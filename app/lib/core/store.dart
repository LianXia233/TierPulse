import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'ffi_core.dart';
import 'kernel_source.dart';
import 'labels.dart';
import 'native.dart';

class TpStore extends ChangeNotifier {
  Map<String, dynamic> appInfo = {};
  Map<String, dynamic> paths = {};
  String deviceAbi = 'arm64-v8a';
  bool ready = false;
  String? initError;

  ThemeMode themeMode = ThemeMode.system;
  int accentIndex = 0;
  bool pureBlack = false;
  bool animations = true;

  List<dynamic> presets = [];
  List<Map<String, dynamic>> profiles = [];
  String activeProfileId = '';

  Map<String, dynamic> kernelInfo = {};
  String kernelManifestUrl = kDefaultKernelManifestUrl;
  String kernelMirrorId = 'auto';
  String kernelMirrorCustom = '';
  bool autoCheckKernelUpdate = true;
  DateTime? kernelLastCheckAt;
  String? kernelLastCheckSource;
  String? kernelLastCheckError;
  bool kernelBusy = false;
  bool kernelSilentChecking = false;
  double kernelProgress = 0;
  String kernelStageText = '';
  Map<String, dynamic>? kernelCheckResult;
  String? kernelMessage;
  bool kernelNeedsRestart = false;

  Map<String, dynamic> vpnStatus = {'state': 'stopped'};
  Map<String, dynamic> telemetry = {};
  String? lastError;
  bool _ticking = false;
  Timer? _timer;
  Timer? _saveTimer;
  Timer? _kernelTimer;
  bool _disposed = false;

  Map<String, dynamic> get activeProfile {
    if (profiles.isEmpty) return <String, dynamic>{};
    final idx = profiles.indexWhere((p) => p['id'] == activeProfileId);
    return profiles[idx >= 0 ? idx : 0];
  }

  String get packageName => appInfo['packageName']?.toString() ?? 'com.tierpulse.tierpulse';
  String get appVersion => appInfo['versionName']?.toString() ?? '1.0.0';
  String get vpnState => vpnStatus['state']?.toString() ?? 'stopped';
  bool get vpnRunning => vpnState == 'running';
  bool get vpnStarting => vpnState == 'starting';
  bool get vpnStopping => vpnState == 'stopping';
  bool get connected => vpnRunning && telemetry['connected'] == true;
  bool get busy => vpnStarting || vpnStopping;
  bool get vpnError => vpnState == 'error';
  String get vpnErrorMessage => vpnStatus['error']?.toString() ?? '';
  /// APK 内置内核版本（Kotlin BuildConfig 注入，与 tools/kernel-version.txt 一致）。
  String get bundledKernelVersion {
    final v = kernelInfo['bundledVersion']?.toString().trim() ?? '';
    if (v.isNotEmpty) return v;
    return kInjectedBundledKernelVersion.isNotEmpty ? kInjectedBundledKernelVersion : '未知';
  }

  /// 当前实际运行的内核版本：使用独立内核时为 active.json 版本，否则为内置版本。
  String get effectiveKernelVersion {
    final usingUpdate = kernelInfo['usingUpdate'] == true;
    final active = kernelInfo['version']?.toString().trim() ?? '';
    if (usingUpdate) return active;
    if (active.isNotEmpty) return active;
    return bundledKernelVersion;
  }

  String get _stateFile => '${paths['filesDir'] ?? ''}/tierpulse_state.json';

  /// 当前更新清单是否指向 GitHub Releases 预设地址。
  bool get kernelUsesGithubPreset => isGithubReleaseManifestUrl(kernelManifestUrl);

  /// 当前清单指向的 GitHub 仓库（非 GitHub 地址返回空串）。
  String get kernelGithubRepo => githubRepoFromManifestUrl(kernelManifestUrl);

