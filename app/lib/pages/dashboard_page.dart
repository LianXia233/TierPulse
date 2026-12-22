import 'dart:async';

import 'package:flutter/material.dart';

import '../core/labels.dart';
import '../core/store.dart';
import '../main.dart';
import '../page_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'preset_sheet.dart';
import 'tools_page.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  Future<void> _toggle(TpStore store) async {
    if (store.busy) {
      pmToast(context, store.vpnStarting ? '正在连接，请稍候…' : '正在断开…');
      return;
    }
    final err = await store.toggleConnection();
    if (!mounted) return;
    if (err != null) {
      _showErrorSheet(err);
    }
  }

  void _showErrorSheet(String message) {
    showPmSheet<void>(context,
      title: '无法建立连接',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: context.pm.warnSoft, borderRadius: BorderRadius.circular(16)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline_rounded, color: context.pm.warn, size: 20),
                const SizedBox(width: 9),
                Expanded(child: SelectableText(message, style: TextStyle(fontSize: 13, height: 1.45, color: context.pm.warn))),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text('常见原因：网络名称/密钥不符合规则、手动节点地址无效、未授予 VPN 权限或内核未成功加载。可以前往「工具 → 配置体检」逐项排查。', style: context.text.bodySmall?.copyWith(color: context.pm.muted, height: 1.5)),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: PmPrimaryButton(
                  label: '配置体检',
                  icon: Icons.fact_check_rounded,
                  onPressed: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ToolDetailPage(kind: 'audit')));
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final tele = store.telemetry;
    final traffic = (tele['traffic'] as Map?) ?? const {};
    final rx = (traffic['rxBps'] as num?)?.toDouble() ?? 0;
    final tx = (traffic['txBps'] as num?)?.toDouble() ?? 0;
    final rxHistory = ((traffic['rxHistory'] as List?) ?? const []).map((e) => bytesToMbps((e as num?) ?? 0)).toList();
    final txHistory = ((traffic['txHistory'] as List?) ?? const []).map((e) => bytesToMbps((e as num?) ?? 0)).toList();
    final peers = (tele['peers'] as List?) ?? const [];
    final alerts = (tele['alerts'] as List?) ?? const [];
    final logs = (tele['logs'] as List?) ?? const [];

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: () async {
          await store.refreshTelemetry();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            PmPageHeader(
              title: 'TierPulse',
              subtitle: 'EasyTier 点对点组网',
              actions: [
                PmIconAction(icon: Icons.settings_rounded, onTap: () => HomeNavScope.jump(context, 4)),
                PmIconAction(
                  icon: store.themeMode == ThemeMode.dark
                      ? Icons.dark_mode_rounded
                      : store.themeMode == ThemeMode.light
                          ? Icons.light_mode_rounded
                          : Icons.brightness_auto_rounded,
                  onTap: store.cycleTheme,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kPagePadding),
              child: Column(
                children: [
                  _HeroCard(store: store),
                  if (store.kernelUpdateAvailable) ...[
                    const SizedBox(height: 10),
                    _KernelUpdateBar(version: store.kernelLatestVersion),
                  ],
                  if (alerts.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final a in alerts.take(3)) Padding(padding: const EdgeInsets.only(bottom: 8), child: _AlertBar(alert: Map<String, dynamic>.from(a as Map))),
                  ],
                  const SizedBox(height: 12),
                  _ConnectionCard(store: store, rx: rx, tx: tx, onToggle: () => _toggle(store)),
                ],
              ),
            ),
            PmSectionTitle('实时流量曲线', subtitle: '过去一分钟隧道下载 / 上传速率', trailing: Text('峰值 ${formatBpsPeak(rxHistory, txHistory)}', style: context.text.bodySmall?.copyWith(color: context.pm.muted))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kPagePadding),
              child: PmCard(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
                child: Column(
                  children: [
                    if (rxHistory.length < 2)
                      SizedBox(
                        height: 112,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.show_chart_rounded, size: 34, color: context.pm.muted.withValues(alpha: 0.6)),
                              const SizedBox(height: 8),
                              Text(store.vpnRunning ? '正在采样流量，稍候即可看到曲线…' : '连接后这里会显示实时流量曲线', style: context.text.bodySmall?.copyWith(color: context.pm.muted)),
                            ],
                          ),
                        ),
                      )
                    else
                      PmChart(
                        values: rxHistory,
                        secondary: txHistory,
                        height: 112,
                        maxValue: null,
                        color: context.scheme.primary,
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: PmStat(label: '累计下载', value: formatBytes((traffic['rxTotal'] as num?) ?? 0), icon: Icons.south_rounded, tint: context.scheme.primary)),
                        Expanded(child: PmStat(label: '累计上传', value: formatBytes((traffic['txTotal'] as num?) ?? 0), icon: Icons.north_rounded, tint: context.pm.series2)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            PmSectionTitle('在线节点', subtitle: peers.isEmpty ? '网络中的其他设备会显示在这里' : '共 ${peers.length} 个节点 · 直连优先展示', trailing: _TextAction(label: '查看全部', onTap: () => HomeNavScope.jump(context, 2))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kPagePadding),
              child: AnimatedSize(
                duration: kMid,
                curve: Curves.easeOutCubic,
                child: peers.isEmpty
                    ? PmCard(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                        child: Row(
                          children: [
                            PmIconBadge(Icons.share_location_rounded, color: context.pm.muted, size: 38, radius: 12),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(store.vpnRunning ? '尚未发现其他节点' : '未连接网络', style: context.text.titleMedium?.copyWith(fontSize: 14)),
                                  const SizedBox(height: 2),
                                  Text(
                                    store.vpnRunning ? '确保其他设备使用同一网络名称与密钥并已上线；公共节点发现通常需要数秒。' : '开启连接后，这里会预览在线设备、直连/中继关系和延迟。',
                                    style: context.text.bodySmall?.copyWith(color: context.pm.muted, height: 1.4, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )
                    : Column(
                        children: [
                          for (final p in peers.take(3)) Padding(padding: const EdgeInsets.only(bottom: 8), child: _PeerMiniCard(peer: Map<String, dynamic>.from(p as Map))),
                        ],
                      ),
              ),
            ),
            const PmSectionTitle('快捷工具', subtitle: '配置预览、体检与日志 · 本地核心真实执行'),
            const _QuickToolsGrid(),
            PmSectionTitle('最近事件', subtitle: '内核与 App 运行记录', trailing: _TextAction(label: '全部日志', onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ToolDetailPage(kind: 'logs'))))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kPagePadding),
              child: PmCard(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                child: logs.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Center(child: Text('暂无事件记录', style: context.text.bodySmall?.copyWith(color: context.pm.muted))),
                      )
                    : Column(
                        children: [
                          for (final l in logs.reversed.take(6).toList())
                            _LogLine(entry: Map<String, dynamic>.from(l as Map), compact: true),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.store, required this.rx, required this.tx, required this.onToggle});
  final TpStore store;
  final double rx;
  final double tx;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final scheme = context.scheme;
    final running = store.vpnRunning;
    final starting = store.vpnStarting;
    final stopping = store.vpnStopping;
    final statusColor = running ? pm.ok : ((starting || stopping) ? const Color(0xFFFF9F0A) : pm.muted);
    final statusText = running ? '已连接' : (starting ? '连接中' : (stopping ? '断开中' : (store.vpnError ? '启动失败' : '未连接')));
    final String caption;
    if (running) {
      final inst = store.telemetry['instanceName']?.toString() ?? '';
      caption = '${store.activeProfile['name'] ?? '当前网络'}${inst.isEmpty ? '' : ' · $inst'}';
    } else if (starting) {
      caption = '正在启动 EasyTier 内核并等待虚拟 IP 分配…';
    } else if (stopping) {
      caption = '正在释放 TUN 设备并通知系统断开…';
    } else if (store.vpnError) {
      caption = '上次启动失败，可点击重试，或先到工具 → 配置体检排查';
    } else {
      caption = '确认网络名称与密钥已填写后，点击建立组网隧道';
    }

    return PmCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.alphaBlend(scheme.primary.withValues(alpha: context.isDark ? 0.13 : 0.07), pm.card),
          pm.card,
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PmIconBadge(running ? Icons.speed_rounded : Icons.power_settings_new_rounded, color: running ? scheme.primary : pm.muted, size: 32, radius: 10),
              const SizedBox(width: 9),
              Expanded(child: Text(running ? '实时速率' : '组网连接', style: context.text.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w700))),
              PmPill(label: statusText, dense: true, color: statusColor),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _RateTile(icon: Icons.south_rounded, color: scheme.primary, label: '下载', value: formatRate(rx), mbps: bytesToMbps(rx), active: running)),
              const SizedBox(width: 10),
              Expanded(child: _RateTile(icon: Icons.north_rounded, color: pm.series2, label: '上传', value: formatRate(tx), mbps: bytesToMbps(tx), active: running)),
            ],
          ),
          const SizedBox(height: 12),
          PmPrimaryButton(
            label: stopping ? '正在断开…' : (starting ? '正在连接…' : (running ? '断开连接' : '立即连接')),
            icon: running ? Icons.stop_rounded : Icons.play_arrow_rounded,
            destructive: running || store.vpnError,
            loading: starting || stopping,
            onPressed: store.busy ? null : onToggle,
          ),
          const SizedBox(height: 8),
          Text(caption, textAlign: TextAlign.center, style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted, height: 1.35)),
        ],
      ),
    );
  }
}

