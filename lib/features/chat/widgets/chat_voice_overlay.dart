import 'package:flutter/material.dart';

/// Leaves the original press recognizer mounted while its feedback covers the
/// chat. A moving Quick Ask card supplies its own clipped viewport.
class ChatVoiceOverlay extends StatefulWidget {
  const ChatVoiceOverlay({
    super.key,
    this.boundary,
    required this.stage,
    required this.press,
    required this.changes,
  });
  final GlobalKey? boundary;
  final WidgetBuilder stage;
  final Widget press;
  final VoiceOverlayController changes;
  @override
  State<ChatVoiceOverlay> createState() => _ChatVoiceOverlayState();
}

class VoiceOverlayController extends ChangeNotifier {
  double? composerHeight;

  void refresh() => notifyListeners();
}

class _ChatVoiceOverlayState extends State<ChatVoiceOverlay> {
  final _portal = OverlayPortalController()..show();
  final _scope = FocusScopeNode(debugLabel: 'Voice input');
  Rect? _rect;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    // An external keyboard may still own a suggestion, model or shortcut.
    // A held Space moves into this scope with the original recognizer and
    // must keep focus until its key-up.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_scope.hasFocus) _scope.requestFocus();
    });
  }

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleBounds();
  }

  @override
  void didUpdateWidget(ChatVoiceOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.boundary != oldWidget.boundary) {
      _rect = null;
      _scheduleBounds();
    }
  }

  void _scheduleBounds() {
    if (_scheduled || widget.boundary == null) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || widget.boundary == null) return;
      final overlay = Overlay.of(context);
      final boundary = widget.boundary?.currentContext?.findRenderObject();
      final root = overlay.context.findRenderObject();
      Rect? rect;
      if (boundary is RenderBox &&
          boundary.attached &&
          boundary.hasSize &&
          root is RenderBox) {
        rect =
            boundary.localToGlobal(Offset.zero, ancestor: root) & boundary.size;
      }
      if (rect != _rect) {
        _rect = rect;
        widget.changes.refresh();
      }
      // Follow the card's transition, IME and rotation on frames that already
      // exist. The callback does not request a new frame while idle.
      _scheduleBounds();
    });
  }

  @override
  Widget build(BuildContext context) => BlockSemantics(
    child: Semantics(
      container: true,
      child: FocusScope(
        node: _scope,
        child: OverlayPortal(
          controller: _portal,
          overlayChildBuilder: (_) => AnimatedBuilder(
            animation: widget.changes,
            builder: (context, _) {
              if (widget.boundary == null) {
                return SizedBox.expand(child: widget.stage(context));
              }
              final bounds = _rect;
              if (bounds == null) return const SizedBox.shrink();
              return Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fromRect(
                    rect: bounds,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(32),
                      child: widget.stage(context),
                    ),
                  ),
                ],
              );
            },
          ),
          child: ExcludeFocusTraversal(
            // OverlayPortal attaches the panel's accessibility tree to
            // this anchor. An offstage-only child would have zero width.
            child: SizedBox(
              width: double.infinity,
              height: widget.changes.composerHeight,
              child: Offstage(child: widget.press),
            ),
          ),
        ),
      ),
    ),
  );
}
