import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import 'model_action_button.dart';

/// Keep the editor in the same scroll view while the keyboard changes the
/// available space. A short landscape sheet places its actions beside the form.
class SettingsEditorLayout extends StatefulWidget {
  const SettingsEditorLayout({
    super.key,
    required this.title,
    required this.onSave,
    required this.saving,
    required this.saveKey,
    required this.saveLabel,
    required this.children,
    this.handleKey,
    this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 6),
  });

  final String title;
  final VoidCallback? onSave;
  final bool saving;
  final Key saveKey;
  final Key? handleKey;
  final String saveLabel;
  final EdgeInsets padding;
  final List<Widget> children;

  @override
  State<SettingsEditorLayout> createState() => _SettingsEditorLayoutState();
}

class _SettingsEditorLayoutState extends State<SettingsEditorLayout> {
  double _drag = 0;

  void _close() {
    if (!widget.saving) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final side = bounds.maxHeight < 132 && bounds.maxWidth >= 340;
        final compact = bounds.maxHeight < 200;
        final close = ModelActionButton(
          label: context.strings.close,
          icon: LucideIcons.x,
          onPressed: widget.saving ? null : _close,
        );
        final save = ModelActionButton(
          key: widget.saveKey,
          label: widget.saveLabel,
          icon: LucideIcons.check,
          primary: true,
          loading: widget.saving,
          onPressed: widget.onSave,
        );
        final header = GestureDetector(
          key: widget.handleKey,
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (_) => _drag = 0,
          onVerticalDragUpdate: (details) => _drag += details.delta.dy,
          onVerticalDragEnd: (details) {
            if (_drag >= 48 ||
                (_drag > 0 && (details.primaryVelocity ?? 0) > 600)) {
              _close();
            }
          },
          child: side
              ? Semantics(
                  label: widget.title,
                  container: true,
                  explicitChildNodes: true,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Flex(
                      direction: bounds.maxHeight >= 96
                          ? Axis.vertical
                          : Axis.horizontal,
                      mainAxisSize: MainAxisSize.min,
                      children: [close, save],
                    ),
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!compact)
                      Container(
                        width: 32,
                        height: 4,
                        margin: const EdgeInsets.only(top: 8),
                        decoration: BoxDecoration(
                          color: c.fill3,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        children: [
                          close,
                          Expanded(
                            child: Text(
                              widget.title,
                              textAlign: TextAlign.center,
                              maxLines: compact ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  (compact
                                          ? AppTextStyles.subhead
                                          : AppTextStyles.title3)
                                      .copyWith(color: c.labelPrimary),
                            ),
                          ),
                          save,
                        ],
                      ),
                    ),
                  ],
                ),
        );
        return Flex(
          direction: side ? Axis.horizontal : Axis.vertical,
          textDirection: side ? TextDirection.rtl : null,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: side
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.stretch,
          children: [
            header,
            Flexible(
              fit: side ? FlexFit.tight : FlexFit.loose,
              child: SingleChildScrollView(
                primary: false,
                padding: widget.padding,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.children,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
