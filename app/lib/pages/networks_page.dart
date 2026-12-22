import 'package:flutter/material.dart';

import '../core/labels.dart';
import '../core/profile_utils.dart';
import '../core/store.dart';
import '../form_kit.dart';
import '../gen_kit.dart';
import '../main.dart';
import '../page_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'network_sections.dart';
import 'preset_sheet.dart';


String pStr(Map<String, dynamic> p, String k, [String d = '']) => p[k]?.toString() ?? d;
bool pBool(Map<String, dynamic> p, String k, [bool d = false]) => p[k] is bool ? p[k] as bool : d;
int pInt(Map<String, dynamic> p, String k, [int d = 0]) => (p[k] as num?)?.toInt() ?? d;

Map<String, dynamic> flagsOf(Map<String, dynamic> p) {
  final f = p['flags'];
  if (f is Map<String, dynamic>) return f;
  return const <String, dynamic>{};
}

class NetworksPage extends StatelessWidget {
  const NetworksPage({super.key});

  Future<void> _addProfile(BuildContext context, TpStore store) async {
    if (store.vpnRunning) {
      pmToast(context, '连接中无法切换配置，请先断开连接');
      return;
    }
    await store.addProfile();
    if (context.mounted) pmToast(context, '已新建配置');
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final p = store.activeProfile;
    if (p.isEmpty) {
      return Center(child: Text('配置加载中…', style: context.text.bodyMedium?.copyWith(color: context.pm.muted)));
    }
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          PmPageHeader(
            title: '网络配置',
            subtitle: 'EasyTier 全量参数 · 选项化配置',
            actions: [
              PmIconAction(icon: Icons.auto_awesome_rounded, onTap: () => showPresetSheet(context)),
              PmIconAction(icon: Icons.add_rounded, onTap: () => _addProfile(context, store)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kPagePadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ProfileSwitcher(store: store),
                const SizedBox(height: 12),
                _BasicSection(store: store, p: p),
                const SizedBox(height: 12),
                _AddressSection(store: store, p: p),
                const SizedBox(height: 12),
                RoutingSection(store: store, p: p),
                const SizedBox(height: 12),
                ProxyForwardSection(store: store, p: p),
                const SizedBox(height: 12),
                SecuritySection(store: store, p: p),
                const SizedBox(height: 12),
                DnsSection(store: store, p: p),
                const SizedBox(height: 12),
                AclSection(store: store, p: p),
                const SizedBox(height: 12),
                _FlagsSection(store: store, p: p),
                const SizedBox(height: 10),
                _ConfigFooter(store: store),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileSwitcher extends StatelessWidget {
  const _ProfileSwitcher({required this.store});
  final TpStore store;

  Future<void> _openSheet(BuildContext context) async {
    await showPmSheet<void>(context,
      title: '配置列表',
      maxHeight: 0.85,
      body: AnimatedBuilder(
        animation: store,
        builder: (ctx, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final raw in store.profiles)
                Builder(builder: (context) {
                  final p = raw;
                  final id = p['id']?.toString() ?? '';
                  final active = id == store.activeProfileId;
                  final pm = context.pm;
                  return TpItemBox(
                    tint: active ? context.scheme.primary : null,
                    padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                    child: Row(
                      children: [
                        PmIconBadge(active ? Icons.check_circle_rounded : Icons.layers_outlined, color: active ? context.scheme.primary : pm.muted, size: 34, radius: 11),
                        const SizedBox(width: 10),
                        Expanded(
                          child: PmPressable(
                            scale: 0.99,
                            onTap: () {
                              if (store.vpnRunning && !active) {
                                pmToast(context, '连接中无法切换配置，请先断开连接');
                                return;
                              }
                              store.selectProfile(id);
                              Navigator.of(context).pop();
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(p['name']?.toString() ?? '未命名', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${p['networkName'] ?? ''} · ${methodLabel(p['networkingMethod']?.toString() ?? 'public')} · ${authModeLabel(p['authMode']?.toString() ?? 'psk')}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: '复制配置',
                          icon: Icon(Icons.copy_rounded, size: 18, color: pm.muted),
                          onPressed: () async {
                            if (store.vpnRunning) {
                              pmToast(context, '连接中无法复制或切换配置');
                              return;
                            }
                            await store.duplicateProfile(id);
                            if (context.mounted) pmToast(context, '已创建副本');
                          },
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: '删除配置',
                          icon: Icon(Icons.delete_outline_rounded, size: 18, color: store.profiles.length <= 1 ? pm.muted.withValues(alpha: 0.4) : pm.warn),
                          onPressed: store.profiles.length <= 1
                              ? null
                              : () {
                                  confirmDialog(
                                    context,
                                    title: '删除配置',
                                    message: '确定删除「${p['name'] ?? ''}」吗？此操作不可撤销。',
                                    confirmLabel: '删除',
                                    destructive: true,
                                    onConfirm: () async {
                                      if (store.vpnRunning && active) {
                                        pmToast(context, '连接中无法删除当前配置');
                                        return;
                                      }
                                      await store.deleteProfile(id);
                                      if (context.mounted) pmToast(context, '已删除配置');
                                    },
                                  );
                                },
                        ),
                      ],
                    ),
                  );
                }),
              TpAddButton(label: '新建配置', icon: Icons.add_circle_outline_rounded, onTap: () async {
                if (store.vpnRunning) {
                  pmToast(ctx, '连接中无法新建或切换配置，请先断开连接');
                  return;
                }
                Navigator.of(ctx).pop();
                await store.addProfile();
                if (context.mounted) pmToast(context, '已新建配置');
              }),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = store.activeProfile;
    final pm = context.pm;
    final running = store.vpnRunning;
    return PmCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      onTap: () => _openSheet(context),
      child: Row(
        children: [
          PmIconBadge(Icons.tune_rounded, size: 40, radius: 13),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(p['name']?.toString() ?? '未命名配置', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w700))),
                    if (running) ...[
                      const SizedBox(width: 7),
                      PmPill(label: '使用中', color: pm.ok, dense: true),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${p['networkName'] ?? ''} · ${p['hostname'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted),
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    PmPill(label: methodLabel(p['networkingMethod']?.toString() ?? 'public'), icon: Icons.hub_outlined, dense: true),
                    PmPill(label: authModeLabel(p['authMode']?.toString() ?? 'psk'), icon: Icons.key_rounded, dense: true, color: const Color(0xFF5E5CE6)),
                    PmPill(label: '${store.profiles.length} 个配置可切换', icon: Icons.swap_horiz_rounded, dense: true, color: pm.muted),
                  ],
                ),
              ],
            ),
          ),
          Icon(Icons.unfold_more_rounded, size: 20, color: pm.muted),
        ],
      ),
    );
  }
}

class _BasicSection extends StatelessWidget {
  const _BasicSection({required this.store, required this.p});
  final TpStore store;
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final authMode = pStr(p, 'authMode', 'psk');
    return TpExpandableCard(
      title: '基础身份',
      subtitle: '配置名称、网络名称与认证方式',
      icon: Icons.badge_outlined,
      initiallyExpanded: true,
      children: [
        TpTextField(label: '配置名称', hint: '例如：家庭组网', value: pStr(p, 'name'), onChanged: (v) => store.updateActiveProfile((x) => x['name'] = v)),
        TpTextField(
          label: '网络名称',
          subtitle: '必填，由你手动填写：同一网络的所有设备必须填写完全相同的网络名称',
          hint: '请填写网络名称（3–64 个字符，不含空格）',
          value: pStr(p, 'networkName'),
          monospace: true,
          onChanged: (v) => store.updateActiveProfile((x) => x['networkName'] = v),
        ),
        TpFieldBlock(
          label: '认证方式',
          subtitle: '预共享密钥最简单；凭证认证可精细控制每个凭证的权限、有效期与允许代理的网段',
          child: TpChoiceChips<String>(
            options: const [
              TpOption('psk', '预共享密钥', '所有节点共享同一密钥'),
              TpOption('credential', '凭证认证', '按凭证分配权限（需开启安全模式）'),
            ],
            value: authMode,
            onChanged: (v) {
              store.updateActiveProfile((x) {
                x['authMode'] = v;
                if (v == 'credential') {
                  x['secureMode'] = true;
                  final f = ensureMap(x, 'flags');
                  f['enableEncryption'] = true;
                }
              });
              pmToast(context, v == 'credential' ? '已切换为凭证认证，已自动开启安全模式，请在「安全与凭证」配置' : '已切换为预共享密钥认证');
            },
          ),
        ),
        if (authMode != 'credential')
          TpTextField(
            label: '网络密钥（PSK）',
            subtitle: '必填，由你手动填写：同一网络的所有设备必须填写相同的密钥（至少 8 位，建议 16 位以上强密钥）',
            hint: '请填写网络密钥',
            value: pStr(p, 'networkSecret'),
            obscure: true,
            monospace: true,
            onChanged: (v) => store.updateActiveProfile((x) => x['networkSecret'] = v),
          )
        else
          TpNotice('当前使用凭证认证：网络密钥不再使用，请到下方「安全与凭证」卡片管理凭证与 ACL 分组。'),
        TpTextField(
          label: '主机名',
          subtitle: '在节点列表和 Magic DNS 中显示的本机名称',
          hint: '例如：tierpulse-pc',
          value: pStr(p, 'hostname'),
          suffixIcon: Icons.casino_outlined,
          suffixTooltip: '随机生成',
          onSuffixTap: () => store.randomizeHostname(),
          onChanged: (v) => store.updateActiveProfile((x) => x['hostname'] = v),
        ),
        TpTextField(
          label: '实例名称',
          subtitle: 'EasyTier 内核内部实例标识（字母、数字、-、_），同时用于日志与 RPC',
          hint: 'instance-name',
          value: pStr(p, 'instanceName'),
          monospace: true,
          onChanged: (v) => store.updateActiveProfile((x) => x['instanceName'] = v),
        ),
        TpSwitchTile(
          title: '启动 App 时自动连接（可选）',
          subtitle: '默认关闭，打开 App 不会自动组网；开启后启动时自动使用当前配置连接（首次仍需授予 VPN 权限）',
          icon: Icons.bolt_rounded,
          value: pBool(p, 'autoConnect'),
          onChanged: (v) => store.updateActiveProfile((x) => x['autoConnect'] = v),
        ),
      ],
    );
  }
}

class _AddressSection extends StatelessWidget {
  const _AddressSection({required this.store, required this.p});
  final TpStore store;
  final Map<String, dynamic> p;

  void _setMethod(String method) {
    store.updateActiveProfile((x) => x['networkingMethod'] = method);
  }


  @override
  Widget build(BuildContext context) {
    final method = pStr(p, 'networkingMethod', 'public');
    final dhcp = pBool(p, 'dhcp', true);
    final dhcpv6 = pBool(p, 'dhcpv6');
    final ipv4 = pStr(p, 'ipv4');
    final prefixLen = pInt(p, 'prefixLen', 24);
    final peers = ensureRawList(p, 'peers').whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final telemetryPeers = (store.telemetry['peers'] as List?) ?? const [];
    final exitSuggestions = <String>[];
    for (final e in telemetryPeers) {
      final m = e is Map ? e : const {};
      final ip = m['virtualIpv4']?.toString() ?? '';
      if (ip.isNotEmpty && !exitSuggestions.contains(ip)) exitSuggestions.add(ip);
    }
    for (final e in peers) {
      final uri = e['uri']?.toString() ?? '';
      final host = uri.contains('://') ? uri.split('://').last.split(':').first : '';
      if (host.contains('.') && !exitSuggestions.contains(host)) exitSuggestions.add(host);
    }

    return TpExpandableCard(
      title: '组网与地址',
      subtitle: '公共/手动/独立模式、虚拟 IP、监听端口与 STUN',
      icon: Icons.lan_outlined,
      children: [
        TpFieldBlock(
          label: '组网方式',
          child: TpChoiceChips<String>(
            options: kNetworkMethods,
            value: method,
            onChanged: _setMethod,
          ),
        ),
        if (method == 'public') _PublicServersEditor(store: store, p: p),
        if (method == 'manual') ...[
          const TpSubhead('手动节点', subtitle: '至少填写一个对端地址；公共服务器 / 自建节点 / 其他设备均可', icon: Icons.link_rounded),
          if (peers.isEmpty) const TpEmptyBox('尚未添加任何节点地址。点击下方按钮，通过协议选项 + 地址输入两步完成添加。'),
          for (var i = 0; i < peers.length; i++) _PeerEditor(store: store, p: p, index: i),
          TpAddButton(label: '添加节点地址', icon: Icons.add_link_rounded, onTap: () => _addPeerDialog(context, store)),
        ],
        if (method == 'standalone')
          const TpNotice('独立模式：本机只监听端口并等待其他设备主动接入，不会主动连接公共服务器或任何对端。适合作为内网中转站或固定服务节点。'),
        const SizedBox(height: 4),
        const TpSubhead('虚拟地址', subtitle: '推荐保持 DHCP：内核会自动协商并分配不冲突的地址', icon: Icons.tag_rounded),
        TpSwitchTile(title: 'DHCP 自动分配 IPv4', subtitle: '关闭后需要手动指定虚拟 IPv4 地址与子网前缀', icon: Icons.auto_fix_high_rounded, value: dhcp, onChanged: (v) => store.updateActiveProfile((x) => x['dhcp'] = v)),
        if (dhcp)
          TpTextField(
            label: 'DHCP 网段（可选）',
            subtitle: '留空由内核自动选择；填写格式如 10.126.126.0/24',
            hint: '留空自动分配',
            value: pStr(p, 'dhcpCidr'),
            monospace: true,
            onChanged: (v) => store.updateActiveProfile((x) => x['dhcpCidr'] = v),
          )
        else ...[
          TpTextField(
            label: '虚拟 IPv4 地址',
            hint: '例如 10.126.126.10',
            value: ipv4,
            monospace: true,
            keyboardType: TextInputType.number,
            suffixIcon: Icons.casino_outlined,
            suffixTooltip: '随机生成',
            onSuffixTap: () => store.randomizeIpv4(),
            onChanged: (v) => store.updateActiveProfile((x) => x['ipv4'] = v),
          ),
          TpSliderBlock(
            label: 'IPv4 子网前缀',
            value: prefixLen.clamp(1, 32).toDouble(),
            min: 8,
            max: 32,
            divisions: 24,
            display: (v) => '/${v.round()}',
            subtitle: '通常使用 /24；网段越大可容纳设备越多',
            onChanged: (v) => store.updateActiveProfile((x) => x['prefixLen'] = v.round()),
          ),
        ],
        TpSwitchTile(title: 'DHCP 自动分配 IPv6', subtitle: '开启后自动分配 ULA / 公网 IPv6 地址段', icon: Icons.auto_fix_high_rounded, value: dhcpv6, onChanged: (v) => store.updateActiveProfile((x) => x['dhcpv6'] = v)),
        if (dhcpv6)
          TpTextField(
            label: 'DHCPv6 网段（可选）',
            subtitle: '留空自动选择；填写格式如 fd00::/64',
            hint: '留空自动分配',
            value: pStr(p, 'dhcpv6Cidr'),
            monospace: true,
            onChanged: (v) => store.updateActiveProfile((x) => x['dhcpv6Cidr'] = v),
          ),
        TpTextField(
          label: '静态 IPv6 地址（可选）',
          subtitle: '填写 CIDR（如 240e::1/64 或 fd00::10/64），留空则不启用静态 IPv6',
          hint: '留空不设置',
          value: pStr(p, 'ipv6Cidr'),
          monospace: true,
          onChanged: (v) => store.updateActiveProfile((x) => x['ipv6Cidr'] = v),
        ),
        const SizedBox(height: 4),
        const TpSubhead('监听与发现', subtitle: '留空时内核使用默认监听 0.0.0.0:11010（TCP + UDP）', icon: Icons.settings_ethernet_rounded),
        TpStringListEditor(
          label: '监听地址',
          subtitle: '本机对外提供接入的地址。可添加多个协议（TCP/UDP/WS/QUIC/WG 等）',
          icon: Icons.hearing_rounded,
          values: readStringList(p, 'listeners'),
          suggestions: const [
            'tcp://0.0.0.0:11010',
            'udp://0.0.0.0:11010',
            'tcp://[::]:11010',
            'udp://[::]:11010',
            'ws://0.0.0.0:11011',
            'wss://0.0.0.0:11012',
            'quic://0.0.0.0:11010',
            'wg://0.0.0.0:11013',
            'faketcp://0.0.0.0:11014',
          ],
          hint: 'scheme://host:port',
          emptyLabel: '默认监听 0.0.0.0:11010',
          onChanged: (v) => store.updateActiveProfile((x) => writeStringList(x, 'listeners', v)),
        ),
        TpStringListEditor(
          label: '外网映射监听地址',
          subtitle: '位于 NAT 后时，填写端口映射后的公网可达地址，方便对端主动连接',
          icon: Icons.cell_tower_rounded,
          values: readStringList(p, 'mappedListeners'),
          suggestions: const ['tcp://127.0.0.1:11010', 'udp://127.0.0.1:11010'],
          hint: 'tcp://公网IP:端口',
          emptyLabel: '无映射地址',
          onChanged: (v) => store.updateActiveProfile((x) => writeStringList(x, 'mappedListeners', v)),
        ),
        TpStringListEditor(
          label: 'STUN 服务器',
          subtitle: '用于探测公网地址与 NAT 类型（UDP）',
          icon: Icons.radar_rounded,
          values: readStringList(p, 'stunServers'),
          hint: 'host:port（可省略端口，默认 3478）',
          validate: (v) => _stunFormatError(v),
          emptyLabel: '使用内核内置默认列表',
          onChanged: (v) => store.updateActiveProfile((x) => writeStringList(x, 'stunServers', v)),
        ),
        TpStringListEditor(
          label: 'TCP STUN 服务器',
          subtitle: '在 UDP 受限网络中通过 TCP 探测公网映射',
          icon: Icons.radar_rounded,
          values: readStringList(p, 'tcpStunServers'),
          hint: 'host:port（不要带 tcp:// 前缀）',
          validate: (v) => _stunFormatError(v),
          emptyLabel: '未配置',
          onChanged: (v) => store.updateActiveProfile((x) => writeStringList(x, 'tcpStunServers', v)),
        ),
        TpStringListEditor(
          label: 'IPv6 STUN 服务器',
          subtitle: '用于 IPv6 下的公网地址探测',
          icon: Icons.radar_rounded,
          values: readStringList(p, 'stunServersV6'),
          hint: '[ipv6]:port（不要带协议前缀）',
          validate: (v) => _stunFormatError(v),
          emptyLabel: '未配置',
          onChanged: (v) => store.updateActiveProfile((x) => writeStringList(x, 'stunServersV6', v)),
        ),
        TpStringListEditor(
          label: '作为出口节点的目标',
          subtitle: '填写提供出口能力的节点虚拟 IP；开启后需在「内核参数 → 中继与出口」中启用“允许本机作为出口节点”',
          icon: Icons.exit_to_app_rounded,
          values: readStringList(p, 'exitNodes'),
          suggestions: exitSuggestions,
          hint: '出口节点虚拟 IP，如 10.126.126.1',
          emptyLabel: '未指定出口节点',
          onChanged: (v) => store.updateActiveProfile((x) => writeStringList(x, 'exitNodes', v)),
        ),
      ],
    );
  }
}

/// 两步添加一个节点 / 服务器地址：先选协议，再填地址。
/// 地址既可以只填 host:port，也可以直接粘贴完整 URI（如 wss://example.com:443/ws）。
Future<String?> _askServerUri(BuildContext context, {required String title, required String subtitle, String scheme = 'tcp'}) async {
  final picked = await showTpSelect<String>(
    context: context,
    title: '选择传输协议',
    subtitle: subtitle,
    options: kPeerSchemes,
    value: scheme,
  );
  if (picked == null || !context.mounted) return null;
  final input = await showTpInputDialog(
    context: context,
    title: title,
    message: '可只填 host:port（例如 10.0.0.2:11010、example.com:11010、[2001:db8::1]:11010），也可以直接粘贴完整 URI（例如 wss://example.com:443/ws）。已选协议：$picked://',
    hint: 'host:port 或完整 URI',
    confirmLabel: '添加',
    validate: (raw) {
      final v = raw.trim();
      if (v.isEmpty) return '请输入地址';
      if (v.contains(RegExp(r'\s'))) return '地址不能包含空格';
      final known = kPeerSchemes.map((e) => e.value).toSet();
      String scheme;
      String rest;
      if (v.contains('://')) {
        final i = v.indexOf('://');
        scheme = v.substring(0, i).toLowerCase();
        rest = v.substring(i + 3);
        if (!known.contains(scheme)) return '不支持的协议 “$scheme”，可用：tcp / udp / ws / wss / quic / wg / faketcp / derp';
        if (rest.isEmpty) return '地址缺少主机';
      } else {
        scheme = picked;
        rest = v;
      }
      if (scheme == 'derp') {
        if (rest.contains('/')) return 'derp 地址不支持路径，只填 host:port';
        if (!RegExp(r'^.+(\d{1,5})?$').hasMatch(rest)) return 'derp 地址格式应为 host:port';
        return null;
      }
      String authority = rest;
      if (rest.contains('/')) {
        final idx = rest.indexOf('/');
        authority = rest.substring(0, idx);
        if (scheme != 'ws' && scheme != 'wss') return '$scheme 协议不支持路径，请只填 host:port';
      }
      if (authority.contains('?') || authority.contains('#')) return '地址格式无效';
      final m = RegExp(r'^(\[[^\]]+\]|[^:/\s]+)(?::(\d{1,5}))?$').firstMatch(authority);
      if (m == null) return '格式应为 host:port，例如 example.com:11010（IPv6 用 [地址]:端口）';
      final portStr = m.group(2);
      if (portStr != null) {
        final port = int.tryParse(portStr);
        if (port == null || port < 1 || port > 65535) return '端口需在 1–65535 之间';
      }
      return null;
    },
  );
  if (input == null || !context.mounted) return null;
  final v = input.trim();
  if (v.contains('://')) {
    final i = v.indexOf('://');
    final scheme = v.substring(0, i).toLowerCase();
    var rest = v.substring(i + 3);
    // ws / wss 未写端口时补默认端口（80 / 443），路径保留。
    final slash = rest.indexOf('/');
    final authority = slash < 0 ? rest : rest.substring(0, slash);
    final path = slash < 0 ? '' : rest.substring(slash);
    final hasPort = RegExp(r'^(\[[^\]]+\]|[^:/\s]+):\d+$').hasMatch(authority) || RegExp(r'^\[[^\]]+\]:\d+$').hasMatch(authority);
    if (!hasPort && scheme == 'wss') rest = '$authority:443$path';
    if (!hasPort && scheme == 'ws') rest = '$authority:80$path';
    return '$scheme://$rest';
  }
  return '$picked://$v';
}

Future<void> _addPeerDialog(BuildContext context, TpStore store) async {
  final uri = await _askServerUri(
    context,
    title: '节点地址',
    subtitle: '普通自建节点选 TCP（兼容性最好）；有自建服务端可选 UDP / QUIC / WG / WS；DERP 需要开启安全模式',
  );
  if (uri == null || !context.mounted) return;
  store.updateActiveProfile((x) {
    ensureMapList(x, 'peers').add({'uri': uri, 'publicKey': ''});
  });
  pmToast(context, '已添加节点 $uri');
}

class _PeerEditor extends StatelessWidget {
  const _PeerEditor({required this.store, required this.p, required this.index});
  final TpStore store;
  final Map<String, dynamic> p;
  final int index;

  @override
  Widget build(BuildContext context) {
    final peers = ensureMapList(p, 'peers');
    if (index >= peers.length) return const SizedBox.shrink();
    final peer = peers[index];
    final uri = peer['uri']?.toString() ?? '';
    final scheme = uri.contains('://') ? uri.split('://').first : 'tcp';
    final knownSchemes = kPeerSchemes.map((e) => e.value).toList();
    final currentScheme = knownSchemes.contains(scheme) ? scheme : 'tcp';

    String swapScheme(Map<String, dynamic> x, String next) {
      final cur = peer['uri']?.toString() ?? '';
      if (cur.contains('://')) {
        return '$next://${cur.split('://').skip(1).join('://')}';
      }
      return '$next://$cur';
    }

    return TpItemBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TpItemHeader(
            title: '节点 ${index + 1}',
            subtitle: uri.isEmpty ? '未填写地址' : uri,
            leading: PmIconBadge(Icons.dns_outlined, color: context.scheme.primary, size: 28, radius: 9),
            onDelete: () => store.updateActiveProfile((x) {
              final list = ensureRawList(x, 'peers');
              if (index < list.length) list.removeAt(index);
            }),
          ),
          TpSelectField<String>(
            label: '传输协议',
            title: '选择传输协议',
            options: kPeerSchemes,
            value: currentScheme,
            subtitle: scheme != 'tcp' && !knownSchemes.contains(scheme) ? '当前协议 $scheme（未在内置选项中）' : null,
            onChanged: (v) => store.updateActiveProfile((x) {
              final list = ensureMapList(x, 'peers');
              if (index < list.length) list[index]['uri'] = swapScheme(x, v);
            }),
          ),
          TpTextField(
            label: '节点地址（URI）',
            hint: 'tcp://host:port',
            value: uri,
            monospace: true,
            onChanged: (v) => store.updateActiveProfile((x) {
              final list = ensureMapList(x, 'peers');
              if (index < list.length) list[index]['uri'] = v;
            }),
          ),
          TpTextField(
            label: '节点公钥（可选）',
            subtitle: '安全模式下用于校验对端身份；留空表示不固定公钥',
            hint: 'Base64 编码的公钥',
            value: peer['publicKey']?.toString() ?? '',
            monospace: true,
            onChanged: (v) => store.updateActiveProfile((x) {
              final list = ensureMapList(x, 'peers');
              if (index < list.length) list[index]['publicKey'] = v;
            }),
          ),
        ],
      ),
    );
  }
}

