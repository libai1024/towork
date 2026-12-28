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
    final String? content;
    if (image != null) {
      content =
          '${context.strings.image(image.displayName)}'
          '${prompt.isEmpty ? context.strings.takeALookAtThisImage : prompt}';
    } else if (textFile != null) {
      content = _TextAttachment(textFile, prompt, context.strings).compose();
    } else {
      content = prompt;
    }
    if (content == null || content.length > chatInputLimit) {
      AppToast.show(
        context,
        message: context.strings.inputIsTooLongShortenItOr,
      );
      return;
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
    final epoch = _draftEpoch;
    final source = await AppSheet.show<_AttachmentSource>(
      context,
      title: context.strings.addToChat,
      compactForKeyboard: true,
      child: _AttachmentSources(
        hasCamera: ref.read(mobileImagePickerProvider) != null,
      ),
    );
    if (source == null || !_isCurrent(epoch) || _busy || _hasAttachment) return;
    await _pickAttachment(source, epoch);
  }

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

class _AttachmentSources extends StatelessWidget {
  const _AttachmentSources({required this.hasCamera});

  final bool hasCamera;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final strings = context.strings;
    final items = [
      if (hasCamera)
        (_AttachmentSource.camera, LucideIcons.camera, strings.takePhoto),
      (_AttachmentSource.gallery, LucideIcons.image, strings.chooseImage),
      (_AttachmentSource.text, LucideIcons.folderUp, strings.textFiles),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: LayoutBuilder(
        builder: (context, bounds) {
          const gap = 8.0;
          final tileWidth =
              (bounds.maxWidth - gap * (items.length - 1)) / items.length;
          final list =
              tileWidth < 88 || MediaQuery.textScalerOf(context).scale(13) > 18;
          final buttons = <Widget>[];
          for (final (source, glyph, label) in items) {
            final icon = Icon(glyph, size: 20, color: c.labelPrimary);
            final text = Text(
              label,
              key: ValueKey('attachment-source-$label'),
              textAlign: list ? TextAlign.start : TextAlign.center,
              style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
            );
            final corners = BorderRadius.circular(12);
            final button = AppPressable(
              borderRadius: corners,
              onTap: () => AppSheet.finish(context, source),
              child: Container(
                constraints: BoxConstraints(minHeight: list ? 52 : 68),
                padding: EdgeInsets.symmetric(
                  horizontal: list ? 14 : 4,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.fill1,
                  borderRadius: corners,
                ),
                child: list
                    ? Row(
                        spacing: 12,
                        children: [
                          icon,
                          Expanded(child: text),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 4,
                        children: [icon, text],
                      ),
              ),
            );
            buttons.add(list ? button : Expanded(child: button));
          }
          if (list) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              spacing: gap,
              children: buttons,
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: gap,
              children: buttons,
            ),
          );
        },
      ),
    );
  }
}
