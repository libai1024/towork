import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/capture/quick_capture_entry.dart';
import '../../app/capture/quick_capture_service.dart';
import '../../app/capture/quick_capture_session_controller.dart';
import '../../app/speech_provider.dart';
import '../../app/workspace_clock.dart';
import '../../domain/capture/capture_models.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../todo/todo_detail_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_sheet.dart';
import '../widgets/app_toast.dart';
import 'capture_result_card.dart';
import 'quick_capture_recording_banner.dart';

/// Signal allowing an external press-and-hold button to release or cancel an
/// ongoing quick-capture recording.
class QuickCaptureHoldSignal extends ChangeNotifier {
  bool _released = false;
  bool _cancelled = false;

  bool get isReleased => _released;
  bool get isCancelled => _cancelled;

  void release() {
    if (_released || _cancelled) return;
    _released = true;
    notifyListeners();
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    notifyListeners();
  }
}

Future<void> showQuickCaptureSheet(
  BuildContext context, {
  CaptureSource source = CaptureSource.todoVoice,
  bool autoStartVoice = false,
  String initialText = '',
  String? categoryId,
  String? requestId,
  QuickCaptureHoldSignal? holdSignal,
}) {
  final title = context.strings.quickCaptureSheetTitle;
  final sheet = QuickCaptureSheet(
    source: source,
    autoStartVoice: autoStartVoice,
    initialText: initialText,
    categoryId: categoryId,
    requestId: requestId,
    holdSignal: holdSignal,
  );
  if (holdSignal != null) {
    return AppSheet.showDuringGesture(context, title: title, child: sheet);
  }
  return AppSheet.show<void>(context, title: title, child: sheet);
}

class QuickCaptureSheet extends ConsumerStatefulWidget {
  const QuickCaptureSheet({
    super.key,
    this.source = CaptureSource.todoVoice,
    this.autoStartVoice = false,
    this.initialText = '',
    this.categoryId,
    this.requestId,
    this.holdSignal,
  });

  final CaptureSource source;
  final bool autoStartVoice;
  final String initialText;
  final String? categoryId;
  final String? requestId;
  final QuickCaptureHoldSignal? holdSignal;

  @override
  ConsumerState<QuickCaptureSheet> createState() => _QuickCaptureSheetState();
}

