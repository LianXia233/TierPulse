import 'package:flutter/material.dart';

import '../core/ffi_core.dart';
import '../core/labels.dart';
import '../core/profile_utils.dart';
import '../core/store.dart';
import '../form_kit.dart';
import '../gen_kit.dart';
import '../page_kit.dart';
import '../theme.dart';
import '../widgets.dart';

String _s(Map<String, dynamic> p, String k, [String d = '']) => p[k]?.toString() ?? d;
bool _b(Map<String, dynamic> p, String k, [bool d = false]) => p[k] is bool ? p[k] as bool : d;
int _i(Map<String, dynamic> p, String k, [int d = 0]) => (p[k] as num?)?.toInt() ?? d;
List<String> _l(Map<String, dynamic> p, String k) => readStringList(p, k);

Future<void> _addProxyNetwork(BuildContext context, TpStore store) async {
  final cidr = await showTpInputDialog(
    context: context,
    title: '添加子网代理',
    message: '填写本机可访问的局域网段，例如 192.168.1.0/24 或 fd00:1::/64。其他节点将通过本机访问该网段。',
    hint: '192.168.1.0/24',
    confirmLabel: '下一步',
    validate: (v) {
      if (v.isEmpty) return '请输入 CIDR';
      if (v.contains(' ') || !v.contains('/')) return 'CIDR 需要包含 / 前缀，例如 192.168.1.0/24';
      return null;
    },
  );
  if (cidr == null || !context.mounted) return;
  final mapped = await showTpInputDialog(
    context: context,
    title: '映射网段（可选）',
    message: '当本机网段与其他节点冲突时，可以把 $cidr 映射为另一个虚拟网段。留空表示保持原样。',
    hint: '留空不映射',
    confirmLabel: '添加',
  );
  if (!context.mounted) return;
  store.updateActiveProfile((x) {
    ensureMapList(x, 'proxyNetworks').add({'cidr': cidr, 'mappedCidr': (mapped ?? '').trim(), 'allow': <String>[]});
  });
  pmToast(context, '已添加子网代理 $cidr');
}

/// 路由、子网代理与动态外部网络。
class RoutingSection extends StatelessWidget {
  const RoutingSection({super.key, required this.store, required this.p});
  final TpStore store;
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final proxies = ensureMapList(p, 'proxyNetworks');
    final enableManual = _b(p, 'enableManualRoutes');
    final foreign = (store.telemetry['foreignNetworks'] as List?) ?? const [];
    final advertised = (store.telemetry['advertisedRoutes'] as List?) ?? const [];
    return TpExpandableCard(
      title: '路由与子网代理',
      subtitle: '共享局域网段、手动路由与动态学习路由',
      icon: Icons.call_split_rounded,
      color: const Color(0xFF00A6A6),
      children: [
        const TpSubhead('子网代理', subtitle: '让其他节点可以访问本机所在的局域网设备（如 NAS、打印机、摄像头）', icon: Icons.settings_ethernet_rounded),
        if (proxies.isEmpty) const TpEmptyBox('尚未配置子网代理。若只需访问已安装 EasyTier 的设备，可跳过此项。'),
        for (var i = 0; i < proxies.length; i++) _ProxyNetworkEditor(store: store, p: p, index: i),
        TpAddButton(label: '添加子网代理', icon: Icons.add_circle_outline_rounded, onTap: () => _addProxyNetwork(context, store)),
        const SizedBox(height: 4),
        const TpSubhead('手动路由', icon: Icons.alt_route_rounded),
        TpSwitchTile(
          title: '启用手动路由',
          subtitle: '手动指定目标网段经哪个节点转发（对应 manual_routes）',
          value: enableManual,
          onChanged: (v) => store.updateActiveProfile((x) => x['enableManualRoutes'] = v),
        ),
        if (enableManual)
          TpStringListEditor(
            label: '路由条目',
            subtitle: '格式：目标 CIDR 或 “目标 CIDR via 下一跳虚拟 IP”',
            icon: Icons.route_rounded,
            values: _l(p, 'manualRoutes'),
            suggestions: const ['192.168.1.0/24', '10.20.0.0/16', '192.168.1.0/24 via 10.126.126.2'],
            hint: '192.168.1.0/24 或 192.168.1.0/24 via 10.126.126.2',
            emptyLabel: '暂无手动路由',
            onChanged: (v) => store.updateActiveProfile((x) => writeStringList(x, 'manualRoutes', v)),
          ),
        if (foreign.isNotEmpty)
          TpItemBox(
            tint: const Color(0xFF00A6A6),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const TpSubhead('内核动态学习到的外部网络'),
                for (final e in foreign.take(8)) TpInfoRow(label: '外部网络', value: e is Map ? '${e['networkName'] ?? ''} · ${e['peerId'] ?? ''}'.trim() : e.toString()),
              ],
            ),
          ),
        if (advertised.isNotEmpty)
          TpItemBox(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const TpSubhead('本机正在广播的路由'),
                for (final r in advertised.take(12)) TpInfoRow(label: '广播', value: r.toString()),
              ],
            ),
          ),
      ],
    );
  }
}

class _ProxyNetworkEditor extends StatelessWidget {
  const _ProxyNetworkEditor({required this.store, required this.p, required this.index});
  final TpStore store;
  final Map<String, dynamic> p;
  final int index;

  @override
  Widget build(BuildContext context) {
    final list = ensureMapList(p, 'proxyNetworks');
    if (index >= list.length) return const SizedBox.shrink();
    final item = list[index];
    final cidr = _s(item, 'cidr');
    return TpItemBox(
      tint: const Color(0xFF00A6A6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TpItemHeader(
            title: '子网 ${index + 1}',
            subtitle: cidr.isEmpty ? '未填写网段' : cidr,
            leading: PmIconBadge(Icons.lan_rounded, color: const Color(0xFF00A6A6), size: 28, radius: 9),
            onDelete: () => store.updateActiveProfile((x) {
              final l = ensureRawList(x, 'proxyNetworks');
              if (index < l.length) l.removeAt(index);
            }),
          ),
          TpTextField(
            label: '本机子网 CIDR',
            hint: '192.168.1.0/24',
            value: cidr,
            monospace: true,
            onChanged: (v) => store.updateActiveProfile((x) {
              final l = ensureMapList(x, 'proxyNetworks');
              if (index < l.length) l[index]['cidr'] = v.trim();
            }),
          ),
          TpTextField(
            label: '映射后的虚拟网段（可选）',
            subtitle: '解决两端网段冲突，例如映射为 10.126.126.0/24',
            hint: '留空保持原网段',
            value: _s(item, 'mappedCidr'),
            monospace: true,
            onChanged: (v) => store.updateActiveProfile((x) {
              final l = ensureMapList(x, 'proxyNetworks');
              if (index < l.length) l[index]['mappedCidr'] = v.trim();
            }),
          ),
          TpCsvField(
            label: '允许访问该子网的节点',
            subtitle: '填写节点 Peer ID；留空表示所有节点均可访问',
            values: _l(item, 'allow'),
            hint: '留空 = 不限制',
            onChanged: (v) => store.updateActiveProfile((x) {
              final l = ensureMapList(x, 'proxyNetworks');
              if (index < l.length) l[index]['allow'] = v;
            }),
          ),
        ],
      ),
    );
  }
}

