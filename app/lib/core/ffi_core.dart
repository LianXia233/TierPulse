import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

/// Rust 核心返回的业务错误。
class CoreException implements Exception {
  CoreException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

typedef _NativeCall = Pointer<Uint8> Function(Pointer<Uint8>);
typedef _DartCall = Pointer<Uint8> Function(Pointer<Uint8>);
typedef _NativeFree = Void Function(Pointer<Uint8>);
typedef _DartFree = void Function(Pointer<Uint8>);
typedef _NativeMalloc = Pointer<Uint8> Function(IntPtr);
typedef _DartMalloc = Pointer<Uint8> Function(int);
typedef _NativeLibcFree = Void Function(Pointer<Uint8>);
typedef _DartLibcFree = void Function(Pointer<Uint8>);
typedef _NativeAbi = Uint32 Function();
typedef _DartAbi = int Function();

/// Rust/Tokio 核心（libtierpulse_core.so）的 JSON FFI 客户端。
///
/// 通过 tp_call / tp_free 收发 JSON，不依赖任何第三方 Flutter 插件。
class FfiCore {
  static bool _ready = false;
  static late _DartCall _tpCall;
  static late _DartFree _tpFree;
  static late _DartMalloc _malloc;
  static late _DartLibcFree _free;
  static int abiVersion = 0;

  static void init() {
    if (_ready) return;
    final core = DynamicLibrary.open('libtierpulse_core.so');
    _tpCall = core.lookupFunction<_NativeCall, _DartCall>('tp_call');
    _tpFree = core.lookupFunction<_NativeFree, _DartFree>('tp_free');
    final abi = core.lookupFunction<_NativeAbi, _DartAbi>('tp_abi_version')();
    abiVersion = abi;
    final libc = DynamicLibrary.open('libc.so');
    _malloc = libc.lookupFunction<_NativeMalloc, _DartMalloc>('malloc');
    _free = libc.lookupFunction<_NativeLibcFree, _DartLibcFree>('free');
    if (abi != 1) {
      throw StateError('tierpulse_core FFI ABI 不兼容：$abi（需要 1）');
    }
    _ready = true;
  }

  static bool get isReady => _ready;

  /// 调用 Rust 核心方法；返回 data 字段（Map），业务失败抛出 [CoreException]。
  static Future<Map<String, dynamic>> call(String method, [Map<String, dynamic>? params]) async {
    init();
    final request = jsonEncode({'method': method, 'params': params ?? <String, dynamic>{}});
    final reqBytes = Uint8List.fromList(utf8.encode(request));
    final reqPtr = _malloc(reqBytes.length + 1);
    if (reqPtr == nullptr) {
      throw CoreException('oom', '无法分配请求内存');
    }
    Pointer<Uint8>? respPtr;
    try {
      for (var i = 0; i < reqBytes.length; i++) {
        reqPtr[i] = reqBytes[i];
      }
      reqPtr[reqBytes.length] = 0;
      respPtr = _tpCall(reqPtr);
    } finally {
      _free(reqPtr);
    }
    if (respPtr == nullptr) {
      throw CoreException('ffi', 'Rust 核心返回空指针');
    }
    try {
      var len = 0;
      while (respPtr[len] != 0) {
        len++;
      }
      final out = Uint8List(len);
      for (var i = 0; i < len; i++) {
        out[i] = respPtr[i];
      }
      final decoded = jsonDecode(utf8.decode(out)) as Map<String, dynamic>;
      if (decoded['ok'] == true) {
        final data = decoded['data'];
        if (data is Map<String, dynamic>) return data;
        return {'value': data};
      }
      final error = decoded['error'];
      if (error is Map) {
        throw CoreException(error['code']?.toString() ?? 'error', error['message']?.toString() ?? '核心调用失败');
      }
      throw CoreException('error', '核心返回未知错误');
    } on CoreException {
      rethrow;
    } catch (e) {
      throw CoreException('decode', '解析核心响应失败: $e');
    } finally {
      _tpFree(respPtr);
    }
  }

  /// 便捷读取：失败时返回 null。
  static Future<Map<String, dynamic>?> tryCall(String method, [Map<String, dynamic>? params]) async {
    try {
      return await call(method, params);
    } catch (_) {
      return null;
    }
  }
}