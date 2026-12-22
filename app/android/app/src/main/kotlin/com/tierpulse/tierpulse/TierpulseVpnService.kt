package com.tierpulse.tierpulse

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.system.OsConstants
import android.util.Log
import com.easytier.jni.EasyTierJNI
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * EasyTier 内核的 Android VpnService 宿主。
 *
 * 生命周期（全部在单线程 ScheduledExecutor 上串行执行，避免并发操作 TUN fd / 内核实例）：
 *   1. parseConfig -> runNetworkInstance 启动内核实例
 *   2. 轮询 collectNetworkInfos 等待虚拟 IP 分配
 *   3. 建立 VpnService 接口并把 fd 交给内核 setTunFd
 *   4. 每 2.5 秒采集一次运行信息；代理网段/路由变化时重建 TUN 并动态替换 fd
 */
class TierpulseVpnService : VpnService() {
    companion object {
        private const val TAG = "TierpulseVpn"
        private const val CHANNEL_ID = "tierpulse_vpn"
        private const val NOTIFICATION_ID = 21584

        const val ACTION_START = "com.tierpulse.tierpulse.action.VPN_START"
        const val ACTION_STOP = "com.tierpulse.tierpulse.action.VPN_STOP"
        const val EXTRA_TOML = "toml"
        const val EXTRA_INSTANCE = "instance"
        const val EXTRA_SPEC = "spec"

        const val MAGIC_DNS = "100.100.100.101"
        const val DEFAULT_MTU = 1380

        @Volatile var isActive: Boolean = false
    }

    private data class RouteSpec(
        val routes: List<String> = emptyList(),
        val exitNode: Boolean = false,
        val magicDns: Boolean = true,
        val mtu: Int = DEFAULT_MTU,
        val disallowed: List<String> = emptyList(),
    )

    private data class ParsedInfo(
        val ipv4: String,
        val ipv6: String,
        val kernelVersion: String,
        val peerRoutes: List<String>,
    )

    private var executor: ScheduledExecutorService? = null
    private var monitorFuture: ScheduledFuture<*>? = null
    private var vpnInterface: ParcelFileDescriptor? = null
    private var currentInstance: String? = null
    private var currentRoutes: List<String> = emptyList()
    private var currentSpec: RouteSpec = RouteSpec()
    private var currentInfo: ParsedInfo? = null
    private var pendingRoutes: List<String>? = null
    private var pendingRouteTicks: Int = 0
    private val pendingOldFds = java.util.concurrent.CopyOnWriteArrayList<ParcelFileDescriptor>()
    private val lifecycleLock = Object()
    private val teardownLock = Any()
    @Volatile private var stopRequested = false
    @Volatile private var startGeneration = 0L
    @Volatile private var destroyed = false

    override fun onCreate() {
        super.onCreate()
        executor = Executors.newSingleThreadScheduledExecutor { r ->
            Thread(r, "tierpulse-vpn").apply { isDaemon = true }
        }
        createChannel()
        Log.i(TAG, "VPN 服务已创建")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val exec = executor
        if (exec == null) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        when (intent?.action) {
            ACTION_STOP -> {
                // 立即置位取消标志并唤醒等待中的 doStart，同时把原生状态切为 stopped，
                // 不再让排队的 cleanup 独自承担取消职责（否则会等 doStart 跑满超时）。
                requestStop()
                VpnRuntime.set(
                    state = "stopped", clearError = true, instanceName = null,
                    ipv4 = "", ipv6 = "", tunFd = -1, routeCount = 0,
                    dnsEnabled = false, startedAt = 0, infoJson = "",
                )
                exec.execute { cleanup("stopped", null) }
                return START_NOT_STICKY
            }
            ACTION_START -> {
                val toml = intent.getStringExtra(EXTRA_TOML) ?: ""
                val name = intent.getStringExtra(EXTRA_INSTANCE) ?: ""
                val specJson = intent.getStringExtra(EXTRA_SPEC) ?: "{}"
                if (toml.isBlank() || name.isBlank()) {
                    VpnRuntime.set(state = "error", error = "启动参数不完整", instanceName = null)
                    stopSelf(startId)
                    return START_NOT_STICKY
                }
                // 必须在 5 秒内进入前台
                startForegroundCompat("正在启动 EasyTier 内核…")
                val gen = synchronized(lifecycleLock) {
                    stopRequested = false
                    startGeneration += 1
                    startGeneration
                }
                VpnRuntime.set(
                    state = "starting", clearError = true, instanceName = name,
                    ipv4 = "", ipv6 = "", tunFd = -1, routeCount = 0, startedAt = 0, infoJson = "",
                )
                exec.execute { doStart(toml, name, parseSpec(specJson), gen) }
                return START_NOT_STICKY
            }
            else -> {
                // 系统粘性重启时没有配置，直接退出
                stopSelf(startId)
                return START_NOT_STICKY
            }
        }
    }

