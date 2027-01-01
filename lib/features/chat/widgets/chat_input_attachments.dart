part of 'chat_input_bar.dart';

enum _AttachmentSource { camera, gallery, text, model }

mixin _ChatInputAttachments on ConsumerState<ChatInputBar> {
  late ChatAttachmentDraft _attachments;
  late bool _ownsAttachments;
  ChatAttachment? get _attachment => _attachments.current;
  bool get _submitting => _attachments.submitting;
  int _draftEpoch = 0;
  bool _picking = false;

  final _localAnchor = GlobalKey();
  GlobalKey get _modelAnchor => widget.modelAnchorKey ?? _localAnchor;
  bool get _modelsInMenu => widget.mobile && widget.showModelSelector;

  bool get _recording;
  bool get _busy =>
      widget.isGenerating ||
      widget.inBackground ||
      widget.isSavingInput ||
      _recording ||
      _picking ||
      _submitting;
  bool get _hasAttachment => _attachment != null;
  bool _isCurrent(int epoch) => mounted && epoch == _draftEpoch;

  void _bindAttachments() {
    final controller = widget.controller;
    _ownsAttachments = controller is! ChatDraft;
    _attachments = controller is ChatDraft
        ? controller.attachments
        : ChatAttachmentDraft();
    _attachments.addListener(_attachmentsChanged);
  }

  void _unbindAttachments() {
    _draftEpoch++;
    _attachments.removeListener(_attachmentsChanged);
    if (_ownsAttachments) _attachments.dispose();
  }

  void _attachmentsChanged() => setState(() {});

  void _resetAttachments() {
    _draftEpoch++;
    _attachments.clear();
  }

  void _removeAttachment() {
    if (!_submitting) _resetAttachments();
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
    final owner = _attachments;
    owner.beginSubmit();
    try {
      if (handler != null) {
        sent = await handler(content, image?.inputId, image?.id);
      } else {
        widget.onSend();
        sent = true;
      }
    } finally {
      controller.removeListener(trackEdits);
      owner.finishSubmit(attachment, sent: sent);
      if (mounted) {
        if (sent &&
            !edited &&
            identical(controller, widget.controller) &&
            draft.isNotEmpty) {
          controller.clear();
        }
      }
    }
  }

  Future<void> _showModels() async {
    if (!widget.showModelSelector || _busy) return;
    await showChatModels(context, ref, anchorKey: _modelAnchor);
  }

  Future<void> _openAttachments() async {
    if (_busy) return;
    final models = _modelsInMenu;
    if (_hasAttachment) {
      if (models) await _showModels();
      return;
    }
    if (!models && !ref.read(chatAttachmentsEnabledProvider)) {
      AppToast.show(
        context,
        message: context.strings.connectAnAccountInModelsAndUsage,
      );
      return;
    }
    final epoch = _draftEpoch;
    final source = await AppSheet.show<_AttachmentSource>(
      context,
      title: models
          ? context.strings.attachmentsAndModels
          : context.strings.addToChat,
      compactForKeyboard: true,
      child: _AttachmentSources(
        includeModel: models,
        draft: models ? widget.controller.text.trim() : '',
        hasCamera: ref.read(mobileImagePickerProvider) != null,
      ),
    );
    if (source == null ||
        !mounted ||
        epoch != _draftEpoch ||
        _busy ||
        _hasAttachment ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    if (source == _AttachmentSource.model) return _showModels();
    if (!ref.read(chatAttachmentsEnabledProvider)) {
      AppToast.show(
        context,
        message: context.strings.connectAnAccountInModelsAndUsage,
      );
      return;
    }
    await _pickAttachment(source, epoch);
  }

  Future<void> _pickAttachment(_AttachmentSource source, int epoch) async {
    setState(() => _picking = true);
    try {
      final ChatAttachment draft;
      if (source == _AttachmentSource.text) {
        final file = await ref.read(textFileSelectorProvider).select();
        if (!_isCurrent(epoch) || file == null) return;
        draft = ChatAttachment.file(file);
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
          draft = ChatAttachment.picture(row, preview, remove);
          retained = true;
        } finally {
          if (!retained) unawaited(remove().catchError((Object _) {}));
        }
      }
      _attachments.select(draft);
      widget.focusNode.requestFocus();
    } catch (error) {
      if (mounted && epoch == _draftEpoch) {
        AppToast.show(context, message: _attachmentError(error));
      }
    } finally {
      if (mounted) setState(() => _picking = false);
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
  const _AttachmentSources({
    required this.hasCamera,
    required this.includeModel,
    required this.draft,
  });

  final bool hasCamera, includeModel;
  final String draft;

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
          return Column(
            mainAxisSize: MainAxisSize.min,
            spacing: gap,
            children: [
              if (draft.isNotEmpty &&
                  MediaQuery.viewInsetsOf(context).bottom == 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6, left: 4, right: 4),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.pencil,
                        size: 15,
                        color: c.labelSecondary,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          '${strings.chatDraft}  $draft',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.footnote.copyWith(
                            color: c.labelSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (includeModel)
                ChatModelButton(
                  mobile: true,
                  onMenuSelect: () =>
                      AppSheet.finish(context, _AttachmentSource.model),
                ),
              if (list)
                ...buttons
              else
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: gap,
                    children: buttons,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
