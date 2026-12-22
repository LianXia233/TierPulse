package com.tierpulse.tierpulse

import android.app.Activity
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import com.easytier.jni.EasyTierJNI
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "tierpulse/native"
        private const val REQ_VPN_PERMISSION = 4201
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val rpcExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "tierpulse-rpc").apply { isDaemon = true }
    }
    private var pendingVpnPermission: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        KernelLoader.ensureLoaded(applicationContext)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        KernelLoader.ensureLoaded(applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result -> handleCall(call, result) }
    }

    private fun handleCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "appInfo" -> result.success(appInfo())
                "appPaths" -> result.success(appPaths())
                "getDeviceAbi" -> result.success(deviceAbi())
                "kernelInfo" -> result.success(KernelLoader.infoJson(this))
                "stageKernel" -> {
                    val version = call.argument<String>("version") ?: ""
                    val path = call.argument<String>("path") ?: ""
                    result.success(KernelLoader.stageKernel(this, version, path))
                }
                "clearKernelUpdate" -> result.success(KernelLoader.clearKernelUpdate(this))
                "restartApp" -> {
                    restartApp()
                    result.success(true)
                }
                "ensureVpnPermission" -> ensureVpnPermission(result)
                "startVpn" -> {
                    val toml = call.argument<String>("toml") ?: ""
                    val instance = call.argument<String>("instanceName") ?: ""
                    val spec = call.argument<String>("specJson") ?: "{}"
                    if (toml.isBlank() || instance.isBlank()) {
                        result.error("BAD_ARGS", "TOML 或实例名为空", null)
                    } else if (VpnService.prepare(this) != null) {
                        result.error("VPN_PERMISSION", "尚未授予 VPN 权限，请先授权", null)
                    } else {
                        val intent = Intent(this, TierpulseVpnService::class.java).apply {
                            action = TierpulseVpnService.ACTION_START
                            putExtra(TierpulseVpnService.EXTRA_TOML, toml)
                            putExtra(TierpulseVpnService.EXTRA_INSTANCE, instance)
                            putExtra(TierpulseVpnService.EXTRA_SPEC, spec)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(intent) else startService(intent)
                        result.success(true)
                    }
                }
                "stopVpn" -> {
                    val intent = Intent(this, TierpulseVpnService::class.java).apply {
                        action = TierpulseVpnService.ACTION_STOP
                    }
                    try {
                        startService(intent)
                    } catch (_: Throwable) {
                        // 服务未运行
                    }
                    result.success(true)
                }
                "vpnStatus" -> result.success(VpnRuntime.snapshotJson())
                "collectInfos" -> {
                    val maxLength = call.argument<Int>("maxLength") ?: 8
                    rpcExecutor.execute {
                        try {
                            val out = EasyTierJNI.collectNetworkInfos(maxLength)
                            mainHandler.post { result.success(out ?: "") }
                        } catch (t: Throwable) {
                            mainHandler.post { result.error("KERNEL_ERROR", t.message ?: "采集网络信息失败", null) }
                        }
                    }
                }
                "listInstances" -> {
                    val maxLength = call.argument<Int>("maxLength") ?: 8
                    rpcExecutor.execute {
                        try {
                            val out = EasyTierJNI.listInstances(maxLength)
                            mainHandler.post { result.success(out ?: "") }
                        } catch (t: Throwable) {
                            mainHandler.post { result.error("KERNEL_ERROR", t.message ?: "列出实例失败", null) }
                        }
                    }
                }
                "kernelTest" -> {
                    // 用于设置页快速检测内核是否可以正常解析最小 TOML
                    rpcExecutor.execute {
                        try {
                            val rc = EasyTierJNI.parseConfig("instance_name = \"tierpulse-selftest\"\n")
                            mainHandler.post { result.success(mapOf("ok" to (rc == 0), "error" to (EasyTierJNI.getLastError() ?: ""))) }
                        } catch (t: Throwable) {
                            mainHandler.post { result.success(mapOf("ok" to false, "error" to (t.message ?: "调用失败"))) }
                        }
                    }
                }
                "callKernelRpc" -> {
                    val service = call.argument<String>("serviceName") ?: ""
                    val method = call.argument<String>("methodName") ?: ""
                    val domain = call.argument<String>("domainName")
                    val payload = call.argument<String>("payloadJson") ?: "{}"
                    rpcExecutor.execute {
                        try {
                            val out = EasyTierJNI.callJsonRpc(service, method, domain, payload)
                            mainHandler.post {
                                result.success(mapOf("ok" to true, "data" to (out ?: ""), "error" to null))
                            }
                        } catch (t: Throwable) {
                            mainHandler.post {
                                val msg = t.message?.takeIf { it.isNotBlank() }
                                    ?: EasyTierJNI.getLastError() ?: t.javaClass.simpleName
                                result.success(mapOf("ok" to false, "data" to null, "error" to msg))
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        } catch (t: Throwable) {
            result.error("NATIVE_ERROR", t.message ?: t.javaClass.simpleName, null)
        }
    }

    private fun ensureVpnPermission(result: MethodChannel.Result) {
        val prepare = VpnService.prepare(this)
        if (prepare == null) {
            result.success(true)
            return
        }
        pendingVpnPermission?.success(false)
        pendingVpnPermission = result
        try {
            startActivityForResult(prepare, REQ_VPN_PERMISSION)
        } catch (t: Throwable) {
            pendingVpnPermission = null
            result.error("VPN_PERMISSION", "无法打开 VPN 授权页面: ${t.message}", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_VPN_PERMISSION) {
            val pending = pendingVpnPermission
            pendingVpnPermission = null
            pending?.success(resultCode == Activity.RESULT_OK && VpnService.prepare(this) == null)
        }
    }

    private fun restartApp() {
        val launch = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else PendingIntent.FLAG_UPDATE_CURRENT
        val pi = PendingIntent.getActivity(this, 0x5450, launch, flags)
        try {
            val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.set(AlarmManager.RTC, System.currentTimeMillis() + 450, pi)
        } catch (_: Throwable) {
            startActivity(launch)
        }
        mainHandler.postDelayed({ Runtime.getRuntime().exit(0) }, 500)
    }

    private fun deviceAbi(): String = Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a"

    private fun appPaths(): Map<String, Any?> = mapOf(
        "filesDir" to filesDir.absolutePath,
        "cacheDir" to cacheDir.absolutePath,
        "kernelDir" to java.io.File(filesDir, "kernel").absolutePath,
        "nativeLibDir" to (applicationInfo.nativeLibraryDir ?: ""),
    )

    private fun appInfo(): Map<String, Any?> {
        val pm = packageManager
        var versionName = "1.0.0"
        var versionCode = 1L
        try {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(packageName, android.content.pm.PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(packageName, 0)
            }
            versionName = info.versionName ?: versionName
            versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
        } catch (_: Throwable) {
        }
        return mapOf(
            "packageName" to packageName,
            "versionName" to versionName,
            "versionCode" to versionCode,
            "deviceAbi" to deviceAbi(),
            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    override fun onDestroy() {
        pendingVpnPermission?.success(false)
        pendingVpnPermission = null
        super.onDestroy()
    }
}