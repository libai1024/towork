import 'package:towork/l10n/strings.dart';

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/attachment_provider.dart';
import '../../../app/local_chat_runtime.dart';
import '../../../app/providers.dart';
import '../../../app/app_preferences_provider.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/workspace_nav_bar.dart';
import '../../../core/widgets/app_field_label.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../domain/attachments/local_image.dart';
import '../../../domain/ai/agent_run.dart';
import '../../../domain/models/chat.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import '../../../app/chat/chat_view_model.dart';
import '../../../core/agent/agent_run_card.dart';
import '../../../core/widgets/ai_markdown.dart';

part 'local_image_viewer.dart';

String imageFailureMessage(Object error) => switch (error) {
  AttachmentFailure(code: AttachmentFailureCode.tooLarge) =>
    strings.imageTooLargeChooseAPngOr,
  AttachmentFailure(code: AttachmentFailureCode.invalidImage) =>
    strings.couldntReadThisImageChooseAComplete,
  AttachmentFailure(code: AttachmentFailureCode.missing) =>
    strings.theOriginalAndItsCopyAreUnavailable,
  AttachmentFailure(code: AttachmentFailureCode.inUse) =>
    strings.thisImageIsLinkedToARecognition,
  AttachmentFailure() => strings.couldntReadOrSaveTheImageExisting,
  _ => chatFailureMessage(error),
};

class LocalImageImportPage extends ConsumerStatefulWidget {
  const LocalImageImportPage({super.key, required this.tableId});
  final String tableId;
  @override
  ConsumerState<LocalImageImportPage> createState() =>
      _LocalImageImportPageState();
}

