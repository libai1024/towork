import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/app_preferences_provider.dart';
import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/workspace_nav_bar.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../../theme/app_colors.dart';
import 'widgets/appearance_skin_picker.dart';
import 'widgets/settings_shared.dart';

class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final fontScale = ref.watch(fontScaleProvider);
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final selectedLanguage = ref.watch(
      appPreferencesSnapshotProvider.select((p) => p.language),
    );
    const scales = [.9, 1.0, 1.15];
    final language = <Widget>[
      SettingsSectionTitle(
        label: context.strings.languageLabel,
        topGap: ios ? 14 : 4,
      ),
      _OptionGrid(
        children: [
          for (final (code, name) in [
            ('system', context.strings.systemDefault),
            ('zh', '简体中文'),
            ('en', 'English'),
            ('ja', '日本語'),
          ])
            SheetOptionRow(
              singleChoice: true,
              title: name,
              selected: selectedLanguage == code,
              onTap: () => savePreferences(context, ref, {'language': code}),
            ),
        ],
      ),
    ];
    return Scaffold(
      backgroundColor: AppColors.of(context).bgGround,
      body: SafeArea(
        child: Column(
          children: [
            SettingsNavBar(
              title: context.strings.appearance,
              onBack: () => context.popOrGo(AppRoutes.settings),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 16),
                    children: [
                      if (!ios) ...language,
                      SettingsSectionTitle(
                        label: context.strings.theme,
                        topGap: 4,
                      ),
                      SettingsGroupCard(
                        dividerIndent: 38,
                        children: [
                          for (final (value, label, icon) in [
                            (
                              ThemeMode.system,
                              context.strings.systemDefault,
                              LucideIcons.monitor,
                            ),
                            (
                              ThemeMode.light,
                              context.strings.light,
                              LucideIcons.sun,
                            ),
                            (
                              ThemeMode.dark,
                              context.strings.dark,
                              LucideIcons.moon,
                            ),
                          ])
                            SheetOptionRow(
                              singleChoice: true,
                              title: label,
                              icon: icon,
                              selected: mode == value,
                              onTap: () => savePreferences(context, ref, {
                                'theme': value.name,
                              }),
                              onLongPress: () => AppToast.show(
                                context,
                                message: _moonPhaseLine(),
                              ),
                            ),
                        ],
                      ),
                      SettingsSectionTitle(label: context.strings.textSize),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.pageHorizontal,
                        ),
                        child: WorkspaceSegmentedControl(
                          labels: [
                            context.strings.small,
                            context.strings.standard,
                            context.strings.large,
                          ],
                          selectedIndex: fontScale <= scales.first
                              ? 0
                              : fontScale >= scales.last
                              ? 2
                              : 1,
                          onChanged: (index) => savePreferences(context, ref, {
                            'font_scale': scales[index],
                          }),
                        ),
                      ),
                      const AppearanceSkinPicker(),
                      if (ios) ...language,
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _moonPhaseLine() {
    const synodic = 29.530588853;
    final referenceNewMoon = DateTime.utc(2000, 1, 6, 18, 14);
    final days =
        DateTime.now().toUtc().difference(referenceNewMoon).inMilliseconds /
        Duration.millisecondsPerDay;
    final age = days % synodic;
    final index = ((age / synodic) * 8).round() % 8;
    final phases = [
      ('🌑', strings.newMoon, strings.aGoodTimeToStartAList),
      ('🌒', strings.waxingCrescent, strings.aGoodTimeToBegin),
      ('🌓', strings.firstQuarter, strings.aGoodTimeToWrapUp),
      ('🌔', strings.waxingGibbous, strings.aGoodTimeForAFinalPush),
      ('🌕', strings.fullMoon, strings.aGoodTimeToCelebrate),
      ('🌖', strings.waningGibbous, strings.aGoodTimeToReflect),
      ('🌗', strings.lastQuarter, strings.aGoodTimeToDeclutter),
      ('🌘', strings.waningCrescent, strings.aGoodTimeForAnEarlyNight),
    ];
    final (emoji, name, line) = phases[index];
    return strings.tonight(emoji, name, line);
  }
}

/// Keep language names in the original script. The widest translation decides
/// whether two columns fit, including a checkmark and the row insets.
class _OptionGrid extends StatelessWidget {
  const _OptionGrid({required this.children});
  final List<SheetOptionRow> children;

  bool _fitsTwoColumns(BuildContext context, double width) {
    // Both columns must have room for selection without relaying out the row.
    const insetsAndCheck = 12 * 2 + 8 + 20;
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    );
    final style = DefaultTextStyle.of(context).style
        .merge(AppTextStyles.rowTitle.copyWith(fontWeight: FontWeight.w500));
    try {
      return children.every((row) {
        painter.text = TextSpan(text: row.title, style: style);
        painter.layout();
        return painter.width.ceil() + insetsAndCheck <= width;
      });
    } finally {
      painter.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final available = box.maxWidth - 2 * AppSpacing.pageHorizontal;
      final pair =
          Theme.of(context).platform != TargetPlatform.iOS &&
          _fitsTwoColumns(context, available / 2);
      return SettingsGroupCard(
        dividerIndent: 12,
        children: !pair
            ? children
            : [
                for (var i = 0; i < children.length; i += 2)
                  Row(
                    children: [
                      Expanded(child: children[i]),
                      Expanded(
                        child: i + 1 < children.length
                            ? children[i + 1]
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
              ],
      );
    },
  );
}
