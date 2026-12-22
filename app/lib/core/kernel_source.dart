import 'labels.dart';

/// 默认的 GitHub 仓库（可在构建时通过 `--dart-define=TIERPULSE_GITHUB_REPO=owner/repo` 覆盖）。
const String kDefaultGithubRepo = String.fromEnvironment(
  'TIERPULSE_GITHUB_REPO',
  defaultValue: 'LianXia233/TierPulse',
);

/// GitHub Releases 最新版本的更新清单地址。
String githubReleaseManifestUrl(String repo) {
  final clean = normalizeGithubRepo(repo);
  return 'https://github.com/$clean/releases/latest/download/kernel-manifest.json';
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
  return u.path.endsWith('/releases/latest/download/kernel-manifest.json');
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
  TpOption('auto', '自动', '按 gh-proxy.com → gh-proxy 香港 → GitHub 直连 顺序尝试'),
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

/// 规范化自定义加速前缀：只接受 http(s)，自动补齐末尾 `/`。非法返回空串。
String normalizeMirrorPrefix(String input) {
  var s = input.trim();
  if (s.isEmpty) return '';
  final uri = Uri.tryParse(s);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) return '';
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

/// 返回按优先级排列的候选地址列表（去重）。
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