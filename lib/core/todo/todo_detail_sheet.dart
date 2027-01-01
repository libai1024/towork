import 'dart:async';

import 'package:towork/l10n/strings.dart';

import '../../app/workspace_clock.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/local_workspace_session.dart';
import '../../app/todo/async_todo_commands.dart';
import '../../app/navigation_requests.dart';
import '../../app/routes.dart';
import '../../app/workspace_state.dart';
import '../../domain/models/models.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_text_styles.dart';
import '../capture/todo_capture_trace_card.dart';
import '../widgets/app_button.dart';
import '../widgets/navigation_guard.dart';
import 'todo_tags_editor.dart';
import 'todo_steps_editor.dart';
import 'todo_step_actions.dart';
import '../widgets/app_inline_input.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_sheet.dart';
import '../widgets/app_toast.dart';
import '../widgets/clipboard_feedback.dart';
import '../workspace_actions.dart';
import 'recurrence_action_sheet.dart';
import 'todo_checkbox.dart';
import 'todo_confirmation.dart';
import 'todo_mutation_feedback.dart';
import 'todo_due_editor.dart';
import 'todo_editor_controls.dart';
import 'todo_field_row.dart';
import 'todo_refinement_entry.dart';
import 'todo_reminder_editor.dart';
import 'todo_repeat_editor.dart';
import 'todo_utils.dart';

part 'todo_detail_source.dart';
part 'todo_detail_fields.dart';
part 'todo_detail_choices.dart';

/// 待办详情底部 Sheet（03-todo-detail.md §3）：92% 屏高，
/// 标题/备注就地编辑，字段行就地/二级 Sheet 编辑，AI 溯源卡片，删除确认。
Future<void> showTodoDetailSheet(
  BuildContext context,
  String todoId, {
  ValueChanged<ChatLocation>? onOpenSession,
}) async {
  final session = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(localWorkspaceSessionProvider);
  void Function()? release;
  try {
    if (session?.activeOnly == true) {
      release = await session!.pinTodo(todoId);
      if (!context.mounted) return;
    }
    final height = MediaQuery.of(context).size.height * 0.92 - 20;
    await AppSheet.show<void>(
      context,
      dismissible: Theme.of(context).platform == TargetPlatform.iOS,
      guarded: true,
      child: SizedBox(
        height: height,
        child: TodoDetailSheet(todoId: todoId, onOpenSession: onOpenSession),
      ),
    );
  } finally {
    release?.call();
  }
}

class TodoDetailSheet extends ConsumerStatefulWidget {
  const TodoDetailSheet({super.key, required this.todoId, this.onOpenSession});

  final String todoId;

  /// Lets a containing search route return the session through its own result.
  final ValueChanged<ChatLocation>? onOpenSession;

  @override
  ConsumerState<TodoDetailSheet> createState() => _TodoDetailSheetState();
}

