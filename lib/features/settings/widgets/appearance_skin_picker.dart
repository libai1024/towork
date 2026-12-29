import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/appearance_skin_provider.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/felt_face.dart';
import '../../../domain/settings/appearance_skin.dart';
import 'settings_shared.dart';
import 'skin_preview.dart';

class AppearanceSkinPicker extends ConsumerStatefulWidget {
  const AppearanceSkinPicker({super.key});

  @override
  ConsumerState<AppearanceSkinPicker> createState() =>
      _AppearanceSkinPickerState();
}

class _AppearanceSkinPickerState extends ConsumerState<AppearanceSkinPicker> {
  @override
  void initState() {
    super.initState();
    // Decode while opening the options so tapping the skin feels instant.
    unawaited(ReferenceFelt.prepare());
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(currentAppearanceSkinProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionTitle(label: context.strings.appearanceSkin),
        SettingsGroupCard(
          dividerIndent: 12,
          children: [
            for (final skin in AppearanceSkin.values)
              SheetOptionRow(
                key: ValueKey(skin),
                leading: SkinPreview(skin: skin),
                title: switch (skin) {
                  AppearanceSkin.standard =>
                    context.strings.appearanceSkinStandard,
                  AppearanceSkin.winterPlush =>
                    context.strings.appearanceSkinWinterPlush,
                },
                selected: selected == skin,
                onTap: () async {
                  try {
                    await ref
                        .read(appearanceSkinProvider.notifier)
                        .select(skin);
                  } catch (_) {
                    if (context.mounted) {
                      AppToast.show(
                        context,
                        message: context.strings.couldntSaveSettingsTryAgain,
                      );
                    }
                  }
                },
              ),
          ],
        ),
      ],
    );
  }
}
