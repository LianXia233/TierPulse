import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/labels.dart';
import 'theme.dart';
import 'widgets.dart';

/// 带标题/副标题的开关行。
class TpSwitchTile extends StatelessWidget {
  const TpSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: value ? context.scheme.primary : pm.muted),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600, fontSize: 14)),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!, style: context.text.bodySmall?.copyWith(color: pm.muted, fontSize: 11.5, height: 1.35)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Transform.scale(
            scale: 0.86,
            child: Switch(
              value: value,
              onChanged: onChanged,
              thumbColor: WidgetStateProperty.all(Colors.white),
              trackColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) return context.scheme.primary;
                return pm.track;
              }),
              trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
            ),
          ),
        ],
      ),
    );
  }
}

/// 选项型分段控制器（自动换行，适合 4 个以上选项）。
class TpChoiceChips<T> extends StatelessWidget {
  const TpChoiceChips({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.wrap = true,
  });

  final List<TpOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final scheme = context.scheme;
    final children = <Widget>[];
    for (final opt in options) {
      final selected = opt.value == value;
      children.add(
        PmPressable(
          scale: 0.96,
          onTap: () {
            if (!selected) {
              HapticFeedback.selectionClick();
              onChanged(opt.value);
            }
          },
          child: AnimatedContainer(
            duration: kFast,
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: ShapeDecoration(
              color: selected ? scheme.primary.withValues(alpha: context.isDark ? 0.24 : 0.12) : pm.block,
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: selected ? scheme.primary.withValues(alpha: 0.55) : Colors.transparent, width: 1.2),
              ),
            ),
            child: Text(
              opt.label,
              style: context.text.bodySmall?.copyWith(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? scheme.primary : context.scheme.onSurface.withValues(alpha: 0.86),
              ),
            ),
          ),
        ),
      );
    }
    if (wrap) {
      return Wrap(spacing: 8, runSpacing: 8, children: children);
    }
    return SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [for (final c in children) Padding(padding: const EdgeInsets.only(right: 8), child: c)]));
  }
}

/// 设置项容器：标题 + 说明 + 内容。
class TpFieldBlock extends StatelessWidget {
  const TpFieldBlock({super.key, required this.label, this.subtitle, required this.child, this.trailing});

  final String label;
  final String? subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: context.text.bodySmall?.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: context.scheme.onSurface.withValues(alpha: 0.82))),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle!, style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted, height: 1.35)),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

/// 内部维护控制器、仅在外部值真正变化时同步的文本输入框（支持附加动作按钮与显示/隐藏）。
class TpTextField extends StatefulWidget {
  const TpTextField({
    super.key,
    required this.value,
    required this.onChanged,
    this.hint,
    this.label,
    this.keyboardType,
    this.obscure = false,
    this.maxLines = 1,
    this.suffixIcon,
    this.onSuffixTap,
    this.suffixTooltip,
    this.monospace = false,
    this.readOnly = false,
    this.minLines,
    this.subtitle,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final String? label;
  final String? subtitle;
  final TextInputType? keyboardType;
  final bool obscure;
  final int maxLines;
  final int? minLines;
  final IconData? suffixIcon;
  final VoidCallback? onSuffixTap;
  final String? suffixTooltip;
  final bool monospace;
  final bool readOnly;

  @override
  State<TpTextField> createState() => _TpTextFieldState();
}

class _TpTextFieldState extends State<TpTextField> {
  late final TextEditingController _controller;
  late bool _hidden;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _hidden = widget.obscure;
  }

  @override
  void didUpdateWidget(covariant TpTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focused && widget.value != _controller.text) {
      _controller.value = TextEditingValue(text: widget.value, selection: TextSelection.collapsed(offset: widget.value.length));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final field = Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 1),
      decoration: ShapeDecoration(
        color: pm.card,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: _focused ? context.scheme.primary.withValues(alpha: 0.6) : pm.inset, width: _focused ? 1.3 : 1),
        ),
      ),
      child: Row(
        crossAxisAlignment: widget.maxLines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Focus(
              onFocusChange: (v) => setState(() => _focused = v),
              child: TextField(
                controller: _controller,
                keyboardType: widget.keyboardType,
                obscureText: _hidden,
                maxLines: widget.obscure ? 1 : widget.maxLines,
                minLines: widget.minLines,
                readOnly: widget.readOnly,
                style: context.text.bodyMedium?.copyWith(
                  fontSize: 14,
                  fontFamily: widget.monospace ? 'monospace' : null,
                  fontFamilyFallback: widget.monospace ? const ['RobotoMono', 'Courier'] : null,
                ),
                onChanged: widget.onChanged,
                decoration: InputDecoration(
                  hintText: widget.hint,
                  hintStyle: TextStyle(color: pm.muted.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w400),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: widget.maxLines > 1 ? 12 : 13),
                ),
              ),
            ),
          ),
          if (widget.obscure)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _hidden = !_hidden),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(_hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 19, color: pm.muted),
              ),
            ),
          if (widget.suffixIcon != null)
            Tooltip(
              message: widget.suffixTooltip ?? '',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onSuffixTap,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(widget.suffixIcon, size: 19, color: context.scheme.primary),
                ),
              ),
            ),
        ],
      ),
    );
    if (widget.label == null) return field;
    return TpFieldBlock(label: widget.label!, subtitle: widget.subtitle, child: field);
  }
}