/// SOCKS5、端口转发与 VPN Portal。
class ProxyForwardSection extends StatelessWidget {
  const ProxyForwardSection({super.key, required this.store, required this.p});
  final TpStore store;
  final Map<String, dynamic> p;

  Future<void> _addPortForward(BuildContext context) async {
    final bind = await showTpInputDialog(
      context: context,
      title: '添加端口转发 · 本机监听',
      message: '填写本机/虚拟网卡上的监听地址，例如 0.0.0.0:8080。',
      hint: '0.0.0.0:8080',
      confirmLabel: '下一步',
      validate: (v) {
        if (!RegExp(r'^.+:\d{1,5}$').hasMatch(v) || v.contains(' ')) return '格式应为 host:port，例如 0.0.0.0:8080';
        return null;
      },
    );
    if (bind == null || !context.mounted) return;
    final dst = await showTpInputDialog(
      context: context,
      title: '添加端口转发 · 目标地址',
      message: '填写实际提供服务的地址（虚拟 IP 或子网 IP），例如 10.126.126.2:80。',
      hint: '10.126.126.2:80',
      confirmLabel: '添加',
      validate: (v) {
        if (!RegExp(r'^.+:\d{1,5}$').hasMatch(v) || v.contains(' ')) return '格式应为 host:port，例如 10.126.126.2:80';
        return null;
      },
    );
    if (dst == null || !context.mounted) return;
    store.updateActiveProfile((x) {
      ensureMapList(x, 'portForwards').add({'bindAddr': bind, 'dstAddr': dst, 'proto': 'tcp', 'comment': ''});
    });
    pmToast(context, '已添加端口转发 $bind → $dst');
  }

  Future<void> _addPortalClient(BuildContext context) async {
    final name = await showTpInputDialog(
      context: context,
      title: '添加 VPN Portal 客户端',
      message: '为 WireGuard 客户端设置一个易识别的名称，例如 laptop 或 phone。',
      hint: 'laptop',
      confirmLabel: '下一步',
      validate: (v) => v.isEmpty ? '请输入名称' : null,
    );
    if (name == null || !context.mounted) return;
    final ip = await showTpInputDialog(
      context: context,
      title: '客户端虚拟 IP',
      message: '填写分配给该客户端的虚拟 IPv4 地址（需在组网网段内且未被占用）。',
      hint: '10.126.126.100',
      confirmLabel: '添加',
      validate: (v) {
        if (!RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(v)) return '请输入合法的 IPv4 地址';
        return null;
      },
    );
    if (ip == null || !context.mounted) return;
    store.updateActiveProfile((x) {
      ensureMapList(x, 'vpnPortalClients').add({'name': name, 'virtualIp': ip, 'groups': <String>[]});
    });
    pmToast(context, '已添加客户端 $name（$ip）');
  }

  @override
  Widget build(BuildContext context) {
    final socksEnabled = _b(p, 'socks5Enabled');
    final socksPort = _i(p, 'socks5Port', 1080).toString();
    final socksPortOptions = [...kSocksPorts];
    if (!socksPortOptions.any((o) => o.value == socksPort)) {
      socksPortOptions.add(TpOption(socksPort, socksPort, '当前值'));
    }
    final forwards = ensureMapList(p, 'portForwards');
    final portalEnabled = _b(p, 'vpnPortalEnabled');
    final listen = _s(p, 'vpnPortalListen', '0.0.0.0:51820');
    final listenPort = listen.contains(':') ? listen.split(':').last : '51820';
    final clients = ensureMapList(p, 'vpnPortalClients');
    final portalPortOptions = [...kPortalPorts];
    if (!portalPortOptions.any((o) => o.value == listenPort)) {
      portalPortOptions.add(TpOption(listenPort, listenPort, '当前值'));
    }

    return TpExpandableCard(
      title: '代理、端口转发与 VPN Portal',
      subtitle: 'SOCKS5 入口、TCP/UDP 端口映射、WireGuard 客户端接入',
      icon: Icons.settings_input_component_rounded,
      color: const Color(0xFF5856D6),
      children: [
        const TpSubhead('SOCKS5 代理', subtitle: '在本机监听 SOCKS5，把代理流量送入虚拟网络', icon: Icons.lan_rounded),
        TpSwitchTile(
          title: '启用 SOCKS5 代理',
          subtitle: '对应 socks5_proxy；开启后其他应用可配置 SOCKS5 访问组网内设备',
          value: socksEnabled,
          onChanged: (v) => store.updateActiveProfile((x) => x['socks5Enabled'] = v),
        ),
        if (socksEnabled) ...[
          TpSelectField<String>(
            label: 'SOCKS5 监听端口',
            title: '选择监听端口',
            options: socksPortOptions,
            value: socksPort,
            subtitle: '监听地址固定为 127.0.0.1，仅本机可用',
            onChanged: (v) => store.updateActiveProfile((x) => x['socks5Port'] = int.tryParse(v) ?? 1080),
          ),
          TpNotice('本机 SOCKS5 地址：127.0.0.1:$socksPort（无认证）。请勿在公共网络暴露该端口。'),
        ],
        const SizedBox(height: 4),
        const TpSubhead('端口转发', subtitle: '把本机端口映射到组网内其他设备的服务端口', icon: Icons.alt_route_rounded),
        if (forwards.isEmpty) const TpEmptyBox('尚未配置端口转发。'),
        for (var i = 0; i < forwards.length; i++) _PortForwardEditor(store: store, p: p, index: i),
        TpAddButton(label: '添加端口转发', icon: Icons.add_circle_outline_rounded, onTap: () => _addPortForward(context)),
        const SizedBox(height: 4),
        const TpSubhead('VPN Portal', subtitle: '让未安装 EasyTier 的设备通过标准 WireGuard 客户端接入组网', icon: Icons.vpn_key_rounded),
        TpSwitchTile(
          title: '启用 VPN Portal',
          subtitle: '对应 vpn_portal_config：内置 WireGuard 服务端',
          value: portalEnabled,
          onChanged: (v) => store.updateActiveProfile((x) => x['vpnPortalEnabled'] = v),
        ),
        if (portalEnabled) ...[
          TpFieldBlock(
            label: 'WireGuard 监听端口',
            subtitle: 'UDP 端口；需要确保防火墙 / 端口映射已放行',
            child: TpChoiceChips<String>(
              options: portalPortOptions,
              value: listenPort,
              onChanged: (v) => store.updateActiveProfile((x) => x['vpnPortalListen'] = '0.0.0.0:$v'),
            ),
          ),
          TpTextField(
            label: 'WireGuard 私钥',
            subtitle: '服务端 X25519 私钥（Base64）；留空将由内核自动生成',
            hint: 'Base64 私钥',
            value: _s(p, 'vpnPortalPrivateKey'),
            obscure: true,
            monospace: true,
            suffixIcon: Icons.refresh_rounded,
            suffixTooltip: '重新生成密钥对',
            onSuffixTap: () async {
              await store.generatePortalKey();
              if (context.mounted) pmToast(context, '已生成新的 WireGuard 私钥');
            },
            onChanged: (v) => store.updateActiveProfile((x) => x['vpnPortalPrivateKey'] = v.trim()),
          ),
          const TpNotice('客户端配置：Endpoint 填本机可达地址 + 上方监听端口，AllowedIPs 填目标网段（如 10.126.126.0/24），并填写下方虚拟 IP 与公钥。'),
          if (clients.isEmpty) const TpEmptyBox('尚未添加 VPN Portal 客户端。'),
          for (var i = 0; i < clients.length; i++) _PortalClientEditor(store: store, p: p, index: i),
          TpAddButton(label: '添加 VPN Portal 客户端', icon: Icons.add_circle_outline_rounded, onTap: () => _addPortalClient(context)),
        ],
      ],
    );
  }
}