class _LocalImageImportPageState extends ConsumerState<LocalImageImportPage> {
  final _instruction = TextEditingController();
  final _drafts = <String, TextEditingValue>{};
  List<ImageAttachment> _items = [];
  ImageAttachment? _selected;
  Uint8List? _preview;
  String? _error;
  bool _busy = true;
  bool _loadFailed = false;
  String? _startError;
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _instruction.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_busy) setState(() => _busy = true);
    try {
      final store = await ref.read(attachmentStoreProvider.future);
      final items = await store.forTable(widget.tableId);
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
          _loadFailed = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = imageFailureMessage(error);
          _loadFailed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _work(
    Future<void> Function() action, {
    bool sending = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _startError = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() {
          final message = imageFailureMessage(error);
          if (sending) {
            _startError = message;
          } else {
            _error = message;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _select(ImageAttachment row) async {
    final store = await ref.read(attachmentStoreProvider.future);
    final preview = await store.bytes(row.id);
    if (mounted) {
      final chat = ref.read(localChatRuntimeProvider)?.projection;
      if (chat?.data.deletedInputIds.contains(row.inputId) == true) return;
      final prior = _selected;
      if (prior?.id != row.id) {
        if (prior != null &&
            chat?.turnForInput(prior.inputId) == null &&
            chat?.data.deletedInputIds.contains(prior.inputId) != true) {
          _drafts[prior.id] = _instruction.value.copyWith(
            composing: TextRange.empty,
          );
        }
        _instruction.value =
            _drafts.remove(row.id) ??
            TextEditingValue(
              text: context.strings.addTheClearlyIdentifiableRecordsToThis,
            );
      }
      setState(() {
        _selected = row;
        _preview = preview;
      });
    }
  }

  Future<void> _pick() => _work(() async {
    final choice = await ref.read(imageSelectorProvider).select();
    if (!mounted || choice == null) return;
    final store = await ref.read(attachmentStoreProvider.future);
    final row = await store.import(choice, widget.tableId);
    if (!mounted) return;
    await _select(row);
    final items = await store.forTable(widget.tableId);
    if (mounted) setState(() => _items = items);
  });
  Future<void> _start() => _work(() async {
    final row = _selected;
    final instructions = _instruction.text.trim();
    if (row == null || row.tableId != widget.tableId || instructions.isEmpty) {
      return;
    }
    final store = await ref.read(attachmentStoreProvider.future);
    await store.bytes(row.id);
    if (!mounted) return;
    final controller = ref.read(chatViewModelProvider.notifier);
    if (controller.snapshot.isGenerating) {
      throw const AgentFailure(AgentFailureCode.conflict);
    }
    final accepted = await controller.sendPersisted(
      strings.imageStart(row.displayName, instructions),
      model: '',
      inputId: row.inputId,
      attachmentId: row.id,
      separateSession: true,
    );
    if (!accepted) {
      throw controller.snapshot.error ??
          const AgentFailure(AgentFailureCode.conflict);
    }
  }, sending: true);

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    ref.watch(sessionListProvider);
    final activity = ref.watch(chatActivityProvider);
    final generating = activity.isGenerating;
    final automatic = ref.watch(
      appPreferencesSnapshotProvider.select((p) => p.autoRoute),
    );
    final runtime = ref.watch(localChatRuntimeProvider);
    final deleted =
        runtime?.projection.data.deletedInputIds ?? const <String>{};
    final selected = deleted.contains(_selected?.inputId) ? null : _selected;
    final items = _items.where((row) => !deleted.contains(row.inputId));
    final turn = runtime?.projection.turnForInput(selected?.inputId);
    final route = ModalRoute.of(context);
    ref.listen(chatActivityProvider, (previous, next) {
      final id = runtime?.projection.turnForInput(selected?.inputId)?.run.id;
      if (id == null ||
          (next.runId != id && previous?.runId != id) ||
          route?.isCurrent != true) {
        return;
      }
      if (next.error != null && previous?.error != next.error) {
        AppToast.show(context, message: chatFailureMessage(next.error));
      } else if (next.notice != null && previous?.notice != next.notice) {
        AppToast.show(context, message: next.notice!);
      }
    });
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: c.bgGround,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, bounds) => Column(
              children: [
                WorkspaceNavBar(
                  title: context.strings.importScreenshot,
                  onBack: () {
                    if (!_busy) Navigator.pop(context);
                  },
                ),
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    children: [
                      Text(
                        context.strings.targetTable(
                          ref
                                  .read(dataTableProvider.notifier)
                                  .tableById(widget.tableId)
                                  ?.name ??
                              context.strings.unavailableBuild,
                        ),
                        style: AppTextStyles.subhead,
                      ),
                      const SizedBox(height: 16),
                      if (selected != null && _preview != null)
                        ClipRRect(
                          borderRadius: AppRadii.brLg,
                          child: Image.memory(
                            _preview!,
                            height: 220,
                            fit: BoxFit.contain,
                            key: const ValueKey('selected-image-preview'),
                          ),
                        ),
                      if (selected != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          selected.displayName,
                          style: AppTextStyles.footnote,
                        ),
                        TextButton(
                          onPressed: () =>
                              showLocalImage(context, ref, selected),
                          child: Text(context.strings.viewOriginalImage),
                        ),
                      ],
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(_error!, style: AppTextStyles.body),
                        ),
                      if (_busy) const LinearProgressIndicator(),
                      if (turn != null) ...[
                        Text(turn.content, style: AppTextStyles.body),
                        for (final message in turn.messages.where(
                          (m) =>
                              m.role == ChatRole.assistant &&
                              m.type == ChatMessageType.text,
                        ))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: AiMarkdown(text: message.content),
                          ),
                        AgentRunCard(runId: turn.run.id),
                        if (generating && activity.runId == turn.run.id)
                          TextButton(
                            onPressed: () => ref
                                .read(chatViewModelProvider.notifier)
                                .cancel(),
                            child: Text(context.strings.stopRecognition),
                          ),
                      ],
                      const SizedBox(height: 12),
                      AppButton(
                        label: context.strings.chooseImage,
                        type: AppButtonType.secondary,
                        enabled: !_busy && !generating,
                        onPressed: _pick,
                        expand: true,
                      ),
                      const SizedBox(height: 24),
                      if (items.isNotEmpty)
                        Text(
                          context.strings.savedImages,
                          style: AppTextStyles.subhead,
                        ),
                      for (final row in items)
                        ListTile(
                          title: Text(row.displayName),
                          subtitle: Text(
                            row.state == 'ready'
                                ? context.strings.saved
                                : context.strings.incompleteFileChooseItAgain,
                          ),
                          onTap: _busy || generating
                              ? null
                              : () => _work(() => _select(row)),
                          trailing:
                              runtime?.projection.turnForInput(row.inputId) !=
                                  null
                              ? null
                              : IconButton(
                                  tooltip: context.strings.removeUnusedImage,
                                  icon: const Icon(LucideIcons.trash2),
                                  onPressed: _busy
                                      ? null
                                      : () => _work(() async {
                                          final store = await ref.read(
                                            attachmentStoreProvider.future,
                                          );
                                          await store.removeDraft(row.id);
                                          final items = await store.forTable(
                                            widget.tableId,
                                          );
                                          if (mounted) {
                                            setState(() {
                                              _drafts.remove(row.id);
                                              _items = items;
                                              if (_selected?.id == row.id) {
                                                _selected = null;
                                                _preview = null;
                                              }
                                            });
                                          }
                                        }),
                                ),
                        ),
                      if (_loadFailed)
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  ref.invalidate(attachmentStoreProvider);
                                  unawaited(_load());
                                },
                          child: Text(context.strings.retryReading),
                        ),
                    ],
                  ),
                ),
                if (turn == null && selected != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: math.max(0, (bounds.maxHeight - 56) * .65),
                    ),
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppFieldLabel(
                            label: context.strings.importInstructions,
                            child: TextField(
                              key: ValueKey(selected.id),
                              onTapOutside: (_) =>
                                  FocusManager.instance.primaryFocus?.unfocus(),
                              controller: _instruction,
                              minLines: 1,
                              maxLines: 3,
                              maxLength: 2000,
                              enabled: !_busy,
                              decoration: InputDecoration(
                                hintText: context
                                    .strings
                                    .addRecordsOrSpecifyWhichRecordsTo,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            automatic
                                ? context.strings.automaticImageRoutingNotice
                                : context.strings.theImageWillBeSentToThe,
                            style: AppTextStyles.footnote.copyWith(
                              color: c.labelSecondary,
                            ),
                          ),
                          if (_startError != null)
                            Semantics(
                              liveRegion: true,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  _startError!,
                                  style: AppTextStyles.footnote.copyWith(
                                    color: c.labelPrimary,
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(height: 12),
                          ValueListenableBuilder(
                            valueListenable: _instruction,
                            builder: (context, value, _) => AppButton(
                              label: context.strings.analyzeAndImport,
                              icon: LucideIcons.scanLine,
                              enabled:
                                  !_busy &&
                                  !generating &&
                                  runtime != null &&
                                  value.text.trim().isNotEmpty,
                              onPressed: _start,
                              expand: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
