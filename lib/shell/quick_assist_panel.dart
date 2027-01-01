import 'package:towork/l10n/strings.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../app/assist_provider.dart';
import '../app/capture/quick_capture_entry.dart';
import '../app/voice_shortcuts/voice_shortcut_coordinator.dart';
import '../app/navigation_requests.dart';
import '../app/providers.dart';
import '../app/workspace_state.dart';
import '../core/capture/quick_capture_sheet.dart';
import '../core/widgets/app_chip.dart';
import '../core/widgets/plush_edge.dart';
import '../core/widgets/work_mark.dart';
import '../domain/assist/quick_assist.dart';
import '../domain/capture/capture_models.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../features/chat/chat_actions.dart';
import '../features/chat/widgets/chat_composer_layout.dart';
import '../app/chat/chat_view_model.dart';
import '../features/chat/widgets/chat_input_bar.dart';
import '../features/chat/widgets/chat_model_button.dart';
import '../features/chat/widgets/chat_thread.dart';
import '../features/quick_assist/quick_assist_sheet.dart';

export 'quick_assist_startup.dart';

/// 快捷面板：在别的应用上方半屏展开的一段对话。
///
/// 每次唤起都是一段新对话，和主应用共用同一份本地数据。分享或划词
/// 带进来的文字只预填进输入框。离开面板不会打断正在生成的回复：面板
/// 收到后台等它收完，待办照常落库。
class QuickAssistPanel extends ConsumerStatefulWidget {
  const QuickAssistPanel({super.key});

  /// 面板收到后台后最多再等这么久；之后停止生成并退出。
  static const backgroundLimit = Duration(minutes: 3);

  @override
  ConsumerState<QuickAssistPanel> createState() => _QuickAssistPanelState();
}

class _QuickAssistPanelState extends ConsumerState<QuickAssistPanel> {
  final _sheet = GlobalKey<QuickAssistSheetState>();
  final _modelAnchor = GlobalKey();
  final _voiceBounds = GlobalKey();
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _voice = VoiceInputSignal();
  late final AssistHost _host;
  late final AppNavigationRequests _requests;
  StreamSubscription<AssistLaunch>? _relaunches;

  /// 建议只记住输入来源。发送时始终从输入框读取用户最后编辑的文字。
  bool _fromShare = false;

  /// 面板正在离场，或已经收到后台。
  bool _leaving = false;
  Future<bool>? _pendingSend;

