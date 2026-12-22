/// 选项常量与中文标签（尽量用选项替代手输）。
library;

class TpOption<T> {
  const TpOption(this.value, this.label, [this.hint]);
  final T value;
  final String label;
  final String? hint;
}

const List<String> kAccentNames = ['晴空蓝', '霓虹紫', '玫红', '珊瑚红', '活力橙', '琥珀黄', '青柠绿', '石墨灰'];

const List<TpOption<String>> kNetworkMethods = [
  TpOption('public', '公共节点', '通过你填写的公共服务器发现节点，数量不限'),
  TpOption('manual', '手动节点', '直连指定的对端 / 自建服务器'),
  TpOption('standalone', '独立模式', '只监听，不主动连接，供他人接入'),
];

const List<TpOption<String>> kPeerSchemes = [
  TpOption('tcp', 'TCP', '可靠稳定'),
  TpOption('udp', 'UDP', '低延迟'),
  TpOption('ws', 'WebSocket', '走 HTTP 升级'),
  TpOption('wss', 'WebSocket TLS', '加密 WebSocket'),
  TpOption('quic', 'QUIC', '基于 UDP 的多路传输'),
  TpOption('wg', 'WireGuard', 'UDP 高性能'),
  TpOption('faketcp', 'FakeTCP', '伪装为 TCP 的 UDP'),
  TpOption('derp', 'DERP', '中继模式（需安全模式）'),
];

const List<TpOption<String>> kListenerSchemes = [
  TpOption('tcp', 'TCP'),
  TpOption('udp', 'UDP'),
  TpOption('ws', 'WebSocket'),
  TpOption('wss', 'WebSocket TLS'),
  TpOption('quic', 'QUIC'),
  TpOption('wg', 'WireGuard'),
  TpOption('faketcp', 'FakeTCP'),
];

const List<TpOption<String>> kDefaultProtocols = [
  TpOption('tcp', 'TCP', '默认，穿透性好'),
  TpOption('udp', 'UDP', '延迟低'),
  TpOption('ws', 'WebSocket'),
  TpOption('wss', 'WebSocket TLS'),
  TpOption('quic', 'QUIC'),
];

const List<TpOption<String>> kCompressionOptions = [
  TpOption('None', '不压缩', '速度优先'),
  TpOption('Zstd', 'Zstd', '高压缩率，CPU 开销略高'),
  TpOption('Lzo', 'LZO', '快速压缩'),
];

const List<TpOption<String>> kEncryptionOptions = [
  TpOption('aes-gcm', 'AES-128-GCM', '默认，带硬件加速'),
  TpOption('aes-256-gcm', 'AES-256-GCM', '更高强度'),
  TpOption('chacha20', 'ChaCha20', '移动设备友好'),
  TpOption('xor', 'XOR', '仅混淆，不安全'),
];

const List<TpOption<String>> kSocksPorts = [
  TpOption('1080', '1080', '标准 SOCKS5 端口'),
  TpOption('10808', '10808', '常见代理端口'),
  TpOption('7890', '7890', 'Clash 兼容端口'),
  TpOption('2080', '2080', '备用端口'),
];

const List<TpOption<String>> kPortalPorts = [
  TpOption('51820', '51820', 'WireGuard 默认端口'),
  TpOption('51821', '51821', '备用 UDP 端口'),
  TpOption('11011', '11011', '与组网端口同段'),
];

const List<TpOption<String>> kDnsRecordTypes = [
  TpOption('A', 'A', 'IPv4 地址'),
  TpOption('AAAA', 'AAAA', 'IPv6 地址'),
  TpOption('CNAME', 'CNAME', '别名'),
  TpOption('TXT', 'TXT', '文本记录'),
  TpOption('MX', 'MX', '邮件交换'),
  TpOption('SRV', 'SRV', '服务记录'),
  TpOption('HTTPS', 'HTTPS', 'HTTPS 记录'),
];

const List<TpOption<String>> kChainTypes = [
  TpOption('1', '入站 Inbound', '进入本机的流量'),
  TpOption('2', '出站 Outbound', '本机发出的流量'),
  TpOption('3', '转发 Forward', '经本机转发的流量'),
];

const List<TpOption<String>> kAclActions = [
  TpOption('0', '放行（默认动作）'),
  TpOption('1', '允许'),
  TpOption('2', '丢弃'),
];

const List<TpOption<String>> kAclRuleProtocols = [
  TpOption('5', '任意协议'),
  TpOption('1', 'TCP'),
  TpOption('2', 'UDP'),
  TpOption('3', 'ICMP'),
  TpOption('4', 'ICMPv6'),
];

const List<TpOption<String>> kAclRuleActions = [
  TpOption('1', '允许'),
  TpOption('2', '丢弃'),
  TpOption('0', '不处理（Noop）'),
];

const List<TpOption<String>> kBandwidthLimits = [
  TpOption('18446744073709551615', '不限速'),
  TpOption('1000000', '1 Mbps'),
  TpOption('5000000', '5 Mbps'),
  TpOption('10000000', '10 Mbps'),
  TpOption('20000000', '20 Mbps'),
  TpOption('50000000', '50 Mbps'),
  TpOption('100000000', '100 Mbps'),
];