class _QuickCaptureSheetState extends ConsumerState<QuickCaptureSheet>
    with WidgetsBindingObserver {
  late QuickCaptureSessionController _controller;
  late final TextEditingController _textCtrl;
  final FocusNode _textFocus = FocusNode();
  VoidCallback? _unsubscribe;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _textCtrl = TextEditingController(text: widget.initialText);
    _controller = _createController(widget.source);
    widget.holdSignal?.addListener(_onHoldSignal);
    if (widget.initialText.trim().isNotEmpty) {
      _controller.updateDraftText(widget.initialText);
    } else if (widget.autoStartVoice &&
        !(widget.holdSignal?.isCancelled ?? false)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final hold = widget.holdSignal;
        if (!mounted || hold?.isCancelled == true || hold?.isReleased == true) {
          return;
        }
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
        unawaited(_controller.startVoice(held: hold != null));
      });
    }
  }

  QuickCaptureSessionController _createController(CaptureSource source) {
    final ctrl = QuickCaptureSessionController(
      input: ref.read(speechInputProvider),
      service: ref.read(quickCaptureServiceProvider),
      source: source,
      categoryId: widget.categoryId,
    );
    _unsubscribe = ctrl.addListener((next) {
      if (!mounted) return;
      if (next.permissionDenied) {
        ref
            .read(quickCaptureEntryProvider.notifier)
            .cancelPending(widget.requestId);
      }
      if ((next.phase == QuickCapturePhase.draft ||
              next.phase == QuickCapturePhase.recording ||
              next.phase == QuickCapturePhase.finalizing) &&
          next.transcript.isNotEmpty &&
          _textCtrl.text != next.transcript &&
          !_textFocus.hasFocus) {
        _textCtrl.value = TextEditingValue(
          text: next.transcript,
          selection: TextSelection.collapsed(offset: next.transcript.length),
        );
      }
      setState(() {});
    }, fireImmediately: false);
    return ctrl;
  }

  void _onHoldSignal() {
    final signal = widget.holdSignal;
    if (signal == null || !mounted) return;
    if (signal.isCancelled) {
      _cancelCapture();
    } else if (signal.isReleased) {
      unawaited(_controller.stopVoice());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    if (_controller.snapshot.phase == QuickCapturePhase.requesting) {
      if (state != AppLifecycleState.inactive) _cancelCapture();
      return;
    }
    if (_controller.snapshot.isListeningOrFinalizing) _controller.interrupt();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.holdSignal?.removeListener(_onHoldSignal);
    _unsubscribe?.call();
    _controller.dispose();
    _textCtrl.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  void _cancelCapture() {
    ref
        .read(quickCaptureEntryProvider.notifier)
        .cancelPending(widget.requestId);
    _controller.cancel();
    _textCtrl.clear();
  }

  void _resetForAnother() {
    _unsubscribe?.call();
    _controller.dispose();
    _textCtrl.clear();
    setState(() => _controller = _createController(widget.source));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    final now = ref.watch(workspaceClockProvider).now;
    final s = _controller.snapshot;

    if (s.phase == QuickCapturePhase.committed && s.committed != null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.md,
        ),
        child: CaptureCommittedResultCard(
          result: s.committed!,
          clarifications: s.clarifications,
          now: now,
          undone: s.undone,
          onEditTodo: (todo) => showTodoDetailSheet(context, todo.id),
          onUndo: () => unawaited(_controller.undoCommitted()),
          onClarify: (cl, opt) =>
              unawaited(_controller.answerClarification(cl, opt)),
          onDismissClarification: _controller.dismissClarification,
          onCaptureAnother: _resetForAnother,
        ),
      );
    }

    final listening = s.isListeningOrFinalizing;
    final committing = s.phase == QuickCapturePhase.committing;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l.quickCaptureOfflineDisclosure,
            style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (listening)
            QuickCaptureRecordingBanner(
              phase: s.phase,
              held:
                  widget.holdSignal?.isReleased == false &&
                  widget.holdSignal?.isCancelled == false,
              transcript: s.transcript,
              onStopAndSave: () => unawaited(_controller.stopVoice()),
              onEditDraft: () =>
                  unawaited(_controller.stopVoice(forEditing: true)),
              onCancel: _cancelCapture,
            )
          else ...[
            if (s.interrupted && s.transcript.isNotEmpty)
              QuickCaptureNoticeBanner(
                key: const ValueKey('quick-capture-interrupted-banner'),
                message: l.quickCaptureInterruptedDraftNotice,
                color: c.orange,
              )
            else if (s.problem != null)
              QuickCaptureNoticeBanner(
                key: const ValueKey('quick-capture-problem-banner'),
                message: s.problem!,
                color: c.red,
              ),
            if (s.permissionDenied) ...[
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                children: [
                  AppButton(
                    key: const ValueKey('quick-capture-open-settings'),
                    label: l.openDeviceSettings,
                    type: AppButtonType.secondary,
                    maxLabelLines: null,
                    onPressed: () async {
                      try {
                        await ref.read(speechInputProvider).openSettings();
                      } on Object {
                        if (context.mounted) {
                          AppToast.show(
                            context,
                            message: l.allowMicrophoneAccessInSystemSettings,
                          );
                        }
                      }
                    },
                  ),
                  AppButton(
                    key: const ValueKey('quick-capture-use-text'),
                    label: l.quickCaptureUseTextInstead,
                    type: AppButtonType.ghost,
                    maxLabelLines: null,
                    onPressed: _textFocus.requestFocus,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            TextField(
              key: const ValueKey('quick-capture-text-input'),
              controller: _textCtrl,
              focusNode: _textFocus,
              enabled: !committing,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.done,
              style: AppTextStyles.chatInput.copyWith(color: c.labelPrimary),
              onChanged: (v) {
                _controller.updateDraftText(v);
                setState(() {});
              },
              onSubmitted: (_) {
                if (_textCtrl.text.trim().isNotEmpty) {
                  unawaited(_controller.submitText(_textCtrl.text));
                }
              },
              decoration: InputDecoration(
                hintText: l.quickCaptureTextHint,
                hintStyle: AppTextStyles.chatInput.copyWith(
                  color: c.labelTertiary,
                ),
                filled: true,
                fillColor: c.bgSecondary,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: AppRadii.brLg,
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                AppButton(
                  key: const ValueKey('quick-capture-start-voice-btn'),
                  label: l.quickCaptureTapToSpeak,
                  icon: LucideIcons.mic,
                  type: AppButtonType.secondary,
                  enabled: !committing,
                  maxLabelLines: null,
                  onPressed: () {
                    _textFocus.unfocus();
                    unawaited(_controller.startVoice());
                  },
                ),
                if (s.canRetryStaged)
                  AppButton(
                    key: const ValueKey('quick-capture-retry-btn'),
                    label: l.retry,
                    icon: LucideIcons.refreshCw,
                    loading: committing,
                    enabled: !committing,
                    maxLabelLines: null,
                    onPressed: () => unawaited(_controller.retryFailedCommit()),
                  )
                else
                  AppButton(
                    key: const ValueKey('quick-capture-save-text-btn'),
                    label: l.quickCaptureSaveAction,
                    icon: LucideIcons.check,
                    loading: committing,
                    enabled: !committing && _textCtrl.text.trim().isNotEmpty,
                    maxLabelLines: null,
                    onPressed: () => unawaited(
                      _controller.submitText(
                        _textCtrl.text,
                        overrideSource:
                            s.captureId != null &&
                                widget.source != CaptureSource.todoVoice
                            ? widget.source
                            : CaptureSource.textCapture,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (s.previewCandidates.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            CaptureCandidatePreviewList(
              candidates: s.previewCandidates,
              now: now,
              isStreaming: listening,
            ),
          ],
        ],
      ),
    );
  }
}
