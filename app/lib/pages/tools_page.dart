import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/ffi_core.dart';
import '../core/labels.dart';
import '../core/native.dart';
import '../form_kit.dart';
import '../gen_kit.dart';
import '../main.dart';
import '../page_kit.dart';
import '../theme.dart';
import '../widgets.dart';
import 'preset_sheet.dart';

class ToolMeta {
  const ToolMeta(this.kind, this.icon, this.color, this.desc, this.short);
  final String kind;
  final IconData icon;
  final Color color;
  final String desc;
  final String short;
}

const List<ToolMeta> kToolEntries = [
  ToolMeta('toml', Icons.description_rounded, Color(0xFF5E5CE6), '查看 Rust 核心生成的完整 EasyTier 配置', '完整内核配置'),
  ToolMeta('audit', Icons.fact_check_rounded, Color(0xFFFF8D28), '逐项校验当前配置，列出错误与优化建议', '错误与建议'),
  ToolMeta('logs', Icons.terminal_rounded, Color(0xFFCB30E0), '查看内核与 App 的运行日志，支持等级筛选', '内核 + App'),
  ToolMeta('kerneltest', Icons.memory_rounded, Color(0xFF8E8E93), '验证内核动态库加载、符号与最小配置解析', '加载与符号'),
  ToolMeta('rpc', Icons.api_rounded, Color(0xFF00C7BE), '直接调用 EasyTier 内核 JSON-RPC 管理接口', 'JSON-RPC 调试'),
  ToolMeta('presets', Icons.auto_awesome_rounded, Color(0xFFFF2D55), '家庭 / 办公 / 游戏 / 出口 / 局域网 / 共享节点', '一键套用'),
];

String _descFor(String kind) => kToolEntries.firstWhere((t) => t.kind == kind, orElse: () => kToolEntries.first).desc;

class ToolsPage extends StatelessWidget {
  const ToolsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          const PmPageHeader(title: '工具箱', subtitle: '配置预览、体检与运行日志'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kPagePadding),
            child: Column(
              children: [
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: kToolEntries.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.92,
                  ),
                  itemBuilder: (context, i) {
                    final t = kToolEntries[i];
                    return PmCard(
                      padding: const EdgeInsets.all(12),
                      radius: 18,
                      onTap: () {
                        if (t.kind == 'presets') {
                          showPresetSheet(context);
                        } else {
                          Navigator.of(context).push(MaterialPageRoute(builder: (_) => ToolDetailPage(kind: t.kind)));
                        }
                      },
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          PmIconBadge(t.icon, color: t.color, size: 36, radius: 11),
                          const SizedBox(height: 7),
                          Text(
                            kToolTitles[t.kind] ?? t.kind,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall?.copyWith(fontWeight: FontWeight.w600, fontSize: 12),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            t.short,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall?.copyWith(fontSize: 9.5, color: context.pm.muted),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 14),
                PmCard(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Row(
                    children: [
                      PmIconBadge(Icons.memory_rounded, color: const Color(0xFF5E5CE6), size: 34, radius: 11),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Rust 核心引擎', style: context.text.titleSmall?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text('配置生成、校验、遥测汇总与内核校验均由 libtierpulse_core.so（Rust + Tokio 运行时）完成。', style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: context.pm.muted, height: 1.4)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ToolDetailPage extends StatelessWidget {
  const ToolDetailPage({super.key, required this.kind});
  final String kind;

  @override
  Widget build(BuildContext context) {
    final title = kToolTitles[kind] ?? '工具';
    final body = switch (kind) {
      'toml' => const _TomlTool(),
      'logs' => const _LogsTool(),
      'rpc' => const _RpcTool(),
      'audit' => const _AuditTool(),
      'kerneltest' => const _KernelTestTool(),
      'presets' => const _PresetsTool(),
      _ => const TpEmptyBox('未知工具'),
    };
    return Scaffold(
      backgroundColor: context.pm.page,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 30),
          children: [
            PmPageHeader(title: title, subtitle: _descFor(kind), subtitleMaxLines: 2, showBack: true, titleFontSize: 26),
            Padding(padding: const EdgeInsets.symmetric(horizontal: kPagePadding), child: body),
          ],
        ),
      ),
    );
  }
}

class _CodeBox extends StatelessWidget {
  const _CodeBox({required this.text, this.copyLabel = '复制', this.maxLines = 600});
  final String text;
  final String copyLabel;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: ShapeDecoration(
            color: pm.block,
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pm.inset)),
          ),
          child: SelectableText(text, maxLines: maxLines, style: context.text.bodySmall?.copyWith(fontFamily: 'monospace', fontSize: 11.8, height: 1.55)),
        ),
        const SizedBox(height: 10),
        PmPrimaryButton(label: copyLabel, icon: Icons.copy_rounded, onPressed: text.isEmpty ? null : () => tpCopy(context, text)),
      ],
    );
  }
}

