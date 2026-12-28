import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../../../domain/attachments/local_image.dart';

/// Keep the original store's removal callback, even after the input loses
/// its provider scope. A stored file belongs to either the draft or the turn.
class ChatAttachment {
  ChatAttachment.picture(this.image, this.preview, this.removeDraft)
    : text = null;
  ChatAttachment.file(this.text)
    : image = null,
      preview = null,
      removeDraft = null;

  final ImageAttachment? image;
  final Uint8List? preview;
  final SelectedTextFile? text;
  final Future<void> Function()? removeDraft;

  void _discard() {
    final remove = removeDraft;
    if (remove != null) unawaited(remove().catchError((Object _) {}));
  }
}

/// Owned by the workspace editor, or the ephemeral input in Quick Ask.
/// The slot may outlive a page during navigation. Exactly one send owns
/// cleanup while its transaction is pending, even across a second mount.
class ChatAttachmentDraft extends ChangeNotifier {
  ChatAttachment? _current;
  bool _submitting = false;
  bool _disposed = false;

  ChatAttachment? get current => _current;
  bool get submitting => _submitting;
  bool get isEmpty => _current == null && !_submitting;

  void select(ChatAttachment attachment) {
    if (_disposed || !isEmpty) {
      attachment._discard();
      return;
    }
    _current = attachment;
    notifyListeners();
  }

  void clear() {
    final old = _current;
    if (old == null) return;
    _current = null;
    if (!_submitting) old._discard();
    if (!_disposed) notifyListeners();
  }

  void beginSubmit() {
    assert(!_disposed && !_submitting);
    _submitting = true;
    notifyListeners();
  }

  void finishSubmit(ChatAttachment? attachment, {required bool sent}) {
    assert(_submitting);
    _submitting = false;
    if (identical(attachment, _current)) {
      if (sent) _current = null;
    } else if (!sent) {
      // The session changed or was disposed during a failed save.
      attachment?._discard();
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    clear();
    super.dispose();
  }
}