  /// 自动/手动检查发现兼容的新内核且尚未安装时为 true。
  bool get kernelUpdateAvailable {
    final res = kernelCheckResult;
    if (res == null || res['compatible'] != true || res['isNewer'] != true) return false;
    final v = (res['manifest'] as Map?)?['version']?.toString() ?? '';
    if (v.isEmpty) return false;
    // isNewer 已由 Rust 按完整版本号（主版本 + +tp.N 修订号）判定；
    // 这里再用规范化等值比较排除“仅前导 v / 大小写不同”引起的误报。
    return !isSameKernelVersion(v, effectiveKernelVersion);
  }

  String get kernelLatestVersion => (kernelCheckResult?['manifest'] as Map?)?['version']?.toString() ?? '';

  bool get kernelChecking => kernelBusy || kernelSilentChecking;

  /// 设置页展示用：当前更新清单按加速源展开后的候选主机顺序。
  List<String> get kernelUrlPreviewHosts {
    final repo = kernelGithubRepo;
    final assetUrl = repo.isNotEmpty
        ? 'https://github.com/$repo/releases/download/$kKernelReleaseTag/libeasytier_android_jni.so'
        : kernelManifestUrl.trim();
    if (assetUrl.isEmpty) return const [];
    final candidates = kernelUrlCandidates(assetUrl, kernelMirrorId, kernelMirrorCustom);
    return candidates.map((u) {
      final uri = Uri.tryParse(u);
      if (uri == null) return u;
      if (uri.scheme == 'file' || uri.scheme.isEmpty) return '本机文件';
      return uri.host.isEmpty ? u : uri.host;
    }).toList();
  }

  Future<void> init() async {
    try {
      FfiCore.init();
      appInfo = await NativeBridge.appInfo();
      paths = await NativeBridge.appPaths();
      deviceAbi = appInfo['deviceAbi']?.toString() ?? await NativeBridge.deviceAbi();
      final presetRes = await FfiCore.call('config/presets');
      presets = (presetRes['presets'] as List?) ?? [];
      kernelInfo = await NativeBridge.kernelInfo();
      await _loadState();
      vpnStatus = await NativeBridge.vpnStatus();
      if (vpnRunning || vpnStarting) {
        _startPolling();
      }
      ready = true;
    } catch (e) {
      initError = e.toString();
      ready = true;
    }
    _notify();
    if (initError == null && autoCheckKernelUpdate) {
      _scheduleAutoKernelCheck();
    }
    if (initError == null && activeProfile['autoConnect'] == true && vpnState == 'stopped') {
      Timer(const Duration(milliseconds: 900), () async {
        if (_disposed || vpnState != 'stopped' || activeProfile['autoConnect'] != true) return;
        final err = await connect();
        if (err != null) await addLog('warn', '自动连接失败：$err', source: 'app');
      });
    }
  }

