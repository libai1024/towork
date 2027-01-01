import 'package:towork/l10n/strings.dart';

import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/workspace_layout.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_text_styles.dart';
import 'app_pressable.dart';
import 'glass_surface.dart';

/// Inset, continuous-corner sheets on phones; compact dialogs on desktop.
class AppSheet {
  AppSheet._();

  /// Finish the form that submitted the write, even if another page opened
  /// while waiting for storage. Use a context inside the sheet.
  static void finish<T>(BuildContext context, [T? result]) {
    if (!context.mounted) return;
    final route = ModalRoute.of(context);
    if (route is! PopupRoute || !route.isActive) return;
    final navigator = route.navigator!;
    if (route.isCurrent) {
      navigator.pop(result);
    } else {
      navigator.removeRoute(route, result);
    }
  }

  /// Keeps the original pointer down while a press-and-hold action is live.
  /// Pushing a popup route would cancel the gesture before pointer up.
  static Future<void> showDuringGesture(
    BuildContext context, {
    required String title,
    required Widget child,
  }) async {
    final colors = AppColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final sheet = Scaffold.of(context).showBottomSheet(
      (sheetContext) => BlockSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ModalBarrier(
              color: colors.scrim.withValues(alpha: dark ? .36 : .18),
              semanticsLabel: MaterialLocalizations.of(sheetContext)
                  .modalBarrierDismissLabel,
              onDismiss: () => Navigator.of(sheetContext).maybePop(),
            ),
            SafeArea(
              minimum: const EdgeInsets.all(8),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: _SheetSurface(
                    title: title,
                    mobile: true,
                    child: child,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      constraints: const BoxConstraints(minWidth: double.infinity),
      backgroundColor: Colors.transparent,
      elevation: 0,
      enableDrag: false,
      showDragHandle: false,
    );
    await sheet.closed;
  }

  static Future<T?> show<T>(
    BuildContext context, {
    required Widget child,
    String? title,
    Widget? titleLeading,
    Widget? titleContent,
    bool isScrollControlled = true,
    bool dismissible = true,
    bool compactForKeyboard = false,
    bool guarded = false,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final transition = reduceMotion
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: Duration(milliseconds: 260),
            reverseDuration: Duration(milliseconds: 220),
          );
    // 遮罩走 scrim token（黑色基底），沿用既有的明暗两档透明度。
    final barrier = AppColors.of(context).scrim
        .withValues(alpha: dark ? .36 : .18);
    if (usesDesktopWorkspace(MediaQuery.sizeOf(context))) {
      return showDialog<T>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: dismissible,
        barrierColor: barrier,
        animationStyle: transition,
        builder: (dialogContext) => Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.all(24),
          insetAnimationDuration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: MediaQuery.sizeOf(dialogContext).height * .85,
            ),
            child: _SheetSurface(
              title: title,
              titleLeading: titleLeading,
              titleContent: titleContent,
              child: child,
            ),
          ),
        ),
      );
    }
    // Keep search state, focus and any in-flight request as the IME changes
    // the title row into a trailing close button.
    final body = compactForKeyboard
        ? KeyedSubtree(key: GlobalKey(), child: child)
        : child;
    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: false,
      useSafeArea: true,
      isDismissible: dismissible,
      // Flutter's native sheet drag calls pop directly, bypassing PopScope.
      enableDrag: dismissible && !guarded,
      isScrollControlled: isScrollControlled,
      backgroundColor: Colors.transparent,
      barrierColor: barrier,
      elevation: 0,
      showDragHandle: false,
      sheetAnimationStyle: transition,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (sheetContext) {
        final media = MediaQuery.of(sheetContext);
        final sheet = Padding(
          padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.max(
                  0,
                  media.size.height -
                      media.viewInsets.bottom -
                      media.viewPadding.top -
                      media.viewPadding.bottom -
                      24,
                ),
              ),
              child: _SheetSurface(
                title: title,
                titleLeading: titleLeading,
                titleContent: titleContent,
                mobile: true,
                showHandle: dismissible,
                compact:
                    compactForKeyboard &&
                    media.viewInsets.bottom > 0 &&
                    media.size.height -
                            media.viewInsets.bottom -
                            media.viewPadding.vertical <
                        232,
                child: body,
              ),
            ),
          ),
        );
        return guarded && dismissible ? _GuardedSheetDrag(child: sheet) : sheet;
      },
    );
  }
}

