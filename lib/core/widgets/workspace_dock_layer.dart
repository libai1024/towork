import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';

/// Keeps an existing bottom dock floating, but reserves its actual measured
/// height plus a visual gap at the end of the scrollable content. Dock and
/// content remain separately mounted; this never consumes SafeArea twice.
class WorkspaceDockLayer extends StatefulWidget {
  const WorkspaceDockLayer({
    super.key,
    required this.content,
    this.dock,
    this.gap = 16,
    this.initialDockExtent = 72,
  });

  final Widget Function(BuildContext context, double clearance) content;
  final Widget? dock;
  final double gap;
  final double initialDockExtent;

  @override
  State<WorkspaceDockLayer> createState() => _WorkspaceDockLayerState();
}

class _WorkspaceDockLayerState extends State<WorkspaceDockLayer> {
  final _dockKey = GlobalKey();
  bool _scheduled = false;
  double? _extent;

  @override
  void initState() {
    super.initState();
    _measureAfterLayout();
  }

  @override
  void didUpdateWidget(WorkspaceDockLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dock == null) {
      _extent = null;
    } else if (oldWidget.dock == null) {
      _measureAfterLayout();
    }
  }

  void _measureAfterLayout() {
    if (_scheduled || widget.dock == null) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || widget.dock == null) return;
      final target = _dockKey.currentContext?.findRenderObject();
      if (target is! RenderBox || !target.hasSize) return;
      final extent = target.size.height;
      if (extent != _extent) setState(() => _extent = extent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final dock = widget.dock;
    final paper = AppColors.of(context).bgGround;
    final clearance = dock == null
        ? 0.0
        : (_extent ?? widget.initialDockExtent) + widget.gap;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.content(context, clearance),
        if (dock != null) ...[
          // Fade scrolling text before it reaches the floating controls. The
          // background does not change dock measurement or intercept drags.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: clearance,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, .35, 1],
                    colors: [
                      paper.withValues(alpha: 0),
                      paper.withValues(alpha: .96),
                      paper,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: NotificationListener<SizeChangedLayoutNotification>(
              onNotification: (_) {
                _measureAfterLayout();
                return true;
              },
              child: SizeChangedLayoutNotifier(key: _dockKey, child: dock),
            ),
          ),
        ],
      ],
    );
  }
}
