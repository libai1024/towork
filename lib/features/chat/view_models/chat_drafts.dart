import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/chat/chat_view_model.dart';
import '../../../app/providers.dart';
import '../../../app/update/restart_readiness.dart';
import '../../../app/workspace_state.dart';

/// Unsent text belongs to this workspace window. Neither attachments nor
/// dictated audio are copied into the draft collection or written to disk.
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

  bool isEmpty() => _editors.values.every((editor) => editor.text.isEmpty);

  /// The first message creates a session. Carry its editor across the layout
  /// change, so that the keyboard and any subsequent typing stay attached.
  void assignNewSession(String id) {
    final editor = _editors.remove(null);
    if (editor != null) _editors[id] = editor;
  }

  void switchSession(String? previous, String? next) {
    _editors[previous]?.clearComposing();
    // Also release inactive editors cleared by a late receipt.
    for (final id in _editors.keys.toList()) {
      if (id != next && _editors[id]!.text.isEmpty) _remove(id);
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
    super.dispose();
  }
}