class _TodoDetailSheetState extends ConsumerState<TodoDetailSheet>
    with GuardExternalNavigation<TodoDetailSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _noteCtrl;
  final _tagCtrl = TextEditingController();
  final _titleFocus = FocusNode();
  final _noteFocus = FocusNode();
  final _stepsKey = GlobalKey<TodoStepsEditorState>();
  final _scroll = ScrollController();

  /// 当前内联展开的字段（due / remind / repeat / tags），一次只开一个。
  String? _expanded;
  bool _scrolled = false;
  late String _titleBaseline;
  late String _noteBaseline;
  Future<bool>? _textSave, _tagSave;
  bool _handlingAction = false;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    final todo = ref.read(todoListProvider.notifier).byId(widget.todoId);
    _titleCtrl = TextEditingController(text: todo?.title ?? '');
    _noteCtrl = TextEditingController(text: todo?.note ?? '');
    _titleBaseline = _titleCtrl.text;
    _noteBaseline = _noteCtrl.text;
    _titleFocus.addListener(() {
      if (!_titleFocus.hasFocus) _saveText();
    });
    _noteFocus.addListener(() {
      if (!_noteFocus.hasFocus) _saveText();
    });
    _scroll.addListener(() {
      final v = _scroll.offset > 8;
      if (v != _scrolled) setState(() => _scrolled = v);
    });
  }

  @override
  void dispose() {
    _tagCtrl.dispose();
    _titleCtrl.dispose();
    _noteCtrl.dispose();
    _titleFocus.dispose();
    _noteFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Todo? get _todo => ref.read(todoListProvider.notifier).byId(widget.todoId);

  Future<bool> _commitEdit(
    Todo before,
    Todo after, {
    bool repeatSettings = false,
  }) => _whileEditing(
    () => saveTodoEdit(
      context,
      ref,
      before,
      after,
      repeatSettings: repeatSettings,
    ),
  );

  Future<bool> _whileEditing(Future<bool> Function() action) async {
    if (_editing) return false;
    setState(() => _editing = true);
    try {
      return await action();
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<bool> _afterText(
    Todo displayed,
    Future<bool> Function(Todo current) action,
  ) async {
    if (!await _saveText() || !mounted) return false;
    final result = await workspaceUi(context, () {
      final current = ref
          .read(workspaceUiCommandsProvider)
          .forPropertyEdit(displayed);
      return action(current);
    });
    return result == true;
  }

  Future<bool> _update(
    Todo displayed,
    Todo Function(Todo) change, {
    bool repeatSettings = false,
  }) => _afterText(
    displayed,
    (current) =>
        _commitEdit(current, change(current), repeatSettings: repeatSettings),
  );

  Future<bool> _saveTag() =>
      _tagSave ??= _drainTag().whenComplete(() => _tagSave = null);

  Future<bool> _drainTag() async {
    while (mounted) {
      final raw = _tagCtrl.text;
      final tag = raw.replaceAll('#', '').trim();
      if (raw.isEmpty) return true;
      final todo = _todo;
      if (todo == null) return false;
      if (tag.isNotEmpty && !todo.tags.contains(tag)) {
        final saved = await _update(
          todo,
          (item) => item.copyWith(tags: [...item.tags, tag]),
        );
        if (!saved || !mounted) return false;
      }
      if (_tagCtrl.text == raw) {
        _tagCtrl.clear();
        return true;
      }
    }
    return false;
  }

  Future<bool> _saveText() async {
    final pending = _textSave;
    if (pending != null) {
      if (!await pending || !mounted) return false;
      // A second edit can arrive after the drain's final comparison but before
      // its completion callback. Recheck the draft, not just the old result.
      return _saveText();
    }
    return _textSave = _drainText().whenComplete(() {
      _textSave = null;
      if (mounted) setState(() {});
    });
  }

  /// Coalesce blur/submit/close into one write. Edits made while awaiting the
  /// receipt are drained next; failed drafts stay in their controllers.
  Future<bool> _drainText() async {
    while (true) {
      if (!mounted) return false;
      final todo = _todo;
      if (todo == null) return true;
      final title = _titleCtrl.text.trim();
      final note = _noteCtrl.text.trim();
      final titleChanged = title != _titleBaseline;
      final noteChanged = note != _noteBaseline;
      if (!titleChanged && !noteChanged) return true;
      if (title.isEmpty) {
        AppToast.show(
          context,
          message: context.strings.enterATitleBeforeClosing,
        );
        return false;
      }
      final saved = await workspaceUi(context, () async {
        if ((titleChanged && todo.title != _titleBaseline) ||
            (noteChanged && (todo.note ?? '') != _noteBaseline)) {
          throw const WorkspaceFailure(WorkspaceFailureCode.versionConflict);
        }
        return _commitEdit(
          todo,
          todo.copyWith(
            title: titleChanged ? title : todo.title,
            note: noteChanged ? (note.isEmpty ? null : note) : todo.note,
          ),
        );
      });
      if (saved != true) return false;
      if (titleChanged) _titleBaseline = title;
      if (noteChanged) _noteBaseline = note;
    }
  }

  Future<bool> _flushDraft() async {
    if (!await _saveText() || !mounted) return false;
    // The step editor validates the snapshot it rendered. A new tag is
    // additive and can safely use the next receipt, so commit it last.
    final steps = _stepsKey.currentState;
    if (steps != null && !await steps.flush()) return false;
    return mounted && await _saveTag();
  }

  Future<bool> _afterDraft([FutureOr<void> Function(Todo)? action]) async {
    if (_handlingAction ||
        (_editing && _textSave == null && _tagSave == null)) {
      return false;
    }
    _handlingAction = true;
    try {
      if (!await _flushDraft() || !mounted) return false;
      final current = _todo;
      if (current != null && action != null) await action(current);
      return true;
    } finally {
      _handlingAction = false;
    }
  }

  @override
  Future<bool> canLeaveForNavigation() => _afterDraft();

  Future<void> _close() => _afterDraft((_) => Navigator.of(context).pop());

  Future<void> _toggleField(String key) async {
    if (_expanded == 'tags' && !await _saveTag()) return;
    if (!mounted) return;
    setState(() => _expanded = _expanded == key ? null : key);
  }

  // -------------------------------------------------------------------------
  // 构建
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    ref.watch(todoListProvider);
    final c = AppColors.of(context);
    final todo = _todo;
    if (todo == null) {
      // §6.2 空态：深链进入但待办已不存在
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.inbox, size: 48, color: c.labelQuaternary),
            const SizedBox(height: 16),
            Text(
              context.strings.taskUnavailable,
              style: AppTextStyles.title3.copyWith(color: c.labelSecondary),
            ),
            const SizedBox(height: 8),
            Text(
              context.strings.itMayHaveBeenDeletedOrChanged,
              style: AppTextStyles.body.copyWith(color: c.labelTertiary),
            ),
            const SizedBox(height: 16),
            AppButton(
              label: context.strings.backToTasks,
              type: AppButtonType.ghost,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
    }

    final done = todo.status == TodoStatus.done;
    if (!_editing && _textSave == null) {
      if (_titleCtrl.text == _titleBaseline && todo.title != _titleBaseline) {
        _titleCtrl.text = _titleBaseline = todo.title;
      }
      if (_noteCtrl.text == _noteBaseline &&
          (todo.note ?? '') != _noteBaseline) {
        _noteCtrl.text = _noteBaseline = todo.note ?? '';
      }
    }
    final inactive = done || todo.status == TodoStatus.cancelled;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _close();
      },
      child: AbsorbPointer(
        absorbing: _editing,
        child: Column(
          children: [
            _buildHeader(c, todo),
            AnimatedOpacity(
              opacity: _scrolled ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: Divider(height: 0.5, color: c.separator),
            ),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.only(bottom: 12),
                children: [
                  _buildTitleArea(c, todo, inactive),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TodoStepsEditor(
                      key: _stepsKey,
                      steps: todo.steps,
                      readOnly: todo.status == TodoStatus.cancelled,
                      onEdit: (edit) => _afterText(
                        todo,
                        (current) =>
                            commitTodoStep(context, ref, current, edit),
                      ),
                    ),
                  ),
                  _buildFields(c, todo),
                  if (!inactive)
                    TodoDetailRefinementRow(
                      todo: todo,
                      onOpen: () => _afterDraft(
                        (current) =>
                            openTodoRefinementFromDetail(context, ref, current),
                      ),
                    ),
                  if (todo.source == TodoSource.ai) _buildTraceCard(c, todo),
                  TodoCaptureTraceSection(todoId: todo.id),
                  _buildMeta(c, todo),
                  const SizedBox(height: 12),
                  _buildDanger(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // B. 标题区
  Widget _buildTitleArea(AppColors c, Todo todo, bool inactive) {
    final done = todo.status == TodoStatus.done;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: TodoCheckbox(
              checked: done,
              size: 28,
              checkedColor: c.brand,
              onTap: () => _afterDraft(
                (current) => _whileEditing(() async {
                  await toggleTodoWithUndo(
                    context,
                    ref.read(asyncTodoCommandsProvider),
                    current,
                  );
                  return true;
                }),
              ),
              semanticLabel: done
                  ? context.strings.markIncomplete(todo.title)
                  : context.strings.markComplete(todo.title),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _titleCtrl,
                  focusNode: _titleFocus,
                  style: AppTextStyles.title3.copyWith(
                    color: inactive ? c.labelTertiary : c.labelPrimary,
                    decoration: inactive ? TextDecoration.lineThrough : null,
                    decorationColor: c.labelTertiary,
                  ),
                  maxLines: null,
                  textInputAction: TextInputAction.done,
                  onEditingComplete: _saveText,
                  decoration: appInlineInput(
                    hintText: context.strings.taskTitle,
                    hintStyle: AppTextStyles.title3.copyWith(
                      color: c.labelTertiary,
                    ),
                  ),
                ),
                TextField(
                  controller: _noteCtrl,
                  focusNode: _noteFocus,
                  style: AppTextStyles.callout.copyWith(
                    color: c.labelSecondary,
                  ),
                  maxLines: null,
                  onEditingComplete: _saveText,
                  decoration: appInlineInput(
                    hintText: context.strings.addANoteBuildtitlearea,
                    hintStyle: AppTextStyles.callout.copyWith(
                      color: c.labelTertiary,
                    ),
                    padding: const EdgeInsets.only(top: 4),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
