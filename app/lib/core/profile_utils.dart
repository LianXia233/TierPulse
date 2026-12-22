/// 对来自 Rust 的 Profile JSON 做安全、就地可变的访问辅助。
library;

List<dynamic> ensureRawList(Map<String, dynamic> p, String key) {
  final v = p[key];
  if (v is List) return v;
  final l = <dynamic>[];
  p[key] = l;
  return l;
}

List<String> readStringList(dynamic container, String key) {
  if (container is! Map) return const [];
  final v = container[key];
  if (v is! List) return const [];
  return v.map((e) => e?.toString() ?? '').where((e) => e.isNotEmpty).toList();
}

void writeStringList(Map<String, dynamic> p, String key, List<String> values) {
  p[key] = values.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
}

Map<String, dynamic> ensureMap(Map<String, dynamic> p, String key) {
  final v = p[key];
  if (v is Map<String, dynamic>) return v;
  final m = <String, dynamic>{};
  if (v is Map) m.addAll(Map<String, dynamic>.from(v));
  p[key] = m;
  return m;
}

/// 返回与原始 JSON 数组共享底层存储的 Map 列表视图，支持 add/remove。
List<Map<String, dynamic>> ensureMapList(Map<String, dynamic> p, String key) {
  final raw = ensureRawList(p, key);
  for (var i = 0; i < raw.length; i++) {
    final e = raw[i];
    if (e is Map<String, dynamic>) continue;
    if (e is Map) raw[i] = Map<String, dynamic>.from(e);
  }
  return raw.cast<Map<String, dynamic>>();
}

List<String> readStringListField(Map<String, dynamic> container, String key) => readStringList(container, key);