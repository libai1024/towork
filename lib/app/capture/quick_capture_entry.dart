import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/capture/capture_models.dart';

/// Public cross-platform V3 quick-capture launch intent.
///
/// Consumed by iOS App Intents / Action Button / Control Center shortcuts and
/// Android home screen / tile quick-capture entries. Deduplicated in Dart by
/// [requestId] so host recreation or repeated platform callbacks start at most
/// one recording session.
class QuickCaptureIntent {
  const QuickCaptureIntent({
    required this.requestId,
    required this.source,
    this.autoStartVoice = true,
    this.initialText = '',
    this.categoryId,
  });

  final String requestId;
  final CaptureSource source;

  /// When true, microphone recording begins only once the host is foregrounded,
  /// interactive, and authorized—never stealthily in the background.
  final bool autoStartVoice;

  /// Optional explicit text draft (e.g. from explicit text quick capture).
  final String initialText;
  final String? categoryId;
}

enum QuickCaptureConsumeResult {
  /// Intent was accepted and is ready to open immediately.
  accepted,

  /// Intent was accepted and queued until the host becomes interactive.
  awaitingInteractive,

  /// [QuickCaptureIntent.requestId] was already consumed or cancelled.
  duplicate,

  /// Intent was rejected because [requestId] is empty or invalid.
  invalid,
}

class QuickCaptureEntryState {
  const QuickCaptureEntryState({
    this.pending,
    this.interactive = true,
    this.lastConsumedId,
  });

  final QuickCaptureIntent? pending;
  final bool interactive;
  final String? lastConsumedId;

  bool get canDispatchNow => pending != null && interactive;
}

/// Application-layer coordinator for V3 system voice shortcuts and in-app
/// quick-capture launches.
class QuickCaptureEntryController
    extends StateNotifier<QuickCaptureEntryState> {
  QuickCaptureEntryController({bool initiallyInteractive = true})
    : super(QuickCaptureEntryState(interactive: initiallyInteractive));

  static const int _maxHistory = 256;
  final LinkedHashSet<String> _seenRequestIds = LinkedHashSet<String>();

  bool hasConsumed(String requestId) => _seenRequestIds.contains(requestId);

  /// Registers a [QuickCaptureIntent]. Duplicate [QuickCaptureIntent.requestId]
  /// deliveries across Activity/Scene rebuilds return [QuickCaptureConsumeResult.duplicate].
  QuickCaptureConsumeResult submitIntent(QuickCaptureIntent intent) {
    final id = intent.requestId.trim();
    if (id.isEmpty) return QuickCaptureConsumeResult.invalid;
    if (_seenRequestIds.contains(id)) {
      return QuickCaptureConsumeResult.duplicate;
    }
    _remember(id);
    state = QuickCaptureEntryState(
      pending: intent,
      interactive: state.interactive,
      lastConsumedId: state.lastConsumedId,
    );
    return state.interactive
        ? QuickCaptureConsumeResult.accepted
        : QuickCaptureConsumeResult.awaitingInteractive;
  }

  /// Updates foreground/interactive readiness. When transitioning from
  /// background/locked to interactive, any queued [pending] intent becomes
  /// eligible for UI presentation (`canDispatchNow == true`).
  void setInteractive(bool interactive) {
    if (state.interactive == interactive) return;
    state = QuickCaptureEntryState(
      pending: state.pending,
      interactive: interactive,
      lastConsumedId: state.lastConsumedId,
    );
  }

  /// Claims and clears the currently dispatchable intent once a UI surface
  /// takes ownership of it. Returns null when not yet interactive or empty.
  QuickCaptureIntent? claimPending() {
    final current = state.pending;
    if (current == null || !state.interactive) return null;
    state = QuickCaptureEntryState(
      pending: null,
      interactive: state.interactive,
      lastConsumedId: current.requestId,
    );
    return current;
  }

  /// Immediately clears any pending intent on user cancel or permission denial
  /// so returning from OS settings never auto-resumes microphone capture.
  void cancelPending([String? requestId]) {
    final current = state.pending;
    if (requestId != null && requestId.trim().isNotEmpty) {
      _remember(requestId.trim());
    }
    if (current == null) return;
    if (requestId != null && current.requestId != requestId) return;
    state = QuickCaptureEntryState(
      pending: null,
      interactive: state.interactive,
      lastConsumedId: state.lastConsumedId,
    );
  }

  void _remember(String id) {
    _seenRequestIds.remove(id);
    _seenRequestIds.add(id);
    while (_seenRequestIds.length > _maxHistory) {
      _seenRequestIds.remove(_seenRequestIds.first);
    }
  }
}

final quickCaptureEntryProvider =
    StateNotifierProvider<QuickCaptureEntryController, QuickCaptureEntryState>(
      (_) => QuickCaptureEntryController(),
    );