Future<void> _addPublicServerDialog(BuildContext context, TpStore store) async {
  final uri = await _askServerUri(
    context,
    title: '公共服务器地址',
    subtitle: '按服务器实际协议选择：TCP / UDP 最常见，也可以选 WebSocket（ws / wss，地址可带 /ws 等路径）等',
  );
  if (uri == null || !context.mounted) return;
  store.updateActiveProfile((x) {
    final list = readStringList(x, 'publicServerUrls').toList();
    if (!list.contains(uri)) list.add(uri);
    writeStringList(x, 'publicServerUrls', list);
  });
  pmToast(context, '已添加公共服务器 $uri');
}

/// 公共服务器列表：不限定数量、不预设任何官方节点，全部由用户自行添加与增删。
class _PublicServersEditor extends StatelessWidget {
  const _PublicServersEditor({required this.store, required this.p});
  final TpStore store;
  final Map<String, dynamic> p;

  void _write(List<String> urls) => store.updateActiveProfile((x) => writeStringList(x, 'publicServerUrls', urls));

  @override
  Widget build(BuildContext context) {
    final urls = readStringList(p, 'publicServerUrls');
    final knownSchemes = kPeerSchemes.map((e) => e.value).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TpSubhead('公共服务器（已添加 ${urls.length} 个）', subtitle: '数量不限，想填几个填几个；同一网络名称的设备会通过这些服务器互相发现并协商打洞。至少添加 1 个。', icon: Icons.dns_outlined),
        if (urls.isEmpty)
          const TpEmptyBox('尚未添加公共服务器。点击下方「添加公共服务器」，选择协议并填写 host:port 即可；可反复添加任意多个。'),
        for (var i = 0; i < urls.length; i++)
          Builder(builder: (context) {
            final uri = urls[i];
            final scheme = uri.contains('://') ? uri.split('://').first : '';
            final schemeHint = knownSchemes.contains(scheme) ? null : '当前协议 ${scheme.isEmpty ? '未知' : scheme}（未在内置选项中）';
            return TpItemBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TpItemHeader(
                    title: '公共服务器 ${i + 1}',
                    subtitle: uri,
                    leading: PmIconBadge(Icons.dns_outlined, color: context.scheme.primary, size: 28, radius: 9),
                    onDelete: () => _write([...urls]..removeAt(i)),
                  ),
                  TpSelectField<String>(
                    label: '传输协议',
                    title: '选择公共服务器协议',
                    options: kPeerSchemes,
                    value: knownSchemes.contains(scheme) ? scheme : 'tcp',
                    subtitle: schemeHint,
                    onChanged: (v) {
                      final next = [...urls];
                      final cur = next[i];
                      next[i] = cur.contains('://') ? '$v://${cur.split('://').skip(1).join('://')}' : '$v://$cur';
                      _write(next);
                    },
                  ),
                  TpTextField(
                    label: '服务器地址（URI）',
                    hint: 'tcp://host:port 或 wss://host:port/ws',
                    value: uri,
                    monospace: true,
                    onChanged: (v) {
                      final next = [...urls];
                      next[i] = v;
                      _write(next);
                    },
                  ),
                ],
              ),
            );
          }),
        TpAddButton(label: '添加公共服务器', icon: Icons.add_link_rounded, onTap: () => _addPublicServerDialog(context, store)),
        TpNotice('提示：公共服务器只负责节点发现与打洞协调，实际数据优先直连；支持添加任意数量，内核会依次尝试连接。'),
      ],
    );
  }
}

