import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';

/// A touch tap is deliberately inert. A screen reader or hardware keyboard
/// activation opens a separate confirmation with the affected record count.
class HoldToConfirmButton extends StatefulWidget {
  const HoldToConfirmButton({
    super.key,
    required this.total,
    required this.onConfirmed,
  });

  final int total;
  final VoidCallback onConfirmed;

  @override
  State<HoldToConfirmButton> createState() => _HoldToConfirmButtonState();
}

class _HoldToConfirmButtonState extends State<HoldToConfirmButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl =
      AnimationController(
        vsync: this,
        duration: const Duration(seconds: 1),
        // Reduce Motion must never shorten a destructive action's hold time.
        animationBehavior: AnimationBehavior.preserve,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _commit();
      });

  bool _done = false, _asking = false, _focused = false;

  void _commit() {
    if (_done || _asking || ModalRoute.isCurrentOf(context) == false) return;
    _done = true;
    widget.onConfirmed();
  }

  Future<void> _confirmActivation() async {
    if (_done || _asking) return;
    _asking = true;
    _ctrl.reset();
    final copy = context.strings;
    final ok = await showAppConfirmDialog(
      context,
      title: copy.clearAllMemoriesShowclearallconfirm,
      message: copy.deletesAllMemoriesIncludingAiExtractedAnd(widget.total),
      confirmLabel: copy.clearAllMemories,
      destructive: true,
    );
    if (!mounted) return;
    _asking = false;
    if (ok) _commit();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: context.strings.clearAllMemories,
      excludeSemantics: true,
      onTap: _confirmActivation,
      child: FocusableActionDetector(
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _confirmActivation(),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onLongPressStart: (_) {
            if (!_asking && !_done) _ctrl.forward(from: 0);
          },
          onLongPressEnd: (_) => _ctrl.reset(),
          onLongPressCancel: _ctrl.reset,
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, child) {
              final pressing = _ctrl.isAnimating;
              return Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: c.brand,
                  borderRadius: AppRadii.brMd,
                  border: _focused
                      ? Border.all(color: c.onBrand, width: 2)
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox.square(
                      dimension: 18,
                      child: pressing && !reduced
                          ? CircularProgressIndicator(
                              value: _ctrl.value,
                              strokeWidth: 2,
                              color: c.onBrand,
                            )
                          : Icon(
                              LucideIcons.trash2,
                              size: 16,
                              color: c.onBrand,
                            ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        pressing
                            ? context.strings.keepHolding
                            : context.strings.holdForSecondToClear,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.body.copyWith(
                          color: c.onBrand,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
