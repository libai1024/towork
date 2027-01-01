part of 'chat_input_bar.dart';

/// A host can start dictation or withdraw an unsent recording before its
/// dismissal animation ends. Already-submitted work is owned by the chat.
class VoiceInputSignal extends ChangeNotifier {
  bool _startRequested = false;

  void start() {
    _startRequested = true;
    notifyListeners();
  }

  void dismiss() {
    _startRequested = false;
    notifyListeners();
  }
}

mixin _ChatInputVoice
    on
        ConsumerState<ChatInputBar>,
        WidgetsBindingObserver,
        _ChatInputAttachments {
  SpeechCaptureController? _capture;
  void Function(String?)? _releaseVoice;
  void Function()? _removeListener;
  bool _holding = false;
  VoiceZone _zone = VoiceZone.none;
  final _voiceTargets = GlobalKey();
  final _voiceFeedback = VoiceOverlayController();
  final _voiceGesture = GlobalKey();
  final _voicePrompt = GlobalKey<VoicePromptState>();
  bool _editingVoice = false;
  bool _disposing = false;
  ChatInputMode? _mode;
  int _voiceAttempt = 0;
  VoidCallback? _dismissPermissionHint;

  void _receiveVoiceSignal() {
    if (widget.voiceSignal?._startRequested == true) {
      _startVoice();
    } else {
      _resetPermissionHint();
      if (_capture != null &&
          _capture!.snapshot.phase != SpeechPhase.submitting) {
        _clearCapture();
      }
    }
  }

  @override
  bool get _recording => _capture != null;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final capture = _capture;
    if (capture == null || state == AppLifecycleState.resumed) return;
    if (capture.snapshot.phase == SpeechPhase.submitting) return;
    // The system permission prompt temporarily makes the app inactive.
    if (capture.snapshot.phase == SpeechPhase.requesting) {
      if (state != AppLifecycleState.inactive) _endPreparation(capture);
      return;
    }
    capture.interrupt();
  }

  /// 已触发「开始录音」震动的相位，避免 recording 期间重复震动。
  SpeechPhase? _lastPhase;

  void _startVoice({bool held = false}) {
    if (_busy || _hasAttachment) return;
    _resetPermissionHint();
    widget.focusNode.unfocus();
    _voiceFeedback.composerHeight = context.size?.height;
    final originSession = ref.read(currentSessionIdProvider);
    final originEditor = widget.controller;
    final route = ModalRoute.of(context);
    final navigation = GoRouter.maybeOf(context)?.routeInformationProvider;
    final originUri = navigation?.value.uri;
    var submissionExplained = false;
    final capture = SpeechCaptureController(
      input: ref.read(speechInputProvider),
      waitForRelease: held,
      // 按住模式松开即发：缩短待发窗口，微信式即时反馈。
      autoSendDelay: held
          ? const Duration(milliseconds: 500)
          : const Duration(seconds: 2),
      // Low-end Android devices may need longer than five seconds for a
      // full minute of offline audio. This timer doesn't block rendering.
      finalTimeout: const Duration(seconds: 30),
      submit: (text, id) async {
        if (!mounted ||
            route?.isCurrent == false ||
            navigation?.value.uri != originUri ||
            widget.controller != originEditor ||
            ref.read(currentSessionIdProvider) != originSession) {
          return false;
        }
        final before = ref.exists(chatViewModelProvider)
            ? ref.read(chatViewModelProvider)
            : null;
        final accepted = await widget.onVoiceSubmit?.call(text, id) ?? false;
        // The chat listener already showed the specific error and its action.
        if (!accepted && mounted && ref.exists(chatViewModelProvider)) {
          final after = ref.read(chatViewModelProvider);
          submissionExplained =
              !identical(before, after) && after.error != null;
        }
        return accepted;
      },
      cancelSubmission: () {
        if (!_disposing && widget.controller == originEditor) {
          widget.onVoiceCancel?.call();
        }
      },
    );
    if (originEditor is ChatDraft) _releaseVoice = originEditor.beginVoice();
    setState(() {
      _capture = capture;
      _holding = held;
      _zone = VoiceZone.none;
    });
    // A notification can request a new route in the last milliseconds of
    // auto-send, before the next frame updates ModalRoute.isCurrent.
    void onNavigate() {
      if (navigation?.value.uri == originUri) return;
      scheduleMicrotask(() {
        if (mounted && identical(capture, _capture)) _interruptVoice();
      });
    }

    // The home page is the first route of a nested Navigator. A local entry
    // lets Android Back dismiss the recording before leaving the workspace.
    var listeningForBack = true;
    final back = route == null
        ? null
        : addWorkspaceHistory(
            route,
            onRemove: () {
              if (listeningForBack && mounted && identical(_capture, capture)) {
                _clearCapture();
              }
            },
          );
    navigation?.addListener(onNavigate);
    final unsubscribe = capture.addListener((snapshot) {
      if (!mounted || !identical(_capture, capture)) return;
      if (capture.interrupted) {
        _editingVoice = false;
        _holding = false;
        _zone = VoiceZone.none;
      }
      // 进入录音那一下给清晰的开始震动（每次新录音只震一次）。
      final phaseChanged = snapshot.phase != _lastPhase;
      if (phaseChanged) {
        _lastPhase = snapshot.phase;
        if (snapshot.phase == SpeechPhase.recording) {
          unawaited(HapticFeedback.mediumImpact());
        }
      }
      if (snapshot.phase == SpeechPhase.draft ||
          snapshot.phase == SpeechPhase.sent ||
          snapshot.phase == SpeechPhase.cancelled) {
        if (snapshot.phase == SpeechPhase.draft) {
          _retainDraft(snapshot.text);
          if (_editingVoice && snapshot.text.trim().isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted &&
                  _capture == null &&
                  widget.controller == originEditor &&
                  route?.isCurrent != false &&
                  ref.read(currentSessionIdProvider) == originSession) {
                widget.focusNode.requestFocus();
              }
            });
          }
          final problem =
              snapshot.problem ??
              (capture.interrupted
                  ? context.strings.recordingInterrupted
                  : null);
          if (snapshot.permissionDenied) {
            _showPermissionHint();
          } else if (problem != null && !submissionExplained) {
            // 上屏前经白名单映射：未知 problem 不透传。
            AppToast.show(
              context,
              message: speechProblemMessage(
                problem,
                hasDraft:
                    snapshot.text.trim().isNotEmpty &&
                    widget.controller.text == snapshot.text,
              ),
            );
          }
        }
        // Don't dispose a StateNotifier from inside its own notification.
        scheduleMicrotask(() {
          if (mounted && identical(_capture, capture)) _clearCapture();
        });
      }
      // Partial transcripts repaint the overlay without rebuilding its
      // offstage press target or re-laying out the whole composer.
      _voiceFeedback.refresh();
      if (phaseChanged) setState(() {});
    }, fireImmediately: false);
    _removeListener = () {
      listeningForBack = false;
      back?.remove();
      navigation?.removeListener(onNavigate);
      unsubscribe();
    };
    unawaited(capture.start());
  }

  void _resetPermissionHint() {
    _voiceAttempt++;
    _dismissPermissionHint?.call();
    _dismissPermissionHint = null;
  }

  void _endPreparation(SpeechCaptureController capture) {
    final pending = capture.preparationFailureAfterRelease();
    final attempt = _voiceAttempt;
    final route = ModalRoute.of(context);
    // Release the microphone now and ignore stale replies from older attempts.
    _clearCapture();
    unawaited(
      pending.then((code) {
        if (code == null ||
            !mounted ||
            attempt != _voiceAttempt ||
            route?.isCurrent == false) {
          return;
        }
        if (code == SpeechFailureCode.permissionDenied) {
          _showPermissionHint();
        } else {
          _dismissPermissionHint = AppToast.show(
            context,
            message: speechProblemMessage(
              speechErrorMessage(SpeechFailure(code)),
            ),
          );
        }
      }),
    );
  }

  void _showPermissionHint() {
    final attempt = _voiceAttempt;
    final route = ModalRoute.of(context);
    bool current() =>
        mounted && attempt == _voiceAttempt && route?.isCurrent != false;
    _dismissPermissionHint = AppToast.show(
      context,
      message: context.strings.allowMicrophoneAccessInSystemSettings,
      actionLabel: context.strings.openDeviceSettings,
      duration: const Duration(seconds: 6),
      onAction: () async {
        if (!current()) return;
        try {
          await ref.read(speechInputProvider).openSettings();
        } catch (_) {
          if (!mounted || !current()) return;
          _dismissPermissionHint = AppToast.show(
            context,
            message: context.strings.allowMicrophoneAccessInSystemSettings,
          );
        }
      },
    );
  }

  void _retainDraft(String text) {
    if (text.isEmpty) return;
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _mode = ChatInputMode.keyboard;
  }

  void _interruptVoice() {
    final capture = _capture;
    if (capture == null || capture.snapshot.phase == SpeechPhase.submitting) {
      return;
    }
    if (widget.controller is ChatDraft) {
      setState(() => _detachCapture(interrupted: true));
    } else {
      _clearCapture();
    }
  }

  void _clearCapture() => setState(() => _detachCapture());

  void _detachCapture({bool interrupted = false}) {
    _removeListener?.call();
    _removeListener = null;
    _lastPhase = null;
    final capture = _capture;
    final snapshot = capture?.snapshot;
    final release = _releaseVoice;
    _releaseVoice = null;
    _editingVoice = false;
    _capture = null;
    _holding = false;
    _zone = VoiceZone.none;
    capture?.dispose();
    if (release == null) return;
    if (!interrupted) {
      release(null);
      return;
    }
    final text = switch (snapshot?.phase) {
      SpeechPhase.starting ||
      SpeechPhase.recording ||
      SpeechPhase.finalizing ||
      SpeechPhase.pending => snapshot?.text,
      _ => null,
    };
    // Navigation can unmount us while the framework is finalizing the tree.
    scheduleMicrotask(() => release(text));
  }

  void _useKeyboard() {
    // The local send may already have committed. A stale tap from the
    // preceding countdown frame cannot turn it into an unsent draft.
    final capture = _capture;
    final phase = capture?.snapshot.phase;
    if (phase == SpeechPhase.submitting) return;
    if (capture != null &&
        (phase == SpeechPhase.recording || phase == SpeechPhase.finalizing)) {
      // Explicit editing waits for the final segment before focusing.
      setState(() {
        _holding = false;
        _zone = VoiceZone.none;
        _editingVoice = true;
      });
      unawaited(capture.stop(forEditing: true));
      return;
    }
    final text = capture?.snapshot.text ?? '';
    _clearCapture();
    _retainDraft(text);
    setState(() => _mode = ChatInputMode.keyboard);
    widget.focusNode.requestFocus();
  }

  void _accessibleVoice() {
    final capture = _capture;
    if (capture == null) {
      _startVoice();
    } else if (capture.snapshot.phase == SpeechPhase.recording) {
      unawaited(capture.stop());
    }
  }

  void _endHold({bool cancelled = false}) {
    if (!_holding) return;
    final zone = _zone;
    final capture = _capture;
    setState(() {
      _holding = false;
      _zone = VoiceZone.none;
    });
    _voiceFeedback.refresh();
    if (capture == null) return;
    if (capture.snapshot.phase == SpeechPhase.requesting &&
        zone != VoiceZone.cancel) {
      _endPreparation(capture);
    } else if (cancelled) {
      // 系统打断时保留尾音，主动滑到取消区再松手仍然直接丢弃。
      capture.interrupt();
    } else if (zone == VoiceZone.cancel) {
      _clearCapture();
    } else if (zone == VoiceZone.revise) {
      _editingVoice = true;
      unawaited(capture.stop(forEditing: true));
    } else {
      unawaited(capture.stop());
    }
  }
}
