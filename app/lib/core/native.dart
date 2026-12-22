import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'ffi_core.dart';
import 'kernel_source.dart';

/// Kotlin 侧 MethodChannel（tierpulse/native）的 Dart 封装。
class NativeBridge {
  static const MethodChannel _ch = MethodChannel('tierpulse/native');

  static Future<Map<String, dynamic>> appInfo() async =>
      Map<String, dynamic>.from(await _ch.invokeMethod('appInfo') ?? {});

  static Future<Map<String, dynamic>> appPaths() async =>
      Map<String, dynamic>.from(await _ch.invokeMethod('appPaths') ?? {});

  static Future<String> deviceAbi() async => (await _ch.invokeMethod<String>('getDeviceAbi')) ?? 'arm64-v8a';

  static Future<bool> ensureVpnPermission() async => (await _ch.invokeMethod<bool>('ensureVpnPermission')) ?? false;

  static Future<bool> startVpn({required String toml, required String instanceName, required String specJson}) async =>
      (await _ch.invokeMethod<bool>('startVpn', {
        'toml': toml,
        'instanceName': instanceName,
        'specJson': specJson,
      })) ?? false;

  static Future<bool> stopVpn() async => (await _ch.invokeMethod<bool>('stopVpn')) ?? false;

  static Future<Map<String, dynamic>> vpnStatus() async =>
      Map<String, dynamic>.from(await _ch.invokeMethod('vpnStatus') ?? {});

  static Future<String> collectInfos({int maxLength = 8}) async =>
      (await _ch.invokeMethod<String>('collectInfos', {'maxLength': maxLength})) ?? '';

  static Future<String> listInstances({int maxLength = 8}) async =>
      (await _ch.invokeMethod<String>('listInstances', {'maxLength': maxLength})) ?? '';

  static Future<Map<String, dynamic>> callKernelRpc({
    required String serviceName,
    required String methodName,
    String? domainName,
    required String payloadJson,
  }) async =>
      Map<String, dynamic>.from(await _ch.invokeMethod('callKernelRpc', {
        'serviceName': serviceName,
        'methodName': methodName,
        'domainName': domainName,
        'payloadJson': payloadJson,
      }) ?? {});

  static Future<Map<String, dynamic>> kernelTest() async =>
      Map<String, dynamic>.from(await _ch.invokeMethod('kernelTest') ?? {});

  static Future<Map<String, dynamic>> kernelInfo() async =>
      Map<String, dynamic>.from(await _ch.invokeMethod('kernelInfo') ?? {});

  static Future<Map<String, dynamic>> stageKernel(String version, String path) async =>
      Map<String, dynamic>.from(await _ch.invokeMethod('stageKernel', {'version': version, 'path': path}) ?? {});

  static Future<Map<String, dynamic>> clearKernelUpdate() async =>
      Map<String, dynamic>.from(await _ch.invokeMethod('clearKernelUpdate') ?? {});

  static Future<void> restartApp() async {
    await _ch.invokeMethod('restartApp');
  }
}

/// 内核独立更新：下载更新清单、下载内核二进制、调用 Rust 校验、交给 Kotlin 安装。
///
/// 所有 GitHub 地址都会按用户选择的加速源展开为若干候选地址（镜像优先、直连兜底），
/// 依次尝试直到成功；内核文件无论来自哪个源都必须通过清单中的 SHA-256 校验。
/// 更新清单不存在（HTTP 404）时抛出，便于界面给出可操作的提示。
class KernelManifestNotFoundException implements Exception {
  KernelManifestNotFoundException(this.message);
  final String message;
  @override
  String toString() => message;
}

class _HttpStatusException implements Exception {
  _HttpStatusException(this.status);
  final int status;
  @override
  String toString() => 'HTTP $status';
}

class KernelUpdateService {
  /// 把底层网络异常收敛成用户能看懂的一句话。
  static String _friendlyError(Object e) {
    if (e is _HttpStatusException) {
      if (e.status == 404) return 'HTTP 404（文件不存在）';
      if (e.status == 403) return 'HTTP 403（访问被拒绝）';
      if (e.status == 429) return 'HTTP 429（请求过多）';
      if (e.status >= 500) return 'HTTP ${e.status}（服务端异常）';
      return 'HTTP ${e.status}';
    }
    if (e is TimeoutException) return '连接超时';
    if (e is HandshakeException) return 'TLS 握手失败';
    if (e is SocketException) {
      final raw = '${e.message} ${e.osError?.message ?? ''}';
      if (raw.contains('Failed host lookup') || raw.contains('No address associated') || raw.toLowerCase().contains('nodename nor servname')) {
        return '域名无法解析';
      }
      if (raw.contains('Connection refused')) return '连接被拒绝';
      if (raw.contains('Network is unreachable')) return '网络不可达';
      if (raw.contains('Connection reset')) return '连接被重置';
      if (raw.contains('timed out')) return '连接超时';
      return '网络错误';
    }
    var msg = e.toString();
    if (msg.startsWith('Exception: ')) msg = msg.substring('Exception: '.length);
    return msg;
  }