/// Allow the header to follow a pull without committing to a dismissal until
/// the route has checked active saves and unsaved drafts.
class _GuardedSheetDrag extends StatefulWidget {
  const _GuardedSheetDrag({required this.child});
  final Widget child;

  @override
  State<_GuardedSheetDrag> createState() => _GuardedSheetDragState();
}

class _GuardedSheetDragState extends State<_GuardedSheetDrag> {
  double _drag = 0;

  void _reset() => setState(() => _drag = 0);

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      excludeFromSemantics: true,
      onVerticalDragUpdate: (event) =>
          setState(() => _drag = math.max(0, _drag + event.delta.dy)),
      onVerticalDragCancel: _reset,
      onVerticalDragEnd: (event) {
        final dismiss =
            _drag > 72 || (_drag > 0 && (event.primaryVelocity ?? 0) > 700);
        _reset();
        if (dismiss) Navigator.of(context).maybePop();
      },
      child: AnimatedContainer(
        duration: reduced || _drag > 0
            ? Duration.zero
            : const Duration(milliseconds: 170),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(
          0,
          reduced ? 0 : 72 * _drag / (72 + _drag),
          0,
        ),
        child: widget.child,
      ),
    );
  }
}

class _SheetSurface extends StatelessWidget {
  const _SheetSurface({
    required this.child,
    this.title,
    this.titleLeading,
    this.titleContent,
    this.mobile = false,
    this.showHandle = false,
    this.compact = false,
  });
  final Widget child;
  final String? title;
  final Widget? titleLeading, titleContent;
  final bool mobile, compact, showHandle;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final ios = mobile && Theme.of(context).platform == TargetPlatform.iOS;
    final close = Tooltip(
      message: context.strings.close,
      excludeFromSemantics: true,
      child: AppPressable(
        semanticLabel: context.strings.close,
        borderRadius: BorderRadius.circular(999),
        onTap: () => Navigator.of(context).maybePop(),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: c.fill1, shape: BoxShape.circle),
            child: Icon(
              ios ? CupertinoIcons.xmark : LucideIcons.x,
              size: 17,
              color: mobile ? c.labelPrimary : c.labelSecondary,
            ),
          ),
        ),
      ),
    );
    return GlassSurface(
      radius: AppRadii.sheet,
      blur: 8,
      opacity: .97,
      child: compact && title == null
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: child,
            )
          : compact && title != null
          ? Semantics(
              namesRoute: true,
              label: title,
              container: true,
              explicitChildNodes: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (ios)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 6,
                        bottom: 6,
                      ),
                      child: close,
                    ),
                  Expanded(child: child),
                  if (!ios)
                    Padding(
                      padding: const EdgeInsets.only(right: 6, bottom: 6),
                      child: close,
                    ),
                ],
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showHandle)
                  Center(
                    child: Container(
                      width: 32,
                      height: 4,
                      margin: const EdgeInsets.only(top: 8, bottom: 4),
                      decoration: BoxDecoration(
                        color: c.fill3,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                if (mobile && title != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                    child: Row(
                      children: [
                        close,
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (titleLeading != null) ...[
                                  titleLeading!,
                                  const SizedBox(width: 6),
                                ],
                                Flexible(
                                  child:
                                      titleContent ??
                                      Text(
                                        title!,
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.subhead.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: c.labelPrimary,
                                        ),
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 44),
                      ],
                    ),
                  )
                else if (title != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 8, 6),
                    child: Row(
                      children: [
                        if (titleLeading != null) ...[
                          titleLeading!,
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Semantics(
                            header: true,
                            child:
                                titleContent ??
                                Text(
                                  title!,
                                  style: AppTextStyles.title3.copyWith(
                                    color: c.labelPrimary,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        close,
                      ],
                    ),
                  )
                else
                  SizedBox(height: mobile ? 6 : 12),
                Flexible(child: child),
                const SizedBox(height: 8),
              ],
            ),
    );
  }
}
