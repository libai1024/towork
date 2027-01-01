part of 'app_toast.dart';

/// Marks an editor above which short feedback can appear. The measurement is
/// local to the overlay. An inactive route cannot push another page's toast up.
class AppToastAnchor extends StatefulWidget {
  const AppToastAnchor({super.key, required this.child});
  final Widget child;

  static final _anchors = Expando<_AppToastAnchorState>();
  static double? _bottomInset(BuildContext context) {
    final owner = Overlay.maybeOf(context, rootOverlay: true);
    final anchor = owner == null ? null : _anchors[owner];
    anchor?._measure();
    return anchor?._inset;
  }

  @override
  State<AppToastAnchor> createState() => _AppToastAnchorState();
}

class _AppToastAnchorState extends State<AppToastAnchor> {
  OverlayState? _overlay;
  double? _inset;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Insets can move a single-line editor without changing its dimensions.
    MediaQuery.viewInsetsOf(context);
    MediaQuery.paddingOf(context);
    MediaQuery.sizeOf(context);
    final next = ModalRoute.isCurrentOf(context) == false
        ? null
        : Overlay.maybeOf(context, rootOverlay: true);
    if (next != _overlay) {
      _release();
      _overlay = next;
      if (next != null) AppToastAnchor._anchors[next] = this;
    }
    _measure();
  }

  void _release() {
    final owner = _overlay;
    if (owner != null && AppToastAnchor._anchors[owner] == this) {
      AppToastAnchor._anchors[owner] = null;
      _inset = null;
      if (AppToast._current != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => AppToast._current?.markNeedsBuild(),
        );
      }
    }
    _overlay = null;
  }

  void _measure() {
    if (_scheduled || _overlay == null) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || _overlay?.mounted != true) return;
      if (AppToastAnchor._anchors[_overlay!] != this) return;
      // A translated sheet can move without its editor rebuilding or resizing.
      // Observe frames while feedback is visible, without scheduling new ones.
      if (AppToast._current != null) _measure();
      final box = context.findRenderObject();
      final overlay = _overlay!.context.findRenderObject();
      if (box is! RenderBox ||
          overlay is! RenderBox ||
          !box.attached ||
          !box.hasSize ||
          !overlay.hasSize) {
        return;
      }
      final top = box.localToGlobal(Offset.zero, ancestor: overlay).dy;
      if (!top.isFinite) return;
      final distance = overlay.size.height - top;
      if (_inset != null && (distance - _inset!).abs() < .5) return;
      _inset = distance;
      AppToast._current?.markNeedsBuild();
    });
  }

  @override
  void deactivate() {
    _release();
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) {
    _measure();
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (notification) {
        _measure();
        return false;
      },
      child: SizeChangedLayoutNotifier(child: widget.child),
    );
  }
}