// ------------------------------------------------------------------ TOML 预览

class _TomlTool extends StatefulWidget {
  const _TomlTool();

  @override
  State<_TomlTool> createState() => _TomlToolState();
}

class _TomlToolState extends State<_TomlTool> {
  bool _loaded = false;
  bool _busy = false;
  bool _redacted = false;
  Map<String, dynamic>? _res;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final store = AppScope.of(context);
    setState(() => _busy = true);
    final res = await store.buildToml();
    if (!mounted) return;
    setState(() {
      _res = res;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final res = _res;
    final errors = ((res?['errors'] as List?) ?? const []).map((e) => e.toString()).toList();
    final warnings = ((res?['warnings'] as List?) ?? const []).map((e) => e.toString()).toList();
    final redactedToml = res?['redactedToml']?.toString() ?? '';
    final fullToml = res?['toml']?.toString() ?? '';
    final text = _redacted ? (redactedToml.isNotEmpty ? redactedToml : fullToml) : (fullToml.isNotEmpty ? fullToml : redactedToml);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PmCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('当前配置：${res?['instanceName'] ?? '--'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text('内核 ABI：${res?['kernelAbi'] ?? 'easytier-android-jni-v1'}', style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted)),
                      ],
                    ),
                  ),
                  PmPill(label: res?['ok'] == true ? '配置有效' : '存在错误', color: res?['ok'] == true ? pm.ok : pm.warn, dense: true),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _MiniToggle(label: '脱敏显示', icon: Icons.visibility_off_rounded, selected: _redacted, onTap: () => setState(() => _redacted = true))),
                  const SizedBox(width: 8),
                  Expanded(child: _MiniToggle(label: '完整配置', icon: Icons.visibility_rounded, selected: !_redacted, onTap: () => setState(() => _redacted = false))),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: '重新生成',
                    child: PmPressable(
                      onTap: _busy ? null : _refresh,
                      child: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: ShapeDecoration(color: context.scheme.primary.withValues(alpha: 0.12), shape: const CircleBorder()),
                        child: _busy
                            ? SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: context.scheme.primary))
                            : Icon(Icons.refresh_rounded, size: 18, color: context.scheme.primary),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (errors.isNotEmpty) ...[
          const SizedBox(height: 10),
          TpNotice(errors.join('\n'), icon: Icons.error_outline_rounded, color: pm.warn,),
        ],
        if (warnings.isNotEmpty) ...[
          const SizedBox(height: 10),
          TpNotice(warnings.join('\n'), icon: Icons.warning_amber_rounded, color: const Color(0xFFE08A1E)),
        ],
        const SizedBox(height: 10),
        if (!_redacted) TpNotice('完整配置包含网络密钥与私钥等敏感信息，请勿公开分享。', icon: Icons.lock_open_rounded, color: const Color(0xFFE08A1E)),
        _CodeBox(text: text.isEmpty ? '（当前配置无法生成，请先修复上方错误）' : text, copyLabel: '复制${_redacted ? '脱敏' : '完整'} TOML', maxLines: 2000),
      ],
    );
  }
}

