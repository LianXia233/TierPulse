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

/// 仪表盘上的运行诊断卡（内核运行健康、配置来源、NAT/公网可达性、告警提示）。
class TpRuntimeHealthCard extends StatelessWidget {
  const TpRuntimeHealthCard({super.key, required this.store});
  final TpStore store;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final tele = store.telemetry;
    final st = store.statusInfo;
    final running = tele['running'] == true || st['running'] == true;
    final alerts = (tele['alerts'] as List?) ?? const [];
    final warnCount = alerts.where((e) => e is Map && e['level'] != 'info').length;
    final directPeers = ((tele['peers'] as List?) ?? const []).where((e) => e is Map && e['direct'] == true).length;
    final peerCount = ((tele['peers'] as List?) ?? const []).length;
    final nat = tele['natType']?.toString() ?? '';
    final color = !running ? pm.muted : (warnCount > 0 ? pm.warn : pm.ok);

    return PmCard(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PmIconBadge(running ? Icons.monitor_heart_outlined : Icons.monitor_outlined, color: color, size: 38, radius: 12),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('运行诊断', style: context.text.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      running
                          ? (warnCount > 0 ? '$warnCount 条注意事项 · 点击前往事件日志' : '内核运行正常 · $peerCount 个在线节点')
                          : '未连接组网 · 连接后可查看隧道诊断',
                      style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted),
                    ),
                  ],
                ),
              ),
              PmPill(label: running ? (warnCount > 0 ? '需关注' : '健康') : '未运行', color: color, dense: true),
            ],
          ),
          if (running) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: pm.inset),
            const SizedBox(height: 8),
            TpInfoRow(label: '直连 / 总节点', value: '$directPeers / $peerCount'),
            if (nat.isNotEmpty) TpInfoRow(label: 'NAT 类型', value: nat),
            if ((tele['kernelVersion']?.toString() ?? '').isNotEmpty)
              TpInfoRow(label: '运行内核', value: 'EasyTier v${tele['kernelVersion']}'),
            if ((tele['uptimeSec'] as num?) != null)
              TpInfoRow(label: '本次运行时长', value: formatDurationSeconds((tele['uptimeSec'] as num).toDouble())),
            if (alerts.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final a in alerts.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.circle, size: 7, color: ((a as Map)['level'] == 'error') ? pm.warn : const Color(0xFFE08A1E)),
                      const SizedBox(width: 6),
                      Expanded(child: Text(a['message']?.toString() ?? '', style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted, height: 1.35))),
                    ],
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

/// 工具页通用卡片：网络测试、Ping、DNS、端口检查。
class TpToolRunnerCard extends StatefulWidget {
  const TpToolRunnerCard({super.key, required this.store});
  final TpStore store;

  @override
  State<TpToolRunnerCard> createState() => _TpToolRunnerCardState();
}

class _TpToolRunnerCardState extends State<TpToolRunnerCard> {
  String _mode = 'ping';
  String _host = '';
  String? _port;
  bool _busy = false;
  String _result = '';
  List<dynamic> _trace = const [];

