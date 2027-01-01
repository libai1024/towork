import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/chat/chat_view_model.dart';
import '../../../app/workspace_state.dart';
import '../../../core/agent/agent_run_card.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/sheet_form_guard.dart';
import '../../../l10n/strings.dart';

Future<void> showChatSessionOptions(
  BuildContext context, {
  required String sessionId,
  required String title,
}) => AppSheet.show<void>(
  context,
  title: context.strings.renameChat,
  compactForKeyboard: true,
  guarded: true,
  child: _SessionOptions(sessionId: sessionId, title: title),
);

class _SessionOptions extends ConsumerStatefulWidget {
  const _SessionOptions({required this.sessionId, required this.title});

  final String sessionId, title;

  @override
  ConsumerState<_SessionOptions> createState() => _SessionOptionsState();
}

class _SessionOptionsState extends ConsumerState<_SessionOptions> {
  late final _name = TextEditingController(text: widget.title);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    final strings = context.strings;
    final confirmed = await showAppConfirmDialog(
      context,
      title: strings.deleteThisChat,
      message: strings.tasksCreatedInThisChatWillBe,
      confirmLabel: strings.deleteLabel,
      destructive: true,
    );
    if (!mounted || !confirmed || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    await _save(delete: true);
  }

  Future<void> _save({bool delete = false}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final model = ref.read(chatViewModelProvider.notifier);
      final id = widget.sessionId;
      if (delete) {
        await model.deleteSessionPersisted(id);
        if (mounted && ref.read(currentSessionIdProvider) == id) {
          ref.read(currentSessionIdProvider.notifier).state = null;
        }
      } else {
        await model.renameSessionPersisted(id, _name.text);
      }
      if (mounted) AppSheet.finish<void>(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = chatFailureMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return SheetFormGuard(
      isSaving: () => _saving,
      hasChanges: () => _name.text != widget.title,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: strings.chatName,
              child: TextField(
                key: const ValueKey('chat-session-name'),
                controller: _name,
                autofocus: true,
                readOnly: _saving,
                maxLength: 100,
                decoration: InputDecoration(
                  hintText: strings.chatName,
                  errorText: _error,
                  errorMaxLines: 4,
                ),
                onSubmitted: (_) => _save(),
              ),
            ),
            const SizedBox(height: 8),
            AppButton(
              label: strings.save,
              loading: _saving,
              expand: true,
              maxLabelLines: null,
              onPressed: _saving ? null : _save,
            ),
            TextButton(
              onPressed: _saving ? null : _delete,
              child: Text(strings.deleteChat, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}
