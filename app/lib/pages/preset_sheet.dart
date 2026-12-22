import 'package:flutter/material.dart';

import '../main.dart';
import '../page_kit.dart';
import '../theme.dart';
import '../widgets.dart';

IconData presetIcon(String? key) {
  return switch (key) {
    'home' => Icons.home_rounded,
    'work' => Icons.work_rounded,
    'sports_esports' => Icons.sports_esports_rounded,
    'public' => Icons.public_rounded,
    'lan' => Icons.lan_rounded,
    'dns' => Icons.dns_rounded,
    _ => Icons.auto_awesome_rounded,
  };
}

const List<Color> _presetColors = [
  Color(0xFF007AFF),
  Color(0xFF5E5CE6),
  Color(0xFFFF2D55),
  Color(0xFFFF8D28),
  Color(0xFF00C7BE),
  Color(0xFF34C759),
];

Future<void> showPresetSheet(BuildContext context, {bool popOnApply = true}) async {
  final store = AppScope.of(context);
  await showPmSheet<void>(context,
    title: '场景预设',
    maxHeight: 0.88,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12, left: 2),
          child: Text(
            '预设只修改与该场景相关的字段，不会删除你的名称、密钥与已填节点。套用后仍可继续微调。',
            style: context.text.bodySmall?.copyWith(color: context.pm.muted, height: 1.45),
          ),
        ),
        for (var i = 0; i < store.presets.length; i++)
          Builder(builder: (context) {
            final raw = store.presets[i];
            final preset = Map<String, dynamic>.from(raw as Map);
            final color = _presetColors[i % _presetColors.length];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PmCard(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                radius: 18,
                onTap: () async {
                  final ok = await store.applyPreset(preset['id']?.toString() ?? '');
                  if (!context.mounted) return;
                  if (popOnApply) Navigator.of(context).pop();
                  pmToast(context, ok ? '已套用「${preset['name']}」预设' : '套用预设失败');
                },
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PmIconBadge(presetIcon(preset['icon']?.toString()), color: color, size: 40, radius: 13),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(preset['name']?.toString() ?? '', style: context.text.titleMedium?.copyWith(fontSize: 15))),
                              Icon(Icons.arrow_forward_ios_rounded, size: 13, color: context.pm.muted),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(preset['subtitle']?.toString() ?? '', style: context.text.bodySmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600, color: color)),
                          const SizedBox(height: 4),
                          Text(preset['description']?.toString() ?? '', style: context.text.bodySmall?.copyWith(fontSize: 12, color: context.pm.muted, height: 1.4)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: 8),
      ],
    ),
  );
}