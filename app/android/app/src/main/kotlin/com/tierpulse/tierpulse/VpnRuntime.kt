package com.tierpulse.tierpulse

import org.json.JSONObject

/** VPN 与内核运行状态的线程安全快照，供 Flutter 侧轮询。 */
object VpnRuntime {
    @Volatile var state: String = "stopped"
    @Volatile var error: String? = null
    @Volatile var instanceName: String? = null
    @Volatile var ipv4: String = ""
    @Volatile var ipv6: String = ""
    @Volatile var mtu: Int = 1380
    @Volatile var tunFd: Int = -1
    @Volatile var routeCount: Int = 0
    @Volatile var dnsEnabled: Boolean = false
    @Volatile var startedAt: Long = 0
    @Volatile var kernelVersion: String = ""
    /** 最近一次 collectNetworkInfos 的原始 JSON 快照，统一由 VPN 服务线程采集，Flutter 直接读取缓存。 */
    @Volatile var infoJson: String = ""
    @Volatile var updatedAt: Long = System.currentTimeMillis()

    @Synchronized
    fun set(
        state: String = this.state,
        error: String? = this.error,
        clearError: Boolean = false,
        instanceName: String? = this.instanceName,
        ipv4: String = this.ipv4,
        ipv6: String = this.ipv6,
        mtu: Int = this.mtu,
        tunFd: Int = this.tunFd,
        routeCount: Int = this.routeCount,
        dnsEnabled: Boolean = this.dnsEnabled,
        startedAt: Long = this.startedAt,
        kernelVersion: String = this.kernelVersion,
        infoJson: String = this.infoJson,
    ) {
        this.state = state
        this.error = if (clearError) null else error
        this.instanceName = instanceName
        this.ipv4 = ipv4
        this.ipv6 = ipv6
        this.mtu = mtu
        this.tunFd = tunFd
        this.routeCount = routeCount
        this.dnsEnabled = dnsEnabled
        this.startedAt = startedAt
        this.kernelVersion = kernelVersion
        this.infoJson = infoJson
        this.updatedAt = System.currentTimeMillis()
    }

    fun snapshotJson(): Map<String, Any?> = mapOf(
        "state" to state,
        "error" to error,
        "instanceName" to instanceName,
        "ipv4" to ipv4,
        "ipv6" to ipv6,
        "mtu" to mtu,
        "tunFd" to tunFd,
        "routeCount" to routeCount,
        "dnsEnabled" to dnsEnabled,
        "startedAt" to startedAt,
        "kernelVersion" to kernelVersion,
        "infoJson" to infoJson,
        "updatedAt" to updatedAt,
    )

    fun snapshotObject(): JSONObject = JSONObject(snapshotJson())
}