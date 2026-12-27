import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../app/todo/async_todo_commands.dart';
import '../../app/todo/daily_overview.dart';
import '../../app/todo/todo_view_model.dart';
import '../../domain/models/models.dart';
import '../../l10n/repository_messages.dart';
import '../../l10n/strings.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../../theme/winter_home_palette.dart';
import '../widgets/app_day_calendar.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_sheet.dart';
import '../widgets/app_toast.dart';
import '../widgets/plush_edge.dart';
import '../widgets/workspace_bottom_bar.dart';
import '../workspace_actions.dart';
import 'create_todo_sheet.dart';
import 'daily_overview_header.dart';
import 'daily_overview_row.dart';
import 'daily_overview_timed_row.dart';
import 'todo_detail_sheet.dart';
import 'todo_step_actions.dart';

/// Date-scoped agenda shared by the right drawer and desktop panel.
/// Local state holds only the selected scope, date and disclosure state.
class DailyOverviewPanel extends ConsumerStatefulWidget {
  const DailyOverviewPanel({
    super.key,
    required this.onClose,
    this.showTimedPreview = false,
  });
  final VoidCallback onClose;
  final bool showTimedPreview;

  @override
  ConsumerState<DailyOverviewPanel> createState() => _DailyOverviewPanelState();
}

class _DailyOverviewPanelState extends ConsumerState<DailyOverviewPanel> {
  DateTime? _day;
  String? _category;
  bool _completedOpen = false;

  Future<void> _pickDay(DailyOverview data) async {
    final selected = await AppSheet.show<DateTime>(
      context,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppDayCalendar(
              selected: data.day,
              now: data.now,
              onSelected: (day) => Navigator.of(context).pop(day),
            ),
            AppPressable(
              semanticLabel: context.strings.backToToday,
              onTap: () =>
                  Navigator.of(context).pop(DateUtils.dateOnly(data.now)),
              child: Text(context.strings.backToToday),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      _day = DateUtils.isSameDay(selected, data.now) ? null : selected;
      _completedOpen = false;
    });
  }