  static Future<String> _fetchText(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || url.trim().isEmpty) {
      throw Exception('更新源地址为空');
    }
    if (uri.scheme == 'file' || uri.scheme.isEmpty) {
      final f = File(uri.scheme == 'file' ? uri.toFilePath() : url.trim());
      if (!await f.exists()) throw Exception('更新清单文件不存在');
      return await f.readAsString();
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw Exception('更新源仅支持 http / https / file');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 20));
      req.headers.set(HttpHeaders.userAgentHeader, 'TierPulse-KernelUpdater/1.0');
      req.headers.set(HttpHeaders.acceptHeader, 'application/json, */*');
      final resp = await req.close().timeout(const Duration(seconds: 30));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200 && resp.statusCode != 206) {
        throw _HttpStatusException(resp.statusCode);
      }
      return body;
    } finally {
      client.close(force: true);
    }
  }

  /// 拉取更新清单并交给 Rust 解析/兼容性检查。
  ///
  /// 返回 Rust 的结果 Map，并附加 `_source`（实际成功的地址）与 `_tried`（尝试过的地址数）。
  static Future<Map<String, dynamic>> checkManifest({
    required String url,
    required String currentVersion,
    required String appVersion,
    required String deviceAbi,
    String mirrorId = 'auto',
    String customPrefix = '',
  }) async {
    final candidates = kernelUrlCandidates(url, mirrorId, customPrefix);
    final errors = <String>[];
    var allNotFound = true;
    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      try {
        final text = await _fetchText(candidate);
        final res = await FfiCore.call('kernel/parse_manifest', {
          'text': text,
          'currentVersion': currentVersion,
          'appVersion': appVersion,
          'deviceAbi': deviceAbi,
        });
        res['_source'] = candidate;
        res['_tried'] = i + 1;
        return res;
      } catch (e) {
        if (e is! _HttpStatusException || e.status != 404) allNotFound = false;
        errors.add(_shortError(candidate, e));
      }
    }
    if (allNotFound) {
      final repo = githubRepoFromManifestUrl(url);
      final isGithub = isGithubReleaseManifestUrl(url);
      throw KernelManifestNotFoundException(
        isGithub
            ? '仓库 $repo 的最新 Release 中没有找到 kernel-manifest.json（HTTP 404）。请确认该仓库已发布包含内核清单的 Release，或点“更换仓库”填写实际仓库 / 切换到“自定义地址”。'
            : '该地址返回 HTTP 404，请检查更新清单地址是否填写正确。',
      );
    }
    throw Exception('全部 ${candidates.length} 个更新源均失败：${errors.join('；')}');
  }

  /// 下载内核到缓存目录 -> Rust 校验 SHA-256/ELF/JNI 符号 -> Kotlin 安装到 filesDir/kernel。
  ///
  /// 按加速源候选列表依次尝试；某个源下载失败或校验不通过都会切换到下一个候选地址。
  static Future<Map<String, dynamic>> downloadVerifyInstall({
    required Map<String, dynamic> manifest,
    required String deviceAbi,
    required String cacheDir,
    required void Function(int received, int total) onProgress,
    String mirrorId = 'auto',
    String customPrefix = '',
    void Function(String source)? onSourceChanged,
  }) async {
    final rawUrl = (manifest['url'] as String? ?? '').trim();
    final sha = (manifest['sha256'] as String? ?? '').trim().toLowerCase();
    final version = (manifest['version'] as String? ?? '').trim();
    final parsed = Uri.tryParse(rawUrl);
    if (parsed == null || (parsed.scheme != 'http' && parsed.scheme != 'https')) {
      throw Exception('清单中的下载地址无效');
    }
    if (version.isEmpty || sha.isEmpty) {
      throw Exception('清单缺少版本号或 SHA-256');
    }
    final candidates = kernelUrlCandidates(rawUrl, mirrorId, customPrefix);
    final errors = <String>[];
    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      onSourceChanged?.call(candidate);
      final temp = File('$cacheDir/kernel_update_${DateTime.now().millisecondsSinceEpoch}_$i.so');
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
      try {
        final uri = Uri.parse(candidate);
        final req = await client.getUrl(uri).timeout(const Duration(seconds: 25));
        req.headers.set(HttpHeaders.userAgentHeader, 'TierPulse-KernelUpdater/1.0');
        final resp = await req.close().timeout(const Duration(seconds: 30));
        if (resp.statusCode != 200 && resp.statusCode != 206) {
          throw _HttpStatusException(resp.statusCode);
        }
        final total = resp.contentLength > 0 ? resp.contentLength : (manifest['size'] as int? ?? 0);
        final sink = temp.openWrite();
        var received = 0;
        var lastTick = DateTime.now().millisecondsSinceEpoch;
        try {
          await for (final chunk in resp.timeout(const Duration(seconds: 45))) {
            sink.add(chunk);
            received += chunk.length;
            final now = DateTime.now().millisecondsSinceEpoch;
            if (now - lastTick > 120) {
              lastTick = now;
              onProgress(received, total);
            }
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        onProgress(received, total > 0 ? total : received);

        final validate = await FfiCore.call('kernel/validate_artifact', {
          'path': temp.path,
          'expectedSha256': sha,
          'deviceAbi': deviceAbi,
        });
        if (validate['ok'] != true) {
          final detail = (validate['errors'] as List?)?.map((e) => e.toString()).join('；') ?? '校验失败';
          throw Exception('内核校验未通过：$detail');
        }
        final staged = await NativeBridge.stageKernel(version, temp.path);
        return {
          'staged': staged,
          'validation': validate,
          'size': received,
          'source': candidate,
          'tried': i + 1,
        };
      } catch (e) {
        errors.add(_shortError(candidate, e));
      } finally {
        client.close(force: true);
        try {
          if (await temp.exists()) await temp.delete();
        } catch (_) {}
      }
    }
    throw Exception('全部 ${candidates.length} 个下载源均失败：${errors.join('；')}');
  }

  static String _shortError(String url, Object e) {
    final host = Uri.tryParse(url)?.host ?? url;
    final label = host == 'github.com' ? 'GitHub 直连' : host;
    return '$label：${_friendlyError(e)}';
  }
}
