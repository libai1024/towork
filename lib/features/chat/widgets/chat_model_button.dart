import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/app_preferences_provider.dart';
import '../../../app/model_settings_provider.dart';
import '../../../app/local_chat_runtime.dart';
import '../../../app/workspace_state.dart';
import '../../../core/ai/brand_logos.dart';
import '../../../core/ai/model_identity.dart';
import '../../../core/ai/model_identity_label.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_skin_theme.dart';
import '../../../theme/summer_surf_palette.dart';
import '../../../theme/app_text_styles.dart';
import 'chat_model_picker.dart';

/// The model picker follows the composer across window and keyboard changes.
class ChatModelButton extends ConsumerStatefulWidget {
  const ChatModelButton({
    super.key,
    this.enabled = true,
    this.mobile = false,
    this.iconOnly = false,
    this.anchorKey,
    this.onMenuSelect,
  });
  final bool enabled;
  final bool mobile;
  final bool iconOnly;
  final GlobalKey? anchorKey;

  /// In the phone menu, close the sheet first. The permanent plus button
  /// anchors the popover while the temporary sheet is being dismissed.
  final VoidCallback? onMenuSelect;

  @override
  ConsumerState<ChatModelButton> createState() => _ChatModelButtonState();
}

class _ChatModelButtonState extends ConsumerState<ChatModelButton> {
  final _anchor = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final surf = SummerSurfPalette.maybeOf(context);
    final raised = surf != null || AppSkinTheme.warmWhiteOf(context);
    final model = ref.watch(chatModelProvider);
    final accounts = ref.watch(liveModelAccountsProvider);
    final account = accounts?.connectedActive;
    final live = ref.watch(localChatRuntimeProvider) != null;
    final automatic =
        live &&
        accounts?.hasCredentials == true &&
        ref.watch(
          appPreferencesSnapshotProvider.select((value) => value.autoRoute),
        );
    final label = automatic
        ? context.strings.automaticFallback
        : account != null
        ? accounts!.connectionModel(account)
        : live
        ? context.strings.connectModel
        : model;
    final prefix = !automatic && account != null
        ? accounts!.connectionPrefix(account)
        : null;
    final menu = widget.onMenuSelect != null;
    final glyphSize = widget.iconOnly || menu ? 19.0 : 15.0;
    final glyph = automatic
        ? Icon(LucideIcons.route, size: glyphSize, color: colors.labelSecondary)
        : account != null || !live
        ? BrandLogo(
            brand: account?.iconFor() ?? brandOfModel(model),
            size: glyphSize,
          )
        : null;
    Widget identity(TextStyle style) => ModelIdentityLabel(
      provider: prefix,
      model: prefix == null ? label : account!.modelLabel,
      style: style,
    );
    if (menu) {
      return Tooltip(
        message: context.strings.chooseModel,
        excludeFromSemantics: true,
        child: AppPressable(
          key: const ValueKey('composer-model-menu'),
          minSize: 48,
          semanticLabel: context.strings.chooseModelBuild(label),
          onTap: widget.onMenuSelect,
          borderRadius: BorderRadius.circular(12),
          child: ExcludeSemantics(
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: surf?.model ?? colors.fill1,
                border: surf == null
                    ? null
                    : Border.all(color: surf.rim, width: .8),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  glyph ??
                      Icon(
                        LucideIcons.plug,
                        size: glyphSize,
                        color: colors.labelSecondary,
                      ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: identity(
                      AppTextStyles.menuLabel.copyWith(
                        color: colors.labelPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    LucideIcons.chevronsUpDown,
                    size: 16,
                    color: colors.labelSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Tooltip(
      excludeFromSemantics: true,
      message: context.strings.chooseModel,
      child: AppPressable(
        key: widget.anchorKey ?? _anchor,
        minSize: widget.mobile ? 48 : 44,
        semanticLabel: context.strings.chooseModelBuild(label),
        onTap: widget.enabled
            ? () => showChatModels(
                context,
                ref,
                anchorKey: widget.anchorKey ?? _anchor,
              )
            : null,
        borderRadius: BorderRadius.circular(16),
        child: ExcludeSemantics(
          child: Container(
            margin: raised
                ? EdgeInsets.symmetric(
                    vertical: widget.mobile ? 6 : 4,
                    horizontal: widget.iconOnly ? 6 : 0,
                  )
                : EdgeInsets.zero,
            constraints: BoxConstraints(minHeight: raised ? 36 : 44),
            decoration: raised
                ? BoxDecoration(
                    color: surf?.model ?? colors.bgTertiary,
                    border: surf == null
                        ? colors.composerControlBorder(context)
                        : Border.all(
                            color: surf.rim,
                            width: .8,
                            strokeAlign: BorderSide.strokeAlignOutside,
                          ),
                    borderRadius: BorderRadius.circular(20),
                  )
                : null,
            padding: widget.iconOnly
                ? EdgeInsets.zero
                : EdgeInsets.symmetric(horizontal: raised ? 12 : 8),
            child: widget.iconOnly
                ? Center(
                    heightFactor: 1,
                    child:
                        glyph ??
                        Icon(
                          LucideIcons.plug,
                          size: glyphSize,
                          color: colors.labelSecondary,
                        ),
                  )
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (glyph != null) ...[glyph, const SizedBox(width: 5)],
                        Flexible(
                          child: identity(
                            (widget.mobile
                                    ? AppTextStyles.footnote
                                    : AppTextStyles.modelLabel)
                                .copyWith(
                                  color: raised
                                      ? colors.labelPrimary
                                      : colors.labelSecondary,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