    private fun parseSpec(json: String): RouteSpec {
        return try {
            val o = JSONObject(json)
            val routes = mutableListOf<String>()
            o.optJSONArray("routes")?.let { arr ->
                for (i in 0 until arr.length()) {
                    val s = arr.optString(i, "").trim()
                    if (s.isNotEmpty()) routes.add(s)
                }
            }
            val disallowed = mutableListOf<String>()
            o.optJSONArray("disallowed")?.let { arr ->
                for (i in 0 until arr.length()) {
                    val s = arr.optString(i, "").trim()
                    if (s.isNotEmpty()) disallowed.add(s)
                }
            }
            RouteSpec(
                routes = routes,
                exitNode = o.optBoolean("exitNode", false),
                magicDns = o.optBoolean("magicDns", true),
                mtu = o.optInt("mtu", DEFAULT_MTU).let { if (it in 576..9000) it else DEFAULT_MTU },
                disallowed = disallowed,
            )
        } catch (t: Throwable) {
            Log.w(TAG, "解析路由参数失败，使用默认值", t)
            RouteSpec()
        }
    }

    private fun requestStop() {
        synchronized(lifecycleLock) {
            stopRequested = true
            startGeneration += 1
            isActive = false
            lifecycleLock.notifyAll()
        }
    }

    private fun isStartCancelled(gen: Long): Boolean =
        stopRequested || gen != startGeneration || destroyed

    private fun waitForIp(gen: Long, millis: Long) {
        synchronized(lifecycleLock) {
            if (!isStartCancelled(gen)) {
                try { lifecycleLock.wait(millis) } catch (_: InterruptedException) { /* 循环顶重新检查取消位 */ }
            }
        }
    }

