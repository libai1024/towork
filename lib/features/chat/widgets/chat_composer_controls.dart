import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Normally puts the editor above the actions. A landscape keyboard may
/// leave only one row. Preserve the editable state when the two rows join.
class ChatComposerControls extends StatefulWidget {
  const ChatComposerControls({
    super.key,
    required this.entry,
    required this.leading,
    required this.trailing,
    required this.actionSize,
    this.modelBuilder,
    this.attachment,
  });

  final Widget entry, leading, trailing;
  final double actionSize;
  final Widget Function(bool iconOnly)? modelBuilder;
  final Widget? attachment;

  @override
  State<ChatComposerControls> createState() => _ChatComposerControlsState();
}

class _ChatComposerControlsState extends State<ChatComposerControls> {
  final _editor = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final action = widget.actionSize;
        final split =
            widget.modelBuilder != null && box.maxHeight >= action * 2;
        final compact = !split && box.maxWidth < 420;
        final model = widget.modelBuilder?.call(compact);
        final entry = ConstrainedBox(
          key: _editor,
          constraints: BoxConstraints(
            maxHeight: math.max(action, box.maxHeight - (split ? action : 0)),
          ),
          child: widget.entry,
        );
        final row = Row(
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
            const SizedBox(width: 8),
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
                  padding: const EdgeInsets.symmetric(horizontal: 4),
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