const List<TpOption<String>> kRpcServices = [
  TpOption('api.instance.PeerManageRpcService', 'PeerManageRpcService', '节点管理：列出/添加/删除对端等'),
  TpOption('api.instance.OspfRpcService', 'OspfRpcService', 'OSPF 路由服务'),
  TpOption('api.instance.InstanceControlRpcService', 'InstanceControlRpcService', '实例控制'),
  TpOption('api.instance.TcpProxyRpcService', 'TcpProxyRpcService', 'TCP 代理（domainName 可填 tcp）'),
  TpOption('api.manage.MagicsRpcService', 'MagicsRpcService', '魔法能力'),
];

const Map<String, List<String>> kRpcMethodHints = {
  'api.instance.PeerManageRpcService': ['list_peers', 'list_peer_routes', 'add_peer', 'remove_peer', 'list_route', 'get_peer_info'],
  'api.instance.OspfRpcService': ['list_ospf', 'trigger_ospf_recompute'],
  'api.instance.InstanceControlRpcService': ['list_instances', 'get_instance_info'],
  'api.instance.TcpProxyRpcService': ['list_proxy', 'add_proxy', 'remove_proxy'],
  'api.manage.MagicsRpcService': ['magic_ipv6', 'get_magic_ips'],
};

const Map<String, String> kToolTitles = {
  'toml': 'TOML 预览',
  'logs': '运行日志',
  'rpc': 'RPC 调试',
  'audit': '配置体检',
  'kerneltest': '内核自检',
  'presets': '场景预设',
};

String formatRate(num bytesPerSecond) {
  final v = bytesPerSecond.toDouble();
  if (v < 0 || v.isNaN) return '0 B/s';
  if (v < 1024) return '${v.toStringAsFixed(0)} B/s';
  if (v < 1024 * 1024) return '${(v / 1024).toStringAsFixed(1)} KB/s';
  if (v < 1024 * 1024 * 1024) return '${(v / 1048576).toStringAsFixed(2)} MB/s';
  return '${(v / 1073741824).toStringAsFixed(2)} GB/s';
}

double bytesToMbps(num bytesPerSecond) => bytesPerSecond.toDouble() * 8 / 1000000.0;

String formatMbpsValue(double mbps) {
  if (mbps <= 0) return '0.0';
  if (mbps >= 100) return mbps.toStringAsFixed(0);
  if (mbps >= 10) return mbps.toStringAsFixed(1);
  return mbps.toStringAsFixed(2);
}

String relationLabel(String relation) => switch (relation) {
      'direct' => '直连',
      'relay' => '中继',
      _ => '未知',
    };

String tunnelLabel(String type) {
  final t = type.toLowerCase();
  if (t.isEmpty) return '隧道';
  if (t.contains('tcp')) return 'TCP';
  if (t.contains('udp')) return 'UDP';
  if (t.contains('quic')) return 'QUIC';
  if (t.contains('ws')) return 'WebSocket';
  if (t.contains('wg')) return 'WireGuard';
  if (t.contains('relay')) return '中继';
  return type;
}

String authModeLabel(String mode) => mode == 'credential' ? '凭证认证' : '预共享密钥';

String methodLabel(String method) => switch (method) {
      'public' => '公共节点',
      'manual' => '手动节点',
      'standalone' => '独立模式',
      _ => method,
    };

String bandwidthLabel(String raw) {
  if (raw == '18446744073709551615' || raw.isEmpty) return '不限速';
  final v = double.tryParse(raw) ?? 0;
  if (v >= 1000000 && v < 1000000000) return '${(v / 1000000).toStringAsFixed(v % 1000000 == 0 ? 0 : 1)} Mbps';
  if (v >= 1000000000) return '${(v / 1000000000).toStringAsFixed(v % 1000000000 == 0 ? 0 : 1)} Gbps';
  if (v >= 1000) return '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)} Kbps';
  return '${v.toStringAsFixed(0)} bps';
}

/// 从代理网段、手动路由推导传给 Android VpnService 的静态路由规格。
Map<String, dynamic> buildVpnSpec(Map<String, dynamic> profile) {
  final routes = <String>[];
  final proxy = (profile['proxyNetworks'] as List?) ?? const [];
  for (final p in proxy) {
    if (p is Map) {
      final cidr = (p['cidr'] ?? '').toString().trim();
      if (cidr.isNotEmpty) routes.add(cidr);
    }
  }
  if (profile['enableManualRoutes'] == true) {
    for (final r in (profile['manualRoutes'] as List?) ?? const []) {
      final s = r.toString().trim();
      if (s.isNotEmpty) routes.add(s);
    }
  }
  final exitNodes = ((profile['exitNodes'] as List?) ?? const []).where((e) => e.toString().trim().isNotEmpty).toList();
  final flags = (profile['flags'] as Map?) ?? const {};
  final disallowed = <String>[];
  final pkg = profile['_packageName'];
  if (pkg is String && pkg.isNotEmpty) disallowed.add(pkg);
  return {
    'routes': routes,
    'exitNode': exitNodes.isNotEmpty,
    'magicDns': profile['enableMagicDns'] != false,
    'mtu': (flags['mtu'] as num?)?.toInt() ?? 1380,
    'disallowed': disallowed,
  };
}