    private fun doStart(toml: String, name: String, spec: RouteSpec, gen: Long) {
        // 若 ACTION_STOP 的 cleanup 已先于本任务在 executor 上执行完，必须立刻退出，
        // 避免重新写入 currentInstance 或启动一个无人回收的内核实例。
        if (isStartCancelled(gen)) return
        currentInstance = name
        currentSpec = spec
        currentRoutes = emptyList()
        currentInfo = null
        try {
            // 清理可能残留的同名实例
            runCatching { EasyTierJNI.deleteNetworkInstance(name) }
            EasyTierJNI.parseConfig(toml)
            val runCode = EasyTierJNI.runNetworkInstance(toml)
            if (runCode != 0) throw IllegalStateException("内核启动失败（code=$runCode）")
            Log.i(TAG, "EasyTier 实例已启动: $name")

            // 等待 DHCP / 手动配置的虚拟 IP 可用
            val deadline = System.currentTimeMillis() + 15_000
            var info: ParsedInfo? = null
            var lastJson: String? = null
            while (System.currentTimeMillis() < deadline) {
                if (isStartCancelled(gen)) return
                val json = try {
                    EasyTierJNI.collectNetworkInfos(8)
                } catch (t: Throwable) {
                    Log.w(TAG, "collectNetworkInfos 失败: ${t.message}")
                    null
                }
                if (!json.isNullOrBlank()) lastJson = json
                info = parseInfo(json, name)
                if (info != null && info.ipv4.isNotEmpty()) break
                waitForIp(gen, 250)
            }
            if (isStartCancelled(gen)) return
            val ready = info
            if (ready == null || ready.ipv4.isEmpty()) {
                throw IllegalStateException("等待虚拟 IP 超时：内核未在 15 秒内就绪")
            }
            currentInfo = ready
            VpnRuntime.set(kernelVersion = ready.kernelVersion)

            val routes = computeRoutes(ready, spec)
            establishAndAttach(name, ready, routes, null)
            currentRoutes = routes
            // 在 lifecycleLock 内与 requestStop/onDestroy 串行化“已连接”状态的发布，
            // 确保停止之后绝不会把状态改回 running。
            val published = synchronized(lifecycleLock) {
                if (isStartCancelled(gen)) {
                    false
                } else {
                    VpnRuntime.set(
                        state = "running", clearError = true, instanceName = name,
                        ipv4 = ready.ipv4, ipv6 = ready.ipv6, mtu = spec.mtu,
                        tunFd = vpnInterface?.fd ?: -1, routeCount = routes.size,
                        dnsEnabled = spec.magicDns, startedAt = System.currentTimeMillis(),
                        kernelVersion = ready.kernelVersion, infoJson = lastJson ?: "",
                    )
                    isActive = true
                    true
                }
            }
            if (!published) return // 已建立的 TUN 与实例由排队的 cleanup 立即回收
            updateNotification("已连接 · ${ready.ipv4.substringBefore('/')}")
            Log.i(TAG, "VPN 已建立: ipv4=${ready.ipv4}, ipv6=${ready.ipv6}, routes=${routes.size}, fd=${vpnInterface?.fd}")
            monitorFuture?.cancel(false)
            monitorFuture = executor?.scheduleWithFixedDelay(::monitorTick, 2500, 2500, TimeUnit.MILLISECONDS)
        } catch (t: Throwable) {
            if (isStartCancelled(gen)) {
                Log.i(TAG, "VPN 启动已取消")
                return
            }
            val msg = t.message?.takeIf { it.isNotBlank() } ?: t.javaClass.simpleName
            Log.e(TAG, "启动 VPN 失败: $msg", t)
            cleanup("error", msg)
        }
    }

    private fun monitorTick() {
        if (!isActive) return
        val name = currentInstance ?: return
        try {
            val json = EasyTierJNI.collectNetworkInfos(8)
            val info = parseInfo(json, name) ?: return
            if (!json.isNullOrBlank()) VpnRuntime.set(infoJson = json)
            val spec = currentSpec
            val routes = computeRoutes(info, spec)
            val ipChanged = info.ipv4 != currentInfo?.ipv4 || info.ipv6 != currentInfo?.ipv6
            val routesChanged = routes.toSet() != currentRoutes.toSet()
            if (ipChanged) {
                rebuildTun(name, info, routes)
                pendingRoutes = null
                pendingRouteTicks = 0
            } else if (routesChanged) {
                // 路由集合变化需连续两个采集周期保持一致才重建 TUN，防止对端路由抖动造成反复重载。
                val prev = pendingRoutes
                if (prev != null && prev.toSet() == routes.toSet()) {
                    pendingRouteTicks += 1
                } else {
                    pendingRoutes = routes
                    pendingRouteTicks = 1
                }
                if (pendingRouteTicks >= 2) {
                    rebuildTun(name, info, routes)
                    pendingRoutes = null
                    pendingRouteTicks = 0
                } else {
                    currentInfo = info
                }
            } else {
                pendingRoutes = null
                pendingRouteTicks = 0
                currentInfo = info
            }
            VpnRuntime.set(
                ipv4 = info.ipv4, ipv6 = info.ipv6, mtu = spec.mtu,
                tunFd = vpnInterface?.fd ?: -1, routeCount = currentRoutes.size,
                dnsEnabled = spec.magicDns, kernelVersion = info.kernelVersion,
                infoJson = json ?: VpnRuntime.infoJson,
            )
        } catch (t: Throwable) {
            Log.w(TAG, "监控采集失败: ${t.message}")
        }
    }

