import 'package:flutter/material.dart';

/// The keyboard can leave less than two rows in a landscape or split window.
/// Keep an editor on screen before reserving space for floating navigation.
// Two 48-point rows, up to 52 points of skin padding, and a 60-point header.
double chatHeaderClearance(BoxConstraints box) => box.maxHeight < 208 ? 0 : 60;

/// Empty chat and Quick Ask place the editor below the content. Give the
/// editor the actual remaining viewport limit, even when the keyboard moves.
class ChatComposerColumn extends StatelessWidget {
  const ChatComposerColumn({
    super.key,
    required this.content,
    required this.composer,
  });

  final Widget content, composer;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Column(
      children: [
        Expanded(child: content),
        ConstrainedBox(constraints: box.loosen(), child: composer),
      ],
    ),
  );
}

/// Lets messages pass beneath the composer while the final row stays reachable.
class ChatComposerLayout extends StatefulWidget {
  const ChatComposerLayout({
    super.key,
    required this.messages,
    required this.composer,
  });

  final Widget Function(double bottomPadding) messages;
  final Widget composer;

  @override
  State<ChatComposerLayout> createState() => _ChatComposerLayoutState();
}

class _ChatComposerLayoutState extends State<ChatComposerLayout> {
  final _composerKey = GlobalKey();
  double _height = 120;
  bool _scheduled = false;

  void _measure() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final height = _composerKey.currentContext?.size?.height;
      if (height != null && (height - _height).abs() > .5) {
        setState(() => _height = height);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _measure();
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          Positioned.fill(child: widget.messages(_height + 8)),
          Padding(
            padding: EdgeInsets.only(top: chatHeaderClearance(box)),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (_) {
                  _measure();
                  return false;
                },
                child: SizeChangedLayoutNotifier(
                  child: SizedBox(key: _composerKey, child: widget.composer),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