/// 从列表选项中选择一个值（底部弹层）；extraBuilder 可用于追加"自定义输入"入口。
Future<T?> showTpSelect<T>({
  required BuildContext context,
  required String title,
  required List<TpOption<T>> options,
  required T value,
  String? subtitle,
}) {
  return showPmSheet<T>(context,
    title: title,
    maxHeight: 0.82,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10, left: 2),
            child: Text(subtitle, style: context.text.bodySmall?.copyWith(color: context.pm.muted, height: 1.4)),
          ),
        for (final opt in options)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PmPressable(
              onTap: () => Navigator.of(context).pop(opt.value),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                decoration: ShapeDecoration(
                  color: opt.value == value ? context.scheme.primary.withValues(alpha: context.isDark ? 0.18 : 0.09) : context.pm.card,
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(15),
                    side: BorderSide(color: opt.value == value ? context.scheme.primary.withValues(alpha: 0.45) : context.pm.inset),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(opt.label, style: context.text.bodyMedium?.copyWith(fontSize: 14.5, fontWeight: FontWeight.w600)),
                          if (opt.hint != null && opt.hint!.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(opt.hint!, style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: context.pm.muted)),
                            ),
                        ],
                      ),
                    ),
                    if (opt.value == value) Icon(Icons.check_circle_rounded, size: 20, color: context.scheme.primary),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// 选择器设置行：显示当前值，点击后弹出选项列表。
class TpSelectField<T> extends StatelessWidget {
  const TpSelectField({
    super.key,
    required this.label,
    required this.title,
    required this.options,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.displayBuilder,
  });

  final String label;
  final String title;
  final String? subtitle;
  final List<TpOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final String Function(T value)? displayBuilder;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final opt = options.where((o) => o.value == value).cast<TpOption<T>?>().firstWhere((o) => o != null, orElse: () => null);
    final text = displayBuilder?.call(value) ?? opt?.label ?? value.toString();
    final hint = opt?.hint;
    return TpFieldBlock(
      label: label,
      subtitle: subtitle,
      child: PmPressable(
        onTap: () async {
          final picked = await showTpSelect<T>(context: context, title: title, options: options, value: value, subtitle: subtitle);
          if (picked != null && picked != value) onChanged(picked);
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 11, 10, 11),
          decoration: ShapeDecoration(
            color: pm.card,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: pm.inset),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text, style: context.text.bodyMedium?.copyWith(fontSize: 14, fontWeight: FontWeight.w600)),
                    if (hint != null && hint.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(fontSize: 11, color: pm.muted)),
                      ),
                  ],
                ),
              ),
              Icon(Icons.unfold_more_rounded, size: 19, color: pm.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// 字符串列表编辑器：Chips 展示 + 推荐选项快速添加 + 必要的自定义输入。
class TpStringListEditor extends StatelessWidget {
  const TpStringListEditor({
    super.key,
    required this.label,
    required this.values,
    required this.onChanged,
    this.subtitle,
    this.suggestions = const [],
    this.hint = '输入后添加',
    this.emptyLabel = '暂无条目',
    this.icon,
    this.validate,
  });

  final String label;
  final String? subtitle;
  final List<String> values;
  final ValueChanged<List<String>> onChanged;
  final List<String> suggestions;
  final String hint;
  final String emptyLabel;
  final IconData? icon;
  final String? Function(String value)? validate;

  Future<void> _openAdd(BuildContext context) async {
    final leftover = suggestions.where((s) => !values.contains(s)).toList();
    final picked = await showTpAddListSheet(
      context: context,
      title: '添加$label',
      suggestions: leftover,
      customHint: hint,
    );
    if (picked == null || picked.isEmpty) return;
    final next = [...values];
    for (final item in picked) {
      final v = item.trim();
      if (v.isNotEmpty && !next.contains(v)) next.add(v);
    }
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (icon != null) ...[
                Padding(padding: const EdgeInsets.only(top: 1, right: 7), child: Icon(icon, size: 16, color: pm.muted)),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: context.text.bodySmall?.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: context.scheme.onSurface.withValues(alpha: 0.82))),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle!, style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted, height: 1.35)),
                      ),
                  ],
                ),
              ),
              PmPressable(
                onTap: () => _openAdd(context),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: ShapeDecoration(
                    color: context.scheme.primary.withValues(alpha: context.isDark ? 0.2 : 0.1),
                    shape: const StadiumBorder(),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 15, color: context.scheme.primary),
                      const SizedBox(width: 3),
                      Text('添加', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.scheme.primary)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (values.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: ShapeDecoration(
                color: pm.block.withValues(alpha: 0.6),
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(13)),
              ),
              child: Text(emptyLabel, style: context.text.bodySmall?.copyWith(fontSize: 12, color: pm.muted)),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final v in values) PmChip(label: v, onDelete: () => onChanged(values.where((e) => e != v).toList())),
              ],
            ),
        ],
      ),
    );
  }
}

