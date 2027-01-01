import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/appearance_skin_provider.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/felt_face.dart';
import '../../../domain/settings/appearance_skin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import 'settings_shared.dart';
import 'skin_preview.dart';

class AppearanceSkinPicker extends ConsumerStatefulWidget {
  const AppearanceSkinPicker({super.key});

  @override
  ConsumerState<AppearanceSkinPicker> createState() =>
      _AppearanceSkinPickerState();
}

class _AppearanceSkinPickerState extends ConsumerState<AppearanceSkinPicker> {
  double _drag = 0;

  @override
  void initState() {
    super.initState();
    unawaited(ReferenceFelt.prepare());
  }

  Future<void> _select(AppearanceSkin skin) async {
    try {
      await ref.read(appearanceSkinProvider.notifier).select(skin);
    } catch (_) {
      if (mounted) {
        AppToast.show(
          context,
          message: context.strings.couldntSaveSettingsTryAgain,
        );
      }
    }
  }

  void _swipe(DragEndDetails end) {
    final velocity = end.primaryVelocity ?? 0;
    if (_drag.abs() < 24 && velocity.abs() < 420) return;
    final offset = (_drag.abs() >= 24 ? _drag : velocity) < 0 ? 1 : -1;
    final index = ref.read(currentAppearanceSkinProvider).index + offset;
    if (index >= 0 && index < AppearanceSkin.values.length) {
      unawaited(_select(AppearanceSkin.values[index]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(currentAppearanceSkinProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionTitle(label: context.strings.appearanceSkin),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 496),
            child: GestureDetector(
              key: const ValueKey('skin-gallery'),
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onHorizontalDragStart: (_) => _drag = 0,
              onHorizontalDragUpdate: (event) => _drag += event.delta.dx,
              onHorizontalDragEnd: _swipe,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.pageHorizontal,
                  5,
                  AppSpacing.pageHorizontal,
                  0,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final skin in AppearanceSkin.values) ...[
                      if (skin.index > 0) const SizedBox(width: 10),
                      Expanded(
                        child: _SkinCard(
                          key: ValueKey(skin),
                          skin: skin,
                          selected: skin == selected,
                          select: () => _select(skin),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SkinCard extends StatelessWidget {
  const _SkinCard({
    super.key,
    required this.skin,
    required this.selected,
    required this.select,
  });

  final AppearanceSkin skin;
  final bool selected;
  final VoidCallback select;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final title = switch (skin) {
      AppearanceSkin.standard => context.strings.appearanceSkinStandard,
      AppearanceSkin.winterPlush => context.strings.appearanceSkinWinterPlush,
      AppearanceSkin.summerSurf => context.strings.appearanceSkinSummerSurf,
    };
    final accent = MediaQuery.highContrastOf(context)
        ? c.labelPrimary
        : c.accentText;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: AppPressable(
        onTap: select,
        // Keep the selection frame independent of the currently active skin.
        plushPlacement: null,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: [
            Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected ? accent : c.separator,
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: SkinPreview(skin: skin),
                    ),
                  ),
                ),
                if (selected)
                  Positioned(
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          LucideIcons.check,
                          color: c.bgPrimary,
                          size: 13,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTextStyles.footnote.copyWith(
                color: selected ? accent : c.labelSecondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
