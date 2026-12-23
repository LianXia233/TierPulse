import 'labels.dart';

/// 默认的 GitHub 仓库（可在构建时通过 `--dart-define=TIERPULSE_GITHUB_REPO=owner/repo` 覆盖）。
const String kDefaultGithubRepo = String.fromEnvironment(
  'TIERPULSE_GITHUB_REPO',
  defaultValue: 'LianXia233/TierPulse',
);

/// 固定存放内核 Release 与更新清单的 GitHub 标签（由 build-kernel.yml 维护）。
/// 使用固定标签而非 `releases/latest`，避免发 App `v*` Release 时抢占 latest 导致清单 404。
const String kKernelReleaseTag = 'kernel-latest';

/// GitHub Releases 固定内核标签的更新清单地址。
String githubReleaseManifestUrl(String repo) {
  final clean = normalizeGithubRepo(repo);
  return 'https://github.com/$clean/releases/download/$kKernelReleaseTag/kernel-manifest.json';
}

final String kDefaultKernelManifestUrl = githubReleaseManifestUrl(kDefaultGithubRepo);

/// 规范化 `owner/repo`（也接受完整 GitHub 地址、带 .git 或末尾斜杠的写法）。非法返回空串。
String normalizeGithubRepo(String input) {
  var s = input.trim();
  if (s.isEmpty) return '';
  s = s.replaceFirst(RegExp(r'^(https?://)?(www\.)?github\.com/', caseSensitive: false), '');
  s = s.replaceFirst(RegExp(r'\.git$'), '');
  s = s.replaceAll(RegExp(r'^/+|/+$'), '');
  final m = RegExp(r'^([A-Za-z0-9](?:[A-Za-z0-9-]{0,38}))\/([A-Za-z0-9._-]{1,100})$').firstMatch(s);
  if (m == null) return '';
  return '${m.group(1)}/${m.group(2)}';
}

bool isGithubReleaseManifestUrl(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null || u.host.toLowerCase() != 'github.com') return false;
  return RegExp(r'^/[^/]+/[^/]+/releases/(latest/download/[^/]+|download/[^/]+/[^/]+)$').hasMatch(u.path) &&
      u.path.endsWith('/kernel-manifest.json');
}

/// 旧版本保存在本地的 `releases/latest` 默认清单地址迁移为固定 `kernel-latest` 标签地址。
String migrateKernelManifestUrl(String url) {
  final s = url.trim();
  final u = Uri.tryParse(s);
  if (u != null && u.host.toLowerCase() == 'github.com' &&
      u.path.endsWith('/releases/latest/download/kernel-manifest.json')) {
    final repo = githubRepoFromManifestUrl(s);
    if (repo.isNotEmpty) return githubReleaseManifestUrl(repo);
  }
  return s;
}

/// 更新清单拉取候选地址：只允许 HTTPS 直连，绝不通过第三方镜像包装。
/// 镜像若同时控制清单与二进制哈希，SHA-256 校验即失效（供应链远程代码执行风险）。
List<String> kernelManifestCandidates(String url) {
  final raw = url.trim();
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    throw Exception('更新清单地址必须是 https:// 地址（不支持 http 或 file:// 本机路径）');
  }
  return [raw];
}

String githubRepoFromManifestUrl(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null || u.host.toLowerCase() != 'github.com') return '';
  final parts = u.pathSegments;
  if (parts.length >= 2) return '${parts[0]}/${parts[1]}';
  return '';
}

/// 加速源选项（实测可用的 GitHub 加速节点；失败会自动回退到下一个候选 / 直连）。
/// `prefix` 为空表示需要用户填写自定义前缀。
const List<TpOption<String>> kKernelMirrors = [
  TpOption('auto', '自动', '二进制下载加速：按 gh-proxy.com → 香港节点 → GitHub 直连尝试（清单始终 HTTPS 直连）'),
  TpOption('direct', 'GitHub 直连', '直连 github.com 与对象存储，不经过第三方'),
  TpOption('ghproxy', 'gh-proxy.com', 'https://gh-proxy.com/'),
  TpOption('ghproxy_org', 'gh-proxy.org', 'https://gh-proxy.org/'),
  TpOption('ghproxy_hk', 'gh-proxy 香港', 'https://hk.gh-proxy.com/'),
  TpOption('ghfast', 'ghfast.top', 'https://ghfast.top/（第三方节点，时好时坏）'),
  TpOption('custom', '自定义前缀', '例如 https://your-proxy.example/'),
];

const Map<String, String> kKernelMirrorPrefixes = {
  'ghproxy': 'https://gh-proxy.com/',
  'ghproxy_org': 'https://gh-proxy.org/',
  'ghproxy_hk': 'https://hk.gh-proxy.com/',
  'ghfast': 'https://ghfast.top/',
};

String kernelMirrorLabel(String id) {
  for (final o in kKernelMirrors) {
    if (o.value == id) return o.label;
  }
  return '自动';
}

/// 规范化自定义加速前缀：只接受 https://，自动补齐末尾 `/`。非法（含 http://）返回空串。
String normalizeMirrorPrefix(String input) {
  var s = input.trim();
  if (s.isEmpty) return '';
  final uri = Uri.tryParse(s);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return '';
  if (!s.endsWith('/')) s = '$s/';
  return s;
}

bool _isGithubUrl(Uri uri) {
  final host = uri.host.toLowerCase();
  return host == 'github.com' ||
      host == 'raw.githubusercontent.com' ||
      host == 'objects.githubusercontent.com' ||
      host == 'release-assets.githubusercontent.com' ||
      host.endsWith('.githubusercontent.com');
}

/// 把 GitHub 地址改写为经加速前缀访问的地址；非 GitHub 地址或前缀非法时原样返回。
String applyMirrorPrefix(String url, String prefix) {
  final cleanPrefix = normalizeMirrorPrefix(prefix);
  final uri = Uri.tryParse(url.trim());
  if (cleanPrefix.isEmpty || uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return url.trim();
  if (!_isGithubUrl(uri)) return url.trim();
  // 已经是加速地址（以该前缀开头）时不重复拼接。
  if (url.trim().startsWith(cleanPrefix)) return url.trim();
  return '$cleanPrefix${url.trim()}';
}

/// 返回内核二进制下载候选地址（仅用于 .so 资产下载，不用于清单拉取）。
/// 加速镜像返回的哈希不可信，SHA-256 必须来自 HTTPS 直连获取的清单。
///
/// - `direct`：仅直连
/// - `auto`：gh-proxy.com → hk.gh-proxy.com → 直连
/// - 指定镜像：该镜像 → 直连（镜像不可用时自动回退）
/// - `custom`：自定义前缀 → 直连
List<String> kernelUrlCandidates(String url, String mirrorId, String customPrefix) {
  final raw = url.trim();
  final uri = Uri.tryParse(raw);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || !_isGithubUrl(uri)) {
    return [raw];
  }
  final out = <String>[];
  void add(String v) {
    if (v.isNotEmpty && !out.contains(v)) out.add(v);
  }

  switch (mirrorId) {
    case 'direct':
      break;
    case 'auto':
      add(applyMirrorPrefix(raw, kKernelMirrorPrefixes['ghproxy']!));
      add(applyMirrorPrefix(raw, kKernelMirrorPrefixes['ghproxy_hk']!));
      break;
    case 'custom':
      add(applyMirrorPrefix(raw, customPrefix));
      break;
    default:
      final prefix = kKernelMirrorPrefixes[mirrorId];
      if (prefix != null) add(applyMirrorPrefix(raw, prefix));
  }
  add(raw);
  return out;
}

/// 构建时通过 `--dart-define=TIERPULSE_BUNDLED_KERNEL_VERSION` 注入的内置内核版本
/// （与 tools/kernel-version.txt 及独立内核清单版本保持同一真源）。
const String kInjectedBundledKernelVersion = String.fromEnvironment(
  'TIERPULSE_BUNDLED_KERNEL_VERSION',
  defaultValue: '',
);

/// 规范化内核版本字符串用于等值比较：去空白、去前导 v、统一小写。
String normalizeKernelVersion(String version) {
  var s = version.trim();
  if (s.isEmpty) return '';
  if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
  return s.toLowerCase();
}

/// 两个版本标识是否等价（忽略前导 v、大小写与首尾空白）。
bool isSameKernelVersion(String a, String b) {
  final na = normalizeKernelVersion(a);
  final nb = normalizeKernelVersion(b);
  return na.isNotEmpty && na == nb;
}

/// 由当前内核版本推断下一个 TierPulse 修订版本号（如 2.7.1+tp.1 → 2.7.1+tp.2）。
/// 用于「生成清单模板」：避免在已有 +tp.N 后继续拼接出 2.7.1+tp.1+tp.1。
String suggestNextKernelVersion(String current) {
  var s = current.trim();
  if (s.isEmpty || s == '未知') return '';
  if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
  final m = RegExp(r'^(.*?)\+tp\.(\d+)$', caseSensitive: false).firstMatch(s);
  if (m != null) {
    final base = m.group(1)!;
    final n = int.tryParse(m.group(2)!) ?? 0;
    return '$base+tp.${n + 1}';
  }
  // 已有其它 + 后缀时原样返回，避免拼出两个 + 号。
  if (s.contains('+')) return s;
  return '$s+tp.1';
}