    private fun rebuildTun(name: String, info: ParsedInfo, routes: List<String>) {
        val oldFd = vpnInterface
        if (oldFd == null || info.ipv4.isEmpty()) return
        try {
            establishAndAttach(name, info, routes, oldFd)
            currentRoutes = routes
            currentInfo = info
            Log.i(TAG, "路由变化，已重建 TUN 并替换 fd=${vpnInterface?.fd}（${routes.size} 条路由）")
        } catch (t: Throwable) {
            Log.w(TAG, "重建 TUN 失败，保留旧接口: ${t.message}")
        }
    }

    private fun computeRoutes(info: ParsedInfo, spec: RouteSpec): List<String> {
        val out = LinkedHashSet<String>()
        // 本机虚拟网段，保证对端虚拟 IP 走 TUN
        virtualNetworkCidr(info.ipv4)?.let { out.add(it) }
        if (info.ipv6.isNotEmpty()) virtualNetworkCidr(info.ipv6)?.let { out.add(it) }
        if (spec.magicDns) out.add("$MAGIC_DNS/32")
        for (r in info.peerRoutes) if (validateCidr(r) != null) out.add(normalizeCidr(r))
        for (r in spec.routes) if (validateCidr(r) != null) out.add(normalizeCidr(r))
        if (spec.exitNode) {
            out.add("0.0.0.0/0")
            if (info.ipv6.isNotEmpty()) out.add("::/0")
        }
        return out.toList()
    }