class _MiniToggle extends StatelessWidget {
  const _MiniToggle({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = selected ? context.scheme.primary : context.pm.muted;
    return PmPressable(
      scale: 0.97,
      onTap: onTap,
      child: AnimatedContainer(
        duration: kFast,
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
        decoration: ShapeDecoration(
          color: selected ? context.scheme.primary.withValues(alpha: context.isDark ? 0.2 : 0.1) : context.pm.block,
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? context.scheme.primary.withValues(alpha: 0.5) : Colors.transparent)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: c),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c)),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ 运行日志

class _LogsTool extends StatefulWidget {
  const _LogsTool();

  @override
  State<_LogsTool> createState() => _LogsToolState();
}

class _LogsToolState extends State<_LogsTool> {
  bool _loaded = false;
  bool _busy = false;
  String _level = 'all';
  List<Map<String, dynamic>> _entries = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final store = AppScope.of(context);
    setState(() => _busy = true);
    try {
      final list = await store.listLogs(limit: 300);
      if (!mounted) return;
      setState(() {
        _entries = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      });
    } catch (_) {
      if (mounted) setState(() => _entries = []);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    final store = AppScope.of(context);
    await store.clearLogs();
    if (mounted) pmToast(context, '日志已清空');
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final filtered = _level == 'all' ? _entries : _entries.where((e) => (e['level']?.toString() ?? 'info') == _level).toList();
    final shown = filtered.reversed.toList();
    final counts = <String, int>{};
    for (final e in _entries) {
      final l = e['level']?.toString() ?? 'info';
      counts[l] = (counts[l] ?? 0) + 1;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PmCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              PmIconBadge(Icons.terminal_rounded, color: const Color(0xFFCB30E0), size: 36, radius: 11),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('共 ${_entries.length} 条日志', style: context.text.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text('错误 ${counts['error'] ?? 0} · 警告 ${counts['warn'] ?? 0} · 信息 ${(counts['info'] ?? 0) + (counts['debug'] ?? 0)}', style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted)),
                  ],
                ),
              ),
              IconButton(visualDensity: VisualDensity.compact, tooltip: '刷新', icon: _busy ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: context.scheme.primary)) : Icon(Icons.refresh_rounded, size: 20, color: context.scheme.primary), onPressed: _busy ? null : _refresh),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '清空日志',
                icon: Icon(Icons.delete_sweep_outlined, size: 20, color: _entries.isEmpty ? pm.muted.withValues(alpha: 0.4) : pm.warn),
                onPressed: _entries.isEmpty ? null : () => confirmDialog(context, title: '清空日志', message: '确定清空全部 ${_entries.length} 条运行日志吗？此操作不可撤销。', confirmLabel: '清空', destructive: true, onConfirm: _clear),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final item in const [('all', '全部', Icons.apps_rounded), ('info', '信息', Icons.bolt_rounded), ('warn', '警告', Icons.warning_amber_rounded), ('error', '错误', Icons.error_outline_rounded), ('debug', '调试', Icons.bug_report_outlined)])
              PmPressable(
                scale: 0.95,
                onTap: () => setState(() => _level = item.$1),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: ShapeDecoration(
                    color: _level == item.$1 ? context.scheme.primary.withValues(alpha: context.isDark ? 0.22 : 0.11) : pm.block,
                    shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(11), side: BorderSide(color: _level == item.$1 ? context.scheme.primary.withValues(alpha: 0.5) : Colors.transparent)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(item.$3, size: 14, color: _level == item.$1 ? context.scheme.primary : pm.muted),
                      const SizedBox(width: 5),
                      Text('${item.$2} ${item.$1 == 'all' ? _entries.length : (counts[item.$1] ?? 0)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _level == item.$1 ? context.scheme.primary : pm.muted)),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (shown.isEmpty)
          const TpEmptyBox('暂无符合条件的日志。')
        else
          PmCard(
            padding: const EdgeInsets.fromLTRB(13, 4, 13, 4),
            child: Column(
              children: [
                for (final e in shown.take(200)) _ToolLogTile(entry: e),
              ],
            ),
          ),
      ],
    );
  }
}