class _RateTile extends StatelessWidget {
  const _RateTile({required this.icon, required this.color, required this.label, required this.value, required this.mbps, required this.active});
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final double mbps;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final c = active ? color : pm.muted;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: pm.block,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pm.inset),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: c),
              const SizedBox(width: 4),
              Text(label, style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted, fontWeight: FontWeight.w600)),
              const Spacer(),
              Text('${formatMbpsValue(mbps)} Mbps', style: context.text.bodySmall?.copyWith(fontSize: 10, color: pm.muted, fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: context.text.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w800, color: active ? context.scheme.onSurface : pm.muted, letterSpacing: -0.3, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 13, color: pm.muted),
            const SizedBox(width: 4),
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted))),
          ],
        ),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: context.text.titleMedium?.copyWith(fontSize: 18, fontWeight: FontWeight.w700, height: 1.15, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
      ],
    );
  }
}

String formatBpsPeak(List<double> rx, List<double> tx) {
  double m = 0;
  for (final v in rx) {
    if (v > m) m = v;
  }
  for (final v in tx) {
    if (v > m) m = v;
  }
  return '${formatMbpsValue(m)} Mbps';
}

class _TextAction extends StatelessWidget {
  const _TextAction({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PmPressable(
      scale: 0.94,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.scheme.primary)),
            Icon(Icons.chevron_right_rounded, size: 17, color: context.scheme.primary),
          ],
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.store});
  final TpStore store;

  String _stateLabel() {
    if (store.vpnRunning) return '已连接';
    if (store.vpnStarting) return '连接中';
    if (store.vpnStopping) return '断开中';
    if (store.vpnError) return '启动失败';
    return '未连接';
  }

  Color _stateColor(BuildContext context) {
    if (store.vpnRunning) return context.pm.ok;
    if (store.vpnStarting || store.vpnStopping) return const Color(0xFFFF9F0A);
    if (store.vpnError) return context.pm.warn;
    return context.pm.muted;
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final scheme = context.scheme;
    final tele = store.telemetry;
    final profile = store.activeProfile;
    final connected = store.vpnRunning;
    final startedAt = (store.vpnStatus['startedAt'] as num?)?.toInt() ?? 0;
    final peers = (tele['peers'] as List?) ?? const [];
    final virtualIp = tele['virtualIpv4Inet']?.toString() ?? (connected ? '分配中…' : '');
    final networkName = profile['networkName']?.toString() ?? '';

    return PmCard(
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 16),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.alphaBlend(scheme.primary.withValues(alpha: context.isDark ? 0.16 : 0.09), pm.card),
          pm.card,
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PmIconBadge(connected ? Icons.hub_rounded : Icons.lan_outlined, color: connected ? scheme.primary : pm.muted, size: 40, radius: 13),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('组网状态', style: context.text.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      connected
                          ? '${profile['name'] ?? '当前网络'} · ${methodLabel(profile['networkingMethod']?.toString() ?? 'public')}'
                          : '${profile['name'] ?? '当前网络'} · ${methodLabel(profile['networkingMethod']?.toString() ?? 'public')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted),
                    ),
                  ],
                ),
              ),
              AnimatedContainer(
                duration: kMid,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: ShapeDecoration(
                  color: _stateColor(context).withValues(alpha: context.isDark ? 0.2 : 0.12),
                  shape: const StadiumBorder(),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: kMid,
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(color: _stateColor(context), shape: BoxShape.circle, boxShadow: connected ? [BoxShadow(color: _stateColor(context).withValues(alpha: 0.6), blurRadius: 7)] : null),
                    ),
                    const SizedBox(width: 6),
                    Text(_stateLabel(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _stateColor(context))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(connected ? '虚拟 IPv4 地址' : '网络名称', style: context.text.bodySmall?.copyWith(color: pm.muted, fontSize: 11.5)),
                    const SizedBox(height: 3),
                    Text(
                      connected ? (virtualIp.isEmpty ? '分配中…' : virtualIp) : (networkName.trim().isEmpty ? '未填写网络名称' : networkName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleLarge?.copyWith(
                        fontSize: connected ? 23 : 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: (!connected && networkName.trim().isEmpty) ? pm.muted : null,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (connected)
                PmPill(
                  label: (tele['natType']?.toString().isNotEmpty == true) ? tele['natType'].toString() : 'NAT 未知',
                  icon: Icons.router_rounded,
                  dense: true,
                )
              else if (networkName.trim().isEmpty)
                PmPressable(
                  scale: 0.94,
                  onTap: () => HomeNavScope.jump(context, 1),
                  child: PmPill(label: '去填写', icon: Icons.edit_rounded, dense: true, color: scheme.primary),
                )
              else
                PmPill(label: authModeLabel(profile['authMode']?.toString() ?? 'psk'), icon: Icons.key_rounded, dense: true),
            ],
          ),
          if (store.vpnError && store.vpnErrorMessage.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
              decoration: BoxDecoration(color: pm.warnSoft, borderRadius: BorderRadius.circular(13)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline_rounded, size: 17, color: pm.warn),
                  const SizedBox(width: 7),
                  Expanded(child: Text(store.vpnErrorMessage, style: TextStyle(fontSize: 12, height: 1.4, color: pm.warn))),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Divider(height: 1, color: pm.inset),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _HeroStat(label: '在线节点', value: connected ? '${peers.length} 个' : '--', icon: Icons.devices_rounded)),
              Expanded(child: _HeroStat(label: '在线时长', value: connected && startedAt > 0 ? _fmtDuration(DateTime.now().millisecondsSinceEpoch - startedAt) : '--', icon: Icons.timer_outlined)),
              Expanded(
                child: _HeroStat(
                  label: '内核版本',
                  value: (tele['kernelVersion']?.toString().isNotEmpty == true)
                      ? 'v${tele['kernelVersion']}'
                      : (store.kernelInfo['loaded'] == true ? 'v${store.effectiveKernelVersion}' : '未加载'),
                  icon: Icons.memory_rounded,
                ),
              ),
            ],
          ),
          if (connected) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.public_rounded, size: 13, color: pm.muted),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    [
                      if ((tele['hostname']?.toString() ?? '').isNotEmpty) tele['hostname'].toString(),
                      if ((tele['publicIpv4']?.toString() ?? '').isNotEmpty) '公网 ${tele['publicIpv4']}',
                      if ((tele['routes'] as List?)?.isNotEmpty == true) '${(tele['routes'] as List).length} 个可达节点',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall?.copyWith(fontSize: 11, color: pm.muted),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

String _fmtDuration(int ms) {
  if (ms <= 0) return '00:00';
  final s = ms ~/ 1000;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  if (h > 0) return '$h:${two(m)}:${two(sec)}';
  return '${two(m)}:${two(sec)}';
}

class _KernelUpdateBar extends StatelessWidget {
  const _KernelUpdateBar({required this.version});
  final String version;

  @override
  Widget build(BuildContext context) {
    final color = context.scheme.primary;
    return PmPressable(
      scale: 0.98,
      onTap: () => HomeNavScope.jump(context, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        decoration: BoxDecoration(color: color.withValues(alpha: context.isDark ? 0.16 : 0.09), borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            Icon(Icons.system_update_alt_rounded, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '发现新内核 v$version，点击前往设置安装',
                style: TextStyle(fontSize: 12.5, height: 1.4, color: color, fontWeight: FontWeight.w700),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: color),
          ],
        ),
      ),
    );
  }
}