    private fun establishAndAttach(name: String, info: ParsedInfo, routes: List<String>, old: ParcelFileDescriptor?) {
        val spec = currentSpec
        val builder = Builder()
            .setSession("TierPulse · $name")
            .setBlocking(false)
            .setMtu(spec.mtu)
        val (v4ip, v4prefix) = splitInet(info.ipv4) ?: throw IllegalStateException("虚拟 IPv4 无效: ${info.ipv4}")
        builder.addAddress(v4ip, v4prefix)
        if (info.ipv6.isNotEmpty()) {
            val (v6ip, v6prefix) = splitInet(info.ipv6) ?: throw IllegalStateException("虚拟 IPv6 无效")
            builder.addAddress(v6ip, v6prefix)
        }
        // 注意：allowFamily 是白名单语义。之前只允许 AF_INET6 会把 IPv4 流量全部挡在 VPN 之外，
        // 导致组网成功但 ping 不通对端虚拟 IPv4。这里显式同时放行 IPv4 与 IPv6。
        try {
            builder.allowFamily(OsConstants.AF_INET)
            if (info.ipv6.isNotEmpty()) builder.allowFamily(OsConstants.AF_INET6)
        } catch (_: Throwable) {
        }
        if (spec.magicDns) {
            builder.addDnsServer(MAGIC_DNS)
        }
        var added = 0
        for (cidr in routes) {
            val parsed = validateCidr(cidr) ?: continue
            try {
                builder.addRoute(parsed.first, parsed.second)
                added++
            } catch (t: Throwable) {
                Log.w(TAG, "添加路由失败 $cidr: ${t.message}")
            }
        }
        val disallowedApps = LinkedHashSet<String>()
        disallowedApps.add(packageName)
        for (p in spec.disallowed) disallowedApps.add(p)
        for (pkg in disallowedApps) {
            try {
                builder.addDisallowedApplication(pkg)
            } catch (t: Throwable) {
                Log.w(TAG, "排除应用失败 $pkg: ${t.message}")
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setMetered(false)
        }
        val newPfd = builder.establish() ?: throw IllegalStateException("VpnService.Builder.establish() 返回 null（请检查 VPN 授权）")
        try {
            val rc = EasyTierJNI.setTunFd(name, newPfd.fd)
            if (rc != 0) throw IllegalStateException("setTunFd 失败（code=$rc）")
        } catch (t: Throwable) {
            runCatching { newPfd.close() }
            throw t
        }
        vpnInterface = newPfd
        if (stopRequested || destroyed) {
            // 若建立 TUN 期间收到停止/销毁，不再把接口留给后续任务，立即释放新 fd。
            runCatching { newPfd.close() }
            if (vpnInterface === newPfd) vpnInterface = null
            return
        }
        if (old != null && old !== newPfd) {
            // setTunFd 只是把新 fd 投递进内核队列，替换是异步完成的。
            // 立刻关闭旧 fd 会让内核读到 EBADF 并可能丢弃共享虚拟网卡上的隧道，
            // 延迟 6 秒关闭，等内核完成 fd 切换后再释放旧描述符。
            pendingOldFds.add(old)
            executor?.schedule({
                runCatching { old.close() }
                pendingOldFds.remove(old)
            }, 6, TimeUnit.SECONDS)
        }
        Log.d(TAG, "TUN 已附加: fd=${newPfd.fd}, routes=$added")
    }

    private fun closeResourcesAndDeleteInstance() {
        synchronized(teardownLock) {
            monitorFuture?.cancel(false)
            monitorFuture = null
            isActive = false
            val name = currentInstance
            currentInstance = null
            if (name != null) {
                try {
                    EasyTierJNI.deleteNetworkInstance(name)
                } catch (t: Throwable) {
                    Log.w(TAG, "停止实例失败: ${t.message}")
                }
            }
            val pfd = vpnInterface
            vpnInterface = null
            if (pfd != null) {
                runCatching { pfd.close() }
            }
            for (old in pendingOldFds) {
                runCatching { old.close() }
            }
            pendingOldFds.clear()
            currentRoutes = emptyList()
            currentInfo = null
            pendingRoutes = null
            pendingRouteTicks = 0
        }
    }

    private fun cleanup(finalState: String, finalError: String?) {
        val wasActive = isActive
        closeResourcesAndDeleteInstance()
        val pair = synchronized(lifecycleLock) {
            if (destroyed) return
            // 若清理与用户停止并发，优先呈现 stopped 而非过时的 error。
            if (stopRequested && finalState == "error") {
                "stopped" to null
            } else {
                finalState to finalError
            }
        }
        VpnRuntime.set(
            state = pair.first, error = pair.second, clearError = pair.second == null, instanceName = null,
            ipv4 = "", ipv6 = "", tunFd = -1, routeCount = 0,
            dnsEnabled = false, startedAt = 0, infoJson = "",
        )
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Throwable) {
        }
        if (wasActive || pair.first != "stopped" || pair.second != null) {
            Log.i(TAG, "VPN 已清理: state=${pair.first}, error=${pair.second}")
        }
        if (!destroyed) stopSelf()
    }

    override fun onRevoke() {
        Log.w(TAG, "VPN 授权被撤销")
        requestStop()
        executor?.execute { cleanup("stopped", "VPN 授权已被系统或其它 VPN 应用撤销") }
        super.onRevoke()
    }

    override fun onDestroy() {
        // 与 doStart 使用同一把锁同步取消与状态发布，避免主线程 shutdownNow 中断 sleep 后被 catch 写成 error。
        requestStop()
        monitorFuture?.cancel(false)
        monitorFuture = null
        val exec = executor
        if (exec != null && !exec.isShutdown) {
            val latch = java.util.concurrent.CountDownLatch(1)
            try {
                exec.execute {
                    try {
                        closeResourcesAndDeleteInstance()
                    } finally {
                        latch.countDown()
                    }
                }
                latch.await(1500, TimeUnit.MILLISECONDS)
            } catch (_: Throwable) {
            }
        }
        closeResourcesAndDeleteInstance()
        synchronized(lifecycleLock) {
            destroyed = true
            VpnRuntime.set(
                state = "stopped", clearError = true, instanceName = null,
                ipv4 = "", ipv6 = "", tunFd = -1, routeCount = 0,
                dnsEnabled = false, startedAt = 0, infoJson = "",
            )
        }
        exec?.shutdown()
        if (exec != null) exec.shutdownNow()
        executor = null
        super.onDestroy()
    }