  Future<void> _run() async {
    final host = _host.trim().isNotEmpty ? _host.trim() : (widget.store.telemetry['virtualIpv4']?.toString() ?? '');
    if (host.isEmpty) {
      pmToast(context, '请输入目标地址');
      return;
    }
    setState(() {
      _busy = true;
      _result = '';
      _trace = const [];
    });
    try {
      Map<String, dynamic> res;
      if (_mode == 'ping') {
        res = await widget.store.diagPing(host, port: int.tryParse((_port ?? '').trim()));
      } else if (_mode == 'dns') {
        res = await widget.store.diagDns(host);
      } else {
        res = await widget.store.diagTrace(host, port: int.tryParse((_port ?? '').trim()));
      }
      if (!mounted) return;
      setState(() {
        _result = const JsonEncoder.withIndent('  ').convert(res);
        final r = res['hops'] ?? res['trace'];
        if (r is List) _trace = r;
      });
    } catch (e) {
      if (mounted) setState(() => _result = '执行失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final isDns = _mode == 'dns';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TpChoiceChips<String>(
          options: const [
            TpOption('ping', 'Ping 测试', 'ICMP / TCP 延迟与可达性'),
            TpOption('trace', '链路追踪', '逐跳探测路由路径'),
            TpOption('dns', 'DNS 解析', 'Magic DNS 与公共域名解析'),
          ],
          value: _mode,
          onChanged: (v) => setState(() => _mode = v),
        ),
        TpTextField(
          label: isDns ? '域名或节点主机名' : '目标地址（虚拟 IP / 域名）',
          hint: isDns ? 'example.com 或主机名' : (widget.store.telemetry['virtualIpv4']?.toString() ?? '10.126.126.x'),
          value: _host,
          monospace: true,
          onChanged: (v) => setState(() => _host = v),
        ),
        if (!isDns)
          TpTextField(
            label: 'TCP 端口（可选）',
            hint: '留空则使用 ICMP/系统默认方式探测',
            value: _port ?? '',
            keyboardType: TextInputType.number,
            onChanged: (v) => setState(() => _port = v),
          ),
        PmPrimaryButton(label: _busy ? '探测中…' : (isDns ? '解析 DNS' : (_mode == 'trace' ? '开始链路追踪' : '开始 Ping')), icon: Icons.network_ping_rounded, loading: _busy, onPressed: _busy ? null : _run),
        if (_result.isNotEmpty) ...[
          const SizedBox(height: 12),
          TpItemBox(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text('探测结果', style: context.text.bodySmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: pm.muted)),
                    const Spacer(),
                    GestureDetector(onTap: () => tpCopy(context, _result, '已复制探测结果'), child: Icon(Icons.copy_rounded, size: 16, color: context.scheme.primary)),
                  ],
                ),
                const SizedBox(height: 6),
                SelectableText(_result, style: context.text.bodySmall?.copyWith(fontFamily: 'monospace', fontSize: 11.5, height: 1.45)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// 网络诊断工具卡（包含端点延迟测试、TCP/UDP 监听列表、HTTP 测速）。
class TpDiagnosticsToolsCard extends StatefulWidget {
  const TpDiagnosticsToolsCard({super.key, required this.store});
  final TpStore store;

  @override
  State<TpDiagnosticsToolsCard> createState() => _TpDiagnosticsToolsCardState();
}

class _TpDiagnosticsToolsCardState extends State<TpDiagnosticsToolsCard> {
  String _target = '';
  String _port = '11010';
  bool _testing = false;
  String _result = '';

  Future<void> _tcpPing() async {
    final target = _target.trim();
    final port = int.tryParse(_port.trim()) ?? 11010;
    if (target.isEmpty) {
      pmToast(context, '请输入公共服务器或节点主机');
      return;
    }
    setState(() {
      _testing = true;
      _result = '正在连接 $target:$port …';
    });
    try {
      final r = await widget.store.diagTcpPing(target, port: port, count: 4);
      if (!mounted) return;
      final samples = ((r['samplesMs'] as List?) ?? const []).map((e) => (e as num).toStringAsFixed(1)).join(' / ');
      final ok = r['ok'] == true;
      setState(() => _result = ok ? 'TCP 连通正常：平均 ${(r['avgMs'] as num?)?.toStringAsFixed(1) ?? '-'} ms\n样本：$samples ms\n丢包：${r['loss'] ?? 0}%' : '连接失败：${r['error'] ?? r['message'] ?? '目标端口不可达'}');
    } catch (e) {
      if (mounted) setState(() => _result = '探测异常：$e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final tele = widget.store.telemetry;
    final listeners = ((tele['listeners'] as List?) ?? const []).map((e) => e.toString()).toList();
    final peers = ((tele['peers'] as List?) ?? const []).whereType<Map>().toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TpNotice('提示：未连接组网时也可测试公网服务器端口；填写对端虚拟 IP 可测试加密隧道内的延迟与可达性。', icon: Icons.lightbulb_outline_rounded, color: context.scheme.primary),
        TpTextField(
          label: '目标主机 / IP',
          hint: '服务器域名或节点虚拟 IP',
          value: _target,
          monospace: true,
          onChanged: (v) => setState(() => _target = v),
        ),
        TpTextField(label: '端口', hint: '11010', value: _port, keyboardType: TextInputType.number, onChanged: (v) => setState(() => _port = v)),
        PmPrimaryButton(label: _testing ? '测试中…' : 'TCP 端口延迟测试', icon: Icons.speed_rounded, onPressed: _testing ? null : _tcpPing, loading: _testing),
        if (_result.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TpNotice(_result, icon: _result.contains('失败') || _result.contains('异常') ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, color: _result.contains('失败') || _result.contains('异常') ? pm.warn : pm.ok),
          ),
        if (peers.isNotEmpty) ...[
          const SizedBox(height: 8),
          TpSubhead('快捷填入节点地址', subtitle: '点一下把在线节点的 IP 填入上方输入框', icon: Icons.touch_app_outlined),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in peers)
                if ((p['virtualIpv4']?.toString() ?? '').isNotEmpty)
                  PmChip(
                    label: '${p['hostname'] ?? '节点'} · ${p['virtualIpv4']}',
                    icon: Icons.add_location_alt_outlined,
                    color: context.scheme.primary,
                    onTap: () => setState(() => _target = p['virtualIpv4'].toString()),
                  ),
            ],
          ),
        ],
        if (listeners.isNotEmpty) ...[
          const SizedBox(height: 6),
          TpSubhead('本机监听端口', subtitle: '内核在本机监听的协议与端口', icon: Icons.hearing_rounded),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final l in listeners) PmChip(label: l, color: pm.muted)]),
        ],
      ],
    );
  }
}

