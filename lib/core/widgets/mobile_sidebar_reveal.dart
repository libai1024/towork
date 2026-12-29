import 'package:towork/l10n/strings.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../theme/app_colors.dart';
import 'workspace_history.dart';

/// A stationary sidebar revealed by sliding the full-width page to the right.
/// Owns only presentation, gestures and a local back-stack entry.
class MobileSidebarReveal extends StatefulWidget {
  const MobileSidebarReveal({
    super.key,
    required this.sidebar,
    this.endSidebar,
    required this.child,
  });

  final Widget sidebar;
  final Widget? endSidebar;
  final Widget child;

  @override
  State<MobileSidebarReveal> createState() => MobileSidebarRevealState();
}

class MobileSidebarRevealState extends State<MobileSidebarReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    lowerBound: -1,
    value: 0,
    duration: const Duration(milliseconds: 300),
  );
  LocalHistoryEntry? _history;
  final _menu = FocusScopeNode(debugLabel: 'workspace-menu');
  final _overview = FocusScopeNode(debugLabel: 'daily-overview');
  FocusNode? _returnTo;
  bool _sidebarMounted = false;
  double _dragSide = 1;
  double _width = 0;
  bool _disposing = false;
  double _revealWidth = 0;
  bool _dragStartedOpen = false;
  bool _dragging = false;

  void _prepareOpening({bool end = false}) {
    if (_history == null) {
      final source = FocusManager.instance.primaryFocus;
      // Returning to an editor would re-open the software keyboard on dismiss.
      _returnTo =
          source is! FocusScopeNode &&
              source?.context?.findAncestorWidgetOfExactType<EditableText>() ==
                  null
          ? source
          : null;
      source?.unfocus();
    }
    if (!end && !_sidebarMounted) {
      setState(() => _sidebarMounted = true);
    }
    final route = ModalRoute.of(context);
    if (_history == null && route != null) {
      _history = addWorkspaceHistory(
        route,
        onRemove: () {
          _history = null;
          if (!_disposing && mounted) _settle(0);
        },
      );
    }
  }

  void open() {
    _prepareOpening();
    _settle(1);
  }

  void openEnd() {
    if (widget.endSidebar == null) return;
    _prepareOpening(end: true);
    _settle(-1);
  }

  void close() {
    final entry = _history;
    if (entry != null) {
      entry.remove();
    } else {
      _settle(0);
    }
  }

  void _settle(double target) {
    if (MediaQuery.disableAnimationsOf(context) || _animation.value == target) {
      _animation.value = target;
      _focusAfterLayout(target);
    } else {
      _animation
          .animateTo(target, curve: Curves.easeOutCubic)
          .whenComplete(() => _focusAfterLayout(target));
    }
  }

  void _focusAfterLayout(double target) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _dragging ||
          _animation.value != target ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      if (target == 0) {
        final previous = _returnTo;
        _returnTo = null;
        final active = FocusManager.instance.primaryFocus;
        if (previous != null &&
            previous.context?.mounted == true &&
            previous.canRequestFocus &&
            (active == null ||
                active is FocusScopeNode ||
                !active.canRequestFocus ||
                _menu.hasFocus ||
                _overview.hasFocus)) {
          previous.requestFocus();
        }
        return;
      }
      final scope = target > 0 ? _menu : _overview;
      final inside = scope.context;
      if (inside == null || !inside.mounted || scope.hasFocus) return;
      final first = FocusTraversalGroup.of(inside)
          .findFirstFocus(scope, ignoreCurrentFocus: true);
      (first ?? scope).requestFocus();
    });
  }

  Widget _panel(FocusScopeNode node, Widget child, {required bool visible}) =>
      Offstage(
        offstage: !visible,
        child: GestureDetector(
          onHorizontalDragStart: _dragStart,
          onHorizontalDragUpdate: _dragUpdate,
          onHorizontalDragEnd: _dragEnd,
          onHorizontalDragCancel: _dragCancel,
          child: CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.escape): close},
            child: FocusScope(
              node: node,
              canRequestFocus: visible,
              descendantsAreFocusable: visible,
              child: child,
            ),
          ),
        ),
      );

  void _dragStart(DragStartDetails details) {
    _dragging = true;
    _dragStartedOpen = _animation.value.abs() > .5;
    _dragSide = _animation.value == 0
        ? (widget.endSidebar != null && details.globalPosition.dx > _width / 2
              ? -1
              : 1)
        : _animation.value.sign;
    _animation.stop();
  }

  void _dragUpdate(DragUpdateDetails details) {
    if (_revealWidth <= 0) return;
    final next = (_animation.value + details.delta.dx / _revealWidth).clamp(
      _dragSide < 0 ? -1.0 : 0.0,
      _dragSide < 0 ? 0.0 : 1.0,
    );
    if (next != 0) _prepareOpening(end: next < 0);
    _animation.value = next;
  }

  void _dragEnd(DragEndDetails details) {
    _dragging = false;
    final velocity = details.primaryVelocity ?? 0;
    final shouldOpen = velocity.abs() > 450
        ? velocity * _dragSide > 0
        : _animation.value.abs() > .5;
    shouldOpen ? (_dragSide < 0 ? openEnd() : open()) : close();
  }

  void _dragCancel() {
    // Losing the arena to a tap, long press or vertical scroll is not a swipe.
    if (!_dragging) return;
    _dragging = false;
    _dragStartedOpen ? (_dragSide < 0 ? openEnd() : open()) : close();
  }

  @override
  void dispose() {
    _disposing = true;
    _history?.remove();
    _overview.dispose();
    _menu.dispose();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth;
        _revealWidth = math
            .min(
              380.0,
              math.min(constraints.maxWidth * .85, constraints.maxWidth - 48),
            )
            .clamp(0.0, double.infinity);
        return ClipRect(
          child: ColoredBox(
            color: c.bgSecondary,
            child: AnimatedBuilder(
              animation: _animation,
              child: RepaintBoundary(child: widget.child),
              builder: (context, page) {
                final progress = _animation.value.abs();
                final revealed = progress > 0;
                final corners = BorderRadius.circular(36 * progress);
                final outline = RoundedSuperellipseBorder(
                  borderRadius: corners,
                  side: BorderSide(
                    color: c.labelPrimary.withValues(alpha: .1 * progress),
                    width: .65,
                  ),
                );
                return Semantics(
                  scopesRoute: revealed,
                  container: revealed,
                  explicitChildNodes: true,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_sidebarMounted)
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: _revealWidth,
                          child: _panel(
                            _menu,
                            widget.sidebar,
                            visible: _animation.value > 0,
                          ),
                        ),
                      // Release the daily panel and its date filters once closed.
                      // Keep the drag recognizer mounted until the finger lifts.
                      if (widget.endSidebar != null &&
                          (_animation.value < 0 ||
                              (_dragging && _dragSide < 0)))
                        Positioned(
                          right: 0,
                          top: 0,
                          bottom: 0,
                          width: _revealWidth,
                          child: _panel(
                            _overview,
                            widget.endSidebar!,
                            visible: _animation.value < 0,
                          ),
                        ),
                      Transform.translate(
                        offset: Offset(_revealWidth * _animation.value, 0),
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: outline,
                            shadows: revealed
                                ? [
                                    BoxShadow(
                                      color: c.labelPrimary.withValues(
                                        alpha: .07 * progress,
                                      ),
                                      blurRadius: 28,
                                      offset: const Offset(-8, 0),
                                    ),
                                  ]
                                : const [],
                          ),
                          child: ClipRSuperellipse(
                            key: const ValueKey('mobile-reveal-surface'),
                            borderRadius: corners,
                            child: DecoratedBox(
                              position: DecorationPosition.foreground,
                              decoration: ShapeDecoration(shape: outline),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ExcludeFocus(
                                    excluding: revealed,
                                    child: ExcludeSemantics(
                                      excluding: revealed,
                                      child: IgnorePointer(
                                        ignoring: revealed,
                                        child: page,
                                      ),
                                    ),
                                  ),
                                  if (revealed)
                                    Semantics(
                                      label: _animation.value < 0
                                          ? context
                                                .strings
                                                .collapseDailyOverview
                                          : context.strings.collapseSidebar,
                                      button: true,
                                      onTap: close,
                                      child: GestureDetector(
                                        key: const ValueKey(
                                          'mobile-sidebar-dismiss',
                                        ),
                                        behavior: HitTestBehavior.opaque,
                                        excludeFromSemantics: true,
                                        onTap: close,
                                        onHorizontalDragStart: _dragStart,
                                        onHorizontalDragUpdate: _dragUpdate,
                                        onHorizontalDragEnd: _dragEnd,
                                        onHorizontalDragCancel: _dragCancel,
                                        child: ColoredBox(
                                          color: c.bgGround.withValues(
                                            alpha: .48 * progress,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (widget.endSidebar != null)
                        Positioned(
                          right: 0,
                          top: 0,
                          bottom: 0,
                          width: constraints.maxWidth * .25,
                          child: _SwipeHitRegion(
                            child: IgnorePointer(
                              ignoring: revealed,
                              child: GestureDetector(
                                key: const ValueKey('mobile-overview-edge'),
                                behavior: HitTestBehavior.translucent,
                                excludeFromSemantics: true,
                                onHorizontalDragStart: _dragStart,
                                onHorizontalDragUpdate: _dragUpdate,
                                onHorizontalDragEnd: _dragEnd,
                                onHorizontalDragCancel: _dragCancel,
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        // Match the physical side of the screen, independent of
                        // the width of the revealed sidebar. Translucent hit
                        // testing lets taps and vertical scrolling reach content.
                        width: constraints.maxWidth * .25,
                        child: _SwipeHitRegion(
                          child: IgnorePointer(
                            ignoring: revealed,
                            child: GestureDetector(
                              key: const ValueKey('mobile-sidebar-edge'),
                              behavior: HitTestBehavior.translucent,
                              excludeFromSemantics: true,
                              onHorizontalDragStart: _dragStart,
                              onHorizontalDragUpdate: _dragUpdate,
                              onHorizontalDragEnd: _dragEnd,
                              onHorizontalDragCancel: _dragCancel,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// A childless gesture detector uses the edge for hit testing, not painting.
/// Actual siblings still reserve decorative clearance; these don't occlude it.
class _SwipeHitRegion extends SingleChildRenderObjectWidget {
  const _SwipeHitRegion({required super.child});

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderSwipeHitRegion();
}

class _RenderSwipeHitRegion extends RenderProxyBox {
  @override
  Rect get paintBounds => Rect.zero;

  @override
  void paint(PaintingContext context, Offset offset) {}
}