class _ToolLogTile extends StatelessWidget {
  const _ToolLogTile({required this.entry});
  final Map<String, dynamic> entry;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final level = entry['level']?.toString() ?? 'info';
    final color = level == 'error' ? pm.warn : (level == 'warn' ? const Color(0xFFE08A1E) : (level == 'debug' ? pm.muted : context.scheme.primary));
    final icon = level == 'error' ? Icons.error_outline_rounded : (level == 'warn' ? Icons.warning_amber_rounded : (level == 'debug' ? Icons.bug_report_outlined : Icons.bolt_rounded));
    final ts = (entry['ts'] as num?)?.toInt() ?? 0;
    final dt = DateTime.fromMillisecondsSinceEpoch(ts);
    String two(int v) => v.toString().padLeft(2, '0');
    final time = '${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 15, color: color)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(entry['message']?.toString() ?? '', style: context.text.bodySmall?.copyWith(fontSize: 12.5, height: 1.42, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text('${entry['source'] ?? 'app'} · $time', style: context.text.bodySmall?.copyWith(fontSize: 10.5, color: pm.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ RPC 调试

class _RpcTool extends StatefulWidget {
  const _RpcTool();

  @override
  State<_RpcTool> createState() => _RpcToolState();
}

class _RpcToolState extends State<_RpcTool> {
  String _service = kRpcServices.first.value;
  String _method = kRpcMethodHints[kRpcServices.first.value]?.first ?? '';
  String _domain = '';
  String _payload = '{}';
  bool _busy = false;
  Map<String, dynamic>? _result;
  String? _error;

  List<String> get _methods => kRpcMethodHints[_service] ?? const [];