  Future<void> _loadState() async {
    Map<String, dynamic>? saved;
    try {
      final f = File(_stateFile);
      final tmp = File(_stateFile + '.tmp');
      if (await f.exists()) {
        try {
          saved = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        } catch (_) {
          saved = null;
        }
      }
      // 旧版非原子“先删后改名”若在中途被杀死会遗留 .tmp，这里做兜底恢复。
      if (saved == null && await tmp.exists()) {
        try {
          saved = jsonDecode(await tmp.readAsString()) as Map<String, dynamic>;
        } catch (_) {
          saved = null;
        }
      }
    } catch (_) {
      saved = null;
    }
    if (saved != null) {
      final mode = saved['themeMode']?.toString();
      themeMode = mode == 'light' ? ThemeMode.light : (mode == 'dark' ? ThemeMode.dark : ThemeMode.system);
      accentIndex = ((saved['accentIndex'] as num?)?.toInt() ?? 0).clamp(0, kAccentNames.length - 1);
      pureBlack = saved['pureBlack'] == true;
      animations = saved['animations'] != false;
      final savedUrl = saved['kernelManifestUrl']?.toString().trim() ?? '';
      kernelManifestUrl = savedUrl.isEmpty ? kDefaultKernelManifestUrl : migrateKernelManifestUrl(savedUrl);
      final savedMirror = saved['kernelMirrorId']?.toString() ?? 'auto';
      kernelMirrorId = kKernelMirrors.any((o) => o.value == savedMirror) ? savedMirror : 'auto';
      kernelMirrorCustom = saved['kernelMirrorCustom']?.toString() ?? '';
      autoCheckKernelUpdate = saved['autoCheckKernelUpdate'] != false;
      final list = (saved['profiles'] as List?) ?? const [];
      for (final item in list) {
        if (item is Map) profiles.add(Map<String, dynamic>.from(item));
      }
      activeProfileId = saved['activeProfileId']?.toString() ?? '';
      // 旧版本曾自动生成随机网络名称/密钥；按要求网络名称与密钥必须由用户手动填写，
      // 因此首次升级到本版本时清空旧数据里的自动生成值。
      final identityManual = saved['identityManual'] == true;
      // 旧版本默认开启“启动 App 时自动连接”；新版默认关闭，仅在用户手动打开开关后自动连接。
      final autoConnectMigrated = saved['autoConnectDefaultOff'] == true;
      for (final p in profiles) {
        await _ensureProfileDefaults(p);
        if (!identityManual) {
          p['networkName'] = '';
          p['networkSecret'] = '';
        }
        if (!autoConnectMigrated) {
          p['autoConnect'] = false;
        }
      }
      if (!autoConnectMigrated) save();
    }
    if (profiles.isEmpty) {
      final def = await FfiCore.call('config/default');
      profiles = [def];
    }
    if (!profiles.any((p) => p['id'] == activeProfileId)) {
      activeProfileId = profiles.first['id']?.toString() ?? '';
    }
  }