class _FlagsSection extends StatelessWidget {
  const _FlagsSection({required this.store, required this.p});
  final TpStore store;
  final Map<String, dynamic> p;

  void _set(String key, dynamic value) => store.updateActiveProfile((x) => ensureMap(x, 'flags')[key] = value);

  @override
  Widget build(BuildContext context) {
    final f = flagsOf(p);
    String fs(String k, [String d = '']) => f[k]?.toString() ?? d;
    bool fb(String k, [bool d = false]) => f[k] is bool ? f[k] as bool : d;
    int fi(String k, int d) => (f[k] as num?)?.toInt() ?? d;
    final multiThread = fb('multiThread', true);
    final socketMark = f['socketMark'];
    final enableMagicDns = pBool(p, 'enableMagicDns');

    return TpExpandableCard(
      title: '内核与传输高级参数',
      subtitle: '对应 EasyTier flags：协议、打洞、中继、限速、FEC 等全部选项',
      icon: Icons.memory_rounded,
      color: const Color(0xFF5E5CE6),
      badge: '高级',
      children: [
        const TpSubhead('传输与性能', icon: Icons.speed_rounded),
        TpFieldBlock(
          label: '默认传输协议',
          subtitle: '实际连接对端时优先使用的协议（对端支持时可自动升级）',
          child: TpChoiceChips<String>(options: kDefaultProtocols, value: fs('defaultProtocol', 'tcp'), onChanged: (v) => _set('defaultProtocol', v)),
        ),
        TpTextField(label: '虚拟网卡名称', subtitle: '留空使用默认；最长 15 个字符，不含空格与 /', hint: '留空默认（如 tun0）', value: fs('devName'), monospace: true, onChanged: (v) => _set('devName', v.trim())),
        TpSliderBlock(
          label: 'MTU',
          value: fi('mtu', 1380).clamp(576, 1500).toDouble(),
          min: 576,
          max: 1500,
          divisions: 44,
          display: (v) => v.round().toString(),
          subtitle: '默认 1380。跨公网推荐 1300–1400；局域网可调高到 1500',
          onChanged: (v) => _set('mtu', v.round()),
        ),
        TpSwitchTile(title: '延迟优先', subtitle: 'latency_first：优先调度低延迟路径（游戏 / 语音推荐）', icon: Icons.timer_outlined, value: fb('latencyFirst'), onChanged: (v) => _set('latencyFirst', v)),
        TpSwitchTile(title: '启用加密', subtitle: 'enable_encryption：对隧道载荷加密，关闭可略微降低 CPU 占用', icon: Icons.lock_outline_rounded, value: fb('enableEncryption', true), onChanged: (v) => _set('enableEncryption', v)),
        TpSelectField<String>(label: '加密算法', title: '选择加密算法', options: kEncryptionOptions, value: fs('encryptionAlgorithm', 'aes-gcm'), onChanged: (v) => _set('encryptionAlgorithm', v)),
        const SizedBox(height: 4),
        TpSelectField<String>(label: '数据压缩算法', title: '选择压缩算法', options: kCompressionOptions, value: fs('dataCompressAlgo', 'None'), onChanged: (v) => _set('dataCompressAlgo', v)),
        TpSwitchTile(title: '启用 IPv6', subtitle: 'enable_ipv6：允许 IPv6 隧道与地址分配', icon: Icons.language_rounded, value: fb('enableIpv6', true), onChanged: (v) => _set('enableIpv6', v)),
        TpSwitchTile(title: '多线程运行时', subtitle: 'multi_thread：使用 Tokio 多线程调度器，高吞吐场景建议开启', icon: Icons.memory_rounded, value: multiThread, onChanged: (v) => _set('multiThread', v)),
        if (multiThread)
          TpSliderBlock(label: '工作线程数', value: fi('multiThreadCount', 2).clamp(1, 16).toDouble(), min: 1, max: 16, divisions: 15, display: (v) => '${v.round()} 线程', subtitle: '默认 2；一般不超过设备大核数量', onChanged: (v) => _set('multiThreadCount', v.round())),

        const TpSubhead('P2P 与 NAT 穿透', icon: Icons.hub_outlined),
        TpSwitchTile(title: '禁用 P2P', subtitle: 'disable_p2p：只通过中继通信，不尝试点对点直连', value: fb('disableP2p'), onChanged: (v) => _set('disableP2p', v)),
        TpSwitchTile(title: '仅 P2P 模式', subtitle: 'p2p_only：不中转其他节点流量，只建立自己的直连', value: fb('p2pOnly'), onChanged: (v) => _set('p2pOnly', v)),
        TpSwitchTile(title: '需要 P2P 直连', subtitle: 'need_p2p：没有可用直连路径时视为连接失败（高安全场景）', value: fb('needP2p'), onChanged: (v) => _set('needP2p', v)),
        TpSwitchTile(title: '延迟建立 P2P', subtitle: 'lazy_p2p：先走中继，确认需要大流量后再尝试打洞', value: fb('lazyP2p'), onChanged: (v) => _set('lazyP2p', v)),
        TpSwitchTile(title: '禁用 UDP 打洞', subtitle: 'disable_udp_hole_punching', value: fb('disableUdpHolePunching'), onChanged: (v) => _set('disableUdpHolePunching', v)),
        TpSwitchTile(title: '禁用 TCP 打洞', subtitle: 'disable_tcp_hole_punching', value: fb('disableTcpHolePunching'), onChanged: (v) => _set('disableTcpHolePunching', v)),
        TpSwitchTile(title: '禁用对称 NAT 打洞', subtitle: 'disable_sym_hole_punching：对称 NAT 穿透失败较多，可关闭以减少无效尝试', value: fb('disableSymHolePunching'), onChanged: (v) => _set('disableSymHolePunching', v)),
        TpSwitchTile(title: '禁用 UPnP', subtitle: 'disable_upnp：不自动在路由器上建立端口映射', value: fb('disableUpnp'), onChanged: (v) => _set('disableUpnp', v)),
        TpSwitchTile(title: '优先节点中继', subtitle: 'prefer_peer_relay：优先由普通节点而非公共节点转发流量', value: fb('preferPeerRelay'), onChanged: (v) => _set('preferPeerRelay', v)),
        TpSwitchTile(title: 'UDP 广播中继', subtitle: 'enable_udp_broadcast_relay：转发局域网广播包（局域网游戏联机常用）', value: fb('enableUdpBroadcastRelay'), onChanged: (v) => _set('enableUdpBroadcastRelay', v)),

        const TpSubhead('中继、代理与 TUN', icon: Icons.swap_calls_rounded),
        TpSwitchTile(title: '允许本机作为出口节点', subtitle: 'enable_exit_node：允许其他节点把全部上网流量经本机转发', value: fb('enableExitNode'), onChanged: (v) => _set('enableExitNode', v)),
        TpSwitchTile(title: '允许转发其他节点流量', subtitle: 'disable_relay_data 的反向开关；关闭“禁用转发”才可由本机中转', value: !fb('disableRelayData'), onChanged: (v) => _set('disableRelayData', !v)),
        TpSwitchTile(title: '允许中继所有对端 RPC', subtitle: 'relay_all_peer_rpc：让其他节点通过本机互相访问管理 RPC', value: fb('relayAllPeerRpc'), onChanged: (v) => _set('relayAllPeerRpc', v)),
        TpTextField(label: '中继网络白名单', subtitle: '允许经本机转发的网络名称，多个用逗号分隔；* 表示全部允许', hint: '*', value: fs('relayNetworkWhitelist', '*'), onChanged: (v) => _set('relayNetworkWhitelist', v.trim().isEmpty ? '*' : v.trim())),
        TpSwitchTile(title: 'KCP 代理（TCP 伪装）', subtitle: 'enable_kcp_proxy：将 TCP 流量封装为 KCP/UDP，改善跨网 QoS', value: fb('enableKcpProxy'), onChanged: (v) => _set('enableKcpProxy', v)),
        TpSwitchTile(title: '禁用 KCP 入站', subtitle: 'disable_kcp_input：拒绝来自对端的 KCP 代理流量', value: fb('disableKcpInput'), onChanged: (v) => _set('disableKcpInput', v)),
        TpSwitchTile(title: '禁止 KCP 中继转发', subtitle: 'disable_relay_kcp：不转发 KCP 代理流量给其他节点', value: fb('disableRelayKcp'), onChanged: (v) => _set('disableRelayKcp', v)),
        TpSwitchTile(title: 'QUIC 代理', subtitle: 'enable_quic_proxy：用 QUIC 承载 TCP 流，弱网高丢包下更稳', value: fb('enableQuicProxy'), onChanged: (v) => _set('enableQuicProxy', v)),
        TpSwitchTile(title: '禁用 QUIC 入站', subtitle: 'disable_quic_input：拒绝来自对端的 QUIC 代理流量', value: fb('disableQuicInput'), onChanged: (v) => _set('disableQuicInput', v)),
        TpSwitchTile(title: '禁止 QUIC 中继转发', subtitle: 'disable_relay_quic：不转发 QUIC 代理流量给其他节点', value: fb('disableRelayQuic'), onChanged: (v) => _set('disableRelayQuic', v)),
        TpSwitchTile(title: '跨外网中继启用 KCP', subtitle: 'enable_relay_foreign_network_kcp', value: fb('enableRelayForeignNetworkKcp'), onChanged: (v) => _set('enableRelayForeignNetworkKcp', v)),
        TpSwitchTile(title: '跨外网中继启用 QUIC', subtitle: 'enable_relay_foreign_network_quic', value: fb('enableRelayForeignNetworkQuic'), onChanged: (v) => _set('enableRelayForeignNetworkQuic', v)),
        TpSwitchTile(title: '代理流量走系统转发', subtitle: 'proxy_forward_by_system：让操作系统内核转发代理流量（性能更好，需要系统支持）', value: fb('proxyForwardBySystem'), onChanged: (v) => _set('proxyForwardBySystem', v)),
        TpSwitchTile(title: '禁用 TUN 虚拟网卡', subtitle: 'no_tun：不使用系统 VPN 转发，仅保留子网代理 / SOCKS5 等能力', value: fb('noTun'), onChanged: (v) => _set('noTun', v)),
        TpSwitchTile(title: '使用 smoltcp 用户态栈', subtitle: 'use_smoltcp：绕开系统 TUN，以用户态 TCP/IP 栈转发子网代理（高级）', value: fb('useSmoltcp'), onChanged: (v) => _set('useSmoltcp', v)),
        TpSwitchTile(title: '绑定物理网卡', subtitle: 'bind_device：发送底层数据包时绑定到实际出口网卡', value: fb('bindDevice', true), onChanged: (v) => _set('bindDevice', v)),
        TpSwitchTile(title: '私有模式', subtitle: 'private_mode：拒绝被未授权节点发现与中继（高级）', value: fb('privateMode'), onChanged: (v) => _set('privateMode', v)),
        TpSwitchTile(title: '接受 Magic DNS 配置', subtitle: 'accept_dns 由“Magic DNS”总开关自动同步，此处仅展示当前状态', icon: Icons.dns_outlined, value: fb('acceptDns') || enableMagicDns, onChanged: null),

        const TpSubhead('UDP FEC 前向纠错', subtitle: '通过冗余包抵抗丢包；仅对 UDP 隧道生效，会增加带宽占用', icon: Icons.auto_awesome_motion_rounded),
        TpSwitchTile(title: '启用 UDP FEC', value: fb('enableUdpFec'), onChanged: (v) => _set('enableUdpFec', v)),
        TpSwitchTile(title: 'KCP 流量启用 FEC', subtitle: 'enable_udp_fec_kcp', value: fb('enableUdpFecKcp'), onChanged: (v) => _set('enableUdpFecKcp', v)),
        TpSwitchTile(title: 'QUIC 流量启用 FEC', subtitle: 'enable_udp_fec_quic', value: fb('enableUdpFecQuic'), onChanged: (v) => _set('enableUdpFecQuic', v)),

        const TpSubhead('限速与套接字', icon: Icons.speed_rounded),
        TpSelectField<String>(
          label: '外部网络中继限速',
          title: '选择限速档位',
          options: kBandwidthLimits,
          value: fs('foreignRelayBpsLimit', '18446744073709551615'),
          displayBuilder: bandwidthLabel,
          subtitle: '本机替其他网络转发流量时的总带宽上限（单位 bit/s）',
          onChanged: (v) => _set('foreignRelayBpsLimit', v),
        ),
        TpSelectField<String>(
          label: '本实例接收限速',
          title: '选择限速档位',
          options: kBandwidthLimits,
          value: fs('instanceRecvBpsLimit', '18446744073709551615'),
          displayBuilder: bandwidthLabel,
          subtitle: '本实例从隧道接收数据的总速率上限',
          onChanged: (v) => _set('instanceRecvBpsLimit', v),
        ),
        TpSwitchTile(
          title: '设置套接字标记（SO_MARK）',
          subtitle: 'socket_mark：给底层套接字打上防火墙标记，配合策略路由实现分流',
          value: socketMark != null,
          onChanged: (v) {
            if (v) {
              _set('socketMark', 1);
            } else {
              store.updateActiveProfile((x) => ensureMap(x, 'flags')['socketMark'] = null);
            }
          },
        ),
        if (socketMark != null)
          TpTextField(
            label: 'SO_MARK 数值',
            subtitle: '0–4294967295 的整数，例如 1 / 255',
            hint: '1',
            value: socketMark.toString(),
            keyboardType: TextInputType.number,
            onChanged: (v) {
              final n = int.tryParse(v.trim());
              if (n != null && n >= 0 && n <= 4294967295) _set('socketMark', n);
            },
          ),
      ],
    );
  }
}

class _ConfigFooter extends StatelessWidget {
  const _ConfigFooter({required this.store});
  final TpStore store;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return PmCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PmIconBadge(Icons.fact_check_outlined, color: pm.ok, size: 32, radius: 10),
              const SizedBox(width: 9),
              Expanded(
                child: Text('修改自动保存，并在连接时由 Rust 核心校验并生成 EasyTier 配置。', style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted, height: 1.4)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: PmPrimaryButton(
                  label: '配置体检',
                  icon: Icons.fact_check_rounded,
                  onPressed: () async {
                    final res = await store.validateProfile();
                    if (!context.mounted) return;
                    final errors = ((res['errors'] as List?) ?? const []).map((e) => e.toString()).toList();
                    final warnings = ((res['warnings'] as List?) ?? const []).map((e) => e.toString()).toList();
                    showPmSheet<void>(context,
                      title: '配置体检结果',
                      body: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _ResultBullets(title: '错误', items: errors, color: pm.warn, icon: Icons.error_outline_rounded, emptyText: '没有发现错误'),
                          _ResultBullets(title: '提醒', items: warnings, color: const Color(0xFFE08A1E), icon: Icons.warning_amber_rounded, emptyText: '没有需要提醒的项目'),
                          const SizedBox(height: 8),
                          PmPrimaryButton(label: '知道了', onPressed: () => Navigator.of(context).pop()),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PmPrimaryButton(
                  label: '预览 TOML',
                  icon: Icons.description_outlined,
                  onPressed: () async {
                    final res = await store.buildToml();
                    if (!context.mounted) return;
                    final toml = res['redactedToml']?.toString() ?? res['toml']?.toString() ?? '';
                    final errors = ((res['errors'] as List?) ?? const []).map((e) => e.toString()).toList();
                    showPmSheet<void>(context,
                      title: 'EasyTier 配置预览',
                      maxHeight: 0.86,
                      body: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (errors.isNotEmpty) TpNotice(errors.join('\n'), icon: Icons.error_outline_rounded, color: pm.warn),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(color: pm.block, borderRadius: BorderRadius.circular(14)),
                            child: SelectableText(toml.isEmpty ? '（当前配置无法生成，请先修复错误）' : toml, style: context.text.bodySmall?.copyWith(fontFamily: 'monospace', fontSize: 11.5, height: 1.5)),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(child: PmPrimaryButton(label: '复制 TOML', icon: Icons.copy_rounded, onPressed: toml.isEmpty ? null : () => tpCopy(context, toml, '已复制配置内容'))),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResultBullets extends StatelessWidget {
  const _ResultBullets({required this.title, required this.items, required this.color, required this.icon, required this.emptyText});
  final String title;
  final List<String> items;
  final Color color;
  final IconData icon;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$title（${items.length}）', style: context.text.titleSmall?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700, color: items.isEmpty ? pm.muted : color)),
          const SizedBox(height: 7),
          if (items.isEmpty)
            Text(emptyText, style: context.text.bodySmall?.copyWith(fontSize: 12.5, color: pm.muted))
          else
            for (final e in items)
              Container(
                margin: const EdgeInsets.only(bottom: 7),
                padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
                decoration: BoxDecoration(color: color.withValues(alpha: context.isDark ? 0.14 : 0.09), borderRadius: BorderRadius.circular(12)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 15, color: color)),
                    const SizedBox(width: 7),
                    Expanded(child: SelectableText(e, style: TextStyle(fontSize: 12.5, height: 1.45, color: color, fontWeight: FontWeight.w600))),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

String? _stunFormatError(String value) {
  final v = value.trim();
  if (v.isEmpty) return '请输入 STUN 服务器地址';
  if (v.contains(RegExp(r'\s')) || v.contains('/') || v.contains('@')) {
    return '格式应为 host:port（不要带 tcp:// 前缀）';
  }
  if (v.startsWith('txt:')) {
    final domain = v.substring(4);
    return domain.isEmpty || domain.contains(':') ? 'txt: 后应填写域名' : null;
  }
  if (v.startsWith('[')) {
    final close = v.indexOf(']');
    if (close < 0) return 'IPv6 地址缺少 ]';
    final after = v.substring(close + 1);
    if (after.isEmpty) return null;
    if (!after.startsWith(':')) return '端口格式无效';
    final port = int.tryParse(after.substring(1));
    return (port != null && port >= 1 && port <= 65535) ? null : '端口需在 1–65535 之间';
  }
  final idx = v.lastIndexOf(':');
  if (idx < 0) return null; // 缺省端口 3478
  final host = v.substring(0, idx);
  final port = int.tryParse(v.substring(idx + 1));
  if (host.isEmpty || host.contains(':')) return 'IPv6 地址请写成 [地址]:端口';
  return (port != null && port >= 1 && port <= 65535) ? null : '端口需在 1–65535 之间';
}
