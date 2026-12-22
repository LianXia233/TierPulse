import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/labels.dart';
import '../core/store.dart';
import '../form_kit.dart';
import '../gen_kit.dart';
import '../main.dart';
import '../page_kit.dart';
import '../theme.dart';
import '../widgets.dart';

class NodesPage extends StatefulWidget {
  const NodesPage({super.key});

  @override
  State<NodesPage> createState() => _NodesPageState();
}

class _NodesPageState extends State<NodesPage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final tele = store.telemetry;
    final peers = (tele['peers'] as List?) ?? const [];
    final routes = (tele['routes'] as List?) ?? const [];
    final logs = (tele['logs'] as List?) ?? const [];
    final alerts = (tele['alerts'] as List?) ?? const [];
    final connected = store.connected;

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: () => store.refreshTelemetry(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 30),
          children: [
            PmPageHeader(
              title: '节点与路由',
              subtitle: '本机信息、在线设备与路由',
              actions: [
                PmIconAction(
                  icon: Icons.refresh_rounded,
                  onTap: () async {
                    await store.refreshTelemetry();
                    if (context.mounted) {
                      pmToast(context, store.vpnRunning ? '已刷新节点状态' : '当前未连接');
                    }
                  },
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kPagePadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _LocalNodeCard(store: store),
                  if (alerts.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final a in alerts.take(4))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TpNotice(
                          (a as Map)['message']?.toString() ?? '',
                          icon: (a)['level'] == 'error'
                              ? Icons.error_outline_rounded
                              : ((a)['level'] == 'warn'
                                    ? Icons.warning_amber_rounded
                                    : Icons.info_outline_rounded),
                          color: (a)['level'] == 'error'
                              ? context.pm.warn
                              : ((a)['level'] == 'warn'
                                    ? const Color(0xFFE08A1E)
                                    : context.scheme.primary),
                        ),
                      ),
                  ],
                  const SizedBox(height: 12),
                  if (!connected)
                    _NotConnectedCard(
                      running: store.vpnRunning,
                      starting: store.vpnStarting,
                    )
                  else ...[
                    PmSegmented<int>(
                      items: [
                        (value: 0, label: '星图 ${peers.length}'),
                        (value: 1, label: '路由 ${routes.length}'),
                        (value: 2, label: '事件 ${logs.length}'),
                      ],
                      value: _tab,
                      onChanged: (v) => setState(() => _tab = v),
                    ),
                    const SizedBox(height: 12),
                    AnimatedSwitcher(
                      duration: kMid,
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.02),
                            end: Offset.zero,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: KeyedSubtree(
                        key: ValueKey<int>(_tab),
                        child: switch (_tab) {
                          0 => _PeersTab(peers: peers, store: store),
                          1 => _RoutesTab(tele: tele),
                          _ => _EventsTab(logs: logs),
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotConnectedCard extends StatelessWidget {
  const _NotConnectedCard({required this.running, required this.starting});
  final bool running;
  final bool starting;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return PmCard(
      padding: const EdgeInsets.fromLTRB(18, 26, 18, 22),
      child: Column(
        children: [
          PmIconBadge(
            starting ? Icons.sync_rounded : Icons.share_location_rounded,
            color: pm.muted,
            size: 58,
            radius: 19,
          ),
          const SizedBox(height: 14),
          Text(
            starting ? '正在建立连接…' : (running ? '等待虚拟 IP 分配' : '尚未连接组网'),
            style: context.text.titleMedium?.copyWith(fontSize: 16),
          ),
          const SizedBox(height: 6),
          Text(
            starting
                ? '内核正在解析配置、创建隧道并协商虚拟地址，通常几秒内完成。'
                : (running
                      ? '虚拟网卡已启动，正在等待 EasyTier 分配地址与节点信息。'
                      : '连接后这里会实时展示本机节点、在线设备、每条隧道的延迟与丢包，以及完整路由表。'),
            textAlign: TextAlign.center,
            style: context.text.bodySmall?.copyWith(
              fontSize: 12.5,
              color: pm.muted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          PmPrimaryButton(
            label: '前往仪表盘连接',
            icon: Icons.rocket_launch_rounded,
            onPressed: () => HomeNavScope.jump(context, 0),
          ),
        ],
      ),
    );
  }
}

class _LocalNodeCard extends StatelessWidget {
  const _LocalNodeCard({required this.store});
  final TpStore store;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final tele = store.telemetry;
    final connected = store.connected;
    final ad = (tele['advertisedRoutes'] as List?) ?? const [];
    final listeners = ((tele['listeners'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final stunIps = ((tele['stunPublicIps'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final p = store.activeProfile;
    final hostname = tele['hostname']?.toString().isNotEmpty == true
        ? tele['hostname'].toString()
        : (p['hostname']?.toString() ?? '');
    final ipv4 = connected ? (tele['virtualIpv4Inet']?.toString() ?? '') : '';
    final peerId = tele['peerId']?.toString() ?? '';

    return PmCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.alphaBlend(
            context.scheme.primary.withValues(
              alpha: context.isDark ? 0.15 : 0.08,
            ),
            pm.card,
          ),
          pm.card,
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PmIconBadge(
                Icons.smartphone_rounded,
                color: connected ? context.scheme.primary : pm.muted,
                size: 42,
                radius: 13,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '本机节点',
                      style: context.text.bodySmall?.copyWith(
                        color: pm.muted,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hostname.isEmpty ? '未命名设备' : hostname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleLarge?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
              ),
              PmPill(
                label: connected ? '在线' : (store.vpnRunning ? '启动中' : '离线'),
                color: connected ? pm.ok : pm.muted,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (connected && ipv4.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: context.scheme.primary.withValues(
                  alpha: context.isDark ? 0.14 : 0.08,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '虚拟 IPv4 地址',
                          style: context.text.bodySmall?.copyWith(
                            fontSize: 11,
                            color: pm.muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          ipv4,
                          style: context.text.titleMedium?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '复制地址',
                    icon: Icon(
                      Icons.copy_rounded,
                      size: 18,
                      color: context.scheme.primary,
                    ),
                    onPressed: () =>
                        tpCopy(context, ipv4.split('/').first, '已复制虚拟 IPv4'),
                  ),
                ],
              ),
            ),
          if (connected) ...[
            if ((tele['virtualIpv4Inet']?.toString() ?? '').isNotEmpty)
              TpInfoRow(
                label: 'IPv4 网段',
                value: tele['virtualIpv4Inet'].toString(),
                selectable: true,
              ),
            if ((tele['virtualIpv6Inet']?.toString() ?? '').isNotEmpty)
              TpInfoRow(
                label: 'IPv6 地址',
                value: tele['virtualIpv6Inet'].toString(),
                selectable: true,
              ),
            TpInfoRow(
              label: '实例名称',
              value: tele['instanceName']?.toString().isNotEmpty == true
                  ? tele['instanceName'].toString()
                  : (p['instanceName']?.toString() ?? '--'),
            ),
            if ((tele['kernelVersion']?.toString() ?? '').isNotEmpty)
              TpInfoRow(
                label: '内核版本',
                value: 'EasyTier v${tele['kernelVersion']}',
              ),
            if ((tele['natType']?.toString() ?? '').isNotEmpty)
              TpInfoRow(label: 'NAT 类型', value: tele['natType'].toString()),
            if ((tele['publicIpv4']?.toString() ?? '').isNotEmpty)
              TpInfoRow(
                label: '公网 IPv4',
                value: tele['publicIpv4'].toString(),
                selectable: true,
              ),
            if ((tele['publicIpv6']?.toString() ?? '').isNotEmpty)
              TpInfoRow(
                label: '公网 IPv6',
                value: tele['publicIpv6'].toString(),
                selectable: true,
              ),
            if (stunIps.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final ip in stunIps)
                      PmChip(
                        label: ip,
                        icon: Icons.radar_rounded,
                        color: context.scheme.primary,
                      ),
                  ],
                ),
              ),
            if (listeners.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final l in listeners)
                      PmChip(label: l, icon: Icons.hearing_rounded),
                  ],
                ),
              ),
            if (ad.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in ad)
                      PmChip(
                        label: r.toString(),
                        icon: Icons.signpost_outlined,
                        color: const Color(0xFF00A6A6),
                      ),
                  ],
                ),
              ),
          ],
          if (peerId.isNotEmpty) ...[
            const SizedBox(height: 4),
            Divider(height: 1, color: pm.inset),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Peer ID',
                        style: context.text.bodySmall?.copyWith(
                          fontSize: 11,
                          color: pm.muted,
                        ),
                      ),
                      Text(
                        peerId,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '复制 Peer ID',
                  icon: Icon(Icons.copy_rounded, size: 17, color: pm.muted),
                  onPressed: () => tpCopy(context, peerId, '已复制 Peer ID'),
                ),
              ],
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                store.vpnRunning ? '等待内核上报节点信息…' : '连接后显示虚拟地址、公网映射、NAT 类型与监听端口',
                style: context.text.bodySmall?.copyWith(
                  fontSize: 12,
                  color: pm.muted,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 从配置的公共服务器 URI 提取主机名集合（用于匹配中继/打洞服务器连接）。
Set<String> _serverHostsFromProfile(Map<String, dynamic> profile) {
  final out = <String>{};
  for (final raw in (profile['publicServerUrls'] as List?) ?? const []) {
    final s = raw.toString().trim();
    if (s.isEmpty) continue;
    final u = Uri.tryParse(s.contains('://') ? s : 'tcp://$s');
    if (u != null && u.host.isNotEmpty) out.add(u.host.toLowerCase());
  }
  return out;
}

/// PublicServer 承担打洞与中继，不是终端设备。
/// 通过配置的公共服务器主机连接匹配，或无虚拟 IPv4（纯中继角色）识别，不依赖主机名子串。
bool _isRelayServerPeer(Map<String, dynamic> p, [Set<String> serverHosts = const {}]) {
  if (serverHosts.isNotEmpty) {
    for (final c in (p['conns'] as List?) ?? const []) {
      if (c is! Map) continue;
      for (final k in const ['remoteAddr', 'resolvedRemoteAddr', 'localAddr']) {
        final addr = c[k]?.toString() ?? '';
        if (addr.isEmpty) continue;
        final u = Uri.tryParse(addr.contains('://') ? addr : 'tcp://$addr');
        if (u != null && serverHosts.contains(u.host.toLowerCase())) return true;
      }
    }
  }
  final v4 = p['virtualIpv4']?.toString().trim() ?? '';
  return v4.isEmpty;
}

void _copyPeerIp(BuildContext context, Map<String, dynamic> peer) {
  final ip = peer['virtualIpv4']?.toString() ?? '';
  if (ip.isEmpty) {
    pmToast(context, '该节点没有可复制的虚拟 IP');
    return;
  }
  tpCopy(context, ip, '已复制节点 IP：$ip');
}

class _IpCopyChip extends StatelessWidget {
  const _IpCopyChip({required this.ip});
  final String ip;

  @override
  Widget build(BuildContext context) {
    final primary = context.scheme.primary;
    return PmPressable(
      scale: 0.96,
      onTap: () => tpCopy(context, ip, '已复制节点 IP：$ip'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: primary.withValues(alpha: context.isDark ? 0.18 : 0.09),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: primary.withValues(alpha: 0.22)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.copy_rounded, size: 12.5, color: primary),
            const SizedBox(width: 4),
            Text(
              '复制 IP $ip',
              style: context.text.bodySmall?.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IpCopyBar extends StatelessWidget {
  const _IpCopyBar({required this.ip});
  final String ip;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final primary = context.scheme.primary;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: context.isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.lan_rounded, size: 19, color: primary),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '节点虚拟 IP',
                  style: context.text.bodySmall?.copyWith(
                    fontSize: 10.5,
                    color: pm.muted,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  ip,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleMedium?.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          PmPressable(
            scale: 0.94,
            onTap: () => tpCopy(context, ip, '已复制节点 IP：$ip'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.copy_rounded, size: 14, color: Colors.white),
                  const SizedBox(width: 4),
                  Text(
                    '复制 IP',
                    style: context.text.bodySmall?.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PeersTab extends StatelessWidget {
  const _PeersTab({required this.peers, required this.store});
  final List<dynamic> peers;
  final TpStore store;

  @override
  Widget build(BuildContext context) {
    if (peers.isEmpty) {
      return const TpEmptyBox(
        '尚未发现其他在线节点。\n\n请确认：\n• 其他设备使用同一个网络名称与密钥\n• 公共节点模式下网络名称未被误填\n• 手动节点模式下地址与端口可达\n• 防火墙放行 11010 端口（TCP/UDP）',
      );
    }
    final list = peers.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    list.sort((a, b) {
      final ad = a['direct'] == true ? 0 : 1;
      final bd = b['direct'] == true ? 0 : 1;
      if (ad != bd) return ad - bd;
      return ((a['latencyMs'] as num?) ?? 99999).compareTo(
        ((b['latencyMs'] as num?) ?? 99999),
      );
    });
    final serverHosts = _serverHostsFromProfile(store.activeProfile);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopologyStarCard(store: store, peers: list),
        const SizedBox(height: 12),
        Row(
          children: [
            Text(
              '在线节点',
              style: context.text.titleMedium?.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              [
                '${list.where((e) => !_isRelayServerPeer(e, serverHosts)).length} 台设备',
                if (list.any((e) => _isRelayServerPeer(e, serverHosts)))
                  '${list.where((e) => _isRelayServerPeer(e, serverHosts)).length} 个中继服务器',
              ].join(' · '),
              style: context.text.bodySmall?.copyWith(
                fontSize: 12,
                color: context.pm.muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const Spacer(),
            Text(
              '点按星图节点查看明细',
              style: context.text.bodySmall?.copyWith(
                fontSize: 11,
                color: context.pm.muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final p in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _PeerCard(peer: p, serverHosts: serverHosts),
          ),
      ],
    );
  }
}

/// 可视化星形拓扑：中心为本机，按真实路由（下一跳）逐层展开；直连实线、中继流动虚线。
class _TopologyStarCard extends StatefulWidget {
  const _TopologyStarCard({required this.store, required this.peers});
  final TpStore store;
  final List<Map<String, dynamic>> peers;

  @override
  State<_TopologyStarCard> createState() => _TopologyStarCardState();
}

class _TopologyStarCardState extends State<_TopologyStarCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  )..repeat();

  @override
  void initState() {
    super.initState();
    if (!widget.store.animations) _pulse.stop();
  }

  @override
  void didUpdateWidget(covariant _TopologyStarCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.store.animations) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else if (_pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final peers = widget.peers;
    final localPeerId = widget.store.telemetry['peerId']?.toString() ?? '';
    return PmCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      context.scheme.primary.withValues(
                        alpha: context.isDark ? 0.30 : 0.16,
                      ),
                      context.scheme.primary.withValues(
                        alpha: context.isDark ? 0.16 : 0.08,
                      ),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: context.scheme.primary.withValues(alpha: 0.18),
                  ),
                ),
                child: Icon(
                  Icons.hub_rounded,
                  size: 20,
                  color: context.scheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '组网拓扑',
                      style: context.text.titleMedium?.copyWith(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.1,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '点击节点查看详情 / 复制 IP',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(
                        fontSize: 11.5,
                        color: pm.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Builder(
                builder: (context) {
                  final serverHosts = _serverHostsFromProfile(widget.store.activeProfile);
                  final serverCount = peers.where((e) => _isRelayServerPeer(e, serverHosts)).length;
                  final deviceCount = peers.length - serverCount;
                  final label = serverCount > 0
                      ? (deviceCount > 0
                          ? '$deviceCount 设备 · $serverCount 中继'
                          : '$serverCount 个中继服务器')
                      : '${peers.length} 在线';
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: pm.ok.withValues(
                        alpha: context.isDark ? 0.18 : 0.11,
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: pm.ok,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          label,
                          style: context.text.bodySmall?.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: pm.ok,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final probe = _TopoLayout.compute(
                peers: peers,
                width: w,
                height: 330,
                localPeerId: localPeerId,
                serverHosts: _serverHostsFromProfile(widget.store.activeProfile),
              );
              // 简单拓扑使用紧凑高度，避免画布上下留出大片空白
              final double h;
              if (probe.maxDepth <= 1) {
                h = probe.nodes.length == 1
                    ? 172
                    : (probe.nodes.length == 2
                        ? 190
                        : (probe.nodes.length <= 4 ? 330 : 340));
              } else {
                h = 330;
              }
              final layout = _TopoLayout.compute(
                peers: peers,
                width: w,
                height: h,
                localPeerId: localPeerId,
                serverHosts: _serverHostsFromProfile(widget.store.activeProfile),
              );
              final center = layout.center;
              final localIp =
                  (widget.store.telemetry['virtualIpv4']?.toString() ??
                          widget.store.vpnStatus['ipv4']?.toString() ??
                          '')
                      .split('/')
                      .first;
              return Container(
                height: h,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.05),
                    radius: 0.95,
                    colors: [
                      context.scheme.primary.withValues(alpha: context.isDark ? 0.10 : 0.055),
                      context.scheme.primary.withValues(alpha: 0.0),
                    ],
                  ),
                ),
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, _) {
                    final phase = widget.store.animations ? _pulse.value : 0.0;
                    return Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _StarPainter(
                              layout: layout,
                              phase: phase,
                              primary: context.scheme.primary,
                              directColor: pm.ok,
                              relayColor: const Color(0xFFE08A1E),
                              track: pm.track,
                              dark: context.isDark,
                            ),
                          ),
                        ),
                        // 中心本机节点（圆心严格对齐 center，可点击查看本机详情 / 复制 IP）
                        Positioned(
                          left: center.dx - 60,
                          top: center.dy - 37,
                          width: 120,
                          child: PmPressable(
                            scale: 0.96,
                            onTap: () =>
                                _showLocalNodeSheet(context, widget.store),
                            child: Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.topCenter,
                              children: [
                                Column(
                                  children: [
                                    _LocalStarNode(phase: phase),
                                    const SizedBox(height: 1),
                                    Text(
                                      '本机',
                                      style: context.text.bodySmall?.copyWith(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        height: 1.15,
                                      ),
                                    ),
                                    Text(
                                      localIp.isEmpty ? '点击查看详情' : localIp,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.text.bodySmall?.copyWith(
                                        fontSize: 10,
                                        color: pm.muted,
                                        height: 1.25,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (localIp.isNotEmpty)
                                  Positioned(
                                    right: 12,
                                    top: 50,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => tpCopy(
                                        context,
                                        localIp,
                                        '已复制本机 IP：$localIp',
                                      ),
                                      child: Container(
                                        width: 21,
                                        height: 21,
                                        decoration: BoxDecoration(
                                          color: pm.card,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: context.scheme.primary
                                                .withValues(alpha: 0.45),
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(
                                                alpha: 0.10,
                                              ),
                                              blurRadius: 4,
                                              offset: const Offset(0, 1),
                                            ),
                                          ],
                                        ),
                                        child: Icon(
                                          Icons.copy_rounded,
                                          size: 11,
                                          color: context.scheme.primary,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        for (final node in layout.nodes)
                          AnimatedPositioned(
                            key: ValueKey<String>('peer-star-${node.key}'),
                            duration: kMid,
                            curve: Curves.easeOutCubic,
                            left: node.pos.dx - 48,
                            top: node.labelAbove
                                ? node.pos.dy - 23 - 38
                                : node.pos.dy - 23,
                            width: 96,
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0.72, end: 1),
                              duration: kMid,
                              curve: Curves.easeOutBack,
                              builder: (context, scale, child) =>
                                  Transform.scale(scale: scale, child: child),
                              child: _StarPeerNode(
                                peer: node.peer,
                                labelAbove: node.labelAbove,
                                relayed: node.relayed,
                                isServer: node.isServer,
                              ),
                            ),
                          ),
                        if (layout.hiddenCount > 0)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: pm.block.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: pm.inset),
                              ),
                              child: Text(
                                '另有 ${layout.hiddenCount} 个节点',
                                style: context.text.bodySmall?.copyWith(
                                  fontSize: 11,
                                  color: pm.muted,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              );
            },
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: pm.block.withValues(alpha: context.isDark ? 0.35 : 0.5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _StarLegend(color: context.scheme.primary, label: '本机'),
                const SizedBox(width: 12),
                _StarLegend(color: pm.ok, label: '直连'),
                const SizedBox(width: 12),
                _StarLegend(
                  color: const Color(0xFFE08A1E),
                  label: '中继 / 打洞服务器',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

void _showLocalNodeSheet(BuildContext context, TpStore store) {
  final tele = store.telemetry;
  final v4inet =
      tele['virtualIpv4Inet']?.toString() ??
      store.vpnStatus['ipv4']?.toString() ??
      '';
  final v4 = tele['virtualIpv4']?.toString().isNotEmpty == true
      ? tele['virtualIpv4'].toString()
      : v4inet.split('/').first;
  final rows = <(String, String)>[
    (
      '主机名',
      tele['hostname']?.toString() ??
          store.activeProfile['hostname']?.toString() ??
          '--',
    ),
    (
      '实例名称',
      tele['instanceName']?.toString() ??
          store.activeProfile['instanceName']?.toString() ??
          '--',
    ),
    (
      'Peer ID',
      tele['peerId']?.toString().isNotEmpty == true
          ? tele['peerId'].toString()
          : '--',
    ),
    if (v4inet.isNotEmpty) ('IPv4 网段', v4inet),
    if ((tele['virtualIpv6Inet']?.toString() ?? '').isNotEmpty)
      ('IPv6 地址', tele['virtualIpv6Inet'].toString()),
    (
      '内核版本',
      (tele['kernelVersion']?.toString() ?? '').isNotEmpty
          ? 'EasyTier v${tele['kernelVersion']}'
          : (store.effectiveKernelVersion.isNotEmpty
                ? store.effectiveKernelVersion
                : '--'),
    ),
    if ((tele['natType']?.toString() ?? '').isNotEmpty)
      ('NAT 类型', tele['natType'].toString()),
    if ((tele['publicIpv4']?.toString() ?? '').isNotEmpty)
      ('公网 IPv4', tele['publicIpv4'].toString()),
  ];
  showPmSheet<void>(
    context,
    title: '本机节点',
    body: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (v4.isNotEmpty) _IpCopyBar(ip: v4),
          PmCard(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Column(
              children: [
                for (final (label, value) in rows)
                  TpInfoRow(
                    label: label,
                    value: value,
                    selectable:
                        label == 'Peer ID' ||
                        label.contains('IPv4') ||
                        label.contains('IPv6'),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _StarLegend extends StatelessWidget {
  const _StarLegend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: context.text.bodySmall?.copyWith(
            fontSize: 11,
            color: context.pm.muted,
          ),
        ),
      ],
    );
  }
}

class _TopoNode {
  _TopoNode({
    required this.key,
    required this.peer,
    required this.parent,
    required this.depth,
    required this.angle,
    required this.pos,
    required this.labelAbove,
    required this.relayed,
    required this.isServer,
  });

  final String key;
  final Map<String, dynamic> peer;
  final int? parent;
  final int depth;
  final double angle;
  final Offset pos;
  final bool labelAbove;
  final bool relayed;
  final bool isServer;
}

/// 星形布局计算：根据 EasyTier 路由的 nextHopPeerId / cost 还原真实父子关系并分层排布。
class _TopoLayout {
  _TopoLayout({
    required this.center,
    required this.nodes,
    required this.rings,
    required this.maxDepth,
    required this.hiddenCount,
  });

  final Offset center;
  final List<_TopoNode> nodes;
  final List<Size> rings;
  final int maxDepth;
  final int hiddenCount;

  static _TopoLayout compute({
    required List<Map<String, dynamic>> peers,
    required double width,
    required double height,
    required String localPeerId,
    Set<String> serverHosts = const {},
  }) {
    final center = Offset(width / 2, height * 0.5);
    final shown = peers.take(8).toList();
    final hiddenCount = peers.length - shown.length;
    final n = shown.length;
    if (n == 0) {
      return _TopoLayout(
        center: center,
        nodes: const [],
        rings: const [],
        maxDepth: 0,
        hiddenCount: hiddenCount,
      );
    }

    final keyOf = <String>[''];
    final ids = <String, int>{};
    for (var i = 0; i < n; i++) {
      final raw = shown[i]['peerId']?.toString() ?? '';
      final key = raw.isNotEmpty ? raw : 'idx-$i';
      keyOf.add(key);
      ids[key] = i;
    }

    final parents = List<int?>.filled(n, null);
    for (var i = 0; i < n; i++) {
      final p = shown[i];
      final pid = keyOf[i + 1];
      final cost = (p['cost'] as num?)?.toDouble();
      final nh = p['nextHopPeerId']?.toString();
      if (cost != null &&
          cost > 1 &&
          nh != null &&
          nh.isNotEmpty &&
          nh != localPeerId &&
          nh != pid) {
        final pi = ids[nh];
        if (pi != null && pi != i) parents[i] = pi;
      }
    }
    // 若内核快照没有给出下一跳（例如经公共中继服务器转发），将未直连的中继节点挂到唯一的中继服务器下。
    final serverIdxs = <int>[
      for (var i = 0; i < n; i++)
        if (_isRelayServerPeer(shown[i], serverHosts)) i,
    ];
    if (serverIdxs.length == 1) {
      final srv = serverIdxs.first;
      for (var i = 0; i < n; i++) {
        if (i == srv || parents[i] != null) continue;
        final p = shown[i];
        final cost = (p['cost'] as num?)?.toDouble();
        final direct =
            p['direct'] == true ||
            p['relation'] == 'direct' ||
            (cost != null && cost <= 1);
        if (!direct) parents[i] = srv;
      }
    }
    // 打破可能存在的环路，保证树结构
    for (var i = 0; i < n; i++) {
      int? cur = parents[i];
      var steps = 0;
      while (cur != null && steps <= n) {
        if (cur == i) {
          parents[i] = null;
          break;
        }
        cur = parents[cur];
        steps++;
      }
    }

    final depthMemo = List<int?>.filled(n, null);
    int depthOf(int i) {
      final cached = depthMemo[i];
      if (cached != null) return cached;
      final par = parents[i];
      final d = par == null ? 1 : 1 + depthOf(par);
      depthMemo[i] = d;
      return d;
    }

    var maxDepth = 1;
    for (var i = 0; i < n; i++) {
      final d = depthOf(i);
      if (d > maxDepth) maxDepth = d;
    }

    final children = List<List<int>>.generate(n, (_) => <int>[]);
    for (var i = 0; i < n; i++) {
      final par = parents[i];
      if (par != null) children[par].add(i);
    }
    final roots = <int>[
      for (var i = 0; i < n; i++)
        if (parents[i] == null) i,
    ];
    final angles = List<double>.filled(n, 0);
    final rootCount = roots.length;
    for (var r = 0; r < rootCount; r++) {
      final i = roots[r];
      double a;
      if (rootCount == 1) {
        // 单节点放在右侧，与本机保持足够水平间距且不压住中心节点
        a = children[i].isNotEmpty ? -2.30 : 0;
      } else if (rootCount == 2) {
        a = r == 0 ? 0 : math.pi;
      } else {
        a = -math.pi / 2 + r * 2 * math.pi / rootCount;
      }
      angles[i] = a;
    }

    final queue = <int>[...roots];
    var qi = 0;
    while (qi < queue.length) {
      final parent = queue[qi++];
      final kids = children[parent];
      if (kids.isEmpty) continue;
      final bool singleRootWithKids = rootCount == 1 && parent == roots.first;
      if (kids.length == 1) {
        final child = kids[0];
        if (singleRootWithKids) {
          // 单根有子节点：根放在左上，子节点展开到右上，避免与根和本机标签重叠。
          angles[child] = -0.82;
        } else {
          final sign = math.cos(angles[parent]) >= 0 ? -1.0 : 1.0;
          angles[child] = angles[parent] + sign * 0.9;
        }
        queue.add(child);
      } else {
        final baseAngle = singleRootWithKids ? -0.82 : angles[parent];
        final spread = math.min(0.42, 0.26 * kids.length);
        for (var k = 0; k < kids.length; k++) {
          final child = kids[k];
          final frac = kids.length == 1 ? 0.0 : (k / (kids.length - 1)) * 2 - 1;
          angles[child] = baseAngle + frac * spread;
          queue.add(child);
        }
      }
    }

    double rxFor(int d) {
      if (maxDepth <= 1) return math.min(width * 0.33, 122);
      final minRx = math.min(width * 0.29, 104.0);
      final maxRx = math.max(minRx, width / 2 - 50);
      final t = (d - 1) / (maxDepth - 1);
      return minRx + (maxRx - minRx) * t;
    }

    double ryFor(int d) {
      if (maxDepth <= 1) return math.min(height * 0.305, 108.0);
      const minRy = 84.0;
      final maxRy = height / 2 - 66;
      final t = (d - 1) / (maxDepth - 1);
      return minRy + (maxRy - minRy) * t;
    }

    final nodes = <_TopoNode>[];
    for (var i = 0; i < n; i++) {
      final d = depthOf(i);
      final rx = rxFor(d);
      final ry = ryFor(d);
      final rawPos = Offset(
        center.dx + rx * math.cos(angles[i]),
        center.dy + ry * math.sin(angles[i]),
      );
      // 给节点与上下标签留出安全边距，避免被卡片裁切
      final pos = Offset(
        rawPos.dx.clamp(52.0, math.max(52.0, width - 52.0)),
        rawPos.dy.clamp(66.0, math.max(66.0, height - 66.0)),
      );
      final p = shown[i];
      final cost = (p['cost'] as num?)?.toDouble();
      final parent = parents[i];
      final direct =
          p['direct'] == true ||
          p['relation'] == 'direct' ||
          (cost != null && cost <= 1);
      final isServer = _isRelayServerPeer(p, serverHosts);
      final relayed = parent != null || !direct || isServer;
      nodes.add(
        _TopoNode(
          key: keyOf[i + 1],
          peer: p,
          parent: parent,
          depth: d,
          angle: angles[i],
          pos: pos,
          labelAbove: pos.dy < center.dy - 12,
          relayed: relayed,
          isServer: isServer,
        ),
      );
    }

    final rings = <Size>[];
    for (var d = 1; d <= maxDepth; d++) {
      rings.add(Size(rxFor(d), ryFor(d)));
    }
    return _TopoLayout(
      center: center,
      nodes: nodes,
      rings: rings,
      maxDepth: maxDepth,
      hiddenCount: hiddenCount,
    );
  }
}

class _LocalStarNode extends StatelessWidget {
  const _LocalStarNode({required this.phase});
  final double phase;

  @override
  Widget build(BuildContext context) {
    final primary = context.scheme.primary;
    final r = 32 + 10 * phase;
    return SizedBox(
      width: 72,
      height: 72,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: r * 2,
            height: r * 2,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: primary.withValues(alpha: 0.30 * (1 - phase)),
                width: 1.5,
              ),
            ),
          ),
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [
                  primary,
                  Color.lerp(primary, const Color(0xFF00C7B1), 0.55)!,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: primary.withValues(alpha: 0.32),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: const Icon(
              Icons.router_rounded,
              color: Colors.white,
              size: 26,
            ),
          ),
        ],
      ),
    );
  }
}

class _StarPeerNode extends StatelessWidget {
  const _StarPeerNode({
    required this.peer,
    required this.labelAbove,
    required this.relayed,
    required this.isServer,
  });
  final Map<String, dynamic> peer;
  final bool labelAbove;
  final bool relayed;
  final bool isServer;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final p = peer;
    final direct = !relayed;
    final color = isServer
        ? const Color(0xFFE08A1E)
        : (direct ? pm.ok : const Color(0xFFE08A1E));
    final latency = (p['latencyMs'] as num?)?.toDouble();
    final ip = p['virtualIpv4']?.toString() ?? '';
    final rawName = p['hostname']?.toString().isNotEmpty == true
        ? p['hostname'].toString()
        : '未知节点';
    final name = isServer ? '公共中继服务器' : rawName;
    final String sub;
    if (isServer) {
      sub = latency != null && latency > 0
          ? '${formatLatency(latency)} ms · 打洞中继'
          : '打洞 / 中继';
    } else if (latency != null && latency > 0) {
      sub = '${formatLatency(latency)} ms';
    } else {
      sub = direct
          ? '直连'
          : (p['relation'] == 'relay' || relayed
                ? '中继'
                : relationLabel(p['relation']?.toString() ?? 'unknown'));
    }

    Widget circle;
    if (isServer) {
      circle = Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: pm.card,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: color.withValues(alpha: 0.9), width: 2),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.22),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Icon(Icons.dns_rounded, color: color, size: 23),
      );
    } else {
      circle = Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: pm.card,
          shape: BoxShape.circle,
          border: Border.all(color: color.withValues(alpha: 0.9), width: 2),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.22),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Icon(
          direct ? Icons.bolt_rounded : Icons.swap_calls_rounded,
          color: color,
          size: 22,
        ),
      );
    }

    final label = Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
      decoration: BoxDecoration(
        color: pm.card.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: context.text.bodySmall?.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: context.text.bodySmall?.copyWith(
              fontSize: 9.2,
              color: color,
              fontWeight: FontWeight.w700,
              height: 1.15,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    final badge = ip.isEmpty
        ? null
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _copyPeerIp(context, p),
            child: Container(
              width: 21,
              height: 21,
              decoration: BoxDecoration(
                color: pm.card,
                shape: BoxShape.circle,
                border: Border.all(color: color.withValues(alpha: 0.45)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.10),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Icon(Icons.copy_rounded, size: 11, color: color),
            ),
          );

    final circleWithBadge = Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        circle,
        if (badge != null) Positioned(right: -3, bottom: -3, child: badge),
      ],
    );

    final nodeBody = Column(
      mainAxisSize: MainAxisSize.min,
      children: labelAbove
          ? [label, const SizedBox(height: 2), circleWithBadge]
          : [circleWithBadge, const SizedBox(height: 2), label],
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () => _copyPeerIp(context, p),
      child: PmPressable(
        scale: 0.94,
        onTap: () {
          showPmSheet<void>(
            context,
            title: rawName,
            body: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (ip.isNotEmpty) _IpCopyBar(ip: ip),
                  _PeerCard(peer: p, isServer: isServer),
                ],
              ),
            ),
          );
        },
        child: nodeBody,
      ),
    );
  }
}

class _StarPainter extends CustomPainter {
  _StarPainter({
    required this.layout,
    required this.phase,
    required this.primary,
    required this.directColor,
    required this.relayColor,
    required this.track,
    required this.dark,
  });

  final _TopoLayout layout;
  final double phase;
  final Color primary;
  final Color directColor;
  final Color relayColor;
  final Color track;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = layout.center;
    // 分层轨道虚线椭圆
    for (var r = 0; r < layout.rings.length; r++) {
      final ring = layout.rings[r];
      final rect = Rect.fromCenter(
        center: center,
        width: ring.width * 2,
        height: ring.height * 2,
      );
      final orbit = Paint()
        ..color = track.withValues(alpha: dark ? 0.50 : 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.05;
      _drawDashedOval(
        canvas,
        rect,
        orbit,
        dash: 5,
        gap: 7,
        offset: phase * 16 * (r + 1),
      );
    }

    // 实际路由连线：根节点从本机出发，子节点从父节点出发
    for (var i = 0; i < layout.nodes.length; i++) {
      final node = layout.nodes[i];
      final from = node.parent == null
          ? center
          : layout.nodes[node.parent!].pos;
      final to = node.pos;
      final color = node.relayed ? relayColor : directColor;
      final delta = to - from;
      final dist = delta.distance;
      if (dist < 1) continue;
      final dir = delta / dist;
      final startTrim = node.parent == null ? 31.0 : 24.0;
      final endTrim = 24.0;
      if (dist <= startTrim + endTrim + 2) continue;
      final start = from + dir * startTrim;
      final end = to - dir * endTrim;

      if (!node.relayed) {
        final glow = Paint()
          ..color = color.withValues(alpha: 0.14)
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(start, end, glow);
        final line = Paint()
          ..shader = LinearGradient(
            colors: [
              primary.withValues(alpha: 0.55),
              color.withValues(alpha: 0.88),
            ],
          ).createShader(Rect.fromPoints(start, end))
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(start, end, line);
      } else {
        final line = Paint()
          ..color = color.withValues(alpha: 0.75)
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round;
        _drawDashedLine(
          canvas,
          start,
          end,
          line,
          dash: 6,
          gap: 5,
          offset: -phase * 24,
        );
      }

      // 沿连线流动的光点
      final t = (phase + i * 0.19) % 1.0;
      final pos = Offset.lerp(start, end, t)!;
      canvas.drawCircle(
        pos,
        2.3,
        Paint()..color = color.withValues(alpha: 0.95),
      );
      canvas.drawCircle(
        pos,
        5.0,
        Paint()..color = color.withValues(alpha: 0.16),
      );
    }
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint paint, {
    required double dash,
    required double gap,
    double offset = 0,
  }) {
    final total = (b - a).distance;
    if (total <= 0) return;
    final dir = (b - a) / total;
    final period = dash + gap;
    var t = offset % period;
    if (t > 0) t -= period;
    while (t < total) {
      final s = math.max(0.0, t);
      final e = math.min(total, t + dash);
      if (e > s) canvas.drawLine(a + dir * s, a + dir * e, paint);
      t += period;
    }
  }

  void _drawDashedOval(
    Canvas canvas,
    Rect rect,
    Paint paint, {
    double dash = 5,
    double gap = 7,
    double offset = 0,
  }) {
    if (rect.width <= 0 || rect.height <= 0) return;
    // PathMetrics 是单次遍历的惰性迭代器：不要先 isEmpty 再 first，否则会抛出 StateError 导致整条连线都不绘制。
    final it = (Path()..addOval(rect)).computeMetrics().iterator;
    if (!it.moveNext()) return;
    final metric = it.current;
    final total = metric.length;
    if (total <= 0) return;
    final period = dash + gap;
    var d = offset % period;
    while (d < total) {
      final end = math.min(total, d + dash);
      canvas.drawPath(metric.extractPath(d, end), paint);
      d += period;
    }
  }

  @override
  bool shouldRepaint(covariant _StarPainter old) =>
      old.phase != phase ||
      old.layout != layout ||
      old.primary != primary ||
      old.directColor != directColor ||
      old.relayColor != relayColor ||
      old.track != track ||
      old.dark != dark;
}

class _PeerCard extends StatefulWidget {
  const _PeerCard({required this.peer, this.serverHosts = const {}, this.isServer});
  final Map<String, dynamic> peer;
  final Set<String> serverHosts;
  final bool? isServer;

  @override
  State<_PeerCard> createState() => _PeerCardState();
}

class _PeerCardState extends State<_PeerCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final p = widget.peer;
    final direct = p['direct'] == true || p['relation'] == 'direct';
    final isServer = widget.isServer ?? _isRelayServerPeer(p, widget.serverHosts);
    final relColor = direct && !isServer ? pm.ok : const Color(0xFFE08A1E);
    final conns = ((p['conns'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final latency = (p['latencyMs'] as num?)?.toDouble();
    final loss = (p['lossRate'] as num?)?.toDouble() ?? 0;
    final proxyCidrs = ((p['proxyCidrs'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final virtualIp = p['virtualIpv4']?.toString() ?? '';
    final virtualInet = p['virtualIpv4Inet']?.toString() ?? virtualIp;

    return PmCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PmIconBadge(
                isServer
                    ? Icons.dns_rounded
                    : (direct ? Icons.bolt_rounded : Icons.swap_calls_rounded),
                color: relColor,
                size: 40,
                radius: 13,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            p['hostname']?.toString().isNotEmpty == true
                                ? p['hostname'].toString()
                                : '未知节点',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.titleMedium?.copyWith(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        PmPill(
                          label: isServer
                              ? '中继服务器'
                              : relationLabel(
                                  p['relation']?.toString() ?? 'unknown',
                                ),
                          color: relColor,
                          dense: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (virtualInet.isNotEmpty) virtualInet,
                        if ((p['version']?.toString() ?? '').isNotEmpty)
                          'v${p['version']}',
                        tunnelLabel(p['tunnelType']?.toString() ?? ''),
                      ].where((e) => e.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(
                        fontSize: 12,
                        color: pm.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    latency != null && latency > 0
                        ? '${formatLatency(latency)} ms'
                        : '--',
                    style: context.text.titleMedium?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: latency != null && latency > 0
                          ? context.scheme.primary
                          : pm.muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    '${conns.length} 条连接',
                    style: context.text.bodySmall?.copyWith(
                      fontSize: 10.5,
                      color: pm.muted,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _MicroStat(
                  label: '接收',
                  value: formatBytes((p['rxBytes'] as num?) ?? 0),
                  icon: Icons.south_rounded,
                  color: context.scheme.primary,
                ),
              ),
              Expanded(
                child: _MicroStat(
                  label: '发送',
                  value: formatBytes((p['txBytes'] as num?) ?? 0),
                  icon: Icons.north_rounded,
                  color: pm.series2,
                ),
              ),
              Expanded(
                child: _MicroStat(
                  label: '丢包',
                  value: '${(loss * 100).toStringAsFixed(1)}%',
                  icon: Icons.percent_rounded,
                  color: loss > 0.05 ? pm.warn : pm.muted,
                ),
              ),
              Expanded(
                child: _MicroStat(
                  label: '跳数',
                  value: '${p['cost'] ?? 0} / ${p['pathCost'] ?? 0}',
                  icon: Icons.timeline_rounded,
                  color: pm.muted,
                ),
              ),
            ],
          ),
          if (virtualIp.isNotEmpty ||
              proxyCidrs.isNotEmpty ||
              (p['nextHopPeerId'] as num?) != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (virtualIp.isNotEmpty) _IpCopyChip(ip: virtualIp),
                if ((p['nextHopPeerId'] as num?) != null && !direct)
                  PmChip(
                    label: '下一跳 ${p['nextHopPeerId']}',
                    icon: Icons.arrow_forward_rounded,
                    color: const Color(0xFFE08A1E),
                  ),
                for (final c in proxyCidrs)
                  PmChip(
                    label: '子网 $c',
                    icon: Icons.lan_rounded,
                    color: const Color(0xFF00A6A6),
                  ),
                if ((p['peerId']?.toString() ?? '').isNotEmpty)
                  PmChip(
                    label: 'ID ${p['peerId']}',
                    onDelete: () => tpCopy(
                      context,
                      p['peerId'].toString(),
                      '已复制节点 Peer ID',
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Divider(height: 1, color: pm.inset),
          PmPressable(
            scale: 0.99,
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _open ? '收起连接明细' : '查看连接明细（${conns.length}）',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: context.scheme.primary,
                    ),
                  ),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: kMid,
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 19,
                      color: context.scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: kMid,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 6),
                      if (conns.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            '内核尚未上报连接明细',
                            textAlign: TextAlign.center,
                            style: context.text.bodySmall?.copyWith(
                              fontSize: 12,
                              color: pm.muted,
                            ),
                          ),
                        )
                      else
                        for (var i = 0; i < conns.length; i++)
                          _ConnCard(conn: conns[i], index: i),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _MicroStat extends StatelessWidget {
  const _MicroStat({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 3),
            Text(
              label,
              style: context.text.bodySmall?.copyWith(
                fontSize: 10.5,
                color: context.pm.muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.bodySmall?.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _ConnCard extends StatelessWidget {
  const _ConnCard({required this.conn, required this.index});
  final Map<String, dynamic> conn;
  final int index;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final isDirect = conn['isDirect'] == true;
    final closed = conn['isClosed'] == true;
    final features = ((conn['features'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final latency = (conn['latencyMs'] as num?)?.toDouble();
    final loss = (conn['lossRate'] as num?)?.toDouble() ?? 0;
    final color = closed
        ? pm.muted
        : (isDirect ? pm.ok : const Color(0xFFE08A1E));
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: ShapeDecoration(
        color: pm.block.withValues(alpha: context.isDark ? 0.45 : 0.55),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: pm.inset),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                isDirect ? Icons.bolt_rounded : Icons.swap_calls_rounded,
                size: 15,
                color: color,
              ),
              const SizedBox(width: 5),
              Text(
                '连接 ${index + 1}',
                style: context.text.bodySmall?.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              PmPill(
                label: tunnelLabel(conn['tunnelType']?.toString() ?? ''),
                dense: true,
                color: color,
              ),
              if (conn['isClient'] == true) ...[
                const SizedBox(width: 5),
                const PmPill(
                  label: '主动发起',
                  dense: true,
                  color: Color(0xFF5E5CE6),
                ),
              ],
              if (closed) ...[
                const SizedBox(width: 5),
                PmPill(label: '已关闭', dense: true, color: pm.muted),
              ],
              const Spacer(),
              Text(
                latency != null && latency > 0
                    ? '${formatLatency(latency)} ms · ${(loss * 100).toStringAsFixed(1)}%'
                    : '延迟未知',
                style: context.text.bodySmall?.copyWith(
                  fontSize: 11,
                  color: pm.muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _AddrLine(label: '本端', value: conn['localAddr']?.toString() ?? ''),
          _AddrLine(label: '对端', value: conn['remoteAddr']?.toString() ?? ''),
          if ((conn['resolvedRemoteAddr']?.toString() ?? '').isNotEmpty)
            _AddrLine(
              label: '解析',
              value: conn['resolvedRemoteAddr'].toString(),
            ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  '收 ${formatBytes((conn['rxBytes'] as num?) ?? 0)} / ${conn['rxPackets'] ?? 0} 包',
                  style: context.text.bodySmall?.copyWith(
                    fontSize: 11,
                    color: pm.muted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Expanded(
                child: Text(
                  '发 ${formatBytes((conn['txBytes'] as num?) ?? 0)} / ${conn['txPackets'] ?? 0} 包',
                  textAlign: TextAlign.right,
                  style: context.text.bodySmall?.copyWith(
                    fontSize: 11,
                    color: pm.muted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (features.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final f in features)
                  PmChip(label: f, color: context.scheme.primary),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AddrLine extends StatelessWidget {
  const _AddrLine({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 34,
            child: Text(
              label,
              style: context.text.bodySmall?.copyWith(
                fontSize: 11,
                color: context.pm.muted,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: context.text.bodySmall?.copyWith(
                fontSize: 11.5,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoutesTab extends StatelessWidget {
  const _RoutesTab({required this.tele});
  final Map<String, dynamic> tele;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final routes = (tele['routes'] as List?) ?? const [];
    final advertised = ((tele['advertisedRoutes'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final proxies = ((tele['peers'] as List?) ?? const [])
        .whereType<Map>()
        .expand(
          (p) => ((p['proxyCidrs'] as List?) ?? const []).map(
            (e) => '${p['hostname'] ?? p['peerId']} → $e',
          ),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (routes.isEmpty)
          const TpEmptyBox('路由表为空：尚未学习到任何节点路由。')
        else
          for (final raw in routes)
            Builder(
              builder: (context) {
                final r = Map<String, dynamic>.from(raw as Map);
                final latency = (r['pathLatency'] as num?)?.toInt() ?? 0;
                final cidrs = ((r['proxyCidrs'] as List?) ?? const [])
                    .map((e) => e.toString())
                    .toList();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: PmCard(
                    padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
                    radius: 18,
                    child: Row(
                      children: [
                        PmIconBadge(
                          Icons.route_rounded,
                          color: context.scheme.primary,
                          size: 36,
                          radius: 11,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      r['hostname']?.toString().isNotEmpty ==
                                              true
                                          ? r['hostname'].toString()
                                          : '节点 ${r['peerId']}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.text.titleSmall?.copyWith(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  PmPill(
                                    label: '跳数 ${r['cost'] ?? 0}',
                                    dense: true,
                                    color: pm.muted,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                [
                                  if ((r['virtualIpv4']?.toString() ?? '')
                                      .isNotEmpty)
                                    r['virtualIpv4'].toString(),
                                  '下一跳 ${r['nextHopPeerId'] ?? '-'}',
                                  if (latency > 0) '路径延迟 $latency ms',
                                  if ((r['version']?.toString() ?? '')
                                      .isNotEmpty)
                                    'v${r['version']}',
                                ].join(' · '),
                                style: context.text.bodySmall?.copyWith(
                                  fontSize: 11.5,
                                  color: pm.muted,
                                  height: 1.35,
                                ),
                              ),
                              if (cidrs.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 5,
                                  runSpacing: 5,
                                  children: [
                                    for (final c in cidrs)
                                      PmChip(
                                        label: c,
                                        icon: Icons.lan_rounded,
                                        color: const Color(0xFF00A6A6),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        if (advertised.isNotEmpty) ...[
          const TpSubhead('本机广播路由', subtitle: '其他节点可经本机访问这些网段'),
          TpItemBox(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(
              children: [
                for (final a in advertised)
                  TpInfoRow(label: '广播', value: a, selectable: true),
              ],
            ),
          ),
        ],
        if (proxies.isNotEmpty) ...[
          const TpSubhead('节点代理子网', subtitle: '节点通过 proxy_network 共享的局域网段'),
          TpItemBox(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(
              children: [
                for (final p in proxies)
                  TpInfoRow(label: '子网', value: p, selectable: true),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _EventsTab extends StatelessWidget {
  const _EventsTab({required this.logs});
  final List<dynamic> logs;

  @override
  Widget build(BuildContext context) {
    if (logs.isEmpty) return const TpEmptyBox('暂无运行日志。');
    final list = logs
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList()
        .reversed
        .take(120)
        .toList();
    return PmCard(
      padding: const EdgeInsets.fromLTRB(13, 6, 13, 6),
      child: Column(children: [for (final e in list) _NodeLogLine(entry: e)]),
    );
  }
}

class _NodeLogLine extends StatelessWidget {
  const _NodeLogLine({required this.entry});
  final Map<String, dynamic> entry;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final level = entry['level']?.toString() ?? 'info';
    final color = level == 'error'
        ? pm.warn
        : (level == 'warn'
              ? const Color(0xFFE08A1E)
              : (level == 'debug' ? pm.muted : context.scheme.primary));
    final icon = level == 'error'
        ? Icons.error_outline_rounded
        : (level == 'warn'
              ? Icons.warning_amber_rounded
              : (level == 'debug'
                    ? Icons.bug_report_outlined
                    : Icons.bolt_rounded));
    final ts = (entry['ts'] as num?)?.toInt() ?? 0;
    final dt = DateTime.fromMillisecondsSinceEpoch(ts);
    String two(int v) => v.toString().padLeft(2, '0');
    final time = '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 15, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  entry['message']?.toString() ?? '',
                  style: context.text.bodySmall?.copyWith(
                    fontSize: 12.5,
                    height: 1.42,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${entry['source'] ?? 'app'} · $time',
                  style: context.text.bodySmall?.copyWith(
                    fontSize: 10.5,
                    color: pm.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
