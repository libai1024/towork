import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/chat/chat_view_model.dart';
import '../../../app/providers.dart';
import '../../../app/update/restart_readiness.dart';
import '../../../app/workspace_state.dart';
import 'chat_attachment_draft.dart';

/// Unsent text belongs to this workspace window. A staged attachment stays
/// with the active editor while a route is away. Never retain recorded audio.
final chatDraftsProvider = Provider<ChatDrafts>((ref) {
  final sessions = ref.watch(sessionListProvider.notifier);
  final drafts = ChatDrafts();
  final guards = ref.watch(updateRestartGuardsProvider)..add(drafts.isEmpty);
  ref.listen(chatSessionCreatedProvider, (_, id) {
    if (id != null) drafts.assignNewSession(id);
  });
  ref.listen(currentSessionIdProvider, (previous, next) {
    if (previous != next) drafts.switchSession(previous, next);
  });
  ref.listen(sessionListProvider, (previous, _) {
    drafts.removeMissing((id) => sessions.sessionById(id) != null);
    // Another window may have removed the conversation. Do not bind the
    // empty home to an ID that will fail on the next write.
    final current = ref.read(currentSessionIdProvider.notifier);
    final id = current.state;
    if (id != null &&
        sessions.sessionById(id) == null &&
        previous?.any((session) => session.id == id) == true) {
      current.state = null;
    }
  });
  ref.onDispose(() {
    guards.remove(drafts.isEmpty);
    drafts.dispose();
  });
  return drafts;
});

class ChatDrafts {
  final _editors = <String?, ChatDraft>{};

  ChatDraft forSession(String? id) => _editors.putIfAbsent(id, ChatDraft.new);

  /// Looking at the history must not allocate an editor for every session.
  ChatDraft? existing(String? id) => _editors[id];

  bool isEmpty() => _editors.values.every((editor) => editor._empty);

  /// The first message creates a session. Carry its editor across the layout
  /// change, so that the keyboard and any subsequent typing stay attached.
  void assignNewSession(String id) {
    final editor = _editors.remove(null);
    if (editor != null) _editors[id] = editor;
  }

  void switchSession(String? previous, String? next) {
    _editors[previous]?.clearComposing();
    _editors[previous]?.attachments.clear();
    // Also release inactive editors cleared by a late receipt.
    for (final id in _editors.keys.toList()) {
      if (id != next && _editors[id]!._empty) _remove(id);
    }
  }

  void removeMissing(bool Function(String) exists) {
    for (final id in _editors.keys.toList()) {
      if (id != null && !exists(id)) _remove(id);
    }
  }

  void _remove(String? id) {
    final editor = _editors.remove(id)!;
    // The old TextField remains mounted until the next layout pass.
    WidgetsBinding.instance.addPostFrameCallback((_) => editor.dispose());
  }

  void dispose() {
    for (final editor in _editors.values) {
      editor.dispose();
    }
    _editors.clear();
  }
}

class ChatDraft extends TextEditingController {
  int _revision = 0;
  bool _disposed = false;
  final _recording = ValueNotifier(false);
  final attachments = ChatAttachmentDraft();
  Object? _owner;

  ValueListenable<bool> get recording => _recording;
  bool get _empty => text.isEmpty && !_recording.value && attachments.isEmpty;

  /// Keep the origin editor alive across a session change. Hold no audio or
  /// intermediate transcripts. Only an interruption supplies text on release.
  void Function(String?) beginVoice() {
    final owner = _owner = Object();
    final revision = _revision;
    _recording.value = true;
    return (String? transcript) {
      if (_disposed || !identical(owner, _owner)) return;
      _owner = null;
      if (transcript != null &&
          transcript.trim().isNotEmpty &&
          _revision == revision &&
          text.trim().isEmpty) {
        value = TextEditingValue(
          text: transcript,
          selection: TextSelection.collapsed(offset: transcript.length),
        );
      }
      _recording.value = false;
    };
  }

  @override
  set value(TextEditingValue next) {
    if (next.text != text) _revision++;
    super.value = next;
  }

  /// A delayed receipt may arrive while a different chat is visible. Clear
  /// only the exact revision accepted, even if the same text was retyped.
  Future<bool> submit(Future<bool> Function() send) async {
    final revision = _revision;
    final accepted = await send();
    if (accepted && !_disposed && revision == _revision && text.isNotEmpty) {
      clear();
    }
    return accepted;
  }

  @override
  void dispose() {
    _disposed = true;
    _recording.dispose();
    attachments.dispose();
    super.dispose();
  }
}
