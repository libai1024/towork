import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../theme/app_text_styles.dart';

/// On phones, open up a separate tool row once a draft would wrap between
/// the buttons. The editor keeps its identity when the keyboard moves.
class ChatComposerControls extends StatefulWidget {
  const ChatComposerControls({
    super.key,
    required this.entry,
    required this.leading,
    required this.trailing,
    required this.actionSize,
    this.singleRow = false,
    this.draft = '',
    this.modelBuilder,
    this.attachment,
  });

  final Widget entry, leading, trailing;
  final double actionSize;
  final bool singleRow;
  final String draft;
  final Widget Function(bool iconOnly)? modelBuilder;
  final Widget? attachment;

  @override
  State<ChatComposerControls> createState() => _ChatComposerControlsState();
}

class _ChatComposerControlsState extends State<ChatComposerControls> {
  final _editor = GlobalKey();

  bool _needsToolRow(BuildContext context, BoxConstraints box) {
    if (!widget.singleRow) return box.maxHeight >= widget.actionSize * 2;
    if (box.maxWidth < 320 || box.maxHeight < 200 || widget.draft.isEmpty) {
      return false;
    }
    // Very long pasted content doesn't need to be shaped a second time.
    if (widget.draft.length > 160 || widget.draft.contains('\n')) return true;
    final line = TextPainter(
      text: TextSpan(text: widget.draft, style: AppTextStyles.chatInput),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.localeOf(context),
      maxLines: 1,
    )..layout(maxWidth: box.maxWidth - widget.actionSize * 2 - 4);
    final wraps = line.didExceedMaxLines;
    line.dispose();
    return wraps;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final action = widget.actionSize;
        final split =
            widget.modelBuilder != null && _needsToolRow(context, box);
        final compact = !split && box.maxWidth < 420;
        final model = !split && widget.singleRow
            ? null
            : widget.modelBuilder?.call(compact);
        final entry = ConstrainedBox(
          key: _editor,
          constraints: BoxConstraints(
            maxHeight: math.max(action, box.maxHeight - (split ? action : 0)),
          ),
          child: widget.entry,
        );
        final row = Row(
          crossAxisAlignment: widget.singleRow
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.center,
          children: [
            widget.leading,
            if (split)
              Expanded(
                child: Align(alignment: Alignment.centerLeft, child: model),
              )
            else ...[
              if (model != null)
                ConstrainedBox(
                  constraints: compact
                      ? BoxConstraints.tightFor(width: action)
                      : BoxConstraints(maxWidth: box.maxWidth * .25),
                  child: model,
                ),
              Expanded(child: entry),
            ],
            if (!widget.singleRow) const SizedBox(width: 8),
            widget.trailing,
          ],
        );
        // A pending attachment can be taller than the opening above the IME.
        // Start at the send action and let the user scroll back to the chip.
        return SingleChildScrollView(
          primary: false,
          reverse: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ?widget.attachment,
              if (split)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.singleRow ? 12 : 4,
                  ),
                  child: entry,
                ),
              row,
            ],
          ),
        );
      },
    );
  }
}