  Future<void> _ensureProfileDefaults(Map<String, dynamic> p) async {
    try {
      final normalized = await FfiCore.call('config/normalize', {'profile': p});
      p
        ..clear()
        ..addAll(normalized);
    } catch (_) {}
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void save() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 250), () async {
      try {
        final f = File(_stateFile);
        await f.parent.create(recursive: true);
        final data = {
          'schema': 1,
          'themeMode': themeMode.name,
          'accentIndex': accentIndex,
          'pureBlack': pureBlack,
          'animations': animations,
          'kernelManifestUrl': kernelManifestUrl,
          'kernelMirrorId': kernelMirrorId,
          'kernelMirrorCustom': kernelMirrorCustom,
          'autoCheckKernelUpdate': autoCheckKernelUpdate,
          'identityManual': true,
          'autoConnectDefaultOff': true,
          'profiles': profiles,
          'activeProfileId': activeProfileId,
        };
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(data), flush: true);
        // rename(2) 在 Android/Linux 上原子替换已存在的目标文件，无需先 delete。
        await tmp.rename(f.path);
      } catch (_) {}
    });
  }

  // ------------------------------------------------------------ 外观

  void setThemeMode(ThemeMode m) {
    themeMode = m;
    save();
    _notify();
  }

  void cycleTheme() {
    final next = themeMode == ThemeMode.system
        ? ThemeMode.light
        : themeMode == ThemeMode.light
            ? ThemeMode.dark
            : ThemeMode.system;
    setThemeMode(next);
  }

  void setAccent(int i) {
    accentIndex = i;
    save();
    _notify();
  }

  void setPureBlack(bool v) {
    pureBlack = v;
    save();
    _notify();
  }

  void setAnimations(bool v) {
    animations = v;
    save();
    _notify();
  }

  // ------------------------------------------------------------ 配置管理

  void selectProfile(String id) {
    if (activeProfileId == id) return;
    activeProfileId = id;
    save();
    _notify();
  }

  void updateActiveProfile(void Function(Map<String, dynamic> p) mutate, {bool persist = true}) {
    final p = activeProfile;
    if (p.isEmpty) return;
    mutate(p);
    if (persist) save();
    _notify();
  }

  void replaceProfile(Map<String, dynamic> next) {
    final idx = profiles.indexWhere((p) => p['id'] == next['id']);
    if (idx >= 0) {
      profiles[idx] = next;
    } else {
      profiles.add(next);
    }
    save();
    _notify();
  }

  Future<void> addProfile() async {
    final fresh = await FfiCore.call('config/default');
    fresh['name'] = '新网络 ${profiles.length + 1}';
    profiles.add(fresh);
    activeProfileId = fresh['id']?.toString() ?? activeProfileId;
    save();
    _notify();
  }

  Future<void> duplicateProfile(String id) async {
    final src = profiles.firstWhere((p) => p['id'] == id, orElse: () => activeProfile);
    final fresh = await FfiCore.call('config/default');
    final copy = jsonDecode(jsonEncode(src)) as Map<String, dynamic>;
    copy['id'] = fresh['id'];
    copy['instanceName'] = fresh['instanceName'];
    copy['name'] = '${src['name'] ?? '网络'} 副本';
    profiles.add(copy);
    activeProfileId = copy['id']?.toString() ?? activeProfileId;
    save();
    _notify();
  }

  Future<void> deleteProfile(String id) async {
    if (profiles.length <= 1) return;
    profiles.removeWhere((p) => p['id'] == id);
    if (activeProfileId == id) {
      activeProfileId = profiles.first['id']?.toString() ?? '';
    }
    save();
    _notify();
  }

  Future<bool> applyPreset(String presetId) async {
    try {
      final res = await FfiCore.call('config/apply_preset', {'profile': activeProfile, 'presetId': presetId});
      final next = Map<String, dynamic>.from(res['profile'] as Map);
      final idx = profiles.indexWhere((p) => p['id'] == activeProfileId);
      if (idx >= 0) profiles[idx] = next;
      save();
      _notify();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> randomizeHostname() async {
    try {
      final r = await FfiCore.call('config/random', {'kind': 'hostname'});
      updateActiveProfile((p) => p['hostname'] = r['value']);
    } catch (_) {}
  }

  Future<void> randomizeIpv4() async {
    try {
      final r = await FfiCore.call('config/random', {'kind': 'ipv4'});
      updateActiveProfile((p) => p['ipv4'] = r['value']);
    } catch (_) {}
  }

  Future<void> rotateSecureKeys() async {
    try {
      final r = await FfiCore.call('config/rotate_keys', {'profile': activeProfile});
      replaceProfile(Map<String, dynamic>.from(r['profile'] as Map));
    } catch (_) {}
  }

  Future<void> generatePortalKey() async {
    try {
      final r = await FfiCore.call('config/random', {'kind': 'keypair'});
      updateActiveProfile((p) => p['vpnPortalPrivateKey'] = r['privateKey']?.toString() ?? '');
    } catch (_) {}
  }

  Future<Map<String, dynamic>> validateProfile() async {
    try {
      return await FfiCore.call('config/validate', {'profile': activeProfile});
    } catch (e) {
      return {'errors': [e.toString()], 'warnings': []};
    }
  }

  Future<Map<String, dynamic>> buildToml() async {
    try {
      return await FfiCore.call('config/build_toml', {'profile': activeProfile});
    } catch (e) {
      return {'ok': false, 'errors': [e.toString()], 'warnings': [], 'toml': ''};
    }
  }

  // ------------------------------------------------------------ 连接与遥测

  Future<String?> connect() async {
    if (busy || vpnRunning) return null;
    lastError = null;
    _notify();
    final res = await buildToml();
    if (res['ok'] != true) {
      final errors = (res['errors'] as List?)?.map((e) => e.toString()).toList() ?? ['配置校验失败'];
      lastError = errors.join('\n');
      await addLog('error', '配置校验失败：${errors.join('；')}', source: 'app');
      _notify();
      return lastError;
    }
    final toml = res['toml']?.toString() ?? '';
    final instance = res['instanceName']?.toString() ?? '';
    if (toml.isEmpty || instance.isEmpty) {
      lastError = '生成 TOML 失败';
      _notify();
      return lastError;
    }
    try {
      final granted = await NativeBridge.ensureVpnPermission();
      if (!granted) {
        lastError = '需要授予 VPN 权限才能建立组网连接';
        _notify();
        return lastError;
      }
      final spec = buildVpnSpec(activeProfile);
      spec['disallowed'] = [packageName];
      await FfiCore.call('status/reset', {'instanceName': instance});
      telemetry = {};
      await NativeBridge.startVpn(toml: toml, instanceName: instance, specJson: jsonEncode(spec));
      vpnStatus = await NativeBridge.vpnStatus();
      await addLog('info', '正在启动网络「${activeProfile['name']}」（$instance）', source: 'app');
      _startPolling();
      _notify();
      return null;
    } catch (e) {
      lastError = '启动失败：${_humanizeError(e)}';
      await addLog('error', lastError!, source: 'app');
      _notify();
      return lastError;
    }
  }

  Future<void> disconnect() async {
    if (vpnState == 'stopped' && !vpnRunning) return;
    try {
      await NativeBridge.stopVpn();
      vpnStatus = {...vpnStatus, 'state': 'stopping'};
      _notify();
      await addLog('info', '正在断开连接', source: 'app');
    } catch (e) {
      lastError = '断开失败：${_humanizeError(e)}';
      _notify();
    }
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 1000), (_) => _tick());
    _tick();
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _tick() async {
    if (_ticking) return;
    _ticking = true;
    try {
      final st = await NativeBridge.vpnStatus();
      final prev = vpnState;
      vpnStatus = st;
      final state = st['state']?.toString() ?? 'stopped';
      if (state == 'running') {
        try {
          // 直接使用 VPN 服务线程每轮采集并缓存的上报快照，避免与原生监控并发重复调用内核。
          final cached = st['infoJson']?.toString() ?? '';
          final raw = cached.isNotEmpty ? cached : await NativeBridge.collectInfos(maxLength: 4);
          final name = st['instanceName']?.toString() ?? '';
          final summary = await FfiCore.call('status/summarize', {'raw': raw, 'instanceName': name});
          telemetry = summary;
          if (prev != 'running') {
            await addLog('info', '组网已连接，虚拟地址 ${summary['virtualIpv4Inet'] ?? '分配中'}', source: 'app');
          }
        } catch (e) {
          // 单次采集失败不清空已有数据，仅记录提示
          telemetry = {
            ...telemetry,
            'alerts': [
              ...((telemetry['alerts'] as List?) ?? const []),
              {'level': 'warn', 'message': '采集运行信息失败：${_humanizeError(e)}'},
            ],
          };
        }
      } else if (state == 'error') {
        lastError = st['error']?.toString() ?? '内核运行出错';
        if (prev != 'error') {
          await addLog('error', '连接失败：$lastError', source: 'vpn');
        }
        telemetry = {};
        _stopPolling();
      } else if (state == 'stopped') {
        if (prev == 'running' || prev == 'starting') {
          await addLog('info', '连接已断开', source: 'vpn');
        }
        final err = st['error']?.toString() ?? '';
        if (err.isNotEmpty) lastError = err;
        telemetry = {};
        _stopPolling();
      }
      _notify();
    } catch (_) {
      // 忽略单次轮询失败
    } finally {
      _ticking = false;
    }
  }

  Future<void> refreshTelemetry() async {
    await _tick();
  }

  /// 点击仪表盘按钮：连接或断开。
  Future<String?> toggleConnection() async {
    if (vpnRunning || vpnStarting) {
      await disconnect();
      return null;
    }
    return connect();
  }

  Future<void> addLog(String level, String message, {String source = 'app'}) async {
    try {
      await FfiCore.call('log/append', {'level': level, 'message': message, 'source': source});
    } catch (_) {}
  }

  Future<List<dynamic>> listLogs({int limit = 300}) async {
    try {
      final r = await FfiCore.call('log/list', {'limit': limit});
      return (r['logs'] as List?) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<void> clearLogs() async {
    try {
      await FfiCore.call('log/clear');
    } catch (_) {}
  }

  // ------------------------------------------------------------ 内核管理

  Future<void> refreshKernelInfo() async {
    try {
      kernelInfo = await NativeBridge.kernelInfo();
      _notify();
    } catch (_) {}
  }

  void setKernelManifestUrl(String url) {
    kernelManifestUrl = url.trim();
    if (kernelCheckResult != null) kernelCheckResult = null;
    kernelLastCheckError = null;
    save();
    _notify();
  }

  /// 把更新源恢复为默认的 GitHub Releases 预设地址。
  void resetKernelManifestUrlToDefault() {
    kernelManifestUrl = kDefaultKernelManifestUrl;
    kernelCheckResult = null;
    kernelMessage = null;
    kernelLastCheckError = null;
    save();
    _notify();
  }

  /// 设置 GitHub 仓库（`owner/repo` 或完整地址），更新源切到该仓库的 Releases 最新清单。
  bool setKernelGithubRepo(String repo) {
    final clean = normalizeGithubRepo(repo);
    if (clean.isEmpty) return false;
    kernelManifestUrl = githubReleaseManifestUrl(clean);
    kernelCheckResult = null;
    kernelMessage = null;
    kernelLastCheckError = null;
    save();
    _notify();
    return true;
  }

  void setKernelMirror(String id) {
    if (!kKernelMirrors.any((o) => o.value == id)) return;
    kernelMirrorId = id;
    kernelCheckResult = null;
    kernelLastCheckError = null;
    save();
    _notify();
  }

  void setKernelMirrorCustom(String prefix) {
    kernelMirrorCustom = prefix.trim();
    save();
    _notify();
  }

  void setAutoCheckKernelUpdate(bool enabled) {
    autoCheckKernelUpdate = enabled;
    _kernelTimer?.cancel();
    _kernelTimer = null;
    save();
    _notify();
    if (enabled && ready) _scheduleAutoKernelCheck();
  }

  void _scheduleAutoKernelCheck() {
    _kernelTimer?.cancel();
    _kernelTimer = Timer.periodic(const Duration(hours: 6), (_) {
      if (_disposed || !autoCheckKernelUpdate || kernelChecking) return;
      checkKernelUpdate(silent: true);
    });
    Timer(const Duration(milliseconds: 1600), () {
      if (_disposed || !autoCheckKernelUpdate || kernelChecking) return;
      checkKernelUpdate(silent: true);
    });
  }

  Future<void> checkKernelUpdate({bool silent = false}) async {
    if (kernelChecking) return;
    if (silent) {
      kernelSilentChecking = true;
    } else {
      kernelBusy = true;
      kernelStageText = '正在拉取更新清单…';
      kernelProgress = 0;
      kernelMessage = null;
      kernelCheckResult = null;
    }
    _notify();
    try {
      if (kernelManifestUrl.trim().isEmpty) {
        throw Exception('请先选择或填写内核更新清单地址');
      }
      final res = await KernelUpdateService.checkManifest(
        url: kernelManifestUrl,
        currentVersion: effectiveKernelVersion,
        appVersion: appVersion,
        deviceAbi: deviceAbi,
        mirrorId: kernelMirrorId,
        customPrefix: kernelMirrorCustom,
      );
      kernelCheckResult = res;
      kernelLastCheckAt = DateTime.now();
      kernelLastCheckError = null;
      kernelLastCheckSource = res['_source']?.toString();
      final compatible = res['compatible'] == true;
      final newer = res['isNewer'] == true;
      final manifest = res['manifest'] as Map?;
      final latest = manifest?['version']?.toString() ?? '';
      if (!compatible) {
        kernelMessage = '清单不兼容：${res['reason'] ?? '未知原因'}';
      } else if (!newer) {
        final cur = effectiveKernelVersion;
        kernelMessage = (latest.isNotEmpty && isSameKernelVersion(latest, cur))
            ? '已是最新版本（当前与清单均为 v$latest）'
            : '已是最新版本（当前 v$cur，清单 v$latest）';
        if (silent) {
          await addLog('info', '内核检查完成：当前 v$cur 已是最新（清单 v$latest）', source: 'kernel');
        }
      } else {
        kernelMessage = '发现新版本 $latest（当前 v$effectiveKernelVersion）';
        if (silent) {
          await addLog('info', '自动检测到新内核 v$latest（当前 v$effectiveKernelVersion），可前往设置安装', source: 'kernel');
        }
      }
    } catch (e) {
      final msg = e is KernelManifestNotFoundException ? e.message : _humanizeError(e);
      kernelLastCheckAt = DateTime.now();
      kernelLastCheckError = msg;
      if (silent) {
        await addLog('warn', '自动检查内核更新失败：$msg', source: 'kernel');
      } else {
        kernelMessage = '检查更新失败：$msg';
      }
    } finally {
      kernelBusy = false;
      kernelSilentChecking = false;
      kernelStageText = '';
      _notify();
    }
  }

  Future<void> installKernelUpdate() async {
    if (kernelChecking) return;
    final res = kernelCheckResult;
    if (res == null || res['compatible'] != true) {
      kernelMessage = '当前没有可安装的兼容内核';
      _notify();
      return;
    }
    final manifest = Map<String, dynamic>.from(res['manifest'] as Map);
    kernelBusy = true;
    kernelMessage = null;
    kernelProgress = 0;
    kernelStageText = '准备下载…';
    _notify();
    try {
      final cacheDir = paths['cacheDir']?.toString() ?? Directory.systemTemp.path;
      var sourceHost = '';
      final out = await KernelUpdateService.downloadVerifyInstall(
        manifest: manifest,
        deviceAbi: deviceAbi,
        cacheDir: cacheDir,
        mirrorId: kernelMirrorId,
        customPrefix: kernelMirrorCustom,
        onSourceChanged: (candidate) {
          sourceHost = Uri.tryParse(candidate)?.host ?? '';
          kernelStageText = sourceHost.isEmpty ? '准备下载…' : '连接 $sourceHost …';
          _notify();
        },
        onProgress: (received, total) {
          kernelProgress = total > 0 ? (received / total).clamp(0.0, 1.0) : 0;
          final via = sourceHost.isEmpty ? '' : '（$sourceHost）';
          kernelStageText = total > 0
              ? '下载中$via ${_fmtBytes(received)} / ${_fmtBytes(total)}'
              : '下载中$via ${_fmtBytes(received)}';
          _notify();
        },
      );
      kernelStageText = '校验通过，已安装到应用数据目录';
      kernelInfo = Map<String, dynamic>.from(out['staged'] as Map);
      kernelNeedsRestart = true;
      kernelMessage = '内核 ${manifest['version']} 已安装，重启 App 后生效';
      kernelCheckResult = null;
      kernelLastCheckError = null;
      final host = Uri.tryParse(out['source']?.toString() ?? '')?.host ?? '未知来源';
      await addLog('info', '已安装独立内核 ${manifest['version']}（来源 $host，SHA-256 校验通过），等待重启生效', source: 'kernel');
    } catch (e) {
      kernelMessage = '安装失败：${_humanizeError(e)}';
      await addLog('error', kernelMessage!, source: 'kernel');
    } finally {
      kernelBusy = false;
      kernelStageText = '';
      _notify();
    }
  }

  /// 从已下载到本地的文件安装内核（用于先把 manifest / .so 放到设备上的调试场景）。
  Future<void> installKernelFromFile({required String path, required String version, String sha256 = ''}) async {
    if (kernelBusy) return;
    kernelBusy = true;
    kernelMessage = null;
    kernelStageText = '校验本地内核文件…';
    _notify();
    try {
      final validate = await FfiCore.call('kernel/validate_artifact', {
        'path': path,
        'expectedSha256': sha256,
        'deviceAbi': deviceAbi,
      });
      if (validate['ok'] != true) {
        final errs = (validate['errors'] as List?)?.map((e) => e.toString()).join('；') ?? '校验失败';
        throw Exception(errs);
      }
      kernelInfo = await NativeBridge.stageKernel(version, path);
      kernelNeedsRestart = true;
      kernelMessage = '内核 $version 已安装，重启 App 后生效';
    } catch (e) {
      kernelMessage = '安装失败：${_humanizeError(e)}';
    } finally {
      kernelBusy = false;
      kernelStageText = '';
      _notify();
    }
  }

  Future<void> clearKernelUpdate() async {
    try {
      kernelInfo = await NativeBridge.clearKernelUpdate();
      kernelNeedsRestart = true;
      kernelMessage = '已移除独立更新内核，重启 App 后将回退到内置版本 ${kernelInfo['bundledVersion'] ?? ''}';
      kernelCheckResult = null;
      await addLog('warn', '已移除独立内核更新，等待重启回退内置内核', source: 'kernel');
    } catch (e) {
      kernelMessage = '清除失败：${_humanizeError(e)}';
    }
    _notify();
  }

  Future<void> restartApp() async {
    if (vpnRunning || vpnStarting) {
      await disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    await NativeBridge.restartApp();
  }

  // ------------------------------------------------------------ 导入导出

  String exportConfigJson() {
    final data = {
      'app': 'TierPulse',
      'schema': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'activeProfileId': activeProfileId,
      'profiles': profiles,
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  Future<int> importConfigJson(String text) async {
    final decoded = jsonDecode(text);
    List<dynamic> incoming;
    if (decoded is Map && decoded['profiles'] is List) {
      incoming = decoded['profiles'] as List;
    } else if (decoded is List) {
      incoming = decoded;
    } else if (decoded is Map && decoded['networkName'] != null) {
      incoming = [decoded];
    } else {
      throw Exception('不是有效的 TierPulse 配置 JSON');
    }
    var count = 0;
    for (final item in incoming) {
      if (item is! Map) continue;
      Map<String, dynamic> p;
      try {
        p = await FfiCore.call('config/normalize', {'profile': Map<String, dynamic>.from(item)});
      } catch (_) {
        continue;
      }
      if (profiles.any((e) => e['id'] == p['id'])) {
        final fresh = await FfiCore.call('config/default');
        p['id'] = fresh['id'];
        p['instanceName'] = fresh['instanceName'];
      }
      profiles.add(p);
      count++;
    }
    if (count == 0) throw Exception('没有可导入的有效配置');
    save();
    _notify();
    return count;
  }

  Future<void> resetAll() async {
    _stopPolling();
    try {
      final f = File(_stateFile);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    final fresh = await FfiCore.call('config/default');
    profiles = [fresh];
    activeProfileId = fresh['id']?.toString() ?? '';
    themeMode = ThemeMode.system;
    accentIndex = 0;
    pureBlack = false;
    animations = true;
    kernelManifestUrl = kDefaultKernelManifestUrl;
    kernelMirrorId = 'auto';
    kernelMirrorCustom = '';
    autoCheckKernelUpdate = true;
    kernelCheckResult = null;
    kernelLastCheckAt = null;
    kernelLastCheckSource = null;
    kernelLastCheckError = null;
    kernelMessage = null;
    save();
    _notify();
  }

  String _humanizeError(Object e) {
    var s = e.toString();
    if (s.startsWith('PlatformException(')) {
      final m = RegExp(r'message: (.*?)(, details:|\))').firstMatch(s);
      if (m != null) s = m.group(1) ?? s;
    }
    if (s.startsWith('Exception: ')) s = s.substring('Exception: '.length);
    return s;
  }

  @override
  void dispose() {
    _disposed = true;
    _stopPolling();
    _kernelTimer?.cancel();
    _saveTimer?.cancel();
    super.dispose();
  }
}

String _fmtBytes(num bytes) {
  final b = bytes.toDouble();
  if (b < 1024) return '${b.toStringAsFixed(0)} B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / 1048576).toStringAsFixed(2)} MB';
  return '${(b / 1073741824).toStringAsFixed(2)} GB';
}
