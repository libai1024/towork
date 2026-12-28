import 'package:towork/l10n/strings.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_text_styles.dart';
import 'app_pressable.dart';

/// 轻提示（规范 §4.6）：底部浮出胶囊，反色底 + 白字，r-full，
/// 2.5s 自动消失，可带一个操作按钮（如「撤销」「恢复」）。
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
      Overlay.of(context),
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
    duration: const Duration(milliseconds: 250),
  )..forward();

  late final _progress = _controller.drive(CurveTween(curve: Curves.easeOut));
  late final _completionScale = Tween<double>(
    begin: .8,
    end: 1,
  ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(_controller);
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _controller.value = 1;
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, widget.onTimeout);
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
    return Positioned.fill(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          math.max(padding.left, insets.left) + 16,
          math.max(padding.top, insets.top),
          math.max(padding.right, insets.right) + 16,
          math.max(padding.bottom, insets.bottom),
        ),
        child: LayoutBuilder(
          builder: (context, bounds) {
            // Leave the composer accessible where possible. With a landscape
            // keyboard the entire remaining height may be only one line.
            final gap = widget.centered
                ? 0.0
                : (bounds.maxHeight - 144).clamp(0.0, 96.0);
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
                            : const Offset(0, .3),
                        end: Offset.zero,
                      ).animate(_progress),
                      child: Material(
                        color: Colors.transparent,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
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
    final c = widget.colors;
    final style = AppTextStyles.body.copyWith(color: c.onToast);
    final scale =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) /
        style.fontSize!;
    final hasAction = widget.onAction != null && widget.actionLabel != null;
    final compact = bounds.maxHeight < 110;
    final stacked = hasAction && !compact && bounds.maxWidth < 265 * scale;
    final message = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.completion && bounds.maxWidth >= 240)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ExcludeSemantics(
              child: ScaleTransition(
                scale: _completionScale,
                child: Icon(
                  LucideIcons.circleCheck,
                  size: 20,
                  color: c.onToast,
                ),
              ),
            ),
          ),
        Flexible(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 0 : 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                widget.message,
                style: style,
                maxLines: widget.centered
                    ? null
                    : compact
                    ? 1
                    : scale > 1.3
                    ? 4
                    : 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ],
    );
    final action = AppPressable(
      key: const ValueKey('toast-action'),
      borderRadius: AppRadii.brFull,
      onTap: widget.onAction,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            widget.actionLabel ?? '',
            style: style.copyWith(fontWeight: FontWeight.w600),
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
      onTap: widget.onTimeout,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Icon(Icons.close, size: 18, color: c.onToast),
      ),
    );
    return Container(
      key: const ValueKey('toast-surface'),
      padding: EdgeInsets.symmetric(
        horizontal: bounds.maxWidth < 240 ? 6 : 16,
        vertical: compact ? 0 : 4,
      ),
      decoration: BoxDecoration(
        color: c.toastBackground,
        borderRadius: stacked || scale > 1.3 ? AppRadii.brXxl : AppRadii.brFull,
      ),
      child: stacked
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(child: message),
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
                Flexible(child: message),
                if (hasAction) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: bounds.maxWidth * .4),
                    child: action,
                  ),
                ],
                if (!widget.centered) close,
              ],
            ),
    );
  }
}
