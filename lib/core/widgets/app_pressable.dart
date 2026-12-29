import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';
import 'plush_edge.dart';

/// Shared pointer, touch and keyboard interaction with visible focus.
class AppPressable extends StatefulWidget {
  const AppPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.minSize = 44,
    this.compact = false,
    this.autofocus = false,
    this.focusNode,
    this.behavior = HitTestBehavior.opaque,
    this.borderRadius,
    this.edgeOutline,
    this.plushPlacement = PlushPlacement.inside,
    this.semanticLabel,
  });
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double minSize;

  /// Dense menu rows opt into their own minimum, with content-led height.
  final bool compact;
  final bool autofocus;
  final FocusNode? focusNode;
  final HitTestBehavior behavior;
  final BorderRadius? borderRadius;
  final ShapeBorder? edgeOutline;
  final PlushPlacement? plushPlacement;
  final String? semanticLabel;
  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable> {
  bool _pressed = false, _hover = false, _focus = false;
  Offset? _contact;
  int _pressSerial = 0;
  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final targetSize = enabled && !widget.compact && widget.minSize < 44
        ? 44.0
        : widget.minSize;
    final c = AppColors.of(context);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        autofocus: widget.autofocus,
        focusNode: widget.focusNode,
        enabled: enabled,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              if (widget.onTap != null && widget.borderRadius != null) {
                setState(() {
                  _contact = null;
                  _pressSerial++;
                });
              }
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: widget.behavior,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onTapDown: enabled
              ? (details) => setState(() {
                  _pressed = true;
                  _contact = details.localPosition;
                  _pressSerial++;
                })
              : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedOpacity(
            opacity: _pressed ? AppMotion.pressOpacity : 1,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppMotion.press,
            child: Container(
              constraints: BoxConstraints(
                minWidth: targetSize,
                minHeight: targetSize,
              ),
              foregroundDecoration: BoxDecoration(
                color: _hover ? c.labelPrimary.withValues(alpha: .06) : null,
                borderRadius: widget.borderRadius ?? BorderRadius.circular(8),
                border: _focus ? Border.all(color: c.labelPrimary) : null,
              ),
              child:
                  widget.borderRadius == null || widget.plushPlacement == null
                  ? widget.child
                  : PlushEdge.around(
                      context,
                      radius: widget.borderRadius!,
                      outline: widget.edgeOutline,
                      placement: widget.plushPlacement!,
                      interaction: enabled
                          ? PlushInteraction(
                              pressed: _pressed,
                              pressSerial: _pressSerial,
                              contact: _contact,
                              highlighted: _hover || _focus,
                            )
                          : null,
                      child: widget.child,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