/// 内核配置导出预览卡（展示最终下发给 EasyTier 的 TOML）。
class TpTomlPreviewCard extends StatefulWidget {
  const TpTomlPreviewCard({super.key, required this.store});
  final TpStore store;

  @override
  State<TpTomlPreviewCard> createState() => _TpTomlPreviewCardState();
}

class _TpTomlPreviewCardState extends State<TpTomlPreviewCard> {
  String _toml = '';
  String _error = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await widget.store.buildTomlPreview(widget.store.activeProfile);
      if (!mounted) return;
      setState(() {
        _toml = r['toml']?.toString() ?? '';
        _error = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('当前配置：${widget.store.activeProfile['name'] ?? widget.store.activeProfile['instanceName'] ?? ''}', style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted))),
            GestureDetector(onTap: _load, child: Icon(Icons.refresh_rounded, size: 18, color: context.scheme.primary)),
          ],
        ),
        const SizedBox(height: 8),
        if (_loading)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)))
        else if (_error.isNotEmpty)
          TpNotice(_error, icon: Icons.error_outline_rounded, color: pm.warn)
        else
          TpItemBox(
            padding: const EdgeInsets.all(12),
            child: SelectableText(_toml.isEmpty ? '# 空配置' : _toml, style: context.text.bodySmall?.copyWith(fontFamily: 'monospace', fontSize: 11.5, height: 1.45)),
          ),
        const SizedBox(height: 10),
        PmPrimaryButton(label: '复制 TOML', icon: Icons.copy_rounded, onPressed: _toml.isEmpty ? null : () => tpCopy(context, _toml, '已复制 TOML 配置')),
      ],
    );
  }
}

/// 流量曲线小部件（用于网络页或详情页展示实时速率趋势）。
class TpTrafficSparkline extends StatelessWidget {
  const TpTrafficSparkline({super.key, required this.samples, this.color, this.height = 64});
  final List<num> samples;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.scheme.primary;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _SparkPainter(samples.map((e) => e.toDouble()).toList(), c)),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color);
  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    var maxV = 0.0;
    for (final v in values) {
      if (v > maxV) maxV = v;
    }
    if (maxV <= 0) maxV = 1;
    final path = Path();
    final fill = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - 3 - (size.height - 8) * (values[i] / maxV).clamp(0.0, 1.0);
      if (i == 0) {
        path.moveTo(x, y);
        fill.moveTo(x, size.height);
        fill.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fill.lineTo(x, y);
      }
    }
    fill.lineTo(size.width, size.height);
    fill.close();
    canvas.drawPath(fill, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.25), color.withValues(alpha: 0.0)]).createShader(Offset.zero & size));
    canvas.drawPath(path, Paint()..color = color..strokeWidth = 2..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(covariant _SparkPainter oldDelegate) => oldDelegate.values != values || oldDelegate.color != color;
}

