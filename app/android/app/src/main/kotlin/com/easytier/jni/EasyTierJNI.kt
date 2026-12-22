package com.easytier.jni

fun interface ConfigServerEventCallback {
    fun onEvent(eventJson: String)
}

/**
 * EasyTier JNI 接口的 TierPulse 包装。
 *
 * 与上游 easytier-contrib/easytier-android-jni 的 Kotlin 声明保持完全一致的包名、类名与
 * external 方法签名，但移除了 `init { System.loadLibrary(...) }`：
 * 由 [com.tierpulse.tierpulse.KernelLoader] 决定加载内置内核还是 filesDir 下的独立更新内核，
 * 从而让 EasyTier 内核可以在不重装 APK 的情况下单独升级。
 */
object EasyTierJNI {
    @JvmStatic external fun setTunFd(instanceName: String, fd: Int): Int

    @JvmStatic external fun parseConfig(config: String): Int

    @JvmStatic external fun runNetworkInstance(config: String): Int

    @JvmStatic
    external fun startConfigServerClient(
        url: String,
        hostname: String?,
        machineId: String,
        secureMode: Boolean,
        callback: ConfigServerEventCallback?
    ): Int

    @JvmStatic external fun stopConfigServerClient(): Int

    @JvmStatic external fun isConfigServerClientConnected(): Boolean

    @JvmStatic external fun retainNetworkInstance(instanceNames: Array<String>?): Int

    @JvmStatic external fun deleteNetworkInstance(instanceName: String): Int

    @JvmStatic external fun collectNetworkInfos(maxLength: Int): String?

    @JvmStatic external fun listInstances(maxLength: Int): String?

    @JvmStatic
    external fun callJsonRpc(
        serviceName: String,
        methodName: String,
        domainName: String?,
        payloadJson: String
    ): String?

    @JvmStatic
    fun callJsonRpc(serviceName: String, methodName: String, payloadJson: String): String? {
        return callJsonRpc(serviceName, methodName, null, payloadJson)
    }

    @JvmStatic external fun getLastError(): String?

    @JvmStatic
    fun stopAllInstances(): Int = retainNetworkInstance(null)

    @JvmStatic
    fun retainSingleInstance(instanceName: String): Int = retainNetworkInstance(arrayOf(instanceName))
}