import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:towork/l10n/strings.dart';

import '../../core/widgets/plush_edge.dart';
import '../../app/chat/chat_view_model.dart';
import '../../app/local_chat_runtime.dart';
import '../../app/providers.dart';
import '../../app/workspace_state.dart';
import '../../core/agent/agent_run_card.dart';
import '../../core/todo/daily_overview_panel.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_sheet.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/mobile_sidebar_reveal.dart';
import '../../core/widgets/workspace_history.dart';
import '../../theme/app_colors.dart';
import 'chat_actions.dart';
import 'view_models/chat_drafts.dart';
import 'widgets/chat_composer_layout.dart';
import 'widgets/chat_drawer.dart';
import 'widgets/chat_header.dart';
import 'widgets/chat_home_welcome.dart';
import 'widgets/chat_input_bar.dart';
import 'widgets/chat_thread.dart';
import 'widgets/workspace_search.dart';

part 'chat_home_greeting.dart';

/// 对话首页（01-chat-home.md）。
/// 形态 A：空会话 = 问候 + 默认语音输入；
/// 形态 B：对话中 = 消息流 + 底部输入框，工作与资料从侧栏进入。
class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key});
  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  final _revealKey = GlobalKey<MobileSidebarRevealState>();
  final _modelAnchorKey = GlobalKey();
  bool _desktopOverviewOpen = false;
  final _focusNode = FocusNode();
  final _scrollController = ScrollController();
  String? get _currentSessionId => ref.read(currentSessionIdProvider);
  set _currentSessionId(String? value) =>
      ref.read(currentSessionIdProvider.notifier).state = value;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!usesDesktopWorkspace(MediaQuery.sizeOf(context))) {
      _desktopOverviewOpen = false;
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _stopGenerating() => ref.read(chatViewModelProvider.notifier).cancel();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    ref.watch(currentSessionIdProvider);
    ref.watch(sessionListProvider);
    listenChatFeedback(ref, context);
    ref.listen<String?>(currentSessionIdProvider, (previous, next) {
      if (previous != next) {
        _revealKey.currentState?.close();
      }
    });
    // Opening the source of a task may target the conversation already
    // selected. It still needs to reveal the message and its highlight.
    ref.listen(chatLocationProvider, (_, location) {
      if (location == null) return;
      _focusNode.unfocus();
      _revealKey.currentState?.close();
      if (_desktopOverviewOpen) setState(() => _desktopOverviewOpen = false);
    });
    final session = ref
        .read(sessionListProvider.notifier)
        .sessionById(_currentSessionId);
    final desktop = usesDesktopWorkspace(MediaQuery.sizeOf(context));
    final empty = session == null;
    final content = empty ? _emptyHome(desktop) : _conversation(c, desktop);
    // The floating header paints after the composer. Hide its actions from
    // assistive technology as well as the content below the recording panel.
    final recording = ref
        .watch(chatDraftsProvider)
        .forSession(_currentSessionId)
        .recording;
    Widget behindRecording(Widget child) => ValueListenableBuilder<bool>(
      valueListenable: recording,
      child: child,
      builder: (context, active, child) => ExcludeSemantics(
        excluding: active,
        child: ExcludeFocus(excluding: active, child: child!),
      ),
    );
    final header = behindRecording(_header(c, desktop, session?.title));
    final page = Scaffold(
      backgroundColor: c.bgGround,
      body: SafeArea(
        child: Column(
          children: [
            if (ref.watch(localChatRuntimeProvider)?.readError != null)
              MaterialBanner(
                content: Text(
                  context.strings.couldntRefreshLocalChatsShowingTheLast,
                ),
                actions: [
                  TextButton(
                    onPressed: () async {
                      try {
                        await ref.read(localChatRuntimeProvider)!.refresh();
                      } catch (error) {
                        if (context.mounted) {
                          AppToast.show(
                            context,
                            message: chatFailureMessage(error),
                          );
                        }
                      }
                    },
                    child: Text(context.strings.reload),
                  ),
                ],
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final clearance = chatHeaderClearance(box);
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: Padding(
                          padding: EdgeInsets.only(top: empty ? clearance : 0),
                          child: content,
                        ),
                      ),
                      if (clearance > 0)
                        Align(alignment: Alignment.topCenter, child: header),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (desktop) {
      final winter = PlushEdgeScope.referenceHomeOf(context);
      final overviewWidth = winter
          ? (MediaQuery.sizeOf(context).width * .2375).clamp(306.0, 430.0)
          : 400.0;
      void closeOverview() => setState(() => _desktopOverviewOpen = false);
      return CallbackShortcuts(
        bindings: {
          if (_desktopOverviewOpen)
            const SingleActivator(LogicalKeyboardKey.escape): closeOverview,
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final panel = behindRecording(
              SizedBox(
                width: overviewWidth,
                child: DailyOverviewPanel(
                  onClose: closeOverview,
                  showTimedPreview: winter,
                ),
              ),
            );
            if (constraints.maxWidth >= 850) {
              return Row(
                children: [
                  Expanded(child: page),
                  if (_desktopOverviewOpen) panel,
                ],
              );
            }
            return Stack(
              children: [
                Positioned.fill(
                  child: ExcludeFocus(
                    excluding: _desktopOverviewOpen,
                    child: ExcludeSemantics(
                      excluding: _desktopOverviewOpen,
                      child: page,
                    ),
                  ),
                ),
                if (_desktopOverviewOpen) ...[
                  Positioned.fill(
                    child: ModalBarrier(
                      color: c.labelPrimary.withValues(alpha: .12),
                      onDismiss: closeOverview,
                      semanticsLabel: context.strings.dismiss,
                    ),
                  ),
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    child: WorkspaceOverlayBack(
                      onClose: closeOverview,
                      child: FocusScope(autofocus: true, child: panel),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      );
    }
    return MobileSidebarReveal(
      key: _revealKey,
      endSidebar: DailyOverviewPanel(
        onClose: () => _revealKey.currentState?.close(),
      ),
      sidebar: ChatDrawer(
        currentSessionId: _currentSessionId,
        onSessionSelected: (id) => _currentSessionId = id,
        onNewSession: () => _currentSessionId = null,
        onDismiss: () => _revealKey.currentState?.close(),
      ),
      child: page,
    );
  }

  Widget _header(AppColors c, bool desktop, String? title) => ChatHeader(
    desktop: desktop,
    onMenu: () => _revealKey.currentState?.open(),
    onSearch: () => showWorkspaceSearch(context),
    onOverview: () => desktop
        ? setState(() => _desktopOverviewOpen = !_desktopOverviewOpen)
        : _revealKey.currentState?.openEnd(),
    onNew: () {
      _focusNode.unfocus();
      _stopGenerating();
      _currentSessionId = null;
    },
    onOptions: title == null ? null : () => _rename(title),
  );

  Future<void> _rename(String title) async {
    final controller = TextEditingController(text: title);
    final id = _currentSessionId;
    if (id == null) return;
    var saving = false;
    String? error;
    await AppSheet.show<void>(
      context,
      title: context.strings.renameChat,
      child: StatefulBuilder(
        builder: (sheetContext, update) {
          Future<void> save() async {
            if (saving) return;
            update(() {
              saving = true;
              error = null;
            });
            try {
              await ref
                  .read(chatViewModelProvider.notifier)
                  .renameSessionPersisted(id, controller.text);
              if (sheetContext.mounted) Navigator.of(sheetContext).pop();
            } catch (failure) {
              if (sheetContext.mounted) {
                update(() {
                  saving = false;
                  error = chatFailureMessage(failure);
                });
              }
            }
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: context.strings.chatName,
                  child: TextField(
                    key: const ValueKey('chat-session-name'),
                    controller: controller,
                    autofocus: true,
                    readOnly: saving,
                    maxLength: 100,
                    decoration: InputDecoration(
                      hintText: context.strings.chatName,
                      errorText: error,
                    ),
                    onSubmitted: (_) => save(),
                  ),
                ),
                const SizedBox(height: 8),
                AppButton(
                  label: context.strings.save,
                  loading: saving,
                  expand: true,
                  onPressed: saving ? null : save,
                ),
                TextButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final confirmed = await showDialog<bool>(
                            context: sheetContext,
                            builder: (dialogContext) => AlertDialog(
                              title: Text(context.strings.deleteThisChat),
                              content: Text(
                                context.strings.tasksCreatedInThisChatWillBe,
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.of(dialogContext).pop(false),
                                  child: Text(context.strings.cancel),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      Navigator.of(dialogContext).pop(true),
                                  child: Text(context.strings.deleteLabel),
                                ),
                              ],
                            ),
                          );
                          if (confirmed != true || !sheetContext.mounted) {
                            return;
                          }
                          update(() {
                            saving = true;
                            error = null;
                          });
                          try {
                            await ref
                                .read(chatViewModelProvider.notifier)
                                .deleteSessionPersisted(id);
                            if (mounted && _currentSessionId == id) {
                              _currentSessionId = null;
                            }
                            if (sheetContext.mounted) {
                              Navigator.of(sheetContext).pop();
                            }
                          } catch (failure) {
                            if (sheetContext.mounted) {
                              update(() {
                                saving = false;
                                error = chatFailureMessage(failure);
                              });
                            }
                          }
                        },
                  child: Text(context.strings.deleteChat),
                ),
              ],
            ),
          );
        },
      ),
    );
    Future.delayed(const Duration(milliseconds: 400), controller.dispose);
  }

  Widget _composer(bool mobile) {
    final draft = ref.watch(chatDraftsProvider).forSession(_currentSessionId);
    final activity = ref.watch(chatActivityProvider);
    Future<bool> submit(
      String content,
      String? inputId,
      String? attachmentId, {
      bool fromVoice = false,
    }) => draft.submit(
      () => sendChatMessage(
        ref,
        content,
        inputId: inputId,
        attachmentId: attachmentId,
        fromVoice: fromVoice,
      ),
    );
    return ChatInputBar(
      key: GlobalObjectKey(draft),
      controller: draft,
      focusNode: _focusNode,
      isGenerating: activity.isGenerating,
      isSavingInput: activity.isSavingInput,
      onVoiceSubmit: (text, inputId) {
        draft.text = text;
        return submit(text, inputId, null, fromVoice: true);
      },
      onVoiceCancel: _stopGenerating,
      onSend: () => submit(draft.text, null, null),
      onSendMessage: submit,
      onStop: _stopGenerating,
      mobile: mobile,
      showModelSelector: true,
      modelAnchorKey: _modelAnchorKey,
    );
  }

  Widget _conversation(AppColors c, bool desktop) {
    final generation = ref.watch(chatActivityProvider);
    final felt = PlushEdgeScope.referenceHomeOf(context);
    final winter = desktop && felt;
    final side = desktop ? (winter ? 47.0 : 28.0) : (felt ? 18.0 : 16.0);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: winter ? 860 : 760),
        child: ChatComposerLayout(
          messages: (bottomPadding) => ChatThread(
            sessionId: _currentSessionId!,
            controller: _scrollController,
            horizontalPadding: winter ? 83 : (desktop ? 28 : 20),
            rightPadding: winter ? 61 : null,
            bottomPadding: bottomPadding,
            topPadding: winter ? 98 : 76,
          ),
          composer: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (generation.error != null &&
                  ref.read(localChatRuntimeProvider) == null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Expanded(child: Text(context.strings.replyIncomplete)),
                      TextButton(
                        onPressed: () =>
                            ref.read(chatViewModelProvider.notifier).retry(),
                        child: Text(context.strings.retry),
                      ),
                    ],
                  ),
                ),
              Flexible(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: side,
                    top: felt && generation.error != null ? 24 : 0,
                    right: side,
                    bottom: winter ? 35 : (felt ? 14 : 8),
                  ),
                  child: _composer(!desktop),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