    // ---------------------------------------------------------------- 通知

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val channel = NotificationChannel(CHANNEL_ID, "TierPulse 组网连接", NotificationManager.IMPORTANCE_LOW)
                channel.description = "显示 EasyTier 组网服务的运行状态"
                channel.setShowBadge(false)
                channel.enableVibration(false)
                channel.setSound(null, null)
                nm.createNotificationChannel(channel)
            }
        }
    }

    private fun buildNotification(text: String): Notification {
        val launch = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE else PendingIntent.FLAG_UPDATE_CURRENT
        val contentIntent = launch?.let { PendingIntent.getActivity(this, 0, it, flags) }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder.setSmallIcon(R.drawable.ic_stat_tierpulse)
            .setContentTitle("TierPulse")
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setShowWhen(false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        if (contentIntent != null) builder.setContentIntent(contentIntent)
        return builder.build()
    }

    private fun startForegroundCompat(text: String) {
        val notification = buildNotification(text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun updateNotification(text: String) {
        try {
            val nm = getSystemService(NotificationManager::class.java)
            nm.notify(NOTIFICATION_ID, buildNotification(text))
        } catch (_: Throwable) {
        }
    }

    // ---------------------------------------------------------------- 数据解析

    private fun splitInet(inet: String): Pair<String, Int>? {
        val idx = inet.indexOf('/')
        if (idx <= 0) return null
        val ip = inet.substring(0, idx)
        val prefix = inet.substring(idx + 1).toIntOrNull() ?: return null
        if (prefix !in 0..128) return null
        return Pair(ip, prefix)
    }

    private fun validateCidr(cidr: String): Pair<String, Int>? {
        val s = cidr.trim()
        val idx = s.indexOf('/')
        if (idx <= 0) return null
        val ip = s.substring(0, idx)
        val prefix = s.substring(idx + 1).toIntOrNull() ?: return null
        return if (ip.contains(':')) {
            if (prefix in 0..128) Pair(ip, prefix) else null
        } else {
            if (prefix in 0..32 && ip.matches(Regex("^\\d{1,3}(\\.\\d{1,3}){3}$")) &&
                ip.split('.').all { (it.toIntOrNull() ?: 256) in 0..255 }
            ) Pair(ip, prefix) else null
        }
    }

    private fun normalizeCidr(cidr: String): String {
        val p = validateCidr(cidr) ?: return cidr.trim()
        return "${p.first}/${p.second}"
    }

    private fun virtualNetworkCidr(inet: String): String? {
        val (ip, prefix) = splitInet(inet) ?: return null
        if (ip.contains(':')) return prefixOrNull6(ip, prefix)
        val parts = ip.split('.').map { it.toIntOrNull() ?: return null }
        if (parts.size != 4 || parts.any { it !in 0..255 }) return null
        val value = (parts[0] shl 24) or (parts[1] shl 16) or (parts[2] shl 8) or parts[3]
        val mask = if (prefix == 0) 0 else (0xFFFFFFFF.toLong() shl (32 - prefix)).toInt()
        val net = value and mask
        val out = "${(net ushr 24) and 0xFF}.${(net ushr 16) and 0xFF}.${(net ushr 8) and 0xFF}.${net and 0xFF}"
        return if (prefix == 0) "$out/0" else "$out/$prefix"
    }

    private fun prefixOrNull6(ip: String, prefix: Int): String? {
        return try {
            val addr = java.net.InetAddress.getByName(ip).address
            if (addr.size != 16) return null
            val bytes = ByteArray(16)
            for (i in 0 until prefix) {
                val bit = 0x80 ushr (i % 8)
                if (addr[i / 8].toInt() and bit != 0) {
                    bytes[i / 8] = (bytes[i / 8].toInt() or bit).toByte()
                }
            }
            val net = java.net.InetAddress.getByAddress(bytes).hostAddress ?: return null
            "$net/$prefix"
        } catch (_: Throwable) {
            null
        }
    }

    private fun decodeInet4(inet: JSONObject?): String? {
        if (inet == null) return null
        val addrObj = inet.optJSONObject("address") ?: return null
        val raw = if (addrObj.has("addr")) addrObj.optLong("addr", 0) else 0
        val addr = raw and 0xFFFFFFFFL
        if (addr == 0L) return null
        val ip = "${(addr shr 24) and 0xFF}.${(addr shr 16) and 0xFF}.${(addr shr 8) and 0xFF}.${addr and 0xFF}"
        val len = inet.optInt("network_length", 24).let { if (it in 0..32) it else 24 }
        return "$ip/$len"
    }

    private fun decodeInet6(inet: JSONObject?): String {
        if (inet == null) return ""
        val addrObj = inet.optJSONObject("address") ?: return ""
        if (!addrObj.has("part1")) return ""
        val parts = longArrayOf(
            addrObj.optLong("part1", 0) and 0xFFFFFFFFL,
            addrObj.optLong("part2", 0) and 0xFFFFFFFFL,
            addrObj.optLong("part3", 0) and 0xFFFFFFFFL,
            addrObj.optLong("part4", 0) and 0xFFFFFFFFL,
        )
        if (parts.all { it == 0L }) return ""
        val groups = ArrayList<String>(8)
        for (p in parts) {
            groups.add(((p shr 16) and 0xFFFF).toString(16))
            groups.add((p and 0xFFFF).toString(16))
        }
        val len = inet.optInt("network_length", 64).let { if (it in 0..128) it else 64 }
        return groups.joinToString(":") + "/$len"
    }

    private fun parseInfo(json: String?, instanceName: String): ParsedInfo? {
        if (json.isNullOrBlank()) return null
        return try {
            val root = JSONObject(json)
            val map = root.optJSONObject("map")
            val info: JSONObject? = if (map != null) {
                // 只取本实例的条目：map 里可能残留其它未删除实例，回退取第一项会把别人的 IP/路由挂到本机 TUN。
                map.optJSONObject(instanceName)
            } else if (root.has("my_node_info")) {
                root
            } else {
                root.optJSONObject(instanceName)
            }
            val my = info?.optJSONObject("my_node_info") ?: return null
            val ipv4 = decodeInet4(my.optJSONObject("virtual_ipv4")) ?: return null
            val ipv6 = decodeInet6(my.optJSONObject("virtual_ipv6"))
            val version = my.optString("version", "")
            // 路由集合按规范化 CIDR 去重排序：内核返回顺序变化时不触发无谓的 TUN 重建。
            val peerRoutes = java.util.TreeSet<String>()
            fun collectRoutes(obj: JSONObject?) {
                val arr = obj?.optJSONArray("proxy_cidrs") ?: return
                for (i in 0 until arr.length()) {
                    val s = arr.optString(i, "").trim()
                    if (s.isNotEmpty()) peerRoutes.add(normalizeCidr(s))
                }
            }
            // 注意：这里只收集对端对外宣告的业务网段（proxy_cidrs）。
            // 不要把每个对端虚拟 IP 动态加入路由：新节点上线会立刻触发 TUN 重建，
            // 而移动端共享 TUN 的替换是异步的，容易打断隧道导致节点刚发现就消失。
            // 对端虚拟 IP 与本机同属虚拟子网，已有网段路由覆盖。
            val pairs = info.optJSONArray("peer_route_pairs")
            if (pairs != null) {
                for (i in 0 until pairs.length()) {
                    val pair = pairs.optJSONObject(i) ?: continue
                    collectRoutes(pair.optJSONObject("route"))
                }
            } else {
                val routes = info.optJSONArray("routes")
                if (routes != null) {
                    for (i in 0 until routes.length()) collectRoutes(routes.optJSONObject(i))
                }
            }
            ParsedInfo(ipv4, ipv6, version, peerRoutes.toList())
        } catch (t: Throwable) {
            Log.w(TAG, "解析网络信息失败: ${t.message}")
            null
        }
    }
}
