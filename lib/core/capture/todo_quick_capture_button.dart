import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../domain/capture/capture_models.dart';
import '../../theme/app_colors.dart';
import '../widgets/app_pressable.dart';
import 'quick_capture_sheet.dart';

/// Dedicated Todo-page dock control supporting both tap-to-open quick capture
/// (voice or text) and press-and-hold voice capture (`todoHoldToSpeak`).
class TodoQuickCaptureButton extends StatefulWidget {
  const TodoQuickCaptureButton({super.key, this.categoryId});

  final String? categoryId;

  @override
  State<TodoQuickCaptureButton> createState() => _TodoQuickCaptureButtonState();
}

class _TodoQuickCaptureButtonState extends State<TodoQuickCaptureButton> {
  QuickCaptureHoldSignal? _activeHold;

  void _openTap() {
    unawaited(
      showQuickCaptureSheet(
        context,
        source: CaptureSource.todoVoice,
        autoStartVoice: false,
        categoryId: widget.categoryId,
      ),
    );
  }

  void _startHold() {
    final signal = QuickCaptureHoldSignal();
    _activeHold = signal;
    unawaited(
      showQuickCaptureSheet(
        context,
        source: CaptureSource.todoVoice,
        autoStartVoice: true,
        categoryId: widget.categoryId,
        holdSignal: signal,
      ).whenComplete(() {
        if (identical(_activeHold, signal)) {
          _activeHold = null;
        }
        signal.dispose();
      }),
    );
  }

  void _releaseHold() {
    _activeHold?.release();
    _activeHold = null;
  }

  void _cancelHold() {
    _activeHold?.cancel();
    _activeHold = null;
  }

  @override
  void dispose() {
    _activeHold?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final label = context.strings.quickCaptureVoiceAction;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: GestureDetector(
        onLongPressStart: (_) => _startHold(),
        onLongPressEnd: (_) => _releaseHold(),
        onLongPressCancel: _cancelHold,
        child: AppPressable(
          key: const ValueKey('todo-quick-capture-btn'),
          semanticLabel: label,
          onTap: _openTap,
          borderRadius: BorderRadius.circular(26),
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: c.bgSecondary,
              shape: BoxShape.circle,
              border: Border.all(color: c.separator, width: 0.8),
            ),
            child: Icon(LucideIcons.mic, size: 22, color: c.labelPrimary),
          ),
        ),
      ),
    );
  }
}
