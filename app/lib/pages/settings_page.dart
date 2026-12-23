import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/ffi_core.dart';
import '../core/kernel_source.dart';
import '../core/labels.dart';
import '../core/store.dart';
import '../form_kit.dart';
import '../gen_kit.dart';
import '../main.dart';
import '../page_kit.dart';
import '../theme.dart';
import '../widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _abiLoaded = false;
  String _coreAbi = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_abiLoaded) {
      _abiLoaded = true;
      _loadAbi();
    }
  }

  Future<void> _loadAbi() async {
    try {
      final res = await FfiCore.call('kernel/abi');
      if (!mounted) return;
      setState(() => _coreAbi = '${res['abi'] ?? ''} · FFI v${res['ffiAbi'] ?? ''}');
    } catch (_) {}
  }

  Future<void> _exportJson(TpStore store) async {
    final text = store.exportConfigJson();
    tpCopy(context, text, '已复制配置 JSON（共 ${store.profiles.length} 个网络配置）');
  }

  Future<void> _openImport(TpStore store) async {
    final n = await showPmSheet<int>(context,
      title: '导入配置 JSON',
      maxHeight: 0.86,
      body: _ImportSheet(store: store),
    );
    if (!mounted) return;
    if (n != null && n > 0) {
      pmToast(context, '已导入 $n 个网络配置');
    }
  }

  Future<void> _changeGithubRepo(TpStore store) async {
    final cur = store.kernelGithubRepo;
    final repo = await showTpInputDialog(
      context: context,
      title: '更换 GitHub 仓库',
      message: '填写发布 TierPulse 内核的仓库（owner/repo）。更新清单地址会自动设为该仓库 kernel-latest 标签下的 kernel-manifest.json。',
      initial: cur.isEmpty ? kDefaultGithubRepo : cur,
      hint: 'owner/repo',
      confirmLabel: '保存',
      validate: (v) => normalizeGithubRepo(v).isEmpty ? '格式应为 owner/repo（仅字母、数字、- _ .）' : null,
    );
    if (repo == null || !mounted) return;
    store.setKernelGithubRepo(repo);
    pmToast(context, '已切换到 ${store.kernelGithubRepo} 的 Releases');
  }

  String _fmtCheckTime(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  String _buildManifestTemplate(TpStore store, String version) {
    final abi = store.deviceAbi;
    final manifest = {
      'schema': 1,
      'version': version,
      'abi': 'easytier-android-jni-v1',
      'minAppVersion': store.appVersion,
      'notes': 'TierPulse 独立 EasyTier 内核 $version\n- 基于 EasyTier 官方源码构建（easytier-android-jni）\n- 更新内容：\n- 兼容性：arm64-v8a / Android 7.0+',
      'assets': {
        abi: {
          'url': 'https://your-host.example/tierpulse-kernel/v$version/libeasytier_android_jni.so',
          'sha256': '在此填入 libeasytier_android_jni.so 的 SHA-256',
          'size': 0,
        },
      },
    };
    return const JsonEncoder.withIndent('  ').convert(manifest);
  }

  Future<void> _showManifestTemplate(TpStore store) async {
    final cur = store.effectiveKernelVersion;
    final suggested = suggestNextKernelVersion(cur);
    final fallback = store.bundledKernelVersion == '未知' ? '' : store.bundledKernelVersion;
    final version = await showTpInputDialog(
      context: context,
      title: '生成内核更新清单模板',
      message: '填写即将发布的内核版本号（主版本相同则比较 +tp.N 修订号，例如 2.7.1+tp.2 比 2.7.1+tp.1 新）。',
      initial: suggested.isNotEmpty ? suggested : fallback,
      hint: '2.7.1+tp.2',
      confirmLabel: '生成模板',
      validate: (v) {
        if (v.isEmpty) return '请输入版本号';
        if (!RegExp(r'^[A-Za-z0-9._+\-]{1,48}$').hasMatch(v)) return '版本号只能包含字母、数字、. _ + -，最长 48 位';
        return null;
      },
    );
    if (version == null || !mounted) return;
    final text = _buildManifestTemplate(store, version.trim());
    await showPmSheet<void>(context,
      title: '内核更新清单模板',
      maxHeight: 0.86,
      body: Builder(builder: (context) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TpNotice('把模板保存为 kernel-manifest.json，与编译出的 libeasytier_android_jni.so 一起上传到你的静态托管 / GitHub Releases。将 url、sha256、size 替换为真实值，然后把清单地址填入本页的“更新源”即可推送独立内核。'),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: context.pm.block, borderRadius: BorderRadius.circular(14)),
              child: SelectableText(text, style: context.text.bodySmall?.copyWith(fontFamily: 'monospace', fontSize: 11.2, height: 1.5)),
            ),
            const SizedBox(height: 12),
            PmPrimaryButton(label: '复制清单模板', icon: Icons.copy_rounded, onPressed: () => tpCopy(context, text, '已复制更新清单模板')),
          ],
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final pm = context.pm;
    final info = store.kernelInfo;
    final usingUpdate = info['usingUpdate'] == true;
    final loaded = info['loaded'] == true;
    final pendingRestart = info['pendingRestart'] == true || store.kernelNeedsRestart;
    final checkRes = store.kernelCheckResult;
    final manifest = checkRes == null ? null : Map<String, dynamic>.from((checkRes['manifest'] as Map?) ?? const {});
    final compatible = checkRes?['compatible'] == true;
    final isNewer = checkRes?['isNewer'] == true;
    final version = manifest?['version']?.toString() ?? '';
    final sameAsCurrent = isSameKernelVersion(version, store.effectiveKernelVersion);
    final msg = store.kernelMessage;
    final sha = manifest?['sha256']?.toString() ?? '';

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          PmPageHeader(
            title: '设置',
            subtitle: '外观、内核、数据与关于',
            showBack: true,
            onBack: () => HomeNavScope.jumpToLastTab(context),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kPagePadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ---------------------------------------------------- 外观
                TpExpandableCard(
                  title: '外观与动效',
                  subtitle: '主题模式、强调色与动画开关',
                  icon: Icons.palette_outlined,
                  initiallyExpanded: true,
                  children: [
                    TpFieldBlock(
                      label: '主题模式',
                      subtitle: '跟随系统会根据 Android 系统深色模式自动切换',
                      child: TpChoiceChips<String>(
                        options: const [
                          TpOption('system', '跟随系统', '随系统深浅色自动切换'),
                          TpOption('light', '浅色', '明亮清爽'),
                          TpOption('dark', '深色', '夜间护眼'),
                        ],
                        value: store.themeMode == ThemeMode.system ? 'system' : (store.themeMode == ThemeMode.light ? 'light' : 'dark'),
                        onChanged: (v) => store.setThemeMode(v == 'system' ? ThemeMode.system : (v == 'light' ? ThemeMode.light : ThemeMode.dark)),
                      ),
                    ),
                    TpFieldBlock(
                      label: '强调色',
                      subtitle: '影响按钮、仪表弧线、图表与选中态的主色；共 ${kAccentNames.length} 种',
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (var i = 0; i < kAccentPalette.length; i++)
                            Builder(builder: (context) {
                              final color = kAccentPalette[i];
                              final selected = store.accentIndex == i;
                              return Tooltip(
                                message: kAccentNames[i % kAccentNames.length],
                                child: PmPressable(
                                  scale: 0.9,
                                  onTap: () => store.setAccent(i),
                                  child: AnimatedContainer(
                                    duration: kMid,
                                    curve: Curves.easeOutCubic,
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: color,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: selected ? context.scheme.onSurface : Colors.transparent, width: 2.5),
                                      boxShadow: selected ? [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 10, offset: const Offset(0, 3))] : null,
                                    ),
                                    child: selected ? const Icon(Icons.check_rounded, color: Colors.white, size: 20) : null,
                                  ),
                                ),
                              );
                            }),
                        ],
                      ),
                    ),
                    TpSwitchTile(
                      title: '纯黑背景（深色模式）',
                      subtitle: '将深色模式的页面背景改为纯黑，适合 OLED 屏幕省电',
                      icon: Icons.contrast_rounded,
                      value: store.pureBlack,
                      onChanged: store.themeMode == ThemeMode.light ? null : store.setPureBlack,
                    ),
                    TpSwitchTile(
                      title: '界面动画',
                      subtitle: '页面切换、主题过渡、展开卡片与仪表动画；关闭后操作更直接、更省电',
                      icon: Icons.animation_rounded,
                      value: store.animations,
                      onChanged: store.setAnimations,
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // ---------------------------------------------------- 内核管理
                TpExpandableCard(
                  title: '内核管理',
                  subtitle: 'EasyTier 内核可脱离 APK 独立更新，并支持一键回退',
                  icon: Icons.memory_rounded,
                  color: const Color(0xFF5E5CE6),
                  initiallyExpanded: true,
                  badge: pendingRestart
                      ? '待重启'
                      : (store.kernelUpdateAvailable
                          ? '新内核 v${store.kernelLatestVersion}'
                          : (usingUpdate ? '独立内核' : '内置内核')),
                  children: [
                    TpItemBox(
                      tint: usingUpdate ? const Color(0xFF5E5CE6) : null,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              PmIconBadge(usingUpdate ? Icons.system_update_alt_rounded : Icons.inventory_2_outlined, color: usingUpdate ? const Color(0xFF5E5CE6) : pm.muted, size: 36, radius: 11),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(loaded ? 'EasyTier v${store.effectiveKernelVersion}' : '内核未加载', style: context.text.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
                                    const SizedBox(height: 2),
                                    Text(usingUpdate ? '正在使用 filesDir 中的独立更新内核' : '正在使用 APK 内置的官方内核', style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted)),
                                  ],
                                ),
                              ),
                              PmPill(label: usingUpdate ? '独立更新' : '内置回退', dense: true, color: usingUpdate ? const Color(0xFF5E5CE6) : pm.muted),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TpInfoRow(label: '当前内核', value: store.effectiveKernelVersion),
                          TpInfoRow(label: 'APK 内置版本', value: store.bundledKernelVersion),
                          if ((info['path']?.toString() ?? '').isNotEmpty) TpInfoRow(label: '加载路径', value: info['path'].toString(), selectable: true),
                          if ((info['loadError']?.toString() ?? '').isNotEmpty) TpInfoRow(label: '加载错误', value: info['loadError'].toString(), valueColor: pm.warn),
                          if (pendingRestart) const Padding(padding: EdgeInsets.only(top: 4), child: TpNotice('内核文件已更新，重启 App 后生效。重启时会自动断开当前连接。', icon: Icons.restart_alt_rounded, color: Color(0xFF5E5CE6))),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: PmPrimaryButton(
                                  label: '刷新信息',
                                  icon: Icons.refresh_rounded,
                                  onPressed: () async {
                                    await store.refreshKernelInfo();
                                    if (context.mounted) pmToast(context, '已刷新内核信息');
                                  },
                                ),
                              ),
                              if (pendingRestart) ...[
                                const SizedBox(width: 10),
                                Expanded(
                                  child: PmPrimaryButton(
                                    label: '重启生效',
                                    icon: Icons.restart_alt_rounded,
                                    onPressed: () {
                                      confirmDialog(
                                        context,
                                        title: '重启应用',
                                        message: store.vpnRunning ? '重启会断开当前组网连接，稍后自动重新打开 TierPulse 并加载新内核。' : '将关闭当前界面并自动重新打开 TierPulse，以加载新内核。',
                                        confirmLabel: '立即重启',
                                        onConfirm: () => store.restartApp(),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    const TpSubhead('内核更新源', subtitle: '默认读取 GitHub 固定内核标签（kernel-latest）的清单，不受 App 安装包 Release 影响', icon: Icons.cloud_download_outlined),
                    TpFieldBlock(
                      label: '更新源类型',
                      subtitle: store.kernelUsesGithubPreset
                          ? '自动读取 ${store.kernelGithubRepo} 固定标签 kernel-latest 中的 kernel-manifest.json，发布新内核后无需改地址'
                          : '指向自建 kernel-manifest.json 的 https:// 地址（仅支持 HTTPS 直连拉取）',
                      child: TpChoiceChips<String>(
                        options: const [
                          TpOption('github', 'GitHub Releases', '固定内核标签，不随 App 发版变动'),
                          TpOption('custom', '自定义地址', '自建 HTTPS 静态托管'),
                        ],
                        value: store.kernelUsesGithubPreset ? 'github' : 'custom',
                        onChanged: (v) {
                          if (v == 'github') {
                            store.resetKernelManifestUrlToDefault();
                          } else if (store.kernelUsesGithubPreset) {
                            // 切到自定义时保留当前地址作为起点，方便直接改写。
                            store.setKernelManifestUrl(store.kernelManifestUrl);
                          }
                        },
                      ),
                    ),
                    if (store.kernelUsesGithubPreset)
                      TpItemBox(
                        tint: const Color(0xFF5E5CE6),
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                PmIconBadge(Icons.new_releases_rounded, color: const Color(0xFF5E5CE6), size: 34, radius: 11),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(store.kernelGithubRepo, style: context.text.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w700)),
                                      const SizedBox(height: 2),
                                      Text('GitHub Releases · kernel-latest · kernel-manifest.json', style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted)),
                                    ],
                                  ),
                                ),
                                if (store.kernelGithubRepo != kDefaultGithubRepo)
                                  PmPill(label: '已更换', dense: true, color: const Color(0xFF5E5CE6)),
                              ],
                            ),
                            const SizedBox(height: 8),
                            TpInfoRow(label: '清单地址', value: store.kernelManifestUrl, selectable: true),
                            if (store.kernelGithubRepo == kDefaultGithubRepo)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text('内核清单通过 HTTPS 直连固定标签（kernel-latest）拉取，不经过第三方镜像；下载二进制时可使用下方加速源加速。',
                                    style: context.text.bodySmall?.copyWith(fontSize: 11, color: pm.muted, height: 1.4)),
                              ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: PmPrimaryButton(
                                    label: '更换仓库',
                                    icon: Icons.swap_horiz_rounded,
                                    onPressed: () => _changeGithubRepo(store),
                                  ),
                                ),
                                if (store.kernelGithubRepo != kDefaultGithubRepo) ...[
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: PmPrimaryButton(
                                      label: '恢复默认地址',
                                      icon: Icons.settings_backup_restore_rounded,
                                      onPressed: () {
                                        store.resetKernelManifestUrlToDefault();
                                        pmToast(context, '已恢复默认 GitHub Releases 地址');
                                      },
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      )
                    else
                      TpTextField(
                        label: '更新清单地址',
                        hint: 'https://your-host.example/tierpulse-kernel/kernel-manifest.json',
                        value: store.kernelManifestUrl,
                        monospace: true,
                        onChanged: store.setKernelManifestUrl,
                      ),
                    const SizedBox(height: 6),
                    TpFieldBlock(
                      label: '下载加速源',
                      subtitle: '仅用于加速内核二进制下载（对 GitHub 地址生效）：加速源失败会回退直连；清单始终 HTTPS 直连拉取，二进制强制按清单 SHA-256 校验',
                      child: TpChoiceChips<String>(
                        options: kKernelMirrors,
                        value: store.kernelMirrorId,
                        onChanged: store.setKernelMirror,
                      ),
                    ),
                    if (store.kernelMirrorId == 'custom') ...[
                      TpTextField(
                        label: '自定义加速前缀',
                        hint: 'https://your-proxy.example/',
                        value: store.kernelMirrorCustom,
                        monospace: true,
                        onChanged: store.setKernelMirrorCustom,
                      ),
                      if (store.kernelMirrorCustom.trim().isNotEmpty && normalizeMirrorPrefix(store.kernelMirrorCustom).isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: TpNotice('前缀格式无效，仅支持 https:// 开头；当前将直接连接 GitHub。', icon: Icons.warning_amber_rounded, color: pm.warn),
                        ),
                    ],
                    if (store.kernelUrlPreviewHosts.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TpInfoRow(label: '二进制下载顺序', value: store.kernelUrlPreviewHosts.join(' → ')),
                      ),
                    TpSwitchTile(
                      title: '自动检测内核更新',
                      subtitle: '启动 App 后自动检查（每 6 小时复查一次），发现兼容的新内核时在仪表盘与设置页提示，不会自动下载安装',
                      icon: Icons.update_rounded,
                      value: store.autoCheckKernelUpdate,
                      onChanged: store.setAutoCheckKernelUpdate,
                    ),
                    if (store.kernelLastCheckAt != null || (store.kernelLastCheckError ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TpItemBox(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                          child: Column(
                            children: [
                              TpInfoRow(
                                label: '上次检查',
                                value: store.kernelLastCheckAt == null ? '尚未完成' : _fmtCheckTime(store.kernelLastCheckAt!),
                              ),
                              if ((store.kernelLastCheckSource ?? '').isNotEmpty)
                                TpInfoRow(label: '清单来源', value: Uri.tryParse(store.kernelLastCheckSource!)?.host ?? store.kernelLastCheckSource!),
                              if ((store.kernelLastCheckError ?? '').isNotEmpty)
                                TpInfoRow(label: '检查结果', value: '失败（详见事件日志）', valueColor: pm.warn),
                            ],
                          ),
                        ),
                      ),
                    if (store.kernelChecking || store.kernelStageText.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        decoration: BoxDecoration(color: const Color(0xFF5E5CE6).withValues(alpha: context.isDark ? 0.15 : 0.08), borderRadius: BorderRadius.circular(14)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: const Color(0xFF5E5CE6))),
                                const SizedBox(width: 8),
                                Expanded(child: Text(store.kernelStageText.isEmpty ? '正在处理…' : store.kernelStageText, style: context.text.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: const Color(0xFF5E5CE6)))),
                                if (store.kernelProgress > 0) Text('${(store.kernelProgress * 100).clamp(0, 100).toStringAsFixed(0)}%', style: context.text.bodySmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF5E5CE6))),
                              ],
                            ),
                            if (store.kernelProgress > 0) ...[
                              const SizedBox(height: 8),
                              ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: store.kernelProgress, minHeight: 5, backgroundColor: pm.track, color: const Color(0xFF5E5CE6))),
                            ],
                          ],
                        ),
                      ),
                    if (msg != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TpNotice(
                          msg,
                          icon: msg.contains('失败') || msg.contains('不兼容')
                              ? Icons.error_outline_rounded
                              : (msg.startsWith('发现新版本') || msg.startsWith('已安装')
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.info_outline_rounded),
                          color: msg.contains('失败') || msg.contains('不兼容')
                              ? pm.warn
                              : (msg.startsWith('发现新版本') || msg.startsWith('已安装') || msg.startsWith('已是最新')
                                  ? pm.ok
                                  : context.scheme.primary),
                        ),
                      ),
                    if (checkRes != null && manifest != null) ...[
                      TpItemBox(
                        tint: compatible ? (isNewer ? pm.ok : context.scheme.primary) : pm.warn,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                PmIconBadge(compatible ? (isNewer ? Icons.new_releases_rounded : Icons.verified_rounded) : Icons.block_rounded, color: compatible ? (isNewer ? pm.ok : context.scheme.primary) : pm.warn, size: 34, radius: 11),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('清单版本 v$version', style: context.text.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w700)),
                                      const SizedBox(height: 2),
                                      Text(
                                        compatible
                                            ? (isNewer
                                                ? '兼容当前设备，可安装更新'
                                                : (sameAsCurrent ? '与当前运行版本一致，已是最新，无需更新' : '清单版本不高于当前版本，无需更新'))
                                            : '不兼容：${checkRes['reason'] ?? '未知原因'}',
                                        style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            TpInfoRow(label: '当前内核', value: store.effectiveKernelVersion),
                            if ((manifest['abiName']?.toString() ?? '').isNotEmpty) TpInfoRow(label: '内核 ABI', value: manifest['abiName'].toString()),
                            if ((manifest['minAppVersion']?.toString() ?? '').isNotEmpty) TpInfoRow(label: '最低 App 版本', value: manifest['minAppVersion'].toString()),
                            if (((manifest['size'] as num?) ?? 0) > 0) TpInfoRow(label: '安装包大小', value: formatBytes((manifest['size'] as num).toDouble())),
                            if (sha.isNotEmpty) TpInfoRow(label: 'SHA-256', value: sha.length > 16 ? '${sha.substring(0, 16)}…' : sha, selectable: true),
                            if ((manifest['notes']?.toString() ?? '').isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text('更新说明', style: context.text.bodySmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600, color: pm.muted)),
                              const SizedBox(height: 4),
                              Text(manifest['notes'].toString(), style: context.text.bodySmall?.copyWith(fontSize: 12.5, height: 1.45)),
                            ],
                            const SizedBox(height: 10),
                            if (isNewer)
                              PmPrimaryButton(
                                label: store.kernelBusy ? '正在安装…' : '下载、校验并安装 v$version',
                                icon: Icons.system_update_alt_rounded,
                                onPressed: (store.kernelChecking || !compatible) ? null : () => store.installKernelUpdate(),
                              )
                            else if (compatible)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: (store.kernelChecking || store.kernelBusy) ? null : () => store.installKernelUpdate(),
                                  icon: const Icon(Icons.system_update_alt_rounded, size: 18),
                                  label: Text(store.kernelBusy ? '正在安装…' : '重新安装同版本（修复 / 回滚用）', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: PmPrimaryButton(
                            label: store.kernelChecking ? '正在检查…' : '检查内核更新',
                            icon: Icons.cloud_sync_outlined,
                            onPressed: store.kernelChecking ? null : () async {
                              await store.checkKernelUpdate();
                              if (!context.mounted) return;
                              final m = store.kernelMessage ?? '检查完成';
                              pmToast(context, m.startsWith('检查更新失败') ? '检查失败，详情见下方提示与事件日志' : m);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: PmPrimaryButton(
                            label: '生成清单模板',
                            icon: Icons.description_outlined,
                            onPressed: store.kernelChecking ? null : () => _showManifestTemplate(store),
                          ),
                        ),
                        if (usingUpdate || pendingRestart) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: PmPrimaryButton(
                              label: '回退内置内核',
                              icon: Icons.undo_rounded,
                              destructive: true,
                              onPressed: store.kernelChecking ? null : () {
                                confirmDialog(
                                  context,
                                  title: '移除独立更新内核',
                                  message: '将删除应用数据目录中已安装的独立内核，重启后回退到 APK 内置的 EasyTier ${store.bundledKernelVersion}。确定继续吗？',
                                  confirmLabel: '移除并回退',
                                  destructive: true,
                                  onConfirm: () async {
                                    await store.clearKernelUpdate();
                                    if (context.mounted) pmToast(context, '已移除独立内核，重启后生效');
                                  },
                                );
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '工作原理：更新时从清单（GitHub Releases 预设或自定义地址，可经加速源）下载 libeasytier_android_jni.so → Rust 核心校验 SHA-256 / ELF arm64 / JNI 符号 → 由 Kotlin 安装到应用私有目录 filesDir/kernel/<版本>/ 并写入 active.json。下次启动时 KernelLoader 优先加载该文件（必要时通过 Rust memfd 兜底），无需重新安装 APK；加载失败会自动回退到内置内核。',
                      style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted, height: 1.5),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // ---------------------------------------------------- 数据
                TpExpandableCard(
                  title: '数据与备份',
                  subtitle: '导出 / 导入全部网络配置，或重置应用数据',
                  icon: Icons.save_alt_rounded,
                  color: const Color(0xFF00A6A6),
                  children: [
                    TpNotice('导出的 JSON 包含网络密钥、私钥与凭证密钥等敏感信息，请勿上传到公开位置。'),
                    Row(
                      children: [
                        Expanded(child: PmPrimaryButton(label: '导出并复制 JSON', icon: Icons.ios_share_rounded, onPressed: () => _exportJson(store))),
                        const SizedBox(width: 10),
                        Expanded(child: PmPrimaryButton(label: '导入 JSON', icon: Icons.file_download_outlined, onPressed: () => _openImport(store))),
                      ],
                    ),
                    const SizedBox(height: 10),
                    PmPrimaryButton(
                      label: '重置全部数据',
                      icon: Icons.delete_forever_outlined,
                      destructive: true,
                      onPressed: () {
                        confirmDialog(
                          context,
                          title: '重置全部数据',
                          message: '将删除所有网络配置、运行日志、外观设置与本地状态，并恢复为一份全新的默认配置。独立更新的内核文件不会被删除。此操作不可撤销。\n\n如果正在连接，请先手动断开。',
                          confirmLabel: '全部重置',
                          destructive: true,
                          onConfirm: () async {
                            if (store.vpnRunning) {
                              pmToast(context, '请先断开当前连接再重置');
                              return;
                            }
                            await store.resetAll();
                            if (context.mounted) pmToast(context, '已重置为默认状态');
                          },
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // ---------------------------------------------------- 关于
                TpExpandableCard(
                  title: '关于 TierPulse',
                  subtitle: '版本信息、运行环境与致谢',
                  icon: Icons.info_outline_rounded,
                  color: const Color(0xFF8E8E93),
                  children: [
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.asset('assets/brand_logo.png', width: 54, height: 54, fit: BoxFit.cover, errorBuilder: (context, error, stack) => PmIconBadge(Icons.hub_rounded, size: 54, radius: 16)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('TierPulse', style: context.text.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                              const SizedBox(height: 2),
                              Text('Flutter + Rust/Tokio + EasyTier 内核的安卓组网客户端', style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted, height: 1.4)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TpInfoRow(label: 'App 版本', value: 'v${store.appVersion} (${store.appInfo['versionCode'] ?? '-'})'),
                    TpInfoRow(label: '包名', value: store.packageName, selectable: true),
                    TpInfoRow(label: '设备 ABI', value: store.deviceAbi),
                    TpInfoRow(label: 'Android SDK', value: 'API ${store.appInfo['sdkInt'] ?? '-'}'),
                    TpInfoRow(label: 'EasyTier 内置内核', value: store.bundledKernelVersion),
                    TpInfoRow(label: 'EasyTier 当前内核', value: store.effectiveKernelVersion),
                    if (_coreAbi.isNotEmpty) TpInfoRow(label: 'Rust 核心 ABI', value: _coreAbi, selectable: true),
                    const SizedBox(height: 8),
                    const TpSubhead('技术架构', icon: Icons.account_tree_outlined),
                    Text(
                      '• 界面：Flutter 自绘 Material 3 风格，动效与视觉参考 NetPulse\n'
                      '• 业务核心：Rust 动态库 libtierpulse_core.so（Tokio 运行时），通过 JSON FFI 提供配置建模、TOML 生成、校验、遥测聚合、TCP/DNS 诊断与内核产物校验\n'
                      '• 内核：EasyTier 官方 easytier-android-jni 动态库，由 Kotlin VpnService 管理 TUN、路由、Magic DNS 与前台服务通知\n'
                      '• 独立更新：未修改的官方 JNI 接口 + filesDir 动态加载 / memfd 兜底，实现内核与 APK 解耦升级',
                      style: context.text.bodySmall?.copyWith(fontSize: 12.2, color: pm.muted, height: 1.55),
                    ),
                    const SizedBox(height: 10),
                    const TpSubhead('致谢', icon: Icons.favorite_outline_rounded),
                    Text(
                      'EasyTier（https://github.com/EasyTier/EasyTier）\nNetPulse（https://github.com/LianXia233/NetPulse）',
                      style: context.text.bodySmall?.copyWith(fontSize: 12.2, color: pm.muted, height: 1.5),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Center(
                  child: Text('TierPulse · 本地优先 · 无遥测上传', style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted.withValues(alpha: 0.8))),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ImportSheet extends StatefulWidget {
  const _ImportSheet({required this.store});
  final TpStore store;

  @override
  State<_ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends State<_ImportSheet> {
  String _text = '';
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    final text = _text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请先粘贴配置 JSON');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final n = await widget.store.importConfigJson(text);
      if (!mounted) return;
      Navigator.of(context).pop(n);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '导入失败：${e.toString().replaceFirst('Exception: ', '')}';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TpNotice('支持三种格式：TierPulse 导出的完整备份 {profiles:[...]}、配置数组 [...]，或单个配置对象。导入的配置会追加到现有列表，不会覆盖当前配置。'),
        TpTextField(
          label: '配置 JSON',
          hint: '在此粘贴导出的 JSON 文本…',
          value: _text,
          monospace: true,
          maxLines: 9,
          minLines: 6,
          onChanged: (v) => setState(() {
            _text = v;
            _error = null;
          }),
        ),
        if (_error != null) TpNotice(_error!, icon: Icons.error_outline_rounded, color: pm.warn),
        const SizedBox(height: 4),
        PmPrimaryButton(label: _busy ? '导入中…' : '确认导入', icon: Icons.file_download_done_rounded, onPressed: _busy ? null : _submit, loading: _busy),
        const SizedBox(height: 16),
      ],
    );
  }
}
