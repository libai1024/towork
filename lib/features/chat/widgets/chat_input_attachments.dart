part of 'chat_input_bar.dart';

enum _AttachmentSource { camera, gallery, text }

/// Keep the original store's removal callback, even after the input loses
/// its provider scope. A stored file belongs to either the draft or the turn.
class _ComposerAttachment {
  _ComposerAttachment.picture(this.image, this.preview, this.removeDraft)
    : text = null;
  _ComposerAttachment.file(this.text)
    : image = null,
      preview = null,
      removeDraft = null;

  final ImageAttachment? image;
  final Uint8List? preview;
  final SelectedTextFile? text;
  final Future<void> Function()? removeDraft;

  void discard() {
    final remove = removeDraft;
    if (remove != null) unawaited(remove().catchError((Object _) {}));
  }
}

mixin _ChatInputAttachments on ConsumerState<ChatInputBar> {
  _ComposerAttachment? _attachment;
  int _draftEpoch = 0;
  bool _picking = false;
  bool _submitting = false;

  bool get _recording;
  bool get _busy =>
      widget.isGenerating ||
      widget.isSavingInput ||
      _recording ||
      _picking ||
      _submitting;
  bool get _hasAttachment => _attachment != null;
  bool _isCurrent(int epoch) => mounted && epoch == _draftEpoch;

  void _resetAttachments() {
    _draftEpoch++;
    // The pending save owns cleanup until we know if it committed.
    if (!_submitting) _attachment?.discard();
    _attachment = null;
  }

  void _removeAttachment() {
    if (!_submitting) setState(_resetAttachments);
  }

  void _submit() {
    if (_busy) return;
    if (!_hasAttachment && widget.controller.text.trim().isEmpty) return;
    if (widget.onSendMessage == null && _hasAttachment) return;
    unawaited(_submitWithAttachment());
  }

  Future<void> _submitWithAttachment() async {
    final attachment = _attachment;
    final image = attachment?.image;
    final textFile = attachment?.text;
    final controller = widget.controller;
    final draft = controller.text;
    final prompt = draft.trim();
    final String content;
    if (image != null) {
      content =
          '${context.strings.image(image.displayName)}'
          '${prompt.isEmpty ? context.strings.takeALookAtThisImage : prompt}';
    } else if (textFile != null) {
      const cap = 18000;
      final body = textFile.content.length > cap
          ? context.strings.contentTruncated(textFile.content.substring(0, cap))
          : textFile.content;
      content = prompt.isEmpty
          ? context.strings.contentsOf(textFile.name, body)
          : context.strings.contentsOfSubmitwithattachment(
              prompt,
              textFile.name,
              body,
            );
    } else {
      content = prompt;
    }
    final handler = widget.onSendMessage;
    var sent = false;
    var edited = false;
    void trackEdits() {
      if (controller.text != draft) edited = true;
    }

    controller.addListener(trackEdits);
    setState(() => _submitting = true);
    try {
      if (handler != null) {
        sent = await handler(content, image?.inputId, image?.id);
      } else {
        widget.onSend();
        sent = true;
      }
    } finally {
      controller.removeListener(trackEdits);
      if (!sent && !identical(attachment, _attachment)) attachment?.discard();
      if (mounted) {
        setState(() {
          _submitting = false;
          if (sent && identical(attachment, _attachment)) _attachment = null;
        });
        if (sent &&
            !edited &&
            identical(controller, widget.controller) &&
            draft.isNotEmpty) {
          controller.clear();
        }
      }
    }
  }

  Future<void> _openAttachments() async {
    if (_busy) return;
    if (_hasAttachment) return;
    if (ref.read(chatAttachmentsEnabledProvider) == false) {
      AppToast.show(
        context,
        message: context.strings.connectAnAccountInModelsAndUsage,
      );
      return;
    }
    final c = AppColors.of(context);
    final camera = ref.read(mobileImagePickerProvider);
    final epoch = _draftEpoch;
    final source = await AppSheet.show<_AttachmentSource>(
      context,
      title: context.strings.addToChat,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(
            children: [
              if (camera != null) ...[
                Expanded(
                  child: _sourceTile(
                    c,
                    icon: LucideIcons.camera,
                    label: context.strings.takePhoto,
                    onTap: () =>
                        Navigator.of(context).pop(_AttachmentSource.camera),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _sourceTile(
                  c,
                  icon: LucideIcons.image,
                  label: context.strings.chooseImage,
                  onTap: () =>
                      Navigator.of(context).pop(_AttachmentSource.gallery),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _sourceTile(
                  c,
                  icon: LucideIcons.folderUp,
                  label: context.strings.textFiles,
                  onTap: () =>
                      Navigator.of(context).pop(_AttachmentSource.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !_isCurrent(epoch) || _busy || _hasAttachment) return;
    await _pickAttachment(source, epoch);
  }

  Widget _sourceTile(
    AppColors c, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) => AppPressable(
    semanticLabel: label,
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      decoration: BoxDecoration(
        color: c.fill1,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 20, color: c.labelPrimary),
          const SizedBox(height: 4),
          Text(
            label,
            key: ValueKey('attachment-source-$label'),
            textAlign: TextAlign.center,
            style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
          ),
        ],
      ),
    ),
  );

  Future<void> _pickAttachment(_AttachmentSource source, int epoch) async {
    _picking = true;
    try {
      final _ComposerAttachment draft;
      if (source == _AttachmentSource.text) {
        final file = await ref.read(textFileSelectorProvider).select();
        if (!_isCurrent(epoch) || file == null) return;
        draft = _ComposerAttachment.file(file);
      } else {
        final mobile = ref.read(mobileImagePickerProvider);
        final choice = mobile == null
            ? await ref.read(imageSelectorProvider).select()
            : await mobile.pick(
                source == _AttachmentSource.camera
                    ? ImageSource.camera
                    : ImageSource.gallery,
              );
        if (!_isCurrent(epoch) || choice == null) return;
        final store = await ref.read(attachmentStoreProvider.future);
        if (!_isCurrent(epoch)) return;
        final row = await store.importForChat(choice);
        Future<void> remove() => store.removeDraft(row.id);
        var retained = false;
        try {
          if (!_isCurrent(epoch)) return;
          final preview = await store.bytes(row.id);
          if (!_isCurrent(epoch)) return;
          draft = _ComposerAttachment.picture(row, preview, remove);
          retained = true;
        } finally {
          if (!retained) unawaited(remove().catchError((Object _) {}));
        }
      }
      setState(() => _attachment = draft);
      widget.focusNode.requestFocus();
    } catch (error) {
      if (mounted && epoch == _draftEpoch) {
        AppToast.show(context, message: _attachmentError(error));
      }
    } finally {
      _picking = false;
    }
  }

  String _attachmentError(Object error) => switch (error) {
    AttachmentFailure(code: AttachmentFailureCode.tooLarge) =>
      context.strings.fileTooLargeImagesUpToMb,
    AttachmentFailure(code: AttachmentFailureCode.invalidImage) =>
      context.strings.couldntReadTheImageChooseAStatic,
    _ => context.strings.couldntReadTheFileTryAgain,
  };
}
