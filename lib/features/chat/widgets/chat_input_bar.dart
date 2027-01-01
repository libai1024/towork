import 'package:towork/l10n/strings.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../view_models/chat_drafts.dart';
import '../view_models/chat_attachment_draft.dart';
import '../view_models/speech_capture_controller.dart';
import '../../../app/attachment_provider.dart';
import '../../../app/chat/chat_view_model.dart';
import '../../../app/speech_provider.dart';
import '../../../app/update/restart_readiness.dart';
import 'chat_speech_messages.dart';
export 'chat_speech_messages.dart' show speechProblemMessage;

import 'package:image_picker/image_picker.dart' show ImageSource;

import '../../../app/local_chat_runtime.dart';
import '../../../domain/attachments/local_image.dart';
import '../../../domain/chat/chat_input_limits.dart';
import '../../../domain/speech/speech_input.dart';
import '../../../domain/text_limits.dart';

import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/workspace_history.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/workspace_state.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_inline_input.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/plush_edge.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/summer_surf_palette.dart';
import '../../../theme/app_text_styles.dart';
import 'chat_composer_button.dart';
import 'chat_composer_controls.dart';
import 'chat_model_picker.dart';
import 'chat_model_button.dart';
import 'chat_voice_feedback.dart';
import 'chat_voice_control.dart';
import 'chat_voice_overlay.dart';
import 'voice_input_surface.dart';

export 'chat_model_picker.dart' show showChatModels;

part 'chat_attachment_chip.dart';
part 'chat_input_attachments.dart';
part 'chat_input_voice.dart';
part 'chat_text_attachment.dart';

class ChatInputBar extends ConsumerStatefulWidget {
  const ChatInputBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.isGenerating,
    required this.onSend,
    required this.onStop,
    this.mobile = false,
    this.isSavingInput = false,
    this.inBackground = false,
    this.onVoiceSubmit,
    this.onVoiceCancel,
    this.onSendMessage,
    this.voiceSignal,
    this.showModelSelector = false,
    this.modelAnchorKey,
    this.voiceBounds,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isGenerating;
  final VoidCallback onSend, onStop;
  final bool mobile;
  final bool isSavingInput;
  final bool inBackground;
  final Future<bool> Function(String text, String inputId)? onVoiceSubmit;
  final VoidCallback? onVoiceCancel;

  /// 发送（可带附件）。附件图片以 [LocalChatRuntime] 的持久附件为准：
  /// [inputId]/[attachmentId] 来自所选图片行；文本文件已内联进 [content]。
  /// 返回是否成功；成功后组件负责清空输入框与待发附件。
  final Future<bool> Function(
    String content,
    String? inputId,
    String? attachmentId,
  )?
  onSendMessage;

  /// 半屏快问的语音唤起与退出共用同一条指令通道。
  final VoiceInputSignal? voiceSignal;
  final bool showModelSelector;
  final GlobalKey? modelAnchorKey, voiceBounds;
  @override
  ConsumerState<ChatInputBar> createState() => _ChatInputBarState();
}