class _PortForwardEditor extends StatelessWidget {
  const _PortForwardEditor({required this.store, required this.p, required this.index});
  final TpStore store;
  final Map<String, dynamic> p;
  final int index;

  @override
  Widget build(BuildContext context) {
    final list = ensureMapList(p, 'portForwards');
    if (index >= list.length) return const SizedBox.shrink();
    final item = list[index];
    final proto = _s(item, 'proto', 'tcp').toLowerCase() == 'udp' ? 'udp' : 'tcp';
    void mutate(void Function(Map<String, dynamic> m) fn) => store.updateActiveProfile((x) {
          final l = ensureMapList(x, 'portForwards');
          if (index < l.length) fn(l[index]);
        });
    return TpItemBox(
      tint: const Color(0xFF5856D6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TpItemHeader(
            title: '转发 ${index + 1}',
            subtitle: '${_s(item, 'bindAddr')} → ${_s(item, 'dstAddr')}',
            leading: PmIconBadge(Icons.swap_horiz_rounded, color: const Color(0xFF5856D6), size: 28, radius: 9),
            onDelete: () => store.updateActiveProfile((x) {
              final l = ensureRawList(x, 'portForwards');
              if (index < l.length) l.removeAt(index);
            }),
          ),
          TpTextField(label: '本机监听地址', hint: '0.0.0.0:8080', value: _s(item, 'bindAddr'), monospace: true, onChanged: (v) => mutate((m) => m['bindAddr'] = v.trim())),
          TpTextField(label: '目标地址', hint: '10.126.126.2:80', value: _s(item, 'dstAddr'), monospace: true, onChanged: (v) => mutate((m) => m['dstAddr'] = v.trim())),
          TpFieldBlock(
            label: '协议',
            child: TpChoiceChips<String>(
              options: const [TpOption('tcp', 'TCP', '可靠传输，适合网页/SSH/文件共享'), TpOption('udp', 'UDP', '无连接传输，适合游戏/语音/DNS')],
              value: proto,
              onChanged: (v) => mutate((m) => m['proto'] = v),
            ),
          ),
          TpTextField(label: '备注（可选）', hint: '例如：访问 NAS 管理页', value: _s(item, 'comment'), onChanged: (v) => mutate((m) => m['comment'] = v)),
        ],
      ),
    );
  }
}

class _PortalClientEditor extends StatelessWidget {
  const _PortalClientEditor({required this.store, required this.p, required this.index});
  final TpStore store;
  final Map<String, dynamic> p;
  final int index;

  @override
  Widget build(BuildContext context) {
    final list = ensureMapList(p, 'vpnPortalClients');
    if (index >= list.length) return const SizedBox.shrink();
    final item = list[index];
    void mutate(void Function(Map<String, dynamic> m) fn) => store.updateActiveProfile((x) {
          final l = ensureMapList(x, 'vpnPortalClients');
          if (index < l.length) fn(l[index]);
        });
    return TpItemBox(
      tint: const Color(0xFF5856D6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TpItemHeader(
            title: _s(item, 'name').isEmpty ? '客户端 ${index + 1}' : _s(item, 'name'),
            subtitle: _s(item, 'virtualIp'),
            leading: PmIconBadge(Icons.devices_other_rounded, color: const Color(0xFF5856D6), size: 28, radius: 9),
            onDelete: () => store.updateActiveProfile((x) {
              final l = ensureRawList(x, 'vpnPortalClients');
              if (index < l.length) l.removeAt(index);
            }),
          ),
          TpTextField(label: '客户端名称', hint: 'laptop', value: _s(item, 'name'), onChanged: (v) => mutate((m) => m['name'] = v.trim())),
          TpTextField(label: '虚拟 IP', hint: '10.126.126.100', value: _s(item, 'virtualIp'), monospace: true, onChanged: (v) => mutate((m) => m['virtualIp'] = v.trim())),
          TpCsvField(label: '所属分组', subtitle: '对应 ACL 分组名称，多个用逗号分隔', values: _l(item, 'groups'), hint: 'admin, ops', onChanged: (v) => mutate((m) => m['groups'] = v)),
        ],
      ),
    );
  }
}

/// 安全模式、密钥、凭证与白名单。
class SecuritySection extends StatelessWidget {
  const SecuritySection({super.key, required this.store, required this.p});
  final TpStore store;
  final Map<String, dynamic> p;