  Future<void> _mutate(
    Future<TodoMutation> Function() action,
    String message,
  ) async {
    try {
      final receipt = await workspaceUi(context, action);
      if (!mounted || receipt == null) return;
      if (receipt.count == 0) return;
      AppToast.show(
        context,
        message: message,
        actionLabel: context.strings.undo,
        onAction: () => workspaceUi(context, () async {
          await receipt.undo();
          return true;
        }),
      );
    } on RepositoryException catch (error) {
      if (mounted) {
        AppToast.show(context, message: repositoryErrorMessage(error));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final winter = PlushEdgeScope.referenceHomeOf(context);
    final palette = WinterHomePalette.of(context);
    final roomy =
        winter &&
        widget.showTimedPreview &&
        MediaQuery.sizeOf(context).height >= 900;
    ref.watch(categoryListProvider);
    final categories = ref.read(categoryListProvider.notifier);
    final current = categories.byId(_category);
    final categoryId = current == null || current.archived
        ? null
        : current.parentId ?? current.id;
    final data = ref.watch(
      dailyOverviewProvider((day: _day, categoryId: categoryId)),
    );
    final model = ref.watch(asyncTodoCommandsProvider);
    final (timed: timed, remaining: pending) = winter && widget.showTimedPreview
        ? splitDailyTimedPreview(data.pending)
        : (timed: <Todo>[], remaining: data.pending);
    final l = context.strings;
    void addTask() => AppSheet.show<void>(
      context,
      child: CreateTodoSheet(
        categoryId: categoryId,
        dueAt: DateTime(data.day.year, data.day.month, data.day.day, 18),
      ),
    );
    Widget tasks(List<Todo> todos, {bool inTimeline = false}) => SliverPadding(
      padding: EdgeInsets.only(left: inTimeline ? 16 : 2, right: 14),
      sliver: SliverList.builder(
        itemCount: todos.length,
        itemBuilder: (context, index) {
          final todo = todos[index];
          final category = categories.byId(todo.categoryId);
          final key = ValueKey('overview-task-${todo.id}');
          Future<void> toggle() async {
            if (!await confirmRemainingSteps(context, [todo]) ||
                !context.mounted) {
              return;
            }
            await _mutate(
              () => model.toggleDone(todo.id),
              todo.isActive ? l.completed : l.restored,
            );
          }

          void open() => showTodoDetailSheet(
            context,
            todo.id,
            onDeleted: (deleted) =>
                _mutate(() => model.delete([deleted.id]), l.deleted),
          );
          return inTimeline
              ? DailyOverviewTimedRow(
                  key: key,
                  todo: todo,
                  roomy: roomy,
                  onOpen: open,
                  onToggle: toggle,
                )
              : DailyOverviewRow(
                  key: key,
                  todo: todo,
                  day: data.day,
                  now: data.now,
                  category: category?.id == categoryId ? null : category?.name,
                  onToggle: toggle,
                  onOpen: open,
                );
        },
      ),
    );

    Widget heading(
      String label,
      int count, {
      bool overdue = false,
      bool collapsible = false,
    }) {
      final color = overdue
          ? c.overdueForeground
          : winter && !collapsible
          ? c.labelPrimary
          : c.labelSecondary;
      final line = Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          collapsible ? 0 : (winter ? 18 : 12),
          14,
          collapsible ? 0 : (winter ? 6 : 3),
        ),
        child: Row(
          children: [
            Flexible(
              child: Text(
                label,
                style:
                    (roomy && !collapsible
                            ? AppTextStyles.subhead
                            : AppTextStyles.footnote)
                        .copyWith(color: color, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '$count',
              style:
                  (winter && !collapsible
                          ? (roomy
                                ? AppTextStyles.subhead
                                : AppTextStyles.footnote)
                          : AppTextStyles.caption)
                      .copyWith(
                        color: color,
                        fontWeight: winter && !collapsible
                            ? FontWeight.w600
                            : null,
                      ),
            ),
            if (collapsible) ...[
              const SizedBox(width: 4),
              Icon(
                _completedOpen
                    ? LucideIcons.chevronDown
                    : LucideIcons.chevronRight,
                size: 13,
                color: color,
              ),
            ],
          ],
        ),
      );
      return SliverToBoxAdapter(
        child: collapsible
            ? Semantics(
                expanded: _completedOpen,
                child: AppPressable(
                  semanticLabel: l.completedBuild(count),
                  onTap: () => setState(() => _completedOpen = !_completedOpen),
                  child: ExcludeSemantics(child: line),
                ),
              )
            : Semantics(header: true, child: line),
      );
    }

    return Material(
      key: const ValueKey('daily-overview-panel'),
      color: winter ? palette.today : c.bgGround,
      child: SafeArea(
        minimum: EdgeInsets.symmetric(horizontal: winter ? 19 : 0),
        child: Column(
          children: [
            DailyOverviewHeader(
              data: data,
              roomy: roomy,
              categoryId: categoryId,
              roots: categories.roots,
              onDate: () => _pickDay(data),
              onClose: widget.onClose,
              onCategory: (id) => setState(() {
                _category = id;
                _completedOpen = false;
              }),
            ),
            if (!winter)
              Divider(
                height: 1,
                thickness: .5,
                indent: 16,
                endIndent: 14,
                color: c.separator,
              ),
            Expanded(
              child: CustomScrollView(
                key: ValueKey('overview-list-${data.day}-$categoryId'),
                slivers: [
                  if (data.overdue.isNotEmpty) ...[
                    heading(l.overdueBuild, data.overdue.length, overdue: true),
                    tasks(data.overdue),
                  ],
                  if (timed.isNotEmpty) ...[
                    SliverPadding(
                      padding: EdgeInsets.only(top: roomy ? 26 : 13),
                      sliver: tasks(timed, inTimeline: true),
                    ),
                    SliverToBoxAdapter(
                      child: Divider(
                        height: roomy ? 49 : 19,
                        thickness: .5,
                        indent: 16,
                        endIndent: 14,
                        color: palette.hairline,
                      ),
                    ),
                  ],
                  if (pending.isNotEmpty) ...[
                    heading(l.pendingLabel, pending.length),
                    tasks(pending),
                  ],
                  if (data.completed.isNotEmpty) ...[
                    heading(
                      l.completed,
                      data.completed.length,
                      collapsible: true,
                    ),
                    if (_completedOpen) tasks(data.completed),
                  ],
                  if (data.overdue.isEmpty && data.total == 0)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                        child: Text(
                          l.noTasks,
                          style: AppTextStyles.body.copyWith(
                            color: c.labelSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 12, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: AppPressable(
                      onTap: () {
                        widget.onClose();
                        context.push(
                          categoryId == null
                              ? AppRoutes.todos
                              : AppRoutes.todosForCategory(categoryId),
                        );
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              l.allTasks,
                              style: AppTextStyles.footnote.copyWith(
                                color: c.labelSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Icon(
                            LucideIcons.arrowUpRight,
                            size: 14,
                            color: c.labelSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (winter)
                    Tooltip(
                      message: l.newTask,
                      excludeFromSemantics: true,
                      child: AppPressable(
                        semanticLabel: l.newTask,
                        onTap: addTask,
                        borderRadius: BorderRadius.circular(22),
                        child: Icon(
                          LucideIcons.plus,
                          size: 20,
                          color: c.labelPrimary,
                        ),
                      ),
                    )
                  else
                    WorkspaceAddButton(label: l.newTask, onTap: addTask),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
