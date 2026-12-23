package com.tierpulse.tierpulse

import android.content.Context
import android.os.Build
import android.util.Log
import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

/**
 * 内核加载器：决定从内置 jniLibs 还是从 filesDir/kernel 下的独立更新包加载 EasyTier 内核。
 *
 * 更新包布局：
 *   filesDir/kernel/active.json              -> {"version":"2.7.1+tp.1","file":"v2.7.1+tp.1/libeasytier_android_jni.so","installedAt":...}
 *   filesDir/kernel/v2.7.1+tp.1/libeasytier_android_jni.so
 *
 * 当前进程只能 dlopen 一次同路径的 JNI 库；安装新内核后需要重启 App 才会生效。
 */
object KernelLoader {
    private const val TAG = "TierpulseKernel"
    // 内置内核版本与独立内核发布共用 tools/kernel-version.txt（构建时由 Gradle 注入 BuildConfig），
    // 绝不能在此硬编码，否则内置版本与清单版本不一致会误报有内核更新。
    val BUNDLED_VERSION: String = BuildConfig.BUNDLED_KERNEL_VERSION
    private const val KERNEL_LIB = "libeasytier_android_jni.so"

    @Volatile private var loaded = false
    @Volatile private var usingUpdate = false
    @Volatile private var activeVersion: String = BUNDLED_VERSION
    @Volatile private var activePath: String = ""
    @Volatile private var loadError: String? = null
    @Volatile private var memfd: Int = -1

    init {
        // libtierpulse_core.so 提供 nativeMemfdFromFile，内部用 syscall 创建 memfd。
        runCatching { System.loadLibrary("tierpulse_core") }
    }

    private external fun nativeMemfdFromFile(path: String): Int