/// 列表添加弹层（独立 StatefulWidget，确保操作按钮可读取状态）。
Future<List<String>?> showTpAddListSheet({
  required BuildContext context,
  required String title,
  required List<String> suggestions,
  required String customHint,
}) {
  return showPmSheet<List<String>>(
    context,
    title: title,
    body: _AddListSheetBody(suggestions: suggestions, customHint: customHint),
  );
}

class _AddListSheetBody extends StatefulWidget {
  const _AddListSheetBody({required this.suggestions, required this.customHint});
  final List<String> suggestions;
  final String customHint;

  @override
  State<_AddListSheetBody> createState() => _AddListSheetBodyState();
}

class _AddListSheetBodyState extends State<_AddListSheetBody> {
  final List<String> _selected = [];
  String _custom = '';

  void _toggle(String s) {
    setState(() {
      if (_selected.contains(s)) {
        _selected.remove(s);
      } else {
        _selected.add(s);
      }
    });
  }

  void _addCustom() {
    final v = _custom.trim();
    if (v.isEmpty) return;
    if (!_selected.contains(v)) _selected.add(v);
    _custom = '';
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.suggestions.isNotEmpty) ...[
          Text('推荐选项（可多选）', style: context.text.bodySmall?.copyWith(color: context.pm.muted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in widget.suggestions)
                PmPressable(
                  scale: 0.96,
                  onTap: () => _toggle(s),
                  child: AnimatedContainer(
                    duration: kFast,
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                    decoration: ShapeDecoration(
                      color: _selected.contains(s) ? context.scheme.primary.withValues(alpha: context.isDark ? 0.22 : 0.11) : context.pm.block,
                      shape: RoundedSuperellipseBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: _selected.contains(s) ? context.scheme.primary : Colors.transparent),
                      ),
                    ),
                    child: Text(
                      s,
                      style: context.text.bodySmall?.copyWith(
                        fontSize: 12,
                        fontWeight: _selected.contains(s) ? FontWeight.w700 : FontWeight.w500,
                        color: _selected.contains(s) ? context.scheme.primary : context.scheme.onSurface,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        TpFieldBlock(
          label: '自定义输入',
          subtitle: '仅在推荐选项不够用时手填',
          child: Row(
            children: [
              Expanded(
                child: TpTextField(
                  value: _custom,
                  hint: widget.customHint,
                  onChanged: (v) => _custom = v,
                  suffixIcon: Icons.add_rounded,
                  onSuffixTap: _addCustom,
                ),
              ),
            ],
          ),
        ),
        if (_selected.isNotEmpty) ...[
          Text('已选 ${_selected.length} 项', style: context.text.bodySmall?.copyWith(color: context.pm.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in _selected)
                PmChip(label: s, onDelete: () => setState(() => _selected.remove(s))),
            ],
          ),
          const SizedBox(height: 14),
        ],
        PmPrimaryButton(
          label: _selected.isEmpty ? '未选择任何项' : '添加 ${_selected.length} 项',
          icon: Icons.check_rounded,
          onPressed: _selected.isEmpty ? null : () => Navigator.of(context).pop(_selected),
        ),
      ],
    );
  }
}

