import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:towork/l10n/strings.dart';

import '../app/capture/quick_capture_entry.dart';
import '../app/voice_shortcuts/voice_shortcut_coordinator.dart';
import '../core/capture/quick_capture_sheet.dart';
import '../core/widgets/app_sheet.dart';
import '../domain/voice_shortcuts/voice_shortcut.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

typedef VoiceShortcutPresenter = Future<void> Function(
  BuildContext context,
  VoiceShortcutRequest request, {
  required bool autoStartVoice,
  required bool fallbackOnly,
});

/// Independent V3 -> V1 presentation seam. Defaults to presenting V1's
/// [QuickCaptureSheet] inside [AppSheet], and can be overridden by tests or
/// custom shell layouts without modifying platform consumption logic.
final voiceShortcutPresenterProvider = Provider<VoiceShortcutPresenter>(
  (_) => presentDefaultVoiceShortcutSheet,
);

Future<void> presentDefaultVoiceShortcutSheet(
  BuildContext context,
  VoiceShortcutRequest request, {
  required bool autoStartVoice,
  required bool fallbackOnly,
}) => AppSheet.show<void>(
  context,
  title: context.strings.voiceShortcutTitle,
  child: VoiceShortcutCaptureBody(
    request: request,
    autoStartVoice: autoStartVoice,
    fallbackOnly: fallbackOnly,
  ),
);

/// Thin V3 wrapper around V1's [QuickCaptureSheet] that adds non-duplicating
/// degraded-host and post-settings-return notices while never auto-resuming
/// microphone recording after permission denial.
class VoiceShortcutCaptureBody extends ConsumerStatefulWidget {
  const VoiceShortcutCaptureBody({
    super.key,
    required this.request,
    required this.autoStartVoice,
    this.fallbackOnly = false,
  });

  final VoiceShortcutRequest request;
  final bool autoStartVoice;
  final bool fallbackOnly;

  @override
  ConsumerState<VoiceShortcutCaptureBody> createState() =>
      _VoiceShortcutCaptureBodyState();
}

class _VoiceShortcutCaptureBodyState
    extends ConsumerState<VoiceShortcutCaptureBody>
    with WidgetsBindingObserver {
  bool _deniedBeforeBackground = false;
  bool _returnedAfterDenial = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_checkPermissionOnBackground());
    } else if (state == AppLifecycleState.resumed && _deniedBeforeBackground) {
      if (mounted) {
        setState(() => _returnedAfterDenial = true);
      }
    }
  }

  Future<void> _checkPermissionOnBackground() async {
    final coordinator = ref.read(voiceShortcutCoordinatorProvider.notifier);
    final availability = await coordinator.inspectAvailability(speechLocale);
    if (!mounted) return;
    if (availability.permission != VoiceShortcutPermission.authorized) {
      _deniedBeforeBackground = true;
      coordinator.markPermissionDenied(widget.request.requestId);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    final status = ref.watch(
      voiceShortcutCoordinatorProvider.select((s) => s.lastStatus),
    );
    final showReturnNotice =
        _returnedAfterDenial ||
        (_deniedBeforeBackground &&
            status == VoiceShortcutConsumeStatus.permissionDenied);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.fallbackOnly)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.md,
              0,
            ),
            child: Text(
              l.voiceShortcutUnsupportedFallbackNotice,
              key: const ValueKey('voice-shortcut-unsupported-notice'),
              style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
            ),
          )
        else if (showReturnNotice)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.md,
              0,
            ),
            child: Text(
              l.voiceShortcutPermissionPausedNotice,
              key: const ValueKey('voice-shortcut-return-paused-notice'),
              style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
            ),
          ),
        QuickCaptureSheet(
          key: ValueKey('voice-shortcut-sheet-${widget.request.requestId}'),
          source: widget.request.captureSource,
          autoStartVoice: widget.autoStartVoice && !widget.fallbackOnly,
          requestId: widget.request.requestId,
        ),
      ],
    );
  }
}

/// Mounted inside the main app router shell so system voice shortcuts present
/// V1's offline quick-capture sheet once the workspace is interactive, without
/// disrupting existing Today widget navigation or stacking duplicate sheets.
class VoiceShortcutHost extends ConsumerStatefulWidget {
  const VoiceShortcutHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<VoiceShortcutHost> createState() => _VoiceShortcutHostState();
}

class _VoiceShortcutHostState extends ConsumerState<VoiceShortcutHost> {
  bool _presenting = false;
  String? _activeRequestId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryDispatch());
  }

  void _tryDispatch() {
    if (!mounted || _presenting) return;
    final coordinator = ref.read(voiceShortcutCoordinatorProvider.notifier);
    if (!ref.read(voiceShortcutCoordinatorProvider).canClaimNow &&
        !ref.read(quickCaptureEntryProvider).canDispatchNow) {
      return;
    }
    final claimed = coordinator.claimIfInteractive();
    if (claimed == null) return;
    unawaited(_present(claimed));
  }

  Future<void> _present(VoiceShortcutRequest request) async {
    _presenting = true;
    _activeRequestId = request.requestId;
    final coordinator = ref.read(voiceShortcutCoordinatorProvider.notifier);
    final availability = await coordinator.inspectAvailability(speechLocale);
    if (!mounted) {
      _presenting = false;
      _activeRequestId = null;
      return;
    }
    final fallbackOnly = !availability.recognizerAvailable;
    if (fallbackOnly) {
      coordinator.markUnsupportedHost(request.requestId);
    }
    try {
      final presenter = ref.read(voiceShortcutPresenterProvider);
      await presenter(
        context,
        request,
        autoStartVoice: !fallbackOnly,
        fallbackOnly: fallbackOnly,
      );
    } finally {
      if (mounted) {
        final currentStatus = ref
            .read(voiceShortcutCoordinatorProvider)
            .lastStatus;
        if (currentStatus != VoiceShortcutConsumeStatus.permissionDenied &&
            currentStatus != VoiceShortcutConsumeStatus.unsupportedHost) {
          coordinator.markCancelled(request.requestId);
        }
      }
      _presenting = false;
      _activeRequestId = null;
      if (mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _tryDispatch());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<VoiceShortcutState>(voiceShortcutCoordinatorProvider, (_, next) {
      if (next.canClaimNow && !_presenting) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _tryDispatch());
      }
    });
    ref.listen<QuickCaptureEntryState>(quickCaptureEntryProvider, (prev, next) {
      if (next.canDispatchNow && !_presenting) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _tryDispatch());
      }
      // If QuickCaptureSheet cancelled pending due to permission denial, record
      // the terminal permissionDenied status on the coordinator as well.
      final activeId = _activeRequestId;
      if (_presenting &&
          activeId != null &&
          prev?.pending?.requestId == activeId &&
          next.pending == null &&
          next.lastConsumedId != activeId) {
        ref
            .read(voiceShortcutCoordinatorProvider.notifier)
            .markPermissionDenied(activeId);
      }
    });
    return widget.child;
  }
}