  /// 每次被重新唤起加一，作废之前排队的「收完就关」。
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    _host = ref.read(assistHostProvider);
    _requests = ref.read(appNavigationRequestsProvider);
    // 面板里没有路由器。要去设置页时把去向带回主应用。
    _requests.attach(_navigate);
    _input.addListener(_inputChanged);
    _relaunches = _host.relaunches.listen(_relaunch);
    unawaited(_initialLaunch());
  }

  @override
  void dispose() {
    _requests.detach(_navigate);
    unawaited(_relaunches?.cancel());
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    _voice.dispose();
    super.dispose();
  }

  void _inputChanged() {
    if (_fromShare && _input.text.trim().isEmpty) {
      setState(() => _fromShare = false);
    }
  }

  Future<void> _initialLaunch() async {
    final epoch = _epoch;
    final launch = await _host.launch();
    if (!mounted ||
        epoch != _epoch ||
        _input.text.isNotEmpty ||
        ref.read(currentSessionIdProvider) != null) {
      return;
    }
    _apply(launch);
  }

  void _apply(AssistLaunch launch) {
    if (!mounted || _leaving) return;
    if (launch.quickCapture) {
      ref
          .read(voiceShortcutCoordinatorProvider.notifier)
          .handleAssistLaunch(launch);
      return;
    }
    if (launch.text.isNotEmpty) {
      setState(() => _fromShare = true);
      _input.value = TextEditingValue(
        text: launch.text,
        selection: TextSelection.collapsed(offset: launch.text.length),
      );
    } else if (launch.voice) {
      // 输入条要先挂上监听。后一次唤起或用户已经打字时不再启动录音。
      final epoch = _epoch;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_leaving && epoch == _epoch && _input.text.isEmpty) {
          _voice.start();
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    } else if (ref.read(defaultInputModeProvider) == ChatInputMode.keyboard) {
      _focus.requestFocus();
    }
  }

  void _relaunch(AssistLaunch launch) {
    if (!mounted) return;
    setState(() {
      _epoch++;
      _leaving = false;
    });
    // Only a running reply should carry the old conversation across launches.
    if (!ref.read(chatViewModelProvider).isGenerating) _newConversation();
    _sheet.currentState?.show();
    _apply(launch);
  }

  void _navigate(String location) => unawaited(_openApp(location: location));

  void _openQuickCapture({QuickCaptureIntent? intent}) {
    if (_leaving) return;
    _voice.dismiss();
    _focus.unfocus();
    final draft = intent != null ? intent.initialText : _input.text.trim();
    final hasText = draft.isNotEmpty;
    unawaited(
      showQuickCaptureSheet(
        context,
        source:
            intent?.source ??
            (hasText ? CaptureSource.textCapture : CaptureSource.quickAskVoice),
        autoStartVoice: intent?.autoStartVoice ?? !hasText,
        initialText: draft,
        categoryId: intent?.categoryId,
        requestId: intent?.requestId,
      ),
    );
  }

  Future<bool> _sendMessage(
    String text, {
    String? inputId,
    String? attachmentId,
    bool fromVoice = false,
  }) async {
    if (_leaving || _pendingSend != null) return false;
    return _pendingSend = sendChatMessage(
      ref,
      text,
      inputId: inputId,
      attachmentId: attachmentId,
      fromVoice: fromVoice,
    ).whenComplete(() => _pendingSend = null);
  }

  Future<void> _send() async {
    final epoch = _epoch;
    final text = _input.text;
    final sent = await _sendMessage(text);
    if (mounted && epoch == _epoch && sent && _input.text == text) {
      _input.clear();
    }
  }

  /// 只清除随本次建议发送的内容。其他唤起带来的同一段文字也应保留。
  Future<void> _ask(String text) async {
    final epoch = _epoch;
    final shared = _fromShare ? _input.text : null;
    final sent = await _sendMessage(text);
    if (mounted &&
        sent &&
        epoch == _epoch &&
        shared != null &&
        _input.text == shared) {
      _input.clear();
    }
  }

  void _prefill(String text) {
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
  }

  void _stop() => ref.read(chatViewModelProvider.notifier).cancel();

  void _newConversation() {
    _stop();
    _input.clear();
    setState(() => _fromShare = false);
    ref.read(currentSessionIdProvider.notifier).state = null;
  }

  /// 等当前回复收完。超时返回 false。
  Future<bool> _idle(Duration limit) async {
    if (!ref.read(chatViewModelProvider).isGenerating) return true;
    try {
      // 对话状态被整个换掉时流会直接结束，那也就没有什么可等的了。
      await ref
          .read(chatViewModelProvider.notifier)
          .stream
          .firstWhere(
            (state) => !state.isGenerating,
            orElse: () => const ChatGenerationState(),
          )
          .timeout(limit);
      return true;
    } on TimeoutException {
      return false;
    }
  }

  /// 面板已经收到后台。引擎活着这次回复才收得完，所以等它结束再退出；
  /// 等太久就停掉，不让一个看不见的面板一直占着内存。
  Future<void> _closeWhenIdle(int epoch) async {
    if (!await _idle(QuickAssistPanel.backgroundLimit)) {
      if (!mounted || epoch != _epoch) return;
      _stop();
      await _idle(const Duration(seconds: 3));
    }
    if (!mounted || epoch != _epoch) return;
    await _host.close();
  }

  Future<int?> _dismiss() async {
    if (_leaving) return null;
    _leaving = true;
    final epoch = _epoch;
    _voice.dismiss();
    _focus.unfocus();
    final dismissed = await _sheet.currentState?.dismiss();
    if (!mounted || dismissed != true || epoch != _epoch) return null;
    return epoch;
  }

  Future<void> _close() async {
    final epoch = await _dismiss();
    if (epoch == null || !mounted || epoch != _epoch) return;
    if (ref.read(chatViewModelProvider).isGenerating) {
      await _host.hide(context.strings.generatingInBackground);
      await _closeWhenIdle(epoch);
    } else {
      await _host.close();
    }
  }

  Future<void> _openApp({String? location}) async {
    final launch = _epoch;
    final pending = _pendingSend;
    if (pending != null) {
      final accepted = await pending;
      if (!mounted || launch != _epoch || (!accepted && location == null)) {
        return;
      }
    }
    final epoch = await _dismiss();
    if (epoch == null || !mounted || epoch != _epoch) return;
    final handoff = AssistHandoff(
      sessionId: ref.read(currentSessionIdProvider),
      location: location,
    );
    final generating = ref.read(chatViewModelProvider).isGenerating;
    await _host.openApp(handoff, keepPanel: generating);
    if (generating) await _closeWhenIdle(epoch);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final epoch = _epoch;
    final sessionId = ref.watch(currentSessionIdProvider);
    ref.watch(sessionListProvider);
    ref.listen<QuickCaptureEntryState>(quickCaptureEntryProvider, (_, next) {
      if (!next.canDispatchNow || _leaving) return;
      final claimed = ref
          .read(quickCaptureEntryProvider.notifier)
          .claimPending();
      if (claimed != null && mounted) _openQuickCapture(intent: claimed);
    });
    final generation = ref.watch(chatComposerActivityProvider);
    listenChatFeedback(ref, context);
    final session = ref
        .read(sessionListProvider.notifier)
        .sessionById(sessionId);
    return PlushEdgeScope(
      quietInwardEdges: true,
      child: Material(
        type: MaterialType.transparency,
        child: QuickAssistSheet(
          key: _sheet,
          contentKey: _voiceBounds,
          onDismiss: _close,
          header: _header(c, hasSession: session != null),
          body: ChatComposerColumn(
            content: session == null
                ? _empty(c)
                : ChatThread(
                    sessionId: session.id,
                    controller: _scroll,
                    horizontalPadding: 16,
                  ),
            composer: QuickAssistComposerPadding(
              child: ChatInputBar(
                key: ValueKey(epoch),
                voiceBounds: _voiceBounds,
                controller: _input,
                focusNode: _focus,
                isGenerating: generation.isGenerating,
                isSavingInput: generation.isSavingInput,
                inBackground: generation.inBackground,
                mobile: true,
                voiceSignal: _voice,
                onSend: _send,
                onSendMessage: (content, inputId, attachmentId) => _sendMessage(
                  content,
                  inputId: inputId,
                  attachmentId: attachmentId,
                ),
                onStop: _stop,
                onVoiceSubmit: (text, inputId) async {
                  if (_leaving || epoch != _epoch) return false;
                  _input.text = text;
                  final accepted = await _sendMessage(
                    text,
                    inputId: inputId,
                    fromVoice: true,
                  );
                  if (mounted &&
                      epoch == _epoch &&
                      accepted &&
                      _input.text == text) {
                    _input.clear();
                  }
                  return accepted;
                },
                onVoiceCancel: _stop,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(AppColors c, {required bool hasSession}) {
    Widget action(
      IconData icon,
      String label,
      VoidCallback onTap, {
      Key? key,
    }) => IconButton(
      key: key,
      tooltip: label,
      onPressed: onTap,
      icon: Icon(icon, size: 18, color: c.labelSecondary),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ChatModelButton(anchorKey: _modelAnchor),
            ),
          ),
          if (hasSession)
            action(
              LucideIcons.messageCirclePlus,
              context.strings.newChatHeader,
              _newConversation,
              key: const ValueKey('quick-assist-new'),
            ),
          action(
            LucideIcons.listPlus,
            context.strings.quickCaptureAction,
            _openQuickCapture,
            key: const ValueKey('quick-assist-capture'),
          ),
          action(
            LucideIcons.externalLink,
            context.strings.openInTowork,
            _openApp,
            key: const ValueKey('quick-assist-open-app'),
          ),
          action(
            LucideIcons.x,
            context.strings.close,
            _close,
            key: const ValueKey('quick-assist-close'),
          ),
        ],
      ),
    );
  }

  Widget _empty(AppColors c) {
    final suggestions = !_fromShare
        ? <(String, VoidCallback)>[
            (
              context.strings.whatsLeftToday,
              () => _ask(context.strings.whatElseDoINeedToDo),
            ),
            (
              context.strings.addATask,
              () => _prefill(context.strings.helpMeAddATask),
            ),
            (
              context.strings.whatDidIDoThisWeek,
              () => _ask(context.strings.summarizeWhatICompletedThisWeek),
            ),
          ]
        : <(String, VoidCallback)>[
            (
              context.strings.saveAsTask,
              () => _ask(context.strings.turnThisIntoATask(_input.text)),
            ),
            (
              context.strings.summarize,
              () => _ask(context.strings.summarizeTheseKeyPoints(_input.text)),
            ),
          ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const WorkMark(size: 26),
            const SizedBox(height: 8),
            Text(
              !_fromShare
                  ? context.strings.quickAsk
                  : context.strings.workWithThisText,
              key: const ValueKey('quick-assist-greeting'),
              textAlign: TextAlign.center,
              style: AppTextStyles.displaySmall.copyWith(color: c.labelPrimary),
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final (label, onTap) in suggestions)
                  AppChip(
                    key: ValueKey('quick-assist-suggestion-$label'),
                    label: label,
                    height: 36,
                    onTap: onTap,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