/// 带有动画展开/收起的设置分组卡片（照搬 NetPulse 的卡片质感与缓动）。
class TpExpandableCard extends StatefulWidget {
  const TpExpandableCard({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
    this.color,
    this.initiallyExpanded = false,
    this.badge,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Color? color;
  final List<Widget> children;
  final bool initiallyExpanded;
  final String? badge;

  @override
  State<TpExpandableCard> createState() => _TpExpandableCardState();
}

class _TpExpandableCardState extends State<TpExpandableCard> with SingleTickerProviderStateMixin {
  late bool _expanded = widget.initiallyExpanded;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: kMid,
    value: widget.initiallyExpanded ? 1 : 0,
  );
  late final Animation<double> _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() => _expanded = !_expanded);
    if (_expanded) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final c = widget.color ?? context.scheme.primary;
    return PmCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          PmPressable(
            scale: 0.985,
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 14, 13, 14),
              child: Row(
                children: [
                  PmIconBadge(widget.icon, color: c, size: 38, radius: 12),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(child: Text(widget.title, style: context.text.titleMedium?.copyWith(fontSize: 15.5))),
                            if (widget.badge != null) ...[
                              const SizedBox(width: 7),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
                                child: Text(widget.badge!, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c)),
                              ),
                            ],
                          ],
                        ),
                        if (widget.subtitle != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(widget.subtitle!, style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted)),
                          ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: kMid,
                    curve: Curves.easeOutCubic,
                    child: Icon(Icons.keyboard_arrow_down_rounded, size: 24, color: pm.muted),
                  ),
                ],
              ),
            ),
          ),
          SizeTransition(
            sizeFactor: _curve,
            axisAlignment: -1,
            child: FadeTransition(
              opacity: _curve,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(15, 0, 15, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(height: 1, color: pm.inset),
                    const SizedBox(height: 12),
                    ...widget.children,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 简单信息行。
class TpInfoRow extends StatelessWidget {
  const TpInfoRow({super.key, required this.label, required this.value, this.selectable = false, this.valueColor});

  final String label;
  final String value;
  final bool selectable;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final valueStyle = context.text.bodySmall?.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: valueColor ?? context.scheme.onSurface,
      height: 1.35,
    );
    final labelWidget = Text(label, style: context.text.bodySmall?.copyWith(fontSize: 12.5, color: pm.muted));
    // 长文本（如 URL、路径、SHA-256）改为上下排布并左对齐，避免右侧被挤成多行窄条。
    if (value.length > 26 || value.contains('\n')) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            labelWidget,
            const SizedBox(height: 3),
            SizedBox(
              width: double.infinity,
              child: selectable
                  ? SelectableText(value, style: valueStyle)
                  : Text(value, textAlign: TextAlign.left, style: valueStyle),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 94, child: labelWidget),
          Expanded(
            child: selectable
                ? SelectableText(value, textAlign: TextAlign.right, style: valueStyle)
                : Text(value, textAlign: TextAlign.right, style: valueStyle),
          ),
        ],
      ),
    );
  }
}

/// 通用文本输入弹窗。
Future<String?> showTpInputDialog({
  required BuildContext context,
  required String title,
  String? message,
  String initial = '',
  String hint = '',
  bool obscure = false,
  int maxLines = 1,
  String confirmLabel = '确定',
  String? Function(String value)? validate,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      final pm = ctx.pm;
      String? errorText;
      var text = initial;
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          void submit() {
            final v = text.trim();
            final err = validate?.call(v);
            if (err != null) {
              setLocal(() => errorText = err);
              return;
            }
            Navigator.of(ctx).pop(v);
          }

          return AlertDialog(
            backgroundColor: pm.card,
            surfaceTintColor: Colors.transparent,
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(24)),
            title: Text(title, style: ctx.text.titleLarge?.copyWith(fontSize: 18)),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (message != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(message, style: ctx.text.bodySmall?.copyWith(color: pm.muted, fontSize: 12.5, height: 1.4)),
                    ),
                  TpTextField(
                    value: text,
                    hint: hint,
                    obscure: obscure,
                    maxLines: maxLines,
                    onChanged: (v) {
                      text = v;
                      if (errorText != null) setLocal(() => errorText = null);
                    },
                  ),
                  if (errorText != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(errorText!, style: TextStyle(color: pm.warn, fontSize: 12)),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text('取消', style: TextStyle(color: pm.muted))),
              TextButton(onPressed: submit, child: Text(confirmLabel, style: TextStyle(color: ctx.scheme.primary, fontWeight: FontWeight.w700))),
            ],
          );
        },
      );
    },
  );
}

/// 数值滑块（带数值徽标）。
class TpSliderBlock extends StatelessWidget {
  const TpSliderBlock({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.display,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  final String Function(double v)? display;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(subtitle!, style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: context.pm.muted, height: 1.35)),
            ),
          PmSliderRow(
            label: label,
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            display: display,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// 复制到剪贴板并提示。
void tpCopy(BuildContext context, String text, [String message = '已复制到剪贴板']) {
  Clipboard.setData(ClipboardData(text: text));
  HapticFeedback.lightImpact();
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
        behavior: SnackBarBehavior.floating,
        backgroundColor: context.pm.card,
        elevation: 8,
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.fromLTRB(18, 0, 18, 96),
        duration: const Duration(seconds: 2),
      ),
    );
}