  Future<void> _addCredential(BuildContext context) async {
    final defaultId = 'cred-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    final id = await showTpInputDialog(
      context: context,
      title: '创建托管凭证',
      message: '凭证 ID 用于标识该凭证，可自定义为易记的名称。创建后将自动生成高强度凭证密钥。',
      initial: defaultId,
      hint: 'cred-xxxx',
      confirmLabel: '生成凭证',
      validate: (v) {
        if (v.isEmpty) return '请输入凭证 ID';
        if (v.contains(' ')) return '凭证 ID 不能包含空格';
        return null;
      },
    );
    if (id == null || !context.mounted) return;
    var secret = '';
    try {
      final r = await FfiCore.call('config/random', {'kind': 'secret', 'length': 32});
      secret = r['value']?.toString() ?? '';
    } catch (_) {
      secret = '';
    }
    if (secret.isEmpty) secret = '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${DateTime.now().microsecond}';
    if (!context.mounted) return;
    store.updateActiveProfile((x) {
      x['authMode'] = 'credential';
      x['secureMode'] = true;
      final f = ensureMap(x, 'flags');
      f['enableEncryption'] = true;
      ensureMapList(x, 'managedCredentials').add({
        'credentialId': id,
        'credentialSecret': secret,
        'groups': <String>[],
        'allowRelay': true,
        'allowedProxyCidrs': <String>[],
        'expiryUnix': 0,
        'reusable': true,
      });
    });
    pmToast(context, '已创建凭证「$id」，请妥善保存凭证密钥');
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final secure = _b(p, 'secureMode');
    final authMode = _s(p, 'authMode', 'psk');
    final creds = ensureMapList(p, 'managedCredentials');
    return TpExpandableCard(
      title: '安全与凭证',
      subtitle: '安全模式密钥、凭证认证、TCP/UDP 白名单',
      icon: Icons.shield_outlined,
      color: pm.ok,
      children: [
        TpSwitchTile(
          title: '启用安全模式',
          subtitle: 'secure_mode：节点间使用 X25519 密钥协商并校验对端身份，凭证认证与 DERP 必需',
          icon: Icons.verified_user_rounded,
          value: secure,
          onChanged: (v) async {
            store.updateActiveProfile((x) => x['secureMode'] = v);
            if (v && _s(p, 'securePrivateKey').trim().isEmpty) {
              await store.rotateSecureKeys();
              if (context.mounted) pmToast(context, '已自动生成安全模式密钥对');
            }
          },
        ),
        if (secure) ...[
          TpTextField(
            label: '本节点私钥（local_private_key）',
            subtitle: '妥善保管，不要泄露给他人；更换私钥后需同步更新对端配置的公钥',
            hint: 'Base64 私钥',
            value: _s(p, 'securePrivateKey'),
            obscure: true,
            monospace: true,
            suffixIcon: Icons.refresh_rounded,
            suffixTooltip: '重新生成密钥对',
            onSuffixTap: () {
              confirmDialog(
                context,
                title: '重新生成密钥对',
                message: '将同时替换本机私钥与公钥。已固定本机公钥的对端需要更新配置，否则无法连接。确定继续吗？',
                confirmLabel: '重新生成',
                destructive: true,
                onConfirm: () async {
                  await store.rotateSecureKeys();
                  if (context.mounted) pmToast(context, '已重新生成安全模式密钥对');
                },
              );
            },
            onChanged: (v) => store.updateActiveProfile((x) => x['securePrivateKey'] = v.trim()),
          ),
          TpTextField(
            label: '本节点公钥（local_public_key）',
            subtitle: '可复制后填入其他节点对端配置的 peer_public_key',
            value: _s(p, 'securePublicKey'),
            monospace: true,
            readOnly: true,
            suffixIcon: Icons.copy_rounded,
            suffixTooltip: '复制公钥',
            onSuffixTap: () => tpCopy(context, _s(p, 'securePublicKey'), '已复制本机公钥'),
            onChanged: (_) {},
          ),
        ] else
          const TpNotice('安全模式未开启：隧道流量仍会按“内核与传输高级参数”中的加密算法加密，但不会校验对端身份，也无法使用凭证认证。'),
        const SizedBox(height: 4),
        const TpSubhead('凭证认证', subtitle: '仅当认证方式为“凭证认证”时生效；可精确控制每个凭证的分组权限、有效期与代理范围', icon: Icons.badge_rounded),
        if (authMode != 'credential') const TpNotice('当前认证方式为预共享密钥。在「基础身份 → 认证方式」中切换为凭证认证，或添加凭证时会自动切换。'),
        if (creds.isEmpty) const TpEmptyBox('尚未创建任何托管凭证。'),
        for (var i = 0; i < creds.length; i++) _CredentialEditor(store: store, p: p, index: i),
        TpAddButton(label: '创建托管凭证', icon: Icons.add_moderator_outlined, onTap: () => _addCredential(context)),
        const SizedBox(height: 4),
        const TpSubhead('访问白名单', subtitle: '限制哪些来源地址可以使用本机的 TCP / UDP 组网端口；留空表示不限制', icon: Icons.filter_alt_outlined),
        TpStringListEditor(
          label: 'TCP 白名单',
          icon: Icons.shield_outlined,
          values: _l(p, 'tcpWhitelist'),
          suggestions: const ['0.0.0.0/0', '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '::/0'],
          hint: 'CIDR 网段，例如 192.168.1.0/24',
          emptyLabel: '不限制来源地址',
          onChanged: (v) => store.updateActiveProfile((x) => writeStringList(x, 'tcpWhitelist', v)),
        ),
        TpStringListEditor(
          label: 'UDP 白名单',
          icon: Icons.shield_outlined,
          values: _l(p, 'udpWhitelist'),
          suggestions: const ['0.0.0.0/0', '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '::/0'],
          hint: 'CIDR 网段，例如 192.168.1.0/24',
          emptyLabel: '不限制来源地址',
          onChanged: (v) => store.updateActiveProfile((x) => writeStringList(x, 'udpWhitelist', v)),
        ),
      ],
    );
  }
}

class _CredentialEditor extends StatelessWidget {
  const _CredentialEditor({required this.store, required this.p, required this.index});
  final TpStore store;
  final Map<String, dynamic> p;
  final int index;

  String _expiryLabel(int expiry) {
    if (expiry <= 0) return '永不过期';
    final dt = DateTime.fromMillisecondsSinceEpoch(expiry * 1000);
    String two(int v) => v.toString().padLeft(2, '0');
    final past = dt.isBefore(DateTime.now());
    return '${past ? '已过期 · ' : ''}${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final list = ensureMapList(p, 'managedCredentials');
    if (index >= list.length) return const SizedBox.shrink();
    final item = list[index];
    final expiry = _i(item, 'expiryUnix');
    const expiryOptions = [
      TpOption('0', '永不过期', '不过期，适合长期设备'),
      TpOption('86400', '1 天', '临时访客或测试'),
      TpOption('604800', '7 天', '短期临时设备'),
      TpOption('2592000', '30 天', '一个月'),
      TpOption('7776000', '90 天', '三个月'),
    ];
    String current = '0';
    if (expiry > 0) {
      final remain = expiry - DateTime.now().millisecondsSinceEpoch ~/ 1000;
      TpOption<String>? match;
      for (final o in expiryOptions) {
        final sec = int.parse(o.value);
        if (sec > 0 && remain > sec * 0.72 && remain <= sec) match = o;
      }
      current = match?.value ?? '0';
      if (!expiryOptions.any((o) => o.value == current)) current = '0';
    }
    void mutate(void Function(Map<String, dynamic> m) fn) => store.updateActiveProfile((x) {
          final l = ensureMapList(x, 'managedCredentials');
          if (index < l.length) fn(l[index]);
        });
    return TpItemBox(
      tint: context.pm.ok,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TpItemHeader(
            title: _s(item, 'credentialId').isEmpty ? '凭证 ${index + 1}' : _s(item, 'credentialId'),
            subtitle: _expiryLabel(expiry),
            leading: PmIconBadge(Icons.vpn_key_rounded, color: context.pm.ok, size: 28, radius: 9),
            onDelete: () => store.updateActiveProfile((x) {
              final l = ensureRawList(x, 'managedCredentials');
              if (index < l.length) l.removeAt(index);
            }),
          ),
          TpTextField(label: '凭证 ID', hint: 'cred-xxxx', value: _s(item, 'credentialId'), monospace: true, onChanged: (v) => mutate((m) => m['credentialId'] = v.trim())),
          TpTextField(
            label: '凭证密钥',
            subtitle: '分发给对应设备用于认证；请通过安全渠道传递',
            hint: '凭证密钥',
            value: _s(item, 'credentialSecret'),
            obscure: true,
            monospace: true,
            suffixIcon: Icons.copy_rounded,
            suffixTooltip: '复制凭证密钥',
            onSuffixTap: () => tpCopy(context, _s(item, 'credentialSecret'), '已复制凭证密钥'),
            onChanged: (v) => mutate((m) => m['credentialSecret'] = v.trim()),
          ),
          TpCsvField(label: '所属分组', subtitle: '可访问 ACL 中对应分组允许的资源；多个用逗号分隔', values: _l(item, 'groups'), hint: 'admin, ops', onChanged: (v) => mutate((m) => m['groups'] = v)),
          TpSwitchTile(title: '允许中继转发', subtitle: '允许该凭证对应的设备经本机中继流量', value: _b(item, 'allowRelay', true), onChanged: (v) => mutate((m) => m['allowRelay'] = v)),
          TpCsvField(label: '允许代理的网段', subtitle: '限制该凭证可访问的子网代理 CIDR；留空表示允许全部分组授权范围', values: _l(item, 'allowedProxyCidrs'), hint: '10.0.0.0/8, 192.168.1.0/24', onChanged: (v) => mutate((m) => m['allowedProxyCidrs'] = v)),
          TpSelectField<String>(
            label: '有效期',
            title: '选择凭证有效期',
            options: expiryOptions,
            value: current,
            displayBuilder: (v) => v == '0' ? '永不过期' : '${expiryOptions.firstWhere((o) => o.value == v).label}（${_expiryLabel(expiry)}）',
            subtitle: _expiryLabel(expiry),
            onChanged: (v) {
              final sec = int.tryParse(v) ?? 0;
              mutate((m) => m['expiryUnix'] = sec == 0 ? 0 : DateTime.now().millisecondsSinceEpoch ~/ 1000 + sec);
            },
          ),
          TpSwitchTile(title: '可重复使用', subtitle: '允许多台设备使用同一凭证；关闭后仅限单次认证', value: _b(item, 'reusable', true), onChanged: (v) => mutate((m) => m['reusable'] = v)),
        ],
      ),
    );
  }
}

