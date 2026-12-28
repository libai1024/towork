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
import '../../../domain/ai/model_gateway.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../theme/app_colors.dart';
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
  });
  final bool enabled;
  final bool mobile;
  final bool iconOnly;
  final GlobalKey? anchorKey;

  @override
  ConsumerState<ChatModelButton> createState() => _ChatModelButtonState();
}

class _ChatModelButtonState extends ConsumerState<ChatModelButton> {
  final _anchor = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final raised = colors.whitePreview;
    final model = ref.watch(chatModelProvider);
    final accounts = ref.watch(liveModelAccountsProvider);
    final account = accounts?.active;
    final live = ref.watch(localChatRuntimeProvider) != null;
    final automatic =
        live &&
        account != null &&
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
    final custom =
        !automatic && account?.profile.product == ProviderKind.custom;
    final glyphSize = widget.iconOnly ? 19.0 : 15.0;
    final glyph = automatic
        ? Icon(LucideIcons.route, size: glyphSize, color: colors.labelSecondary)
        : account != null || !live
        ? BrandLogo(
            brand: account?.iconFor() ?? brandOfModel(model),
            size: glyphSize,
          )
        : null;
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
                    color: colors.bgTertiary,
                    border: colors.composerControlBorder(context),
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
                          child: ModelIdentityLabel(
                            provider: custom
                                ? accounts!.providerName(account!)
                                : null,
                            model: custom ? account!.profile.model : label,
                            style: AppTextStyles.modelLabel.copyWith(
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