  Future<void> _run() async {
    if (_method.trim().isEmpty) {
      setState(() => _error = '请填写 RPC 方法名');
      return;
    }
    String payload = _payload.trim().isEmpty ? '{}' : _payload.trim();
    try {
      jsonDecode(payload);
    } catch (_) {
      setState(() => _error = '请求参数不是合法的 JSON，请检查括号、引号与逗号');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });
    try {
      final res = await NativeBridge.callKernelRpc(serviceName: _service, methodName: _method.trim(), domainName: _domain.trim().isEmpty ? null : _domain.trim(), payloadJson: payload);
      if (!mounted) return;
      setState(() => _result = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _pretty(dynamic data) {
    if (data == null) return '';
    final s = data.toString();
    if (s.trim().isEmpty) return '';
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(s));
    } catch (_) {
      return s;
    }
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final store = AppScope.of(context);
    final methods = _methods;
    final res = _result;
    final dataText = _pretty(res?['data']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!store.vpnRunning) const TpNotice('当前未连接：EasyTier RPC 服务仅在网络实例运行时可用，请先在仪表盘建立连接。', icon: Icons.warning_amber_rounded, color: Color(0xFFE08A1E)),
        PmCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TpFieldBlock(
                label: 'RPC 服务',
                subtitle: '不同版本内核暴露的服务可能略有差异',
                child: TpChoiceChips<String>(
                  options: kRpcServices,
                  value: _service,
                  onChanged: (v) => setState(() {
                    _service = v;
                    _method = (kRpcMethodHints[v] ?? const ['']).first;
                    _error = null;
                  }),
                ),
              ),
              TpFieldBlock(
                label: '方法名',
                subtitle: '可从推荐方法中选择，也可以手动输入内核支持的其他方法',
                trailing: methods.isEmpty
                    ? null
                    : PmPressable(
                        scale: 0.95,
                        onTap: () async {
                          final picked = await showTpSelect<String>(context: context, title: '选择方法', options: [for (final m in methods) TpOption(m, m)], value: _method);
                          if (picked != null) setState(() => _method = picked);
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('推荐方法', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.scheme.primary)),
                            Icon(Icons.expand_more_rounded, size: 17, color: context.scheme.primary),
                          ],
                        ),
                      ),
                child: TpTextField(value: _method, hint: 'list_peers', monospace: true, onChanged: (v) => setState(() {
                  _method = v;
                  _error = null;
                })),
              ),
              TpTextField(label: 'domainName（可选）', subtitle: 'TcpProxyRpcService 通常填 tcp，其余服务可留空', hint: '留空', value: _domain, monospace: true, onChanged: (v) => setState(() => _domain = v)),
              TpTextField(label: '请求参数（JSON）', subtitle: '传给内核 RPC 的 payload，默认为空对象 {}', hint: '{}', value: _payload, monospace: true, maxLines: 4, minLines: 2, keyboardType: TextInputType.multiline, onChanged: (v) => setState(() {
                _payload = v;
                _error = null;
              })),
              if (_error != null) TpNotice(_error!, icon: Icons.error_outline_rounded, color: pm.warn),
              PmPrimaryButton(label: _busy ? '调用中…' : '调用 RPC', icon: Icons.api_rounded, onPressed: _busy ? null : _run, loading: _busy),
            ],
          ),
        ),
        if (res != null) ...[
          const SizedBox(height: 12),
          PmCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    PmIconBadge(res['ok'] == true ? Icons.check_circle_rounded : Icons.error_rounded, color: res['ok'] == true ? pm.ok : pm.warn, size: 34, radius: 11),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(res['ok'] == true ? '调用返回' : '调用异常', style: context.text.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text('$_service / ${_method.trim()}', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (res['ok'] == true)
                  _CodeBox(text: dataText.isEmpty ? '（内核返回空字符串）' : dataText, copyLabel: '复制响应')
                else
                  TpNotice((res['error']?.toString().isNotEmpty == true) ? res['error'].toString() : '内核返回了空结果', icon: Icons.error_outline_rounded, color: pm.warn),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

// ------------------------------------------------------------------ 配置体检

class _AuditTool extends StatefulWidget {
  const _AuditTool();

  @override
  State<_AuditTool> createState() => _AuditToolState();
}

class _AuditToolState extends State<_AuditTool> {
  bool _loaded = false;
  bool _busy = false;
  List<String> _errors = [];
  List<String> _warnings = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _run();
    }
  }

  Future<void> _run() async {
    final store = AppScope.of(context);
    setState(() => _busy = true);
    final res = await store.validateProfile();
    if (!mounted) return;
    setState(() {
      _errors = ((res['errors'] as List?) ?? const []).map((e) => e.toString()).toList();
      _warnings = ((res['warnings'] as List?) ?? const []).map((e) => e.toString()).toList();
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final store = AppScope.of(context);
    final p = store.activeProfile;
    final ok = _errors.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PmCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [(ok ? pm.ok : pm.warn).withValues(alpha: context.isDark ? 0.2 : 0.1), pm.card],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  PmIconBadge(ok ? Icons.verified_rounded : Icons.report_problem_rounded, color: ok ? pm.ok : pm.warn, size: 44, radius: 14),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_busy ? '正在体检…' : (ok ? ( _warnings.isEmpty ? '配置完全通过' : '配置可用，有优化建议') : '发现 ${_errors.length} 个错误'), style: context.text.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w700, color: ok ? pm.ok : pm.warn)),
                        const SizedBox(height: 2),
                        Text('${p['name'] ?? '当前配置'} · ${p['networkName'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(color: pm.block.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(13)),
                      child: Column(
                        children: [
                          Text('${_errors.length}', style: context.text.titleLarge?.copyWith(fontSize: 22, fontWeight: FontWeight.w800, color: _errors.isEmpty ? pm.ok : pm.warn)),
                          Text('错误', style: context.text.bodySmall?.copyWith(fontSize: 11, color: pm.muted)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(color: pm.block.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(13)),
                      child: Column(
                        children: [
                          Text('${_warnings.length}', style: context.text.titleLarge?.copyWith(fontSize: 22, fontWeight: FontWeight.w800, color: _warnings.isEmpty ? pm.muted : const Color(0xFFE08A1E))),
                          Text('提醒', style: context.text.bodySmall?.copyWith(fontSize: 11, color: pm.muted)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_errors.isNotEmpty) ...[
          const TpSubhead('需要修复的错误', icon: Icons.error_outline_rounded),
          for (final e in _errors) TpNotice(e, icon: Icons.error_outline_rounded, color: pm.warn),
        ],
        if (_warnings.isNotEmpty) ...[
          const TpSubhead('优化建议', icon: Icons.lightbulb_outline_rounded),
          for (final w in _warnings) TpNotice(w, icon: Icons.warning_amber_rounded, color: const Color(0xFFE08A1E)),
        ],
        if (!_busy && _errors.isEmpty && _warnings.isEmpty)
          const TpNotice('Rust 核心未发现任何问题：网络名称、密钥、地址、路由与高级参数均合法。可以放心连接。', icon: Icons.check_circle_outline_rounded, color: Color(0xFF2FA84F)),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(child: PmPrimaryButton(label: '重新体检', icon: Icons.fact_check_rounded, onPressed: _busy ? null : _run, loading: _busy)),
            const SizedBox(width: 10),
            Expanded(
              child: PmPrimaryButton(
                label: '编辑配置',
                icon: Icons.tune_rounded,
                onPressed: () {
                  Navigator.of(context).pop();
                  HomeNavScope.jump(context, 1);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ 内核自检

class _KernelTestTool extends StatefulWidget {
  const _KernelTestTool();

  @override
  State<_KernelTestTool> createState() => _KernelTestToolState();
}

class _KernelTestToolState extends State<_KernelTestTool> {
  bool _loaded = false;
  bool _busy = false;
  Map<String, dynamic>? _test;
  Map<String, dynamic> _info = {};
  String? _error;
  String _coreAbi = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _info = Map<String, dynamic>.from(AppScope.of(context).kernelInfo);
      _run();
    }
  }

  Future<void> _run() async {
    final store = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final test = await NativeBridge.kernelTest();
      Map<String, dynamic> info = {};
      try {
        info = await NativeBridge.kernelInfo();
      } catch (_) {}
      String coreAbi = '';
      try {
        final abi = await FfiCore.call('kernel/abi');
        coreAbi = '${abi['abi'] ?? ''} · FFI v${abi['ffiAbi'] ?? ''}';
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _test = test;
        _info = info;
        _coreAbi = coreAbi;
      });
      await store.refreshKernelInfo();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final ok = _test?['ok'] == true;
    final loaded = _info['loaded'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PmCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [((ok || loaded) ? pm.ok : pm.warn).withValues(alpha: context.isDark ? 0.2 : 0.1), pm.card],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  PmIconBadge((ok || loaded) ? Icons.memory_rounded : Icons.memory_outlined, color: (ok || loaded) ? pm.ok : pm.warn, size: 44, radius: 14),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _busy && _test == null ? '正在自检…' : (_test == null ? '尚未自检' : (ok ? '内核加载与解析正常' : '内核自检未通过')),
                          style: context.text.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w700, color: (ok || loaded) ? pm.ok : pm.warn),
                        ),
                        const SizedBox(height: 2),
                        Text(ok ? '最小配置解析成功（rc = 0）' : (loaded ? '动态库已加载，但最小配置解析失败' : '内核动态库尚未成功加载'), style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted)),
                      ],
                    ),
                  ),
                ],
              ),
              if (_error != null || (_test?['error']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 10),
                TpNotice(_error ?? _test?['error'].toString() ?? '', icon: Icons.error_outline_rounded, color: pm.warn),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        const TpSubhead('内核运行时信息', icon: Icons.info_outline_rounded),
        PmCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            children: [
              TpInfoRow(label: '加载状态', value: loaded ? '已加载' : '未加载', valueColor: loaded ? pm.ok : pm.warn),
              TpInfoRow(label: '当前内核版本', value: _info['version']?.toString() ?? AppScope.of(context).effectiveKernelVersion),
              TpInfoRow(label: '版本来源', value: _info['usingUpdate'] == true ? '独立更新内核（filesDir）' : 'APK 内置内核'),
              TpInfoRow(label: '内置版本', value: (_info['bundledVersion']?.toString() ?? '').isNotEmpty ? _info['bundledVersion'].toString() : AppScope.of(context).bundledKernelVersion),
              if ((_info['path']?.toString() ?? '').isNotEmpty) TpInfoRow(label: '加载路径', value: _info['path'].toString(), selectable: true),
              if ((_info['abi']?.toString() ?? '').isNotEmpty) TpInfoRow(label: '内核 ABI', value: _info['abi'].toString()),
              if (_coreAbi.isNotEmpty) TpInfoRow(label: 'Rust 核心 ABI', value: _coreAbi),
              if ((_info['loadError']?.toString() ?? '').isNotEmpty) TpInfoRow(label: '加载错误', value: _info['loadError'].toString(), valueColor: pm.warn),
              if (_info['usingUpdate'] == true) TpInfoRow(label: '待重启生效', value: _info['pendingRestart'] == true ? '是' : '否'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const TpNotice('自检会调用 EasyTierJNI.parseConfig 解析最小 TOML。若失败，可到「设置 → 内核管理」清除独立更新内核回退到 APK 内置版本后重试。'),
        PmPrimaryButton(label: _busy ? '自检中…' : '重新自检', icon: Icons.play_arrow_rounded, onPressed: _busy ? null : _run, loading: _busy),
      ],
    );
  }
}

// ------------------------------------------------------------------ 场景预设

class _PresetsTool extends StatelessWidget {
  const _PresetsTool();

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final pm = context.pm;
    const colors = [Color(0xFF007AFF), Color(0xFF5E5CE6), Color(0xFFFF2D55), Color(0xFFFF8D28), Color(0xFF00C7BE), Color(0xFF34C759)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TpNotice('预设会直接修改当前配置「${store.activeProfile['name'] ?? ''}」。未提到的字段保持不变，套用后可在「网络配置」中继续微调。'),
        for (var i = 0; i < store.presets.length; i++)
          Builder(builder: (context) {
            final raw = store.presets[i];
            final preset = Map<String, dynamic>.from(raw as Map);
            final color = colors[i % colors.length];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PmCard(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PmIconBadge(presetIcon(preset['icon']?.toString()), color: color, size: 40, radius: 13),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(preset['name']?.toString() ?? '', style: context.text.titleMedium?.copyWith(fontSize: 15)),
                              const SizedBox(height: 2),
                              Text(preset['subtitle']?.toString() ?? '', style: context.text.bodySmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600, color: color)),
                              const SizedBox(height: 4),
                              Text(preset['description']?.toString() ?? '', style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted, height: 1.4)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    PmPrimaryButton(
                      label: '套用此预设',
                      icon: Icons.auto_fix_high_rounded,
                      onPressed: () async {
                        final ok = await store.applyPreset(preset['id']?.toString() ?? '');
                        if (context.mounted) pmToast(context, ok ? '已套用「${preset['name']}」预设' : '套用预设失败');
                      },
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

// 保留给外部 import 的快捷调用（例如设置页跳到 RPC）
Future<void> openTool(BuildContext context, String kind) async {
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ToolDetailPage(kind: kind)));
}