class _AlertBar extends StatelessWidget {
  const _AlertBar({required this.alert});
  final Map<String, dynamic> alert;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final level = alert['level']?.toString() ?? 'info';
    final color = level == 'error' ? pm.warn : (level == 'warn' ? const Color(0xFFE08A1E) : context.scheme.primary);
    final icon = level == 'error' ? Icons.error_outline_rounded : (level == 'warn' ? Icons.warning_amber_rounded : Icons.info_outline_rounded);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: color.withValues(alpha: context.isDark ? 0.15 : 0.09), borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(alert['message']?.toString() ?? '', style: TextStyle(fontSize: 12.5, height: 1.4, color: color, fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}

class _PeerMiniCard extends StatelessWidget {
  const _PeerMiniCard({required this.peer});
  final Map<String, dynamic> peer;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final direct = peer['direct'] == true || peer['relation'] == 'direct';
    final relColor = direct ? pm.ok : const Color(0xFFE08A1E);
    final latency = (peer['latencyMs'] as num?)?.toDouble();
    final loss = (peer['lossRate'] as num?)?.toDouble() ?? 0;
    return PmCard(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      radius: 18,
      onTap: () => HomeNavScope.jump(context, 2),
      child: Row(
        children: [
          PmIconBadge(direct ? Icons.bolt_rounded : Icons.swap_calls_rounded, color: relColor, size: 38, radius: 12),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        peer['hostname']?.toString() ?? '未知节点',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 7),
                    PmPill(label: relationLabel(peer['relation']?.toString() ?? 'unknown'), color: relColor, dense: true),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if ((peer['virtualIpv4']?.toString() ?? '').isNotEmpty) peer['virtualIpv4'].toString(),
                    tunnelLabel(peer['tunnelType']?.toString() ?? ''),
                    if ((peer['version']?.toString() ?? '').isNotEmpty) 'v${peer['version']}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                latency != null && latency > 0 ? '${formatLatency(latency)} ms' : '--',
                style: context.text.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w700, color: latency != null && latency > 0 ? context.scheme.primary : pm.muted, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              if (loss > 0) Text('丢包 ${(loss * 100).toStringAsFixed(0)}%', style: context.text.bodySmall?.copyWith(fontSize: 10.5, color: loss > 0.1 ? pm.warn : pm.muted)),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickToolsGrid extends StatelessWidget {
  const _QuickToolsGrid();

  static const _tools = [
    (kind: 'toml', icon: Icons.description_rounded, label: 'TOML 预览', subtitle: '完整内核配置', color: Color(0xFF5E5CE6)),
    (kind: 'audit', icon: Icons.fact_check_rounded, label: '配置体检', subtitle: '错误与建议', color: Color(0xFFFF8D28)),
    (kind: 'logs', icon: Icons.terminal_rounded, label: '运行日志', subtitle: '内核 + App', color: Color(0xFFCB30E0)),
    (kind: 'kerneltest', icon: Icons.memory_rounded, label: '内核自检', subtitle: '加载与符号', color: Color(0xFF8E8E93)),
    (kind: 'rpc', icon: Icons.api_rounded, label: 'RPC 调试', subtitle: 'JSON-RPC 接口', color: Color(0xFF00C7BE)),
    (kind: 'presets', icon: Icons.auto_awesome_rounded, label: '场景预设', subtitle: '一键套用', color: Color(0xFFFF2D55)),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kPagePadding),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: _tools.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 0.92,
        ),
        itemBuilder: (context, index) {
          final t = _tools[index];
          return PmCard(
            padding: const EdgeInsets.all(12),
            radius: 18,
            onTap: () {
              if (t.kind == 'presets') {
                showPresetSheet(context);
              } else {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => ToolDetailPage(kind: t.kind)));
              }
            },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                PmIconBadge(t.icon, color: t.color, size: 36, radius: 11),
                const SizedBox(height: 7),
                Text(
                  t.label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall?.copyWith(fontWeight: FontWeight.w600, fontSize: 12),
                ),
                const SizedBox(height: 2),
                Text(
                  t.subtitle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall?.copyWith(fontSize: 9.5, color: context.pm.muted),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LogLine extends StatelessWidget {
  const _LogLine({required this.entry, this.compact = false});
  final Map<String, dynamic> entry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final level = entry['level']?.toString() ?? 'info';
    final color = level == 'error' ? pm.warn : (level == 'warn' ? const Color(0xFFE08A1E) : (level == 'debug' ? pm.muted : context.scheme.primary));
    final icon = level == 'error' ? Icons.error_outline_rounded : (level == 'warn' ? Icons.warning_amber_rounded : Icons.bolt_rounded);
    final ts = (entry['ts'] as num?)?.toInt() ?? 0;
    final dt = DateTime.fromMillisecondsSinceEpoch(ts);
    String two(int v) => v.toString().padLeft(2, '0');
    final time = '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 6 : 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 15, color: color)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry['message']?.toString() ?? '', style: context.text.bodySmall?.copyWith(fontSize: compact ? 12 : 12.5, height: 1.4, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text('${entry['source'] ?? 'app'} · $time', style: context.text.bodySmall?.copyWith(fontSize: 10.5, color: pm.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}