/// Single glass composer; voice capture stays inline with the normal input.
class _ChatInputBarState extends ConsumerState<ChatInputBar>
    with WidgetsBindingObserver, _ChatInputAttachments, _ChatInputVoice {
  late Set<bool Function()> _restartGuards;
  bool _canRestart() =>
      widget.controller.text.isEmpty &&
      !_hasAttachment &&
      !_picking &&
      !_submitting &&
      _capture == null &&
      !widget.isSavingInput &&
      !widget.inBackground &&
      !widget.isGenerating;

  @override
  void initState() {
    super.initState();
    _bindAttachments();
    _restartGuards = ref.read(updateRestartGuardsProvider)..add(_canRestart);
    WidgetsBinding.instance.addObserver(this);
    if (widget.controller.text.trim().isNotEmpty) {
      _mode = ChatInputMode.keyboard;
    }
    widget.controller.addListener(_changed);
    widget.focusNode.addListener(_changed);
    widget.voiceSignal?.addListener(_receiveVoiceSignal);
    // Cache bundled speech after first paint so the mic tap doesn't wait.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(prefetchOfflineSpeechProvider)();
    });
  }

  @override
  void dispose() {
    _disposing = true;
    _resetPermissionHint();
    _unbindAttachments();
    _restartGuards.remove(_canRestart);
    WidgetsBinding.instance.removeObserver(this);
    _detachCapture(interrupted: true);
    _voiceFeedback.dispose();
    widget.controller.removeListener(_changed);
    widget.focusNode.removeListener(_changed);
    widget.voiceSignal?.removeListener(_receiveVoiceSignal);
    super.dispose();
  }

  @override
  void didUpdateWidget(ChatInputBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _resetPermissionHint();
      _detachCapture(interrupted: true);
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
      _unbindAttachments();
      _bindAttachments();
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_changed);
      widget.focusNode.addListener(_changed);
    }
    if (oldWidget.voiceSignal != widget.voiceSignal) {
      oldWidget.voiceSignal?.removeListener(_receiveVoiceSignal);
      widget.voiceSignal?.addListener(_receiveVoiceSignal);
    }
  }

  void _changed() {
    if (!mounted || _disposing) return;
    setState(() {
      if (_capture == null &&
          (widget.controller.text.trim().isNotEmpty ||
              widget.focusNode.hasFocus)) {
        _mode = ChatInputMode.keyboard;
      }
    });
  }

  KeyEventResult _editingKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    if ((key != LogicalKeyboardKey.enter &&
            key != LogicalKeyboardKey.numpadEnter) ||
        keyboard.isAltPressed ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final value = widget.controller.value;
    if (value.isComposingRangeValid && !value.composing.isCollapsed) {
      // Let the platform IME commit the selected candidate first.
      return KeyEventResult.skipRemainingHandlers;
    }
    if (event is KeyDownEvent && !widget.isSavingInput) {
      if (keyboard.isShiftPressed) {
        final selection = value.selection;
        if (selection.isValid) {
          widget.controller.value = value
              .replaced(selection, '\n')
              .copyWith(
                selection: TextSelection.collapsed(offset: selection.start + 1),
                composing: TextRange.empty,
              );
        }
      } else {
        _submit();
      }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final preferred = ref.watch(defaultInputModeProvider);
    ref.listen(defaultInputModeProvider, (_, _) {
      // A peer window can publish this preference while we are editing.
      // Apply it to an idle composer without ending dictation or the IME.
      if (_capture != null ||
          widget.focusNode.hasFocus ||
          widget.controller.text.trim().isNotEmpty ||
          _hasAttachment) {
        return;
      }
      setState(() => _mode = null);
    });
    // 会话切换即放弃待发附件（未发送的图片同步清理暂存文件）。
    ref.listen(currentSessionIdProvider, (previous, next) {
      if (previous == next) return;
      _resetPermissionHint();
      _interruptVoice();
      _resetAttachments();
    });
    final voice =
        !widget.inBackground && (_mode ?? preferred) == ChatInputMode.voice;
    final canSend = widget.controller.text.trim().isNotEmpty || _hasAttachment;
    final keyboardHold =
        widget.mobile &&
        !voice &&
        !canSend &&
        !widget.focusNode.hasFocus &&
        !widget.isGenerating &&
        !widget.inBackground &&
        !widget.isSavingInput;
    final snapshot = _capture?.snapshot;
    final active = snapshot != null;
    if (active && ModalRoute.isCurrentOf(context) == false) {
      final capture = _capture;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_capture, capture)) _interruptVoice();
      });
    }
    final targetSize = _modelsInMenu ? 48.0 : 44.0;
    final inputStyle = AppTextStyles.chatInput.copyWith(color: c.labelPrimary);
    // Keep the IME attached while saving. The submit guard blocks duplicate
    // sends and the draft revision protects edits made during the write.
    final input = TextField(
      key: const ValueKey('chat-text-input'),
      controller: widget.controller,
      focusNode: widget.focusNode,
      minLines: 1,
      maxLines: widget.mobile ? 4 : 6,
      style: inputStyle,
      cursorColor: c.labelPrimary,
      textInputAction: TextInputAction.send,
      textAlignVertical: _modelsInMenu ? TextAlignVertical.center : null,
      onEditingComplete: widget.controller.clearComposing,
      onSubmitted: (_) => _submit(),
      decoration: appInlineInput(
        hintText: keyboardHold && !_modelsInMenu
            ? context.strings.holdToTranscribe
            : context.strings.askAnything,
        constraints: BoxConstraints(minHeight: targetSize),
        hintStyle: inputStyle.copyWith(color: c.labelSecondary),
        padding: EdgeInsets.symmetric(
          horizontal: _modelsInMenu ? 2 : 8,
          vertical: 12,
        ),
      ),
    );
    Widget circle(
      IconData icon,
      String label,
      VoidCallback? action, {
      bool filled = false,
      Key? key,
      VoidCallback? onLongPress,
    }) => ChatComposerButton(
      key: key,
      icon: icon,
      label: label,
      target: targetSize,
      singleRow: _modelsInMenu,
      filled: filled,
      onTap: action,
      onLongPress: onLongPress,
      longPressHint: onLongPress == null ? null : context.strings.chooseModel,
    );

    final voiceControl = ChatVoiceControl(
      key: _voiceGesture,
      keyboardEntry: keyboardHold && !active,
      enabled:
          active ||
          (!widget.isSavingInput &&
              !widget.isGenerating &&
              !widget.inBackground),
      phase: snapshot?.phase,
      onAccessibleActivate: _accessibleVoice,
      onStart: () => _startVoice(held: true),
      onMove: (origin, delta) {
        if (!_holding) return;
        final zone = delta.distance < 14
            ? VoiceZone.none
            : voiceZoneAt(_voiceTargets, origin + delta);
        if (zone != _zone) {
          setState(() => _zone = zone);
          _voiceFeedback.refresh();
          if (zone != VoiceZone.none) {
            unawaited(HapticFeedback.selectionClick());
          }
        }
      },
      onEnd: () => _endHold(),
      onCancel: () => _endHold(cancelled: true),
      onTap: () {
        if (active) {
          _accessibleVoice();
        } else if (keyboardHold) {
          widget.focusNode.requestFocus();
        } else {
          _voicePrompt.currentState?.explain();
        }
      },
      child: Container(
        constraints: BoxConstraints(minHeight: targetSize),
        decoration: BoxDecoration(
          color:
              widget.voiceBounds != null &&
                  !active &&
                  !keyboardHold &&
                  !PlushEdgeScope.referenceHomeOf(context)
              ? SummerSurfPalette.maybeOf(context)?.disc
                        .withValues(alpha: .32) ??
                    c.fill1.withValues(alpha: .65)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: snapshot == null && !keyboardHold
            ? VoicePrompt(key: _voicePrompt, mobile: widget.mobile)
            : const SizedBox.shrink(),
      ),
    );

    final entry = Stack(
      alignment: Alignment.center,
      children: [
        if (!active && (!voice || canSend))
          ExcludeSemantics(
            excluding: keyboardHold,
            child: Focus(
              canRequestFocus: false,
              includeSemantics: false,
              onKeyEvent: _editingKey,
              child: input,
            ),
          ),
        if (voice && !canSend || keyboardHold)
          SizedBox(width: double.infinity, child: voiceControl),
      ],
    );

    final Widget trailing;
    if (widget.inBackground) {
      trailing = circle(
        LucideIcons.hourglass,
        context.strings.generatingInBackground,
        null,
        key: const ValueKey('chat-background-generation'),
      );
    } else if (widget.isGenerating) {
      trailing = circle(
        LucideIcons.square,
        context.strings.stopGenerating,
        widget.onStop,
        filled: true,
      );
    } else if (canSend) {
      trailing = circle(
        LucideIcons.arrowUp,
        context.strings.sendMessage,
        widget.isSavingInput || _submitting ? null : _submit,
        filled: true,
      );
    } else if (voice) {
      trailing = circle(
        LucideIcons.keyboard,
        context.strings.switchToKeyboard,
        _useKeyboard,
        key: const ValueKey('switch-to-keyboard'),
      );
    } else {
      trailing = circle(
        LucideIcons.audioLines,
        context.strings.switchToVoice,
        () {
          widget.focusNode.unfocus();
          setState(() => _mode = ChatInputMode.voice);
        },
        key: const ValueKey('switch-to-voice'),
      );
    }
    return AppToastAnchor(
      child: CallbackShortcuts(
        bindings: {
          if (active)
            const SingleActivator(LogicalKeyboardKey.escape): _clearCapture,
        },
        child: snapshot != null
            ? ChatVoiceOverlay(
                boundary: widget.voiceBounds,
                press: voiceControl,
                changes: _voiceFeedback,
                stage: (_) => _capture == null
                    ? const SizedBox.shrink()
                    : VoiceRecordingPanel(
                        snapshot: _capture!.snapshot,
                        levels: _capture!.levels,
                        zone: _zone,
                        targets: _voiceTargets,
                        holding: _holding,
                        onActivate: _accessibleVoice,
                        onCancel: _holding ? null : _clearCapture,
                        onEdit:
                            _holding || snapshot.phase == SpeechPhase.submitting
                            ? null
                            : _useKeyboard,
                      ),
              )
            : GlassSurface(
                key: const ValueKey('chat-composer'),
                homeSurface: HomeSurface.composer,
                fringeExclusion: _voiceGesture,
                radius: _modelsInMenu
                    ? 28
                    : winterComposerRadius(context, widget.mobile),
                blur: 16,
                opacity: Theme.of(context).brightness == Brightness.dark
                    ? .80
                    : .84,
                padding: _modelsInMenu
                    ? const EdgeInsets.all(4)
                    : winterComposerPadding(context, widget.mobile),
                child: ChatComposerControls(
                  attachment: _hasAttachment ? _attachmentChip(c) : null,
                  actionSize: targetSize,
                  singleRow: _modelsInMenu,
                  draft: widget.controller.text,
                  entry: entry,
                  leading: KeyedSubtree(
                    key: _modelsInMenu ? _modelAnchor : null,
                    child: circle(
                      LucideIcons.plus,
                      _modelsInMenu
                          ? context.strings.attachmentsAndModels
                          : context.strings.addAttachment,
                      _busy ? null : _openAttachments,
                      onLongPress: _modelsInMenu && !_busy ? _showModels : null,
                      key: const ValueKey('add-attachment'),
                    ),
                  ),
                  modelBuilder: widget.showModelSelector
                      ? (iconOnly) => ChatModelButton(
                          iconOnly: iconOnly,
                          enabled: !active && !_busy && !widget.inBackground,
                          mobile: widget.mobile,
                          anchorKey: widget.mobile
                              ? null
                              : widget.modelAnchorKey,
                        )
                      : null,
                  trailing: trailing,
                ),
              ),
      ),
    );
  }
}