    @Synchronized
    fun ensureLoaded(ctx: Context) {
        if (loaded) return
        val app = ctx.applicationContext
        val dir = File(app.filesDir, "kernel")
        val active = File(dir, "active.json")
        if (active.isFile) {
            try {
                val obj = JSONObject(active.readText())
                val version = obj.optString("version", "").trim()
                val rel = obj.optString("file", "").trim()
                val target = File(dir, rel).canonicalFile
                if (version.isNotEmpty() && target.isFile && target.path.startsWith(dir.canonicalPath + File.separator)) {
                    if (tryLoadFile(target)) {
                        loaded = true
                        usingUpdate = true
                        activeVersion = version
                        activePath = target.absolutePath
                        loadError = null
                        Log.i(TAG, "已加载独立更新内核 v$version: ${target.absolutePath}")
                        return
                    }
                } else {
                    loadError = "active.json 指向的内核文件无效"
                }
            } catch (t: Throwable) {
                loadError = "读取 active.json 失败: ${t.message}"
                Log.w(TAG, "读取 active.json 失败", t)
            }
        }
        // 回退到 APK 内置内核
        try {
            System.loadLibrary("easytier_android_jni")
            loaded = true
            usingUpdate = false
            activeVersion = BUNDLED_VERSION
            activePath = "内置 jniLibs/${Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a"}/$KERNEL_LIB"
            Log.i(TAG, "已加载内置 EasyTier 内核 v$BUNDLED_VERSION")
        } catch (t: Throwable) {
            loaded = false
            if (loadError == null) loadError = "加载内置内核失败: ${t.message}"
            Log.e(TAG, "加载内核失败", t)
        }
    }

    private fun tryLoadFile(file: File): Boolean {
        try {
            System.load(file.absolutePath)
            return true
        } catch (t: Throwable) {
            Log.w(TAG, "从应用数据目录直接加载内核失败，尝试 memfd 方式", t)
        }
        // Android 10+ 对应用数据目录有 W^X 限制时，交由 Rust 核心用 memfd_create 复制一份匿名只读内存文件，
        // 再通过 /proc/self/fd/<fd> 交给动态链接器加载。
        try {
            val mfd = nativeMemfdFromFile(file.absolutePath)
            if (mfd >= 0) {
                try {
                    System.load("/proc/self/fd/$mfd")
                    memfd = mfd
                    return true
                } catch (t: Throwable) {
                    runCatching { android.os.ParcelFileDescriptor.adoptFd(mfd).close() }
                    throw t
                }
            }
        } catch (t: Throwable) {
            loadError = "独立内核加载失败: ${t.message}"
            Log.w(TAG, "memfd 加载内核失败", t)
        }
        return false
    }

    private fun kernelDir(ctx: Context): File = File(ctx.applicationContext.filesDir, "kernel")

    fun infoJson(ctx: Context): Map<String, Any?> {
        val active = File(kernelDir(ctx), "active.json")
        var pendingVersion: String? = null
        var pendingPath: String? = null
        if (active.isFile) {
            runCatching {
                val obj = JSONObject(active.readText())
                pendingVersion = obj.optString("version", "")
                pendingPath = obj.optString("file", "")
            }
        }
        return mapOf(
            "loaded" to loaded,
            "usingUpdate" to usingUpdate,
            "version" to activeVersion,
            "activePath" to activePath,
            "bundledVersion" to BUNDLED_VERSION,
            "kernelDir" to kernelDir(ctx).absolutePath,
            "loadError" to loadError,
            "pendingRestart" to (pendingVersion != null && (pendingVersion != activeVersion || !usingUpdate)),
            "pendingVersion" to pendingVersion,
            "pendingPath" to pendingPath,
            "deviceAbi" to (Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a"),
            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
        )
    }

    /** 将已经过 SHA-256 + ELF + JNI 符号校验的临时内核文件安装到 kernel/<version>/ 并写入 active.json。 */
    fun stageKernel(ctx: Context, version: String, tempPath: String): Map<String, Any?> {
        val clean = version.trim()
        if (!Regex("^[A-Za-z0-9._+\\-]{1,48}$").matches(clean)) {
            throw IllegalArgumentException("版本号包含非法字符（仅允许字母、数字、. _ + -）")
        }
        val src = File(tempPath)
        if (!src.isFile) throw IllegalArgumentException("待安装的内核文件不存在")
        val dir = File(kernelDir(ctx), "v$clean")
        if (!dir.exists() && !dir.mkdirs()) throw IllegalStateException("无法创建内核目录")
        val target = File(dir, KERNEL_LIB)
        val tmp = File(dir, "$KERNEL_LIB.tmp")
        FileInputStream(src).use { input ->
            FileOutputStream(tmp).use { out ->
                input.copyTo(out)
                out.fd.sync()
            }
        }
        if (target.exists()) target.delete()
        if (!tmp.renameTo(target)) throw IllegalStateException("写入内核文件失败")
        val activeTmp = File(kernelDir(ctx), "active.json.tmp")
        val active = File(kernelDir(ctx), "active.json")
        val json = JSONObject()
            .put("version", clean)
            .put("file", "v$clean/$KERNEL_LIB")
            .put("installedAt", System.currentTimeMillis())
            .put("size", target.length())
        activeTmp.writeText(json.toString())
        if (active.exists()) active.delete()
        if (!activeTmp.renameTo(active)) throw IllegalStateException("写入 active.json 失败")
        // 清理旧版本目录，仅保留当前版本
        kernelDir(ctx).listFiles()?.forEach { f ->
            if (f.isDirectory && f.name != "v$clean") f.deleteRecursively()
        }
        Log.i(TAG, "已安装内核 v$clean，等待重启生效")
        return infoJson(ctx)
    }

    fun clearKernelUpdate(ctx: Context): Map<String, Any?> {
        val dir = kernelDir(ctx)
        val active = File(dir, "active.json")
        if (active.exists()) active.delete()
        dir.listFiles()?.forEach { f -> if (f.isDirectory) f.deleteRecursively() }
        Log.i(TAG, "已移除独立更新内核，重启后回退到内置 v$BUNDLED_VERSION")
        return infoJson(ctx)
    }
}