/// 多实例信息面板（多开时展示其它实例的运行状态）。
class TpOtherInstancesCard extends StatelessWidget {
  const TpOtherInstancesCard({super.key, required this.store});
  final TpStore store;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final list = store.otherInstances;
    if (list.isEmpty) {
      return const TpEmptyBox('没有其他正在运行的组网实例。\n\nAndroid 系统同一时间通常只允许一个 VpnService 前台运行；若在其他设备或多开环境中运行了多个实例，它们会显示在这里。');
    }
    return Column(
      children: [
        for (final raw in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Builder(builder: (context) {
              final m = Map<String, dynamic>.from(raw as Map);
              final peers = (m['peers'] as List?) ?? const [];
              return PmCard(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  children: [
                    PmIconBadge(Icons.layers_rounded, color: m['running'] == true ? pm.ok : pm.muted, size: 40, radius: 12),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m['instanceName']?.toString() ?? '未命名实例', style: context.text.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text('${m['virtualIpv4'] ?? '未分配 IPv4'} · ${peers.length} 节点', style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted)),
                        ],
                      ),
                    ),
                    PmPill(label: m['running'] == true ? '运行中' : '已停止', color: m['running'] == true ? pm.ok : pm.muted, dense: true),
                  ],
                ),
              );
            }),
          ),
      ],
    );
  }
}

/// 网络质量评分条（0-100，按延迟、丢包、直连占比计算）。
class TpQualityScoreBar extends StatelessWidget {
  const TpQualityScoreBar({super.key, required this.tele});
  final Map<String, dynamic> tele;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final peers = (tele['peers'] as List?) ?? const [];
    if (peers.isEmpty) {
      return Text('连接并发现节点后计算链路质量评分', style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted));
    }
    double lossSum = 0;
    double latSum = 0;
    var latCount = 0;
    var direct = 0;
    for (final p in peers) {
      if (p is! Map) continue;
      lossSum += ((p['lossRate'] as num?) ?? 0).toDouble();
      final lat = (p['latencyMs'] as num?)?.toDouble() ?? 0;
      if (lat > 0) {
        latSum += lat;
        latCount++;
      }
      if (p['direct'] == true) direct++;
    }
    final loss = lossSum / peers.length;
    final lat = latCount > 0 ? latSum / latCount : 120.0;
    final score = (100 - loss * 120 - (lat / 6) - (peers.isEmpty ? 0 : (1 - direct / peers.length) * 18)).round().clamp(0, 100);
    final color = score >= 80 ? pm.ok : (score >= 55 ? const Color(0xFFE08A1E) : pm.warn);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('链路质量评分', style: context.text.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: pm.muted)),
            const Spacer(),
            Text('$score', style: context.text.titleMedium?.copyWith(fontSize: 18, fontWeight: FontWeight.w800, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
            Text(' / 100', style: context.text.bodySmall?.copyWith(fontSize: 11, color: pm.muted)),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: score / 100),
            duration: kSlow,
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => LinearProgressIndicator(value: v, minHeight: 7, backgroundColor: pm.track, valueColor: AlwaysStoppedAnimation(color)),
          ),
        ),
        const SizedBox(height: 6),
        Text('平均延迟 ${lat.toStringAsFixed(0)} ms · 平均丢包 ${(loss * 100).toStringAsFixed(1)}% · 直连占比 ${(direct * 100 / peers.length).toStringAsFixed(0)}%', style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted)),
      ],
    );
  }
}

/// 网络连接时间线（最近几次连接/断开事件）。
class TpConnectionTimeline extends StatelessWidget {
  const TpConnectionTimeline({super.key, required this.store});
  final TpStore store;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final logs = (store.telemetry['logs'] as List?) ?? const [];
    final events = logs.where((e) => e is Map && ('${e['message']}'.contains('连接') || '${e['message']}'.contains('TUN') || '${e['message']}'.contains('断开') || '${e['source']}' == 'vpn')).toList().reversed.take(6).toList();
    if (events.isEmpty) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('暂无连接时间线记录', style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted)));
    }
    return Column(
      children: [
        for (var i = 0; i < events.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(width: 9, height: 9, margin: const EdgeInsets.only(top: 4), decoration: BoxDecoration(color: i == 0 ? context.scheme.primary : pm.muted.withValues(alpha: 0.5), shape: BoxShape.circle)),
                    if (i < events.length - 1) Container(width: 1.5, height: 28, color: pm.inset),
                  ],
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(events[i]['message']?.toString() ?? '', style: context.text.bodySmall?.copyWith(fontSize: 12, height: 1.35)),
                      Text(_fmtTs(events[i]['ts']), style: context.text.bodySmall?.copyWith(fontSize: 10.5, color: pm.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static String _fmtTs(dynamic raw) {
    final ts = (raw as num?)?.toInt() ?? 0;
    if (ts <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }
}

/// 内核配置字段说明映射表（供高级配置抽屉使用）。
const Map<String, String> kAdvancedFieldTips = {
  'multiThread': '开启多线程 TUN 收发，提升多核设备吞吐量',
  'disableUpnp': '禁用 UPnP 端口映射；部分校园网/企业网 NAT 下建议关闭',
  'disableUdpHolePunching': '禁用 UDP 打洞，强制全部走 TCP/中继连接',
  'disableTcpHolePunching': '禁用 TCP 打洞（对称 NAT 下 TCP 打洞成功率较低时可关闭）',
  'disableSymHolePunching': '禁用对称型 NAT 打洞（生日攻击端口预测，部分网络下反而引起运营商限制）',
  'disableQuicProxy': '关闭 QUIC 代理加速通道',
  'disableQuicInput': '拒绝来自对端的 QUIC 代理入站连接',
  'disableRelayQuic': '不转发 QUIC 代理流量给其他节点（中继节点可开启降低负载）',
  'enableQuicProxy': '使用 QUIC 协议代理 TCP 流，在丢包较高的跨境链路上减少队头阻塞',
  'enableKcpProxy': '使用 KCP 代理 TCP 流，适合高丢包弱网环境',
  'enableKcpInput': '允许对端通过 KCP 代理连接本机',
  'enableTcpHolePunching': '开启 TCP 同时打开打洞（对称 NAT 场景补充）',
  'enableSmoltcp': '使用内核内置用户态协议栈 smoltcp 处理本机回环流量（一般无需开启）',
  'noTun': '不创建 TUN 网卡（纯打洞/转发节点使用；安卓客户端连接节点必须关闭）',
  'useSmoltcp': '使用内置用户态 TCP/IP 栈处理本机连接',
  'manualRoutes': '手动指定代理路由 CIDR（会关闭自动学习子网路由）',
  'p2pOnly': '仅建立 P2P 直连，拒绝中继转发',
  'relayAllPeerRpc': '允许所有对等节点转发 RPC 请求',
  'needAutoPublicServer': '公共节点模式：由公共服务器自动分配虚拟 IP（私有组网请勿开启）',
  'foreignNetworkWhitelist': '允许转发的外网网段白名单（逗号分隔 CIDR）',
};

/// 端口号输入格式化辅助。
String normalizePortText(String raw, int fallback) {
  final v = int.tryParse(raw.trim());
  if (v == null || v <= 0 || v > 65535) return '$fallback';
  return '$v';
}

/// 连接端点标签颜色：UDP 绿、TCP 蓝、WG 紫、中继橙。
Color tunnelTypeColor(String type, {Color? primary, Color? ok}) {
  final t = type.toLowerCase();
  if (t.contains('udp')) return ok ?? const Color(0xFF1FA84F);
  if (t.contains('wg')) return const Color(0xFF5E5CE6);
  if (t.contains('tcp')) return primary ?? const Color(0xFF007AFF);
  return const Color(0xFFE08A1E);
}

/// 简单的信号强度格（0-4 格，用于节点卡片显示信号质量）。
class TpSignalBars extends StatelessWidget {
  const TpSignalBars({super.key, required this.bars, required this.color, this.size = 16});
  final int bars;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final track = context.pm.track;
    return SizedBox(
      width: size,
      height: size,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 1; i <= 4; i++)
            Container(
              width: size * 0.2,
              height: size * (0.28 + 0.24 * (i - 1)),
              decoration: BoxDecoration(
                color: i <= bars ? color : track,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    );
  }
}

/// 网络名称合法性（与 Rust 侧保持一致的轻量预检）。
String? validateNetworkNameText(String raw) {
  final v = raw.trim();
  if (v.isEmpty) return '请输入网络名称';
  if (v.length > 64) return '网络名称不能超过 64 个字符';
  if (v.contains(RegExp(r'\s'))) return '网络名称不能包含空格';
  return null;
}

/// 格式化百分比（输入 0-1 小数）。
String formatPercentValue(num v) => '${(v.toDouble() * 100).toStringAsFixed(1)}%';

/// 抖动平滑辅助（给仪表盘数字平滑过渡用）。
double lerpDoubleSafe(double a, double b, double t) => a + (b - a) * t.clamp(0.0, 1.0);

/// 把 CIDR 列表拼接为逗号分隔字符串。
String joinCidrList(dynamic raw) {
  if (raw is List) return raw.map((e) => e.toString()).join(', ');
  return raw?.toString() ?? '';
}

/// 解析逗号或换行分隔的列表（去空、去重、保序）。
List<String> parseDelimitedList(String text, {int maxItems = 64}) {
  final out = <String>[];
  for (final part in text.split(RegExp(r'[,\n，、]+'))) {
    final s = part.trim();
    if (s.isNotEmpty && !out.contains(s)) out.add(s);
    if (out.length >= maxItems) break;
  }
  return out;
}

/// 判断当前配置是否处于"纯客户端 + 公共打洞/中继服务器"模式。
bool isPublicServerRelayMode(Map<String, dynamic> profile) {
  final servers = (profile['publicServerUrls'] as List?) ?? const [];
  return servers.isNotEmpty && (profile['connectionMode'] ?? 'public') == 'public';
}

/// 生成简洁的节点摘要文本。
String summarizePeerBrief(Map<String, dynamic> p) {
  final name = p['hostname']?.toString().isNotEmpty == true ? p['hostname'].toString() : (p['virtualIpv4']?.toString() ?? '未知节点');
  final ip = p['virtualIpv4']?.toString() ?? '';
  final lat = (p['latencyMs'] as num?)?.toDouble() ?? 0;
  final mode = p['direct'] == true ? '直连' : '中继';
  return '$name${ip.isNotEmpty ? '（$ip）' : ''} · $mode${lat > 0 ? ' · ${lat.toStringAsFixed(0)} ms' : ''}';
}

/// 按延迟着色（<40ms 绿，<120ms 主色，<300ms 橙，其余红）。
Color latencyQualityColor(double ms, BuildContext context) {
  final pm = context.pm;
  if (ms <= 0) return pm.muted;
  if (ms < 40) return pm.ok;
  if (ms < 120) return context.scheme.primary;
  if (ms < 300) return const Color(0xFFE08A1E);
  return pm.warn;
}

/// 简单防抖数值格式化（避免小数位频繁跳动）。
String formatRateCompact(num bytesPerSec) {
  final v = bytesPerSec.toDouble();
  if (v < 1024) return '${v.toStringAsFixed(0)} B/s';
  if (v < 1024 * 1024) return '${(v / 1024).toStringAsFixed(1)} KB/s';
  if (v < 1024 * 1024 * 1024) return '${(v / 1024 / 1024).toStringAsFixed(2)} MB/s';
  return '${(v / 1024 / 1024 / 1024).toStringAsFixed(2)} GB/s';
}

/// 将枚举字符串转首字母大写。
String capitalizeLabel(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// 生成随机 6 位数字设备标识尾号（用于首次启动 hostname 建议）。
String suggestDeviceSuffix() {
  final n = math.Random().nextInt(900000) + 100000;
  return '$n';
}
