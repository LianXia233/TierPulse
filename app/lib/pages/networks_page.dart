import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/ffi_core.dart';
import '../core/kernel_source.dart';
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

class NetworksPage extends StatefulWidget {
  const NetworksPage({super.key, this.initialAdd = false});

  /// 外部入口（仪表盘加号）请求直接打开新建网络抽屉。
  final bool initialAdd;

  @override
  State<NetworksPage> createState() => _NetworksPageState();
}

class _NetworksPageState extends State<NetworksPage> {
  bool _addConsumed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_addConsumed && widget.initialAdd) {
      _addConsumed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openProfileEditor(AppScope.of(context), null);
      });
    }
  }

  Future<void> _openProfileEditor(TpStore store, Map<String, dynamic>? existing) async {
    final saved = await showPmSheet<bool>(
      context,
      title: existing == null ? '新建网络配置' : '编辑网络配置',
      maxHeight: 0.93,
      body: _ProfileEditorSheet(store: store, initial: existing),
    );
    if (!mounted) return;
    if (saved == true) {
      pmToast(context, existing == null ? '已创建网络配置' : '网络配置已保存');
    }
  }

  Future<void> _confirmDelete(TpStore store, Map<String, dynamic> p) async {
    if (store.profiles.length <= 1) {
      pmToast(context, '至少保留一个网络配置');
      return;
    }
    final active = store.activeProfileId == p['id'];
    final running = store.vpnRunning && active;
    confirmDialog(
      context,
      title: '删除网络配置',
      message: '确定删除「${p['name'] ?? '未命名配置'}」吗？${running ? '\n\n该配置正在连接中，删除前会先断开 VPN。' : ''}',
      confirmLabel: '删除',
      destructive: true,
      onConfirm: () async {
        await store.deleteProfile(p['id'].toString());
        if (mounted) pmToast(context, '已删除网络配置');
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final profiles = store.profiles;
    final activeId = store.activeProfileId;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          PmPageHeader(
            title: '网络配置',
            subtitle: '共 ${profiles.length} 个配置 · 点击卡片编辑参数',
            actions: [
              PmIconAction(
                icon: Icons.add_rounded,
                tooltip: '新建配置',
                onTap: () => _openProfileEditor(store, null),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kPagePadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _QuickTemplatesCard(
                  onPick: (template) async {
                    final p = store.createProfileFromTemplate(template);
                    if (!mounted) return;
                    await _openProfileEditor(store, p);
                  },
                ),
                const SizedBox(height: 12),
                for (final raw in profiles)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _ProfileListCard(
                      profile: raw,
                      selected: raw['id'] == activeId,
                      connected: store.vpnRunning && raw['id'] == activeId,
                      onTap: () => _openProfileEditor(store, raw),
                      onSelect: () => store.setActiveProfile(raw['id'].toString()),
                      onDelete: profiles.length <= 1 ? null : () => _confirmDelete(store, raw),
                    ),
                  ),
                const SizedBox(height: 6),
                TpNotice('提示：切换当前启用的网络配置后，若 VPN 正在运行，将自动断开并使用新配置重新连接（可在设置中关闭自动连接）。'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickTemplatesCard extends StatelessWidget {
  const _QuickTemplatesCard({required this.onPick});
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final items = [
      ('public', '公共服务器组网', '自建或公共打洞/中继服务器，P2P 优先', Icons.public_rounded, const Color(0xFF007AFF)),
      ('manual', '手动对等节点', '固定对端 tcp/udp 地址直连，最稳定可控', Icons.lan_outlined, const Color(0xFF34C759)),
      ('derp', 'DERP 安全中继', '强制走 DERP 加密中继，严格 NAT 下保底', Icons.shield_outlined, const Color(0xFFE08A1E)),
    ];
    return PmCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('快速新建模板', style: context.text.titleSmall?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final (id, title, sub, icon, color) in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PmPressable(
                scale: 0.98,
                onTap: () => onPick(id),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: color.withValues(alpha: context.isDark ? 0.13 : 0.07), borderRadius: BorderRadius.circular(14)),
                  child: Row(
                    children: [
                      PmIconBadge(icon, color: color, size: 34, radius: 11),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: context.text.bodyMedium?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 1),
                            Text(sub, style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: context.pm.muted)),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 20, color: color),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ProfileListCard extends StatelessWidget {
  const _ProfileListCard({
    required this.profile,
    required this.selected,
    required this.connected,
    required this.onTap,
    required this.onSelect,
    this.onDelete,
  });

  final Map<String, dynamic> profile;
  final bool selected;
  final bool connected;
  final VoidCallback onTap;
  final VoidCallback onSelect;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final mode = profile['connectionMode']?.toString() ?? 'public';
    final serverCount = ((profile['publicServerUrls'] as List?) ?? const []).length;
    final peerCount = ((profile['peers'] as List?) ?? const []).length;
    final subnet = profile['ipv4']?.toString() ?? '';

    return PmPressable(
      scale: 0.98,
      onTap: onTap,
      child: PmCard(
        tint: selected ? context.scheme.primary : null,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                PmIconBadge(
                  mode == 'manual' ? Icons.lan_rounded : (mode == 'derp' ? Icons.shield_rounded : Icons.public_rounded),
                  color: selected ? context.scheme.primary : pm.muted,
                  size: 42,
                  radius: 13,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(profile['name']?.toString().isNotEmpty == true ? profile['name'].toString() : '未命名配置', style: context.text.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(
                        [
                          modeLabel(mode),
                          if (mode == 'public') '$serverCount 个打洞/中继服务器' else '$peerCount 个手动对端',
                          if (subnet.isNotEmpty) subnet,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted),
                      ),
                    ],
                  ),
                ),
                if (connected)
                  const PmPill(label: '连接中', color: Color(0xFF34C759), dense: true)
                else if (selected)
                  PmPill(label: '当前', color: context.scheme.primary, dense: true),
              ],
            ),
            const SizedBox(height: 8),
            Divider(height: 1, color: pm.inset),
            Row(
              children: [
                TextButton.icon(
                  onPressed: onSelect,
                  icon: Icon(selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 17, color: selected ? context.scheme.primary : pm.muted),
                  label: Text(selected ? '当前使用配置' : '设为当前配置', style: TextStyle(fontSize: 12.5, color: selected ? context.scheme.primary : pm.muted)),
                ),
                const Spacer(),
                if (onDelete != null)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '删除配置',
                    onPressed: onDelete,
                    icon: Icon(Icons.delete_outline_rounded, size: 20, color: pm.warn),
                  ),
                Icon(Icons.chevron_right_rounded, size: 20, color: pm.muted),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileEditorSheet extends StatefulWidget {
  const _ProfileEditorSheet({required this.store, this.initial});
  final TpStore store;
  final Map<String, dynamic>? initial;

  @override
  State<_ProfileEditorSheet> createState() => _ProfileEditorSheetState();
}

class _ProfileEditorSheetState extends State<_ProfileEditorSheet> {
  late Map<String, dynamic> _p;
  late bool _isNew;
  bool _saving = false;
  bool _checking = false;
  Map<String, dynamic>? _checkResult;

  @override
  void initState() {
    super.initState();
    _isNew = widget.initial == null;
    if (widget.initial == null) {
      _p = widget.store.newDraftProfile();
    } else {
      _p = deepCopyMap(widget.initial!);
      // 编辑临时副本，点“保存”才真正写回，避免取消时留下半截修改
    }
  }

  void _mutate(void Function(Map<String, dynamic> p) fn) {
    setState(() => fn(_p));
    _checkResult = null;
  }

  Future<void> _runCheck() async {
    setState(() {
      _checking = true;
    });
    try {
      final r = await FfiCore.call('config/validate', {'profile': _p});
      if (!mounted) return;
      setState(() => _checkResult = r);
    } catch (e) {
      if (mounted) setState(() => _checkResult = {'ok': false, 'errors': [e.toString()], 'warnings': <dynamic>[]});
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _save() async {
    setState(() => _checking = true);
    try {
      final r = await FfiCore.call('config/validate', {'profile': _p});
      final errors = ((r['errors'] as List?) ?? const []).map((e) => e.toString()).toList();
      if (errors.isNotEmpty) {
        if (!mounted) return;
        setState(() {
          _checkResult = r;
          _checking = false;
        });
        pmToast(context, '配置校验未通过：${errors.first}');
        return;
      }
      if (!mounted) return;
      // 统一应用默认名称与参数规范化
      final warnings = ((r['warnings'] as List?) ?? const []).map((e) => e.toString()).toList();
      final profileToSave = Map<String, dynamic>.from(r['profile'] is Map ? r['profile'] as Map : _p);
      await widget.store.saveProfile(profileToSave, isNew: _isNew);
      if (!mounted) return;
      if (warnings.isNotEmpty) {
        pmToast(context, '已保存（${warnings.length} 条警告：${warnings.first}）');
      }
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _checking = false);
      pmToast(context, '保存失败：$e');
    }
  }

  void _set(String k, dynamic v) => _mutate((p) => p[k] = v);

  bool _flag(String k) {
    final f = _p['flags'];
    return f is Map ? f[k] == true : false;
  }

  void _setFlag(String k, bool v) => _mutate((p) {
        final f = ensureMap(p, 'flags');
        f[k] = v;
      });

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final p = _p;
    final mode = _s('connectionMode', 'public');
    final modeOptions = [
      TpOption('public', '公共节点 / 中继', '通过打洞/中继服务器发现并连接对等节点'),
      TpOption('manual', '手动对端地址', '直接向填写的 peer uri 列表发起连接'),
      TpOption('derp', 'DERP 中继模式', '走 DERP 服务器加密转发，需开启安全模式'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_checkResult != null) ...[
          _ValidationBanner(result: _checkResult!),
          const SizedBox(height: 12),
        ],
        TpExpandableCard(
          title: '基础身份',
          subtitle: '网络名称、密钥、主机名、虚拟 IP 与认证方式',
          icon: Icons.badge_outlined,
          initiallyExpanded: true,
          children: [
            TpTextField(label: '配置显示名称', subtitle: '仅用于本机列表区分，不参与组网协商', hint: '例如：我的家庭组网', value: _s('name'), onChanged: (v) => _set('name', v.trim())),
            TpTextField(
              label: '网络名称（network_name）',
              subtitle: '所有要互联的设备必须填完全相同的网络名称',
              hint: '手填网络名称，例如 my-home-net',
              value: _s('networkName'),
              monospace: true,
              onChanged: (v) => _set('networkName', v.trim()),
            ),
            TpTextField(
              label: '网络密钥（network_secret）',
              subtitle: '所有要互联的设备必须填完全相同的网络密钥；留空则视为公开网络',
              hint: '手填网络密钥（请勿泄露给陌生人）',
              value: _s('networkSecret'),
              obscure: true,
              monospace: true,
              suffixIcon: Icons.casino_outlined,
              suffixTooltip: '随机生成高强度密钥',
              onSuffixTap: () async {
                try {
                  final r = await FfiCore.call('config/random', {'kind': 'secret', 'length': 24});
                  final s = r['value']?.toString() ?? '';
                  if (s.isNotEmpty) _set('networkSecret', s);
                } catch (_) {
                  _set('networkSecret', List.generate(32, (_) => 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'[(DateTime.now().microsecondsSinceEpoch + _) % 58]).join());
                }
              },
              onChanged: (v) => _set('networkSecret', v.trim()),
            ),
            TpSelectField<String>(
              label: '认证方式',
              subtitle: '预共享密钥最简单；凭证认证可精细化管理设备权限',
              title: '选择认证方式',
              options: const [
                TpOption('psk', '预共享密钥（默认）', '所有设备共用同一个网络密钥'),
                TpOption('credential', '凭证认证', '使用托管凭证与独立凭证密钥认证，需开启安全模式'),
              ],
              value: _s('authMode', 'psk'),
              onChanged: (v) => _mutate((x) {
                x['authMode'] = v;
                if (v == 'credential') {
                  x['secureMode'] = true;
                  ensureMap(x, 'flags')['enableEncryption'] = true;
                }
              }),
            ),
            TpTextField(
              label: '主机名（hostname）',
              subtitle: '其他节点在节点列表和 Magic DNS 中看到的名字；留空使用系统设备名',
              hint: '例如 my-phone',
              value: _s('hostname'),
              onChanged: (v) => _set('hostname', v.trim()),
            ),
            TpTextField(
              label: '虚拟 IPv4（ipv4）',
              subtitle: '公共节点模式下留空由服务器自动分配；手动模式可指定如 10.126.126.22/24',
              hint: '例如 10.126.126.22/24（可留空）',
              value: _s('ipv4'),
              monospace: true,
              onChanged: (v) => _set('ipv4', v.trim()),
            ),
            TpSwitchTile(
              title: '使用 DHCP 自动分配',
              subtitle: 'ipv4_dhcp：让 EasyTier 根据网络名称与密钥自动协商无冲突的虚拟 IP',
              value: _b('ipv4Dhcp'),
              onChanged: (v) => _mutate((x) {
                x['ipv4Dhcp'] = v;
                if (v) x['ipv4'] = '';
              }),
            ),
            if (_b('ipv4Dhcp'))
              TpTextField(
                label: 'DHCP 指定虚拟 IP（可选）',
                subtitle: 'dhcp_ipv4：在 DHCP 模式下尝试指定固定地址，冲突时由内核处理',
                hint: '例如 10.126.126.22',
                value: _s('dhcpIpv4'),
                monospace: true,
                onChanged: (v) => _set('dhcpIpv4', v.trim()),
              ),
          ],
        ),
        const SizedBox(height: 12),

        TpExpandableCard(
          title: '连接与中继服务器',
          subtitle: 'PublicServer 是打洞与中继服务器，不是普通终端节点',
          icon: Icons.hub_outlined,
          color: const Color(0xFFE08A1E),
          initiallyExpanded: true,
          children: [
            TpFieldBlock(
              label: '连接模式',
              subtitle: '决定初始发现节点的方式；连接成功后各节点间仍会自动尝试 P2P 直连',
              child: TpChoiceChips<String>(
                options: modeOptions,
                value: mode,
                onChanged: (v) => _mutate((x) {
                  x['connectionMode'] = v;
                  if (v == 'derp') {
                    x['secureMode'] = true;
                    ensureMap(x, 'flags')['enableEncryption'] = true;
                  }
                }),
              ),
            ),
            if (mode != 'manual') ...[
              TpStringListEditor(
                label: mode == 'derp' ? 'DERP 服务器地址（http/https）' : '公共打洞 / 中继服务器地址',
                subtitle: mode == 'derp'
                    ? '格式为 http://host:port 或 https://host:port；启用安全模式'
                    : '填写打洞与中继服务器 URI，例如 tcp://server.example.com:11010 或 udp://…；支持多个做备用',
                icon: Icons.dns_rounded,
                values: _l('publicServerUrls'),
                suggestions: const [
                  'tcp://server.example.com:11010',
                  'udp://server.example.com:11010',
                  'wss://server.example.com:443',
                ],
                hint: 'tcp://server.example.com:11010',
                emptyLabel: '尚未填写服务器地址',
                onChanged: (v) => _mutate((x) {
                  writeStringList(x, 'publicServerUrls', v);
                  if (v.any((e) => e.startsWith('derp://'))) {
                    x['secureMode'] = true;
                    ensureMap(x, 'flags')['enableEncryption'] = true;
                  }
                }),
              ),
              TpSwitchTile(
                title: '需要自动公共服务器（打洞辅助）',
                subtitle: 'need_auto_public_server：当手填服务器不可达时，尝试从公共节点池获取辅助打洞节点',
                value: _flag('needAutoPublicServer'),
                onChanged: (v) => _setFlag('needAutoPublicServer', v),
              ),
            ],
            if (mode == 'manual')
              TpStringListEditor(
                label: '手动对等节点 URI（peers）',
                subtitle: '支持 tcp://、udp://、wg://、wss://、quic:// 等协议；建议手动网络下至少填写一个公网可达节点',
                icon: Icons.alt_route_rounded,
                values: _l('peers'),
                suggestions: const [
                  'tcp://server.example.com:11010',
                  'udp://server.example.com:11010',
                  'quic://server.example.com:11012',
                ],
                hint: 'tcp://server.example.com:11010',
                emptyLabel: '尚未添加手动对端地址',
                onChanged: (v) => _mutate((x) => writeStringList(x, 'peers', v)),
              ),
            TpStringListEditor(
              label: '额外监听地址（listeners）',
              subtitle: '默认 tcp/udp 监听 11010；如需自定义端口映射或 WireGuard 入站可在此追加',
              icon: Icons.hearing_rounded,
              values: _l('listeners'),
              suggestions: const [
                'tcp://0.0.0.0:11010',
                'udp://0.0.0.0:11010',
                'wg://0.0.0.0:11011',
                'quic://0.0.0.0:11012',
              ],
              hint: 'tcp://0.0.0.0:11010',
              emptyLabel: '使用内核默认监听地址',
              onChanged: (v) => _mutate((x) => writeStringList(x, 'listeners', v)),
            ),
          ],
        ),
        const SizedBox(height: 12),

        TpExpandableCard(
          title: '启动行为与保活',
          subtitle: '自动连接开关、延迟重连、开机自启策略',
          icon: Icons.power_settings_new_rounded,
          color: pm.ok,
          children: [
            TpSwitchTile(
              title: '启动 App 时自动连接此网络',
              subtitle: '默认关闭：打开软件只进入仪表盘，由你手动点击连接；开启后冷启动会自动拉起该网络',
              icon: Icons.bolt_rounded,
              value: _b('autoConnect'),
              onChanged: (v) => _set('autoConnect', v),
            ),
            TpSwitchTile(
              title: '掉线自动重连',
              subtitle: 'VPN 服务被系统回收或异常断开后自动尝试恢复连接（默认开启）',
              value: _b('autoReconnect', true),
              onChanged: (v) => _set('autoReconnect', v),
            ),
            TpSwitchTile(
              title: '延迟 6 秒关闭旧 TUN',
              subtitle: '重连时保留旧虚拟网卡文件描述符数秒，避免内核尚未就绪导致瞬断路由黑洞',
              value: _flag('latencyFirst'),
              onChanged: (v) => _setFlag('latencyFirst', v),
            ),
            TpSliderBlock(
              label: 'RPC 端口',
              subtitle: '本机管理接口监听端口，0 表示随机端口（推荐）',
              value: _i('rpcPort').clamp(0, 65535).toDouble(),
              min: 0,
              max: 20000,
              divisions: 200,
              display: (v) => v.round() == 0 ? '随机' : '${v.round()}',
              onChanged: (v) => _set('rpcPort', v.round()),
            ),
          ],
        ),
        const SizedBox(height: 12),

        TpExpandableCard(
          title: '网络与传输高级参数',
          subtitle: '加密算法、MTU、打洞开关、QUIC / KCP 与多线程',
          icon: Icons.tune_rounded,
          color: const Color(0xFF5856D6),
          children: [
            TpSelectField<String>(
              label: '加密算法',
              title: '选择加密算法',
              options: kEncryptionAlgorithms.map((o) => TpOption(o.value, o.label, o.subtitle)).toList(),
              value: _s('encryptionAlgorithm', 'aes_gcm'),
              onChanged: (v) => _set('encryptionAlgorithm', v),
            ),
            TpTextField(
              label: '加密认证标签（nonce）',
              subtitle: '高级选项，一般留空使用默认；自定义后所有节点必须一致',
              hint: '默认无需填写',
              value: _s('encryptionNonce'),
              monospace: true,
              onChanged: (v) => _set('encryptionNonce', v.trim()),
            ),
            TpSliderBlock(
              label: 'TUN MTU',
              subtitle: '以太网默认 1500；移动网络或 PPPoE 下若分片丢包可调到 1380~1420',
              value: (_i('mtu', 1380) == 0 ? 1380 : _i('mtu', 1380)).clamp(576, 9000).toDouble(),
              min: 576,
              max: 9000,
              divisions: 140,
              display: (v) => '${v.round()}',
              onChanged: (v) => _set('mtu', v.round()),
            ),
            TpSwitchTile(title: '流量加密（enable_encryption）', subtitle: '关闭后隧道内数据明文传输，不建议在公网环境关闭', value: _flag('enableEncryption', true), onChanged: (v) => _setFlag('enableEncryption', v)),
            TpSwitchTile(title: '多线程（multi_thread）', subtitle: '使用多线程处理数据包，高性能设备建议开启', value: _flag('multiThread', true), onChanged: (v) => _setFlag('multiThread', v)),
            TpSwitchTile(title: '禁用 UPnP', subtitle: 'disable_upnp：不在路由器上自动映射端口', value: _flag('disableUpnp'), onChanged: (v) => _setFlag('disableUpnp', v)),
            TpSwitchTile(title: '禁用 UDP 打洞', subtitle: 'disable_udp_hole_punching：对称 NAT 下打洞异常时可关闭测试', value: _flag('disableUdpHolePunching'), onChanged: (v) => _setFlag('disableUdpHolePunching', v)),
            TpSwitchTile(title: '禁用 TCP 打洞', subtitle: 'disable_tcp_hole_punching：关闭 TCP 穿透', value: _flag('disableTcpHolePunching'), onChanged: (v) => _setFlag('disableTcpHolePunching', v)),
            TpSwitchTile(title: '禁用对称 NAT 打洞', subtitle: 'disable_sym_hole_punching：减少特殊端口预测带来的运营商风控', value: _flag('disableSymHolePunching'), onChanged: (v) => _setFlag('disableSymHolePunching', v)),
            TpSwitchTile(title: '启用 KCP 代理', subtitle: 'enable_kcp_proxy：使用 KCP 加速可靠传输（适合高延迟丢包链路）', value: _flag('enableKcpProxy'), onChanged: (v) => _setFlag('enableKcpProxy', v)),
            TpSwitchTile(title: '启用 KCP 入站', subtitle: 'enable_kcp_input：允许对端使用 KCP 连接本机代理', value: _flag('enableKcpInput'), onChanged: (v) => _setFlag('enableKcpInput', v)),
            TpSwitchTile(title: 'QUIC 代理', subtitle: 'enable_quic_proxy：用 QUIC 承载 TCP 流，弱网高丢包下更稳', value: _flag('enableQuicProxy'), onChanged: (v) => _setFlag('enableQuicProxy', v)),
            TpSwitchTile(title: '禁用 QUIC 入站', subtitle: 'disable_quic_input', value: _flag('disableQuicInput'), onChanged: (v) => _setFlag('disableQuicInput', v)),
            TpSwitchTile(title: '禁止 QUIC 中继转发', subtitle: 'disable_relay_quic', value: _flag('disableRelayQuic'), onChanged: (v) => _setFlag('disableRelayQuic', v)),
            TpSwitchTile(title: '跨外网中继启用 KCP', subtitle: 'enable_relay_foreign_network_kcp', value: _flag('enableRelayForeignNetworkKcp'), onChanged: (v) => _setFlag('enableRelayForeignNetworkKcp', v)),
            TpSwitchTile(title: '禁用中继数据转发', subtitle: 'disable_relay_data：纯 P2P 设备可开启；开启后中继流量不再经本机转发', value: _flag('disableRelayData'), onChanged: (v) => _setFlag('disableRelayData', v)),
            TpSwitchTile(title: '仅 P2P 直连', subtitle: 'p2p_only：只接受直连隧道，打洞失败也不走中继', value: _flag('p2pOnly'), onChanged: (v) => _setFlag('p2pOnly', v)),
            TpSwitchTile(title: '不创建 TUN 网卡', subtitle: 'no_tun：本机只作为转发/打洞节点（安卓端访问组网请保持关闭）', value: _flag('noTun'), onChanged: (v) => _setFlag('noTun', v)),
            TpSwitchTile(title: '使用 smoltcp 协议栈', subtitle: 'use_smoltcp：用户态 TCP/IP 栈处理本机流量，兼容性特殊场景使用', value: _flag('useSmoltcp'), onChanged: (v) => _setFlag('useSmoltcp', v)),
            TpSwitchTile(title: '中继所有 RPC', subtitle: 'relay_all_peer_rpc：允许通过本机中转管理请求', value: _flag('relayAllPeerRpc'), onChanged: (v) => _setFlag('relayAllPeerRpc', v)),
            TpSwitchTile(title: '禁用内置 NAT 穿透映射', subtitle: 'disable_nat_punching：完全依赖中继转发（极端受限网络排查用）', value: _flag('disableNatPunching'), onChanged: (v) => _setFlag('disableNatPunching', v)),
          ],
        ),
        const SizedBox(height: 12),

        RoutingSection(store: widget.store, p: p),
        const SizedBox(height: 12),
        ProxyForwardSection(store: widget.store, p: p),
        const SizedBox(height: 12),
        SecuritySection(store: widget.store, p: p),
        const SizedBox(height: 12),
        DnsSection(store: widget.store, p: p),
        const SizedBox(height: 12),
        AclSection(store: widget.store, p: p),
        const SizedBox(height: 12),

        TpExpandableCard(
          title: 'STUN 服务器',
          subtitle: '自定义公网映射探测服务器（可选，留空使用默认列表）',
          icon: Icons.radar_rounded,
          color: const Color(0xFF00A6A6),
          children: [
            TpStringListEditor(
              label: 'STUN 服务器列表',
              subtitle: '支持 host、host:port 或 txt:域名 格式；不支持 tcp:// 或路径',
              values: _l('stunServers'),
              suggestions: const [
                'stun.miwifi.com',
                'stun.chat.bilibili.com',
                'stun.syncthing.net:3478',
              ],
              hint: 'stun.example.com:3478',
              emptyLabel: '未自定义，使用内置默认 STUN',
              onChanged: (v) => _mutate((x) {
                writeStringList(x, 'stunServers', v);
              }),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: PmPrimaryButton(
                label: _checking ? '校验中…' : '校验配置',
                icon: Icons.fact_check_outlined,
                onPressed: _checking ? null : _runCheck,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: PmPrimaryButton(
                label: _checking ? '保存中…' : '保存网络配置',
                icon: Icons.check_rounded,
                onPressed: _checking ? null : _save,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  String _s(String k, [String d = '']) => _p[k]?.toString() ?? d;
  bool _b(String k, [bool d = false]) => _p[k] is bool ? _p[k] as bool : d;
  int _i(String k, [int d = 0]) => (_p[k] as num?)?.toInt() ?? d;
  List<String> _l(String k) => readStringList(_p, k);
}

class _ValidationBanner extends StatelessWidget {
  const _ValidationBanner({required this.result});
  final Map<String, dynamic> result;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final ok = result['ok'] == true;
    final errors = ((result['errors'] as List?) ?? const []).map((e) => e.toString()).toList();
    final warnings = ((result['warnings'] as List?) ?? const []).map((e) => e.toString()).toList();
    return TpNotice(
      [
        ok ? '配置校验通过' : '发现 ${errors.length} 个配置错误（保存前需修正）',
        ...errors,
        ...warnings.map((w) => '提示：$w'),
      ].join('\n'),
      icon: ok ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
      color: ok ? (warnings.isEmpty ? pm.ok : const Color(0xFFE08A1E)) : pm.warn,
    );
  }
}

String modeLabel(String mode) {
  switch (mode) {
    case 'manual':
      return '手动对端';
    case 'derp':
      return 'DERP 中继';
    default:
      return '公共节点';
  }
}

/// 手动模式下的 DERP 地址格式预检（供界面即时提示）。
String? stunEntryFormatError(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return 'STUN 地址不能为空';
  if (s.contains(' ') || s.contains('\t') || s.contains('/') || s.contains('@')) return 'STUN 地址不能包含空白、路径 / 或 @';
  if (s.startsWith('txt:')) {
    final domain = s.substring(4);
    if (domain.isEmpty || domain.contains(':')) return 'txt: 后应填写域名';
    return null;
  }
  final lower = s.toLowerCase();
  if (lower.startsWith('stun://')) {
    final rest = s.substring(7);
    if (!RegExp(r'^.+(:<port>)?$'.replaceAll('<port>', r'\d{1,5}') is String ? r'^.+(:<port>)?$' : r'').hasMatch('')) {
      // 保持简洁：直接检查剩余部分
    }
  }
  if (lower.startsWith('stun://') || lower.startsWith('tcp://') || lower.startsWith('udp://')) return 'STUN 请直接填 host、host:port 或 txt:域名，不要带协议前缀';
  String hostPart = s;
  if (s.startsWith('[')) {
    final close = s.indexOf(']');
    if (close < 0) return 'IPv6 地址缺少 ]';
    hostPart = s.substring(0, close + 1);
    if (s.length > close + 1) {
      if (s[close + 1] != ':') return '端口前需使用冒号';
      final port = int.tryParse(s.substring(close + 2));
      if (port == null || port <= 0 || port > 65535) return '端口范围应为 1~65535';
    }
    return null;
  }
  final colonCount = ':'.allMatches(s).length;
  if (colonCount > 1) {
    // 裸 IPv6
    return null;
  }
  if (colonCount == 1) {
    hostPart = s.split(':').first;
    final port = int.tryParse(s.split(':').last);
    if (port == null || port <= 0 || port > 65535) return '端口范围应为 1~65535';
  }
  if (hostPart.isEmpty) return '主机名不能为空';
  return null;
}

/// DERP / URI 主机端口预检。
String? endpointHostPortError(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '地址不能为空';
  if (s.startsWith('derp://')) {
    final rest = s.substring(7);
    if (rest.contains('/')) return 'derp 地址不支持路径，只填 host:port';
    if (!RegExp(r'^.+(:\d{1,5})?$').hasMatch(rest)) return 'derp 地址格式应为 host:port';
    return null;
  }
  return null;
}

String prettyJson(Object? value) => const JsonEncoder.withIndent('  ').convert(value);

Set<String> kernelPreviewHostsForProfile(Map<String, dynamic> profile) {
  final out = <String>{};
  for (final u in kernelUrlPreviewHostsForTest(profile)) {
    final h = Uri.tryParse(u)?.host;
    if (h != null && h.isNotEmpty) out.add(h);
  }
  return out;
}

List<String> kernelUrlPreviewHostsForTest(Map<String, dynamic> profile) {
  return kernelUrlPreviewHosts('https://github.com/LianXia233/TierPulse/releases/latest/download/kernel-manifest.json', 'direct');
}