/// Magic DNS。
class DnsSection extends StatelessWidget {
  const DnsSection({super.key, required this.store, required this.p});
  final TpStore store;
  final Map<String, dynamic> p;

  Future<void> _addZone(BuildContext context) async {
    final origin = await showTpInputDialog(
      context: context,
      title: '添加 DNS 区域',
      message: '填写区域根域名，例如 lab.internal。区域内节点可用“主机名.区域名”访问。',
      hint: 'lab.internal',
      confirmLabel: '添加',
      validate: (v) {
        if (v.isEmpty) return '请输入区域域名';
        if (v.contains(' ')) return '域名不能包含空格';
        return null;
      },
    );
    if (origin == null || !context.mounted) return;
    store.updateActiveProfile((x) {
      ensureMapList(x, 'dnsZones').add({'origin': origin.trim(), 'ttl': 0, 'records': <dynamic>[]});
    });
    pmToast(context, '已添加 DNS 区域 $origin');
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _b(p, 'enableMagicDns');
    final zones = ensureMapList(p, 'dnsZones');
    const ttlOptions = [
      TpOption('0', '默认', '跟随内核默认 TTL'),
      TpOption('60', '60 秒', '变更频繁的记录'),
      TpOption('300', '5 分钟', '推荐'),
      TpOption('900', '15 分钟'),
      TpOption('3600', '1 小时', '稳定记录'),
      TpOption('86400', '1 天', '静态记录'),
    ];
    return TpExpandableCard(
      title: 'Magic DNS',
      subtitle: '让组网内的设备可通过域名互相访问，并支持自定义区域记录',
      icon: Icons.dns_outlined,
      color: const Color(0xFF007AFF),
      children: [
        TpSwitchTile(
          title: '启用 Magic DNS',
          subtitle: '开启后内核接管 DNS（100.100.100.101），节点主机名可直接解析',
          icon: Icons.auto_awesome_rounded,
          value: enabled,
          onChanged: (v) => store.updateActiveProfile((x) {
            x['enableMagicDns'] = v;
            ensureMap(x, 'flags')['acceptDns'] = v;
          }),
        ),
        if (!enabled)
          const TpNotice('Magic DNS 未启用：主机名无法直接解析，但组网和按虚拟 IP 访问不受影响。')
        else ...[
          TpTextField(
            label: '默认域名（可选）',
            subtitle: '例如 tierpulse.internal；节点可使用“主机名.默认域名”访问。留空则仅使用区域记录',
            hint: '例如 tierpulse.internal',
            value: _s(p, 'dnsDomain'),
            monospace: true,
            onChanged: (v) => store.updateActiveProfile((x) => x['dnsDomain'] = v.trim()),
          ),
          const TpNotice('连接成功后，系统 DNS 会指向 100.100.100.101，仅对组网域名和自定义记录生效，其余查询仍走系统原有 DNS。'),
          const SizedBox(height: 4),
          const TpSubhead('自定义区域与记录', subtitle: '把域名映射到虚拟 IP、子网设备或别名', icon: Icons.public_rounded),
          if (zones.isEmpty) const TpEmptyBox('尚未添加自定义区域。也可以先只使用上面的默认域名。'),
          for (var i = 0; i < zones.length; i++) _DnsZoneEditor(store: store, p: p, index: i, ttlOptions: ttlOptions),
          TpAddButton(label: '添加 DNS 区域', icon: Icons.add_circle_outline_rounded, onTap: () => _addZone(context)),
        ],
      ],
    );
  }
}

class _DnsZoneEditor extends StatelessWidget {
  const _DnsZoneEditor({required this.store, required this.p, required this.index, required this.ttlOptions});
  final TpStore store;
  final Map<String, dynamic> p;
  final int index;
  final List<TpOption<String>> ttlOptions;

  String _ttlDisplay(String v) {
    final i = int.tryParse(v) ?? 0;
    for (final o in ttlOptions) {
      if (o.value == v) return o.label;
    }
    return i > 0 ? '$i 秒' : '默认';
  }

  @override
  Widget build(BuildContext context) {
    final zones = ensureMapList(p, 'dnsZones');
    if (index >= zones.length) return const SizedBox.shrink();
    final zone = zones[index];
    final ttl = _i(zone, 'ttl');
    final ttlStr = ttlOptions.any((o) => o.value == '$ttl') ? '$ttl' : '0';
    final records = ensureMapList(zone, 'records');
    void mutateZone(void Function(Map<String, dynamic> z) fn) => store.updateActiveProfile((x) {
          final l = ensureMapList(x, 'dnsZones');
          if (index < l.length) fn(l[index]);
        });
    return TpItemBox(
      tint: const Color(0xFF007AFF),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TpItemHeader(
            title: '区域 ${index + 1}',
            subtitle: _s(zone, 'origin').isEmpty ? '未填写根域名' : _s(zone, 'origin'),
            leading: PmIconBadge(Icons.public_rounded, color: const Color(0xFF007AFF), size: 28, radius: 9),
            onDelete: () => store.updateActiveProfile((x) {
              final l = ensureRawList(x, 'dnsZones');
              if (index < l.length) l.removeAt(index);
            }),
          ),
          TpTextField(label: '区域根域名', hint: 'lab.internal', value: _s(zone, 'origin'), monospace: true, onChanged: (v) => mutateZone((z) => z['origin'] = v.trim())),
          TpSelectField<String>(
            label: '区域默认 TTL',
            title: '选择 TTL',
            options: ttlOptions,
            value: ttlStr,
            displayBuilder: _ttlDisplay,
            onChanged: (v) => mutateZone((z) => z['ttl'] = int.tryParse(v) ?? 0),
          ),
          if (records.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('该区域暂无记录。', style: context.text.bodySmall?.copyWith(fontSize: 12, color: context.pm.muted)),
            ),
          for (var j = 0; j < records.length; j++) _DnsRecordEditor(store: store, p: p, zoneIndex: index, recordIndex: j),
          TpAddButton(
            label: '添加解析记录',
            icon: Icons.add_rounded,
            onTap: () => mutateZone((z) {
              final raw = ensureRawList(z, 'records');
              raw.add({'name': raw.isEmpty ? '@' : '', 'type': 'A', 'value': '', 'ttl': 0});
            }),
          ),
        ],
      ),
    );
  }
}

