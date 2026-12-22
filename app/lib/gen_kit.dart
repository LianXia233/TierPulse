import 'package:flutter/material.dart';

import 'core/labels.dart';
import 'form_kit.dart';
import 'theme.dart';
import 'widgets.dart';

/// 分组内的小标题。
class TpSubhead extends StatelessWidget {
  const TpSubhead(this.title, {super.key, this.subtitle, this.icon});
  final String title;
  final String? subtitle;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 3,
            height: 15,
            margin: const EdgeInsets.only(top: 1, right: 8),
            decoration: BoxDecoration(color: context.scheme.primary, borderRadius: BorderRadius.circular(2)),
          ),
          if (icon != null) Padding(padding: const EdgeInsets.only(right: 6, top: 1), child: Icon(icon, size: 15, color: context.scheme.primary)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.bodyMedium?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700, letterSpacing: 0.1)),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!, style: context.text.bodySmall?.copyWith(fontSize: 11.5, color: pm.muted, height: 1.4)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 内嵌条目容器（列表中的子项）。
class TpItemBox extends StatelessWidget {
  const TpItemBox({super.key, required this.child, this.tint, this.padding});
  final Widget child;
  final Color? tint;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: padding ?? const EdgeInsets.fromLTRB(12, 10, 10, 4),
      decoration: ShapeDecoration(
        color: tint?.withValues(alpha: context.isDark ? 0.12 : 0.06) ?? pm.block.withValues(alpha: context.isDark ? 0.45 : 0.55),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: tint?.withValues(alpha: 0.25) ?? pm.inset, width: 1),
        ),
      ),
      child: child,
    );
  }
}

/// 条目头部：序号徽标 + 标题 + 删除按钮。
class TpItemHeader extends StatelessWidget {
  const TpItemHeader({super.key, required this.title, this.subtitle, this.onDelete, this.leading, this.trailing});
  final String title;
  final String? subtitle;
  final VoidCallback? onDelete;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          if (leading != null) Padding(padding: const EdgeInsets.only(right: 8), child: leading),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700)),
                if (subtitle != null) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(fontSize: 11, color: pm.muted)),
              ],
            ),
          ),
          ?trailing,
          if (onDelete != null)
            Tooltip(
              message: '删除',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onDelete,
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(Icons.delete_outline_rounded, size: 19, color: pm.warn.withValues(alpha: 0.85)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 添加按钮。
class TpAddButton extends StatelessWidget {
  const TpAddButton({super.key, required this.label, required this.onTap, this.icon = Icons.add_rounded});
  final String label;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 2),
      child: PmPressable(
        onTap: onTap,
        scale: 0.98,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: ShapeDecoration(
            color: context.scheme.primary.withValues(alpha: context.isDark ? 0.13 : 0.07),
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(13),
              side: BorderSide(color: context.scheme.primary.withValues(alpha: 0.35), width: 1),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: context.scheme.primary),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: context.scheme.primary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 提示条。
class TpNotice extends StatelessWidget {
  const TpNotice(this.text, {super.key, this.icon = Icons.info_outline_rounded, this.color});
  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.scheme.primary;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(color: c.withValues(alpha: context.isDark ? 0.13 : 0.08), borderRadius: BorderRadius.circular(13)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 15, color: c)),
          const SizedBox(width: 7),
          Expanded(child: Text(text, style: TextStyle(fontSize: 11.8, height: 1.42, color: c, fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }
}

/// 空列表占位。
class TpEmptyBox extends StatelessWidget {
  const TpEmptyBox(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      decoration: ShapeDecoration(
        color: context.pm.block.withValues(alpha: 0.55),
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(13)),
      ),
      child: Text(text, style: context.text.bodySmall?.copyWith(fontSize: 12, color: context.pm.muted)),
    );
  }
}

/// 逗号分隔列表输入（如 IP 段、端口、节点 ID 列表）。
class TpCsvField extends StatelessWidget {
  const TpCsvField({super.key, required this.label, required this.values, required this.onChanged, this.hint, this.subtitle});
  final String label;
  final List<String> values;
  final ValueChanged<List<String>> onChanged;
  final String? hint;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return TpFieldBlock(
      label: label,
      subtitle: subtitle,
      child: TpTextField(
        value: values.join(', '),
        hint: hint ?? '多项用逗号分隔',
        onChanged: (v) => onChanged(v.split(RegExp(r'[,，\s]+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList()),
      ),
    );
  }
}

/// 通用选择字段（字符串编码的枚举值）。
class TpStringSelectField extends StatelessWidget {
  const TpStringSelectField({super.key, required this.label, required this.title, required this.options, required this.value, required this.onChanged, this.subtitle, this.displayBuilder});
  final String label;
  final String title;
  final List<TpOption<String>> options;
  final String value;
  final ValueChanged<String> onChanged;
  final String? subtitle;
  final String Function(String value)? displayBuilder;

  @override
  Widget build(BuildContext context) {
    return TpSelectField<String>(
      label: label,
      title: title,
      subtitle: subtitle,
      options: options,
      value: value,
      onChanged: onChanged,
      displayBuilder: displayBuilder,
    );
  }
}