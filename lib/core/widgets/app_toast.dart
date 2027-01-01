import 'package:towork/l10n/strings.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_text_styles.dart';
import 'app_pressable.dart';

part 'app_toast_anchor.dart';

/// 普通提示点按收起。带撤销等操作时，保留独立的关闭入口。
class AppToast {
  AppToast._();

  static OverlayEntry? _current;

  /// Capture application-owned presentation dependencies while a page exists.
  /// The returned callback can show feedback after that page closes, and safely
  /// becomes a no-op when the application's root overlay is disposed.
  static ValueChanged<String> presenter(BuildContext context) {
    final overlay = Overlay.of(context, rootOverlay: true);
    final colors = AppColors.of(context);
    return (message) => _show(overlay, colors, message: message);
  }

  /// The optional dismissal callback can only remove this particular toast.
  static VoidCallback show(
    BuildContext context, {
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(milliseconds: 2500),
    bool completion = false,
  }) {
    return _show(
      Overlay.of(context, rootOverlay: true),
      AppColors.of(context),
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
      completion: completion,
    );
  }

  /// Passive feedback centered in the visible viewport. The returned callback
  /// dismisses only this message if it is still visible.
  static VoidCallback showCentered(BuildContext context, String message) =>
      _show(
        Overlay.of(context, rootOverlay: true),
        AppColors.of(context),
        message: message,
        centered: true,
      );

  static VoidCallback _show(
    OverlayState overlay,
    AppColors colors, {
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(milliseconds: 2500),
    bool completion = false,
    bool centered = false,
  }) {
    if (!overlay.mounted) return () {};
    dismiss();

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _ToastWidget(
        colors: colors,
        duration: duration,
        completion: completion,
        centered: centered,
        onTimeout: () => _dismissIfCurrent(entry),
        message: message,
        actionLabel: actionLabel,
        onAction: onAction == null
            ? null
            : () {
                // Removal is reflected on the next frame. Ignore a second tap
                // or a tap on feedback already replaced by a newer message.
                if (!identical(_current, entry)) return;
                dismiss();
                onAction();
              },
      ),
    );
    _current = entry;
    overlay.insert(entry);
    return () => _dismissIfCurrent(entry);
  }

  static void dismiss() {
    final entry = _current;
    _current = null;
    entry?.remove();
    entry?.dispose();
  }

  static void _dismissIfCurrent(OverlayEntry entry) {
    if (identical(_current, entry)) dismiss();
  }
}

class _ToastWidget extends StatefulWidget {
  const _ToastWidget({
    required this.colors,
    required this.duration,
    required this.onTimeout,
    required this.message,
    required this.centered,
    this.actionLabel,
    this.onAction,
    this.completion = false,
  });

  final bool completion, centered;
  final AppColors colors;
  final Duration duration;
  final VoidCallback onTimeout;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<_ToastWidget> createState() => _ToastWidgetState();
}