class _DnsRecordEditor extends StatelessWidget {
  const _DnsRecordEditor({required this.store, required this.p, required this.zoneIndex, required this.recordIndex});
  final TpStore store;
  final Map<String, dynamic> p;
  final int zoneIndex;
  final int recordIndex;

  @override
  Widget build(BuildContext context) {
    final zones = ensureMapList(p, 'dnsZones');
    if (zoneIndex >= zones.length) return const SizedBox.shrink();
    final records = ensureMapList(zones[zoneIndex], 'records');
    if (recordIndex >= records.length) return const SizedBox.shrink();
    final r = records[recordIndex];
    final type = _s(r, 'type', 'A').toUpperCase();
    final typeOptions = [...kDnsRecordTypes];
    if (!typeOptions.any((o) => o.value == type)) typeOptions.add(TpOption(type, type, '当前值'));
    void mutate(void Function(Map<String, dynamic> m) fn) => store.updateActiveProfile((x) {
          final zs = ensureMapList(x, 'dnsZones');
          if (zoneIndex >= zs.length) return;
          final rs = ensureMapList(zs[zoneIndex], 'records');
          if (recordIndex < rs.length) fn(rs[recordIndex]);
        });
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(11, 8, 8, 2),
      decoration: ShapeDecoration(
        color: context.pm.card.withValues(alpha: context.isDark ? 0.5 : 0.7),
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: context.pm.inset)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TpItemHeader(
            title: '记录 ${recordIndex + 1}',
            subtitle: '${_s(r, 'name').isEmpty ? '@' : _s(r, 'name')}  $type  ${_s(r, 'value')}',
            onDelete: () => store.updateActiveProfile((x) {
              final zs = ensureMapList(x, 'dnsZones');
              if (zoneIndex >= zs.length) return;
              final rs = ensureRawList(zs[zoneIndex], 'records');
              if (recordIndex < rs.length) rs.removeAt(recordIndex);
            }),
          ),
          TpTextField(label: '记录名', subtitle: '@ 表示根域名本身；* 表示泛解析', hint: '@ 或 host', value: _s(r, 'name'), monospace: true, onChanged: (v) => mutate((m) => m['name'] = v.trim())),
          TpSelectField<String>(label: '记录类型', title: '选择记录类型', options: typeOptions, value: type, onChanged: (v) => mutate((m) => m['type'] = v)),
          TpTextField(
            label: '记录值',
            subtitle: type == 'A' ? 'IPv4 地址，例如 10.126.126.2' : (type == 'AAAA' ? 'IPv6 地址' : (type == 'CNAME' ? '目标域名' : '按记录类型填写对应内容')),
            hint: type == 'A' ? '10.126.126.2' : (type == 'AAAA' ? 'fd00::2' : '记录值'),
            value: _s(r, 'value'),
            monospace: true,
            onChanged: (v) => mutate((m) => m['value'] = v.trim()),
          ),
          TpTextField(label: '记录 TTL（可选）', subtitle: '0 表示跟随区域默认 TTL', hint: '0', value: _i(r, 'ttl').toString(), keyboardType: TextInputType.number, onChanged: (v) => mutate((m) => m['ttl'] = int.tryParse(v.trim()) ?? 0)),
        ],
      ),
    );
  }
}

/// ACL 访问控制。
class AclSection extends StatelessWidget {
  const AclSection({super.key, required this.store, required this.p});
  final TpStore store;
  final Map<String, dynamic> p;

  Future<void> _addGroupDeclare(BuildContext context) async {
    final name = await showTpInputDialog(
      context: context,
      title: '声明 ACL 分组',
      message: '填写分组名称，例如 admin、guest、ops。分组密钥由你自行设定并分发给组内设备。',
      hint: 'admin',
      confirmLabel: '下一步',
      validate: (v) => v.isEmpty ? '请输入分组名称' : (v.contains(' ') ? '分组名称不能包含空格' : null),
    );
    if (name == null || !context.mounted) return;
    final secret = await showTpInputDialog(
      context: context,
      title: '设置分组密钥',
      message: '分组 $name 的共享密钥，用于向其他节点证明自己属于该分组。',
      hint: '分组密钥',
      confirmLabel: '添加',
      validate: (v) => v.isEmpty ? '请输入分组密钥' : null,
    );
    if (secret == null || !context.mounted) return;
    store.updateActiveProfile((x) {
      ensureMapList(x, 'aclGroupDeclares').add({'groupName': name, 'groupSecret': secret});
    });
    pmToast(context, '已声明分组 $name');
  }

  Future<void> _addChain(BuildContext context) async {
    final name = await showTpInputDialog(
      context: context,
      title: '新建 ACL 规则链',
      message: '填写链名称，例如 “入站保护” 或 “访客限制”。',
      initial: '链 ${ensureRawList(p, 'aclChains').length + 1}',
      hint: '链名称',
      confirmLabel: '创建',
      validate: (v) => v.isEmpty ? '请输入链名称' : null,
    );
    if (name == null || !context.mounted) return;
    store.updateActiveProfile((x) {
      ensureMapList(x, 'aclChains').add({'name': name, 'chainType': 1, 'description': '', 'enabled': true, 'defaultAction': 1, 'rules': <dynamic>[]});
    });
    pmToast(context, '已创建规则链「$name」');
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _b(p, 'aclEnabled');
    final declares = ensureMapList(p, 'aclGroupDeclares');
    final chains = ensureMapList(p, 'aclChains');
    final peerIds = <String>[];
    for (final e in ((store.telemetry['peers'] as List?) ?? const [])) {
      if (e is Map) {
        final id = e['peerId']?.toString() ?? '';
        if (id.isNotEmpty && !peerIds.contains(id)) peerIds.add(id);
      }
    }
    return TpExpandableCard(
      title: 'ACL 访问控制',
      subtitle: '基于分组与规则的入站 / 出站 / 转发流量过滤',
      icon: Icons.security_rounded,
      color: const Color(0xFFFF8D28),
      badge: enabled ? '已启用 · ${chains.length} 链' : null,
      children: [
        TpSwitchTile(
          title: '启用 ACL',
          subtitle: 'acl_enabled：按下方分组与规则链过滤组网流量；未命中任何规则时执行链的默认动作',
          icon: Icons.security_rounded,
          value: enabled,
          onChanged: (v) => store.updateActiveProfile((x) => x['aclEnabled'] = v),
        ),
        if (!enabled)
          const TpNotice('ACL 未启用：所有组网流量默认放行。开启后可先添加分组和规则链，再逐条添加规则。')
        else ...[
          const SizedBox(height: 4),
          const TpSubhead('ACL 分组', subtitle: '分组由“组名 + 密钥”声明；节点通过匹配密钥自动获得组身份', icon: Icons.group_outlined),
          if (declares.isEmpty) const TpEmptyBox('尚未声明任何分组。规则可以按源/目的分组匹配。'),
          for (var i = 0; i < declares.length; i++) _GroupDeclareEditor(store: store, p: p, index: i),
          TpAddButton(label: '声明分组', icon: Icons.group_add_outlined, onTap: () => _addGroupDeclare(context)),
          TpStringListEditor(
            label: '本机所属分组（members）',
            subtitle: '填写本机要加入的组名（可多个）。通常由内核按上面的分组密钥自动匹配，一般无需手动填写',
            icon: Icons.badge_outlined,
            values: _l(p, 'aclGroupMembers'),
            suggestions: declares.map((d) => _s(d, 'groupName')).where((e) => e.isNotEmpty).toList(),
            hint: '分组名称',
            emptyLabel: '未手动指定（由内核按密钥自动匹配）',
            onChanged: (v) => store.updateActiveProfile((x) => writeStringList(x, 'aclGroupMembers', v)),
          ),
          const SizedBox(height: 4),
          const TpSubhead('规则链', subtitle: '入站：进入本机；出站：本机发出；转发：经本机中转。规则按优先级从小到大匹配', icon: Icons.account_tree_outlined),
          if (chains.isEmpty) const TpEmptyBox('尚未创建规则链。没有规则链时 ACL 不会过滤任何流量。'),
          for (var i = 0; i < chains.length; i++) _AclChainEditor(store: store, p: p, index: i, peerIds: peerIds),
          TpAddButton(label: '新建规则链', icon: Icons.add_circle_outline_rounded, onTap: () => _addChain(context)),
        ],
      ],
    );
  }
}

