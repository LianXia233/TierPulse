import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tierpulse/form_kit.dart';
import 'package:tierpulse/theme.dart';
import 'package:tierpulse/core/kernel_source.dart';
import 'package:tierpulse/core/labels.dart';

void main() {
  test('formatRate 格式化速率', () {
    expect(formatRate(0), '0 B/s');
    expect(formatRate(512), '512 B/s');
    expect(formatRate(2048), '2.0 KB/s');
    expect(formatRate(1048576), '1.00 MB/s');
  });

  test('bytesToMbps 换算', () {
    expect(bytesToMbps(125000), closeTo(1.0, 1e-9));
    expect(formatMbpsValue(0), '0.0');
    expect(formatMbpsValue(12.345), '12.3');
    expect(formatMbpsValue(2.5), '2.50');
  });

  test('标签映射', () {
    expect(methodLabel('public'), contains('公共'));
    expect(methodLabel('manual'), contains('手动'));
    expect(methodLabel('standalone'), contains('独立'));
    expect(authModeLabel('credential'), '凭证认证');
    expect(relationLabel('direct'), '直连');
    expect(relationLabel('relay'), '中继');
    expect(bandwidthLabel('18446744073709551615'), '不限速');
    expect(bandwidthLabel('10000000'), contains('10'));
  });

  test('内核 ABI 与工具标题', () {
    expect(kToolTitles['toml'], 'TOML 预览');
    expect(kToolTitles['kerneltest'], '内核自检');
    expect(kToolTitles.containsKey('tcp'), isFalse);
    expect(kToolTitles.containsKey('dns'), isFalse);
    expect(kRpcServices, isNotEmpty);
  });

  test('GitHub Releases 预设地址与仓库规范化', () {
    expect(normalizeGithubRepo('owner/repo'), 'owner/repo');
    expect(normalizeGithubRepo('https://github.com/owner/repo.git'), 'owner/repo');
    expect(normalizeGithubRepo('github.com/owner/repo/'), 'owner/repo');
    expect(normalizeGithubRepo('bad repo'), '');
    expect(normalizeGithubRepo('justowner'), '');
    expect(githubReleaseManifestUrl('owner/repo'), 'https://github.com/owner/repo/releases/download/kernel-latest/kernel-manifest.json');
    expect(kDefaultKernelManifestUrl, startsWith('https://github.com/'));
    expect(isGithubReleaseManifestUrl(kDefaultKernelManifestUrl), isTrue);
    expect(isGithubReleaseManifestUrl('https://example.com/kernel-manifest.json'), isFalse);
    expect(githubRepoFromManifestUrl(kDefaultKernelManifestUrl), kDefaultGithubRepo);
    expect(githubRepoFromManifestUrl('file:///tmp/kernel-manifest.json'), '');
  });

  test('加速源前缀改写', () {
    const gh = 'https://github.com/owner/repo/releases/download/v1/lib.so';
    expect(applyMirrorPrefix(gh, 'https://ghfast.top'), 'https://ghfast.top/$gh');
    expect(applyMirrorPrefix(gh, 'https://proxy.example/'), 'https://proxy.example/$gh');
    expect(applyMirrorPrefix(gh, ''), gh);
    expect(applyMirrorPrefix(gh, 'ftp://bad/'), gh);
    expect(applyMirrorPrefix('https://example.com/lib.so', 'https://ghfast.top/'), 'https://example.com/lib.so');
    expect(applyMirrorPrefix('file:///tmp/lib.so', 'https://ghfast.top/'), 'file:///tmp/lib.so');
    expect(normalizeMirrorPrefix('https://mirror.example'), 'https://mirror.example/');
    expect(normalizeMirrorPrefix('mirror.example'), '');
    expect(normalizeMirrorPrefix('http://mirror.example/'), '');
    // 已带前缀不重复拼接
    final once = applyMirrorPrefix(gh, 'https://ghfast.top/');
    expect(applyMirrorPrefix(once, 'https://ghfast.top/'), once);
  });

  test('内核清单只走 HTTPS 直连且默认指向固定 kernel-latest 标签', () {
    expect(
      githubReleaseManifestUrl('LianXia233/TierPulse'),
      'https://github.com/LianXia233/TierPulse/releases/download/kernel-latest/kernel-manifest.json',
    );
    expect(
      migrateKernelManifestUrl('https://github.com/LianXia233/TierPulse/releases/latest/download/kernel-manifest.json'),
      githubReleaseManifestUrl('LianXia233/TierPulse'),
    );
    final def = kDefaultKernelManifestUrl;
    expect(kernelManifestCandidates(def), [def]);
    expect(() => kernelManifestCandidates('http://example.com/kernel-manifest.json'), throwsException);
  });

  test('候选地址顺序：直连 / 自动 / 指定镜像 / 自定义 / 本地文件', () {
    const gh = 'https://github.com/owner/repo/releases/latest/download/kernel-manifest.json';
    expect(kernelUrlCandidates(gh, 'direct', ''), [gh]);
    final auto = kernelUrlCandidates(gh, 'auto', '');
    expect(auto.length, 3);
    expect(auto[0], 'https://gh-proxy.com/$gh');
    expect(auto[1], 'https://hk.gh-proxy.com/$gh');
    expect(auto[2], gh);
    final ghproxy = kernelUrlCandidates(gh, 'ghproxy', '');
    expect(ghproxy, ['https://gh-proxy.com/$gh', gh]);
    expect(kernelUrlCandidates(gh, 'ghproxy_hk', '')[0], 'https://hk.gh-proxy.com/$gh');

    // 加速源列表只保留实测可用的节点，避免默认自动模式先请求失效域名。
    final ids = kKernelMirrors.map((o) => o.value).toList();
    expect(ids, ['auto', 'direct', 'ghproxy', 'ghproxy_org', 'ghproxy_hk', 'ghfast', 'custom']);
    expect(kKernelMirrorPrefixes['ghproxy'], 'https://gh-proxy.com/');
    expect(kKernelMirrorPrefixes['ghproxy_hk'], 'https://hk.gh-proxy.com/');
    final custom = kernelUrlCandidates(gh, 'custom', 'https://mirror.example');
    expect(custom, ['https://mirror.example/$gh', gh]);
    final badCustom = kernelUrlCandidates(gh, 'custom', 'not-a-url');
    expect(badCustom, [gh]);
    const local = '/sdcard/kernel-manifest.json';
    expect(kernelUrlCandidates(local, 'auto', ''), [local]);
    const selfHosted = 'https://myserver.example/kernel-manifest.json';
    expect(kernelUrlCandidates(selfHosted, 'auto', ''), [selfHosted]);
  });

  test('内核版本规范化、等价判断与下一修订号推断', () {
    // 内置版本与独立内核清单版本完全一致时不得误报更新
    expect(normalizeKernelVersion('2.7.1+tp.1'), '2.7.1+tp.1');
    expect(normalizeKernelVersion('v2.7.1+TP.1'), '2.7.1+tp.1');
    expect(isSameKernelVersion('2.7.1+tp.1', 'v2.7.1+TP.1'), isTrue);
    expect(isSameKernelVersion('2.7.1', '2.7.1'), isTrue);
    expect(isSameKernelVersion('2.7.1', '2.7.1+tp.1'), isFalse);
    expect(isSameKernelVersion('', ''), isFalse);
    // 生成清单模板时避免拼出 2.7.1+tp.1+tp.1
    expect(suggestNextKernelVersion('2.7.1+tp.1'), '2.7.1+tp.2');
    expect(suggestNextKernelVersion('v2.7.1+tp.9'), '2.7.1+tp.10');
    expect(suggestNextKernelVersion('2.7.1'), '2.7.1+tp.1');
    expect(suggestNextKernelVersion('2.7.1+custom'), '2.7.1+custom');
    expect(suggestNextKernelVersion('未知'), '');
    // 文档约定：默认内置版本与独立内核版本使用同一版本文件
    expect(kInjectedBundledKernelVersion, isA<String>());
  });

  testWidgets('输入弹窗能收到用户输入并校验', (tester) async {
    String? result;
    await tester.pumpWidget(MaterialApp(
      theme: buildPmTheme(brightness: Brightness.light, seed: const Color(0xFF007AFF), pureBlack: false),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () async {
                result = await showTpInputDialog(
                  context: context,
                  title: '公共服务器地址',
                  validate: (v) => v.isEmpty ? '请输入地址' : null,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'wss://example.com:443/ws');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(result, 'wss://example.com:443/ws');
  });
}