class _ToastWidgetState extends State<_ToastWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  )..forward();

  late final _progress = _controller.drive(CurveTween(curve: Curves.easeOut));
  late final _completionScale = Tween<double>(
    begin: .92,
    end: 1,
  ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(_controller);
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _controller.value = 1;
    final interactive = widget.onAction != null && widget.actionLabel != null;
    if (interactive && MediaQuery.accessibleNavigationOf(context)) {
      // A screen-reader user needs enough time to reach the action or close.
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer(widget.duration, widget.onTimeout);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final insets = media.viewInsets;
    final padding = media.padding;
    final bottom = math.max(padding.bottom, insets.bottom);
    final editor = widget.centered
        ? null
        : AppToastAnchor._bottomInset(context);
    final hasAction = widget.onAction != null && widget.actionLabel != null;
    final cap =
        (hasAction ? 316 : 296) *
        (media.textScaler.scale(12) / 12).clamp(1.0, 1.45);
    return Positioned.fill(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          math.max(padding.left, insets.left) + 16,
          math.max(padding.top, insets.top),
          math.max(padding.right, insets.right) + 16,
          bottom,
        ),
        child: LayoutBuilder(
          builder: (context, bounds) {
            // Leave the composer accessible where possible. With a landscape
            // keyboard the entire remaining height may be only one line.
            final desired = editor == null
                ? 80.0
                : math.max(0.0, editor - bottom + 10);
            final gap = widget.centered
                ? 0.0
                : (bounds.maxHeight - 136).clamp(0.0, desired);
            final tight = bounds.maxHeight - gap < 110;
            return Padding(
              padding: EdgeInsets.only(bottom: gap),
              child: Align(
                alignment: widget.centered
                    ? Alignment.center
                    : Alignment.bottomCenter,
                child: IgnorePointer(
                  ignoring: widget.centered,
                  child: FadeTransition(
                    opacity: _progress,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: widget.centered || tight
                            ? Offset.zero
                            : const Offset(0, .12),
                        end: Offset.zero,
                      ).animate(_progress),
                      child: Material(
                        type: MaterialType.transparency,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: cap),
                          child: LayoutBuilder(builder: _body),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _body(BuildContext context, BoxConstraints bounds) {
    final c = Theme.of(context).extension<AppColors>() ?? widget.colors;
    final style = AppTextStyles.caption.copyWith(
      color: c.onToast,
      fontWeight: FontWeight.w500,
    );
    final scale =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) /
        style.fontSize!;
    final hasAction = widget.onAction != null && widget.actionLabel != null;
    final compact = bounds.maxHeight < 110;
    final stacked = hasAction && !compact && bounds.maxWidth < 238 * scale;
    final narrow = bounds.maxWidth < 228;
    final contrast = MediaQuery.highContrastOf(context);
    final message = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.completion && !narrow)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ExcludeSemantics(
              child: ScaleTransition(
                scale: _completionScale,
                child: Icon(
                  LucideIcons.circleCheck,
                  size: 16,
                  color: c.onToast,
                ),
              ),
            ),
          ),
        Flexible(
          child: Semantics(
            liveRegion: true,
            child: Text(
              widget.message,
              style: style,
              textAlign: hasAction ? TextAlign.start : TextAlign.center,
              maxLines: compact
                  ? 1
                  : scale > 1.3 || widget.centered
                  ? 4
                  : 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );

    final action = AppPressable(
      key: const ValueKey('toast-action'),
      borderRadius: AppRadii.brFull,
      plushPlacement: null,
      onTap: widget.onAction,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            widget.actionLabel ?? '',
            style: style.copyWith(fontWeight: FontWeight.w700),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
    final close = AppPressable(
      key: const ValueKey('toast-dismiss'),
      semanticLabel: context.strings.dismiss,
      borderRadius: AppRadii.brFull,
      plushPlacement: null,
      onTap: widget.onTimeout,
      child: SizedBox.square(
        dimension: 44,
        child: Icon(
          LucideIcons.x,
          size: 15,
          color: c.onToast.withValues(alpha: contrast ? 1 : .76),
        ),
      ),
    );
    final vertical = compact
        ? 1.0
        : hasAction
        ? 12.0
        : 8.0;
    final horizontal = narrow ? 8.0 : 14.0;
    final body = Padding(
      padding: EdgeInsetsDirectional.only(
        start: horizontal,
        end: hasAction ? 0 : horizontal,
      ),
      child: stacked
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      top: 14,
                      end: horizontal,
                    ),
                    child: message,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: action),
                    close,
                  ],
                ),
              ],
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: vertical),
                    child: message,
                  ),
                ),
                if (hasAction) ...[
                  if (!narrow) ...[
                    const SizedBox(width: 10),
                    Container(
                      width: 1,
                      height: 13,
                      color: c.onToast.withValues(alpha: .23),
                    ),
                  ],
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: bounds.maxWidth * .4),
                    child: action,
                  ),
                  close,
                ],
              ],
            ),
    );

    // The painted pill is smaller than its touch targets. Buttons keep their
    // entire 44-point area, including the transparent strip above and below.
    final inset = hasAction && !compact ? 4.0 : 0.0;
    final pill = Stack(
      children: [
        Positioned.fill(
          top: inset,
          bottom: inset,
          child: DecoratedBox(
            key: const ValueKey('toast-surface'),
            decoration: BoxDecoration(
              color: c.toastBackground.withValues(alpha: contrast ? 1 : .94),
              borderRadius: BorderRadius.circular(hasAction ? 18 : 16),
              boxShadow: contrast
                  ? null
                  : const [
                      BoxShadow(
                        color: Color(0x17000000),
                        blurRadius: 12,
                        offset: Offset(0, 3),
                      ),
                      BoxShadow(
                        color: Color(0x0A000000),
                        blurRadius: 3,
                        offset: Offset(0, 1),
                      ),
                    ],
            ),
          ),
        ),
        body,
      ],
    );
    if (hasAction || widget.centered) return pill;
    return Semantics(
      onDismiss: widget.onTimeout,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTimeout,
        excludeFromSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(widthFactor: 1, heightFactor: 1, child: pill),
        ),
      ),
    );
  }
}