class _GroupDeclareEditor extends StatelessWidget {
  const _GroupDeclareEditor({required this.store, required this.p, required this.index});
  final TpStore store;
  final Map<String, dynamic> p;
  final int index;

  @override
  Widget build(BuildContext context) {
    final list = ensureMapList(p, 'aclGroupDeclares');
    if (index >= list.length) return const SizedBox.shrink();
    final item = list[index];
    void mutate(void Function(Map<String, dynamic> m) fn) => store.updateActiveProfile((x) {
          final l = ensureMapList(x, 'aclGroupDeclares');
          if (index < l.length) fn(l[index]);
        });
    return TpItemBox(
      tint: const Color(0xFFFF8D28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TpItemHeader(
            title: _s(item, 'groupName').isEmpty ? '分组 ${index + 1}' : _s(item, 'groupName'),
            leading: PmIconBadge(Icons.group_rounded, color: const Color(0xFFFF8D28), size: 28, radius: 9),
            onDelete: () => store.updateActiveProfile((x) {
              final l = ensureRawList(x, 'aclGroupDeclares');
              if (index < l.length) l.removeAt(index);
            }),
          ),
          TpTextField(label: '分组名称', hint: 'admin', value: _s(item, 'groupName'), onChanged: (v) => mutate((m) => m['groupName'] = v.trim())),
          TpTextField(label: '分组密钥', hint: '分组密钥', value: _s(item, 'groupSecret'), obscure: true, monospace: true, onChanged: (v) => mutate((m) => m['groupSecret'] = v.trim())),
        ],
      ),
    );
  }
}

class _AclChainEditor extends StatelessWidget {
  const _AclChainEditor({required this.store, required this.p, required this.index, required this.peerIds});
  final TpStore store;
  final Map<String, dynamic> p;
  final int index;
  final List<String> peerIds;

  @override
  Widget build(BuildContext context) {
    final list = ensureMapList(p, 'aclChains');
    if (index >= list.length) return const SizedBox.shrink();
    final chain = list[index];
    final rules = ensureMapList(chain, 'rules');
    final chainType = _i(chain, 'chainType', 1).toString();
    final defaultAction = _i(chain, 'defaultAction', 1).toString();
    final typeOptions = [...kChainTypes];
    if (!typeOptions.any((o) => o.value == chainType)) typeOptions.add(TpOption(chainType, chainType, '当前值'));
    final actionOptions = [...kAclActions];
    if (!actionOptions.any((o) => o.value == defaultAction)) actionOptions.add(TpOption(defaultAction, defaultAction, '当前值'));
    void mutate(void Function(Map<String, dynamic> c) fn) => store.updateActiveProfile((x) {
          final l = ensureMapList(x, 'aclChains');
          if (index < l.length) fn(l[index]);
        });
    return TpItemBox(
      tint: const Color(0xFFFF8D28),
      padding: const EdgeInsets.fromLTRB(11, 10, 9, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TpItemHeader(
            title: _s(chain, 'name').isEmpty ? '规则链 ${index + 1}' : _s(chain, 'name'),
            subtitle: '${kChainTypes.firstWhere((o) => o.value == chainType, orElse: () => TpOption(chainType, '类型 $chainType', null)).label} · ${rules.length} 条规则',
            leading: PmIconBadge(Icons.account_tree_rounded, color: const Color(0xFFFF8D28), size: 28, radius: 9),
            onDelete: () => confirmDialog(
              context,
              title: '删除规则链',
              message: '将同时删除链内的 ${rules.length} 条规则，确定吗？',
              confirmLabel: '删除',
              destructive: true,
              onConfirm: () => store.updateActiveProfile((x) {
                final l = ensureRawList(x, 'aclChains');
                if (index < l.length) l.removeAt(index);
              }),
            ),
          ),
          TpTextField(label: '链名称', value: _s(chain, 'name'), onChanged: (v) => mutate((c) => c['name'] = v.trim())),
          TpTextField(label: '说明（可选）', value: _s(chain, 'description'), onChanged: (v) => mutate((c) => c['description'] = v.trim())),
          TpSelectField<String>(label: '流量方向', title: '选择链类型', options: typeOptions, value: chainType, onChanged: (v) => mutate((c) => c['chainType'] = int.tryParse(v) ?? 1)),
          TpSelectField<String>(label: '默认动作', title: '未命中规则时执行', options: actionOptions, value: defaultAction, onChanged: (v) => mutate((c) => c['defaultAction'] = int.tryParse(v) ?? 1)),
          TpSwitchTile(title: '启用该链', value: _b(chain, 'enabled', true), onChanged: (v) => mutate((c) => c['enabled'] = v)),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 2),
            child: Text('链内规则（${rules.length}）', style: context.text.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700, color: context.pm.muted)),
          ),
          if (rules.isEmpty) const TpEmptyBox('该链还没有规则，所有流量按默认动作处理。'),
          for (var j = 0; j < rules.length; j++) _AclRuleEditor(store: store, p: p, chainIndex: index, ruleIndex: j, peerIds: peerIds),
          TpAddButton(
            label: '添加规则',
            icon: Icons.add_rounded,
            onTap: () => mutate((c) {
              final rs = ensureRawList(c, 'rules');
              rs.add({
                'name': '规则 ${rs.length + 1}',
                'description': '',
                'priority': 1000,
                'enabled': true,
                'protocol': 5,
                'ports': <String>[],
                'sourceIps': <String>[],
                'destinationIps': <String>[],
                'sourcePorts': <String>[],
                'action': 1,
                'rateLimit': 0,
                'burstLimit': 0,
                'stateful': true,
                'sourceGroups': <String>[],
                'destinationGroups': <String>[],
              });
            }),
          ),
        ],
      ),
    );
  }
}

class _AclRuleEditor extends StatelessWidget {
  const _AclRuleEditor({required this.store, required this.p, required this.chainIndex, required this.ruleIndex, required this.peerIds});
  final TpStore store;
  final Map<String, dynamic> p;
  final int chainIndex;
  final int ruleIndex;
  final List<String> peerIds;

  @override
  Widget build(BuildContext context) {
    final chains = ensureMapList(p, 'aclChains');
    if (chainIndex >= chains.length) return const SizedBox.shrink();
    final rules = ensureMapList(chains[chainIndex], 'rules');
    if (ruleIndex >= rules.length) return const SizedBox.shrink();
    final r = rules[ruleIndex];
    final protocol = _i(r, 'protocol', 5).toString();
    final action = _i(r, 'action', 1).toString();
    final rate = _i(r, 'rateLimit');
    final burst = _i(r, 'burstLimit');
    final priority = _i(r, 'priority', 1000);
    final protoOptions = [...kAclRuleProtocols];
    if (!protoOptions.any((o) => o.value == protocol)) protoOptions.add(TpOption(protocol, protocol, '当前值'));
    final actOptions = [...kAclRuleActions];
    if (!actOptions.any((o) => o.value == action)) actOptions.add(TpOption(action, action, '当前值'));
    final groupNames = <String>{
      for (final d in ensureMapList(p, 'aclGroupDeclares')) if (_s(d, 'groupName').isNotEmpty) _s(d, 'groupName'),
    }.toList();

    void mutate(void Function(Map<String, dynamic> rule) fn) => store.updateActiveProfile((x) {
          final cs = ensureMapList(x, 'aclChains');
          if (chainIndex >= cs.length) return;
          final rs = ensureMapList(cs[chainIndex], 'rules');
          if (ruleIndex < rs.length) fn(rs[ruleIndex]);
        });

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(11, 9, 9, 2),
      decoration: ShapeDecoration(
        color: context.pm.card.withValues(alpha: context.isDark ? 0.55 : 0.78),
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(15), side: BorderSide(color: context.pm.inset)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TpItemHeader(
            title: _s(r, 'name').isEmpty ? '规则 ${ruleIndex + 1}' : _s(r, 'name'),
            subtitle: '优先级 $priority · ${kAclRuleProtocols.firstWhere((o) => o.value == protocol, orElse: () => TpOption(protocol, protocol, null)).label} · ${kAclRuleActions.firstWhere((o) => o.value == action, orElse: () => TpOption(action, action, null)).label}',
            leading: Icon(_b(r, 'enabled', true) ? Icons.rule_rounded : Icons.rule_folder_outlined, size: 18, color: _b(r, 'enabled', true) ? context.scheme.primary : context.pm.muted),
            onDelete: () => store.updateActiveProfile((x) {
              final cs = ensureMapList(x, 'aclChains');
              if (chainIndex >= cs.length) return;
              final rs = ensureRawList(cs[chainIndex], 'rules');
              if (ruleIndex < rs.length) rs.removeAt(ruleIndex);
            }),
          ),
          TpTextField(label: '规则名称', value: _s(r, 'name'), onChanged: (v) => mutate((m) => m['name'] = v.trim())),
          TpTextField(label: '说明（可选）', value: _s(r, 'description'), onChanged: (v) => mutate((m) => m['description'] = v.trim())),
          TpSwitchTile(title: '启用规则', value: _b(r, 'enabled', true), onChanged: (v) => mutate((m) => m['enabled'] = v)),
          TpSwitchTile(title: '状态跟踪（stateful）', subtitle: '记住已建立的连接，自动放行同一连接的回程流量', value: _b(r, 'stateful', true), onChanged: (v) => mutate((m) => m['stateful'] = v)),
          TpFieldBlock(
            label: '动作',
            subtitle: '命中后对数据包执行的操作',
            child: TpChoiceChips<String>(options: kAclRuleActions, value: action, onChanged: (v) => mutate((m) => m['action'] = int.tryParse(v) ?? 1)),
          ),
          TpSelectField<String>(label: '协议', title: '选择匹配协议', options: protoOptions, value: protocol, onChanged: (v) => mutate((m) => m['protocol'] = int.tryParse(v) ?? 5)),
          TpSliderBlock(
            label: '规则优先级',
            value: priority.clamp(1, 1000).toDouble(),
            min: 1,
            max: 1000,
            divisions: 99,
            display: (v) => v.round().toString(),
            subtitle: '数值越小越先匹配；默认 1000',
            onChanged: (v) => mutate((m) => m['priority'] = v.round()),
          ),
          TpCsvField(
            label: '目标端口',
            subtitle: protocol == '1' || protocol == '2' ? '单端口（80）或端口范围（8000:9000），多个用逗号分隔' : '仅 TCP / UDP 协议生效',
            values: _l(r, 'ports'),
            hint: '80, 443, 8000:9000',
            onChanged: (v) => mutate((m) => m['ports'] = v),
          ),
          TpCsvField(label: '源端口', subtitle: '留空匹配任意源端口', values: _l(r, 'sourcePorts'), hint: '任意', onChanged: (v) => mutate((m) => m['sourcePorts'] = v)),
          TpCsvField(label: '源 IP / CIDR', subtitle: '留空匹配任意来源；支持单个 IP 或网段', values: _l(r, 'sourceIps'), hint: '10.126.126.0/24', onChanged: (v) => mutate((m) => m['sourceIps'] = v)),
          TpCsvField(label: '目标 IP / CIDR', subtitle: '留空匹配任意目标', values: _l(r, 'destinationIps'), hint: '10.126.126.2 或 0.0.0.0/0', onChanged: (v) => mutate((m) => m['destinationIps'] = v)),
          TpCsvField(label: '源分组', subtitle: '匹配来自这些 ACL 分组；多个用逗号分隔', values: _l(r, 'sourceGroups'), hint: groupNames.isEmpty ? 'admin, guest' : groupNames.join(', '), onChanged: (v) => mutate((m) => m['sourceGroups'] = v)),
          TpCsvField(label: '目标分组', subtitle: '匹配访问这些 ACL 分组；多个用逗号分隔', values: _l(r, 'destinationGroups'), hint: groupNames.isEmpty ? 'admin, guest' : groupNames.join(', '), onChanged: (v) => mutate((m) => m['destinationGroups'] = v)),
          TpSwitchTile(
            title: '速率限制',
            subtitle: '超过速率上限的数据包按“丢弃”处理，用于限流与防滥用',
            value: rate > 0 || burst > 0,
            onChanged: (v) => mutate((m) {
              if (v) {
                m['rateLimit'] = rate > 0 ? rate : 100;
                m['burstLimit'] = burst > 0 ? burst : 200;
              } else {
                m['rateLimit'] = 0;
                m['burstLimit'] = 0;
              }
            }),
          ),
          if (rate > 0 || burst > 0) ...[
            TpTextField(label: '速率上限（包 / 秒）', hint: '100', value: rate.toString(), keyboardType: TextInputType.number, onChanged: (v) => mutate((m) => m['rateLimit'] = int.tryParse(v.trim()) ?? 0)),
            TpTextField(label: '突发上限（包）', hint: '200', value: burst.toString(), keyboardType: TextInputType.number, onChanged: (v) => mutate((m) => m['burstLimit'] = int.tryParse(v.trim()) ?? 0)),
          ],
        ],
      ),
    );
  }
}