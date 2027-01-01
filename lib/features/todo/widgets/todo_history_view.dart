import '../../../core/todo/todo_detail_sheet.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/local_workspace_session.dart';
import '../../../app/routes.dart';
import '../../../app/todo/history.dart';
import '../../../domain/models/todo.dart';
import '../../../l10n/strings.dart';
import 'todo_option_menu_row.dart';

class TodoHistoryEntry extends ConsumerWidget {
  const TodoHistoryEntry({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(localWorkspaceSessionProvider) == null) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TodoOptionMenuRow(
          icon: LucideIcons.history,
          label: context.strings.todoHistoryTitle,
          onTap: () {
            final nav = Navigator.of(context);
            nav.pop();
            nav.push(
              MaterialPageRoute<void>(builder: (_) => const TodoHistoryView()),
            );
          },
        ),
        TodoOptionMenuRow(
          key: const ValueKey('open-activity-timeline-entry'),
          icon: LucideIcons.clock3,
          label: context.strings.activityTimelineTitle,
          onTap: () {
            final router = GoRouter.of(context);
            Navigator.of(context).pop();
            router.push(AppRoutes.activityTimeline);
          },
        ),
      ],
    );
  }
}

class TodoHistoryView extends ConsumerStatefulWidget {
  const TodoHistoryView({super.key});
  @override
  ConsumerState<TodoHistoryView> createState() => _TodoHistoryViewState();
}

class _TodoHistoryViewState extends ConsumerState<TodoHistoryView> {
  DateTime? _day;
  TodoHistoryCursor? _cursor;
  final _items = <Todo>[];
  bool _busy = false;
  int _generation = 0;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _read(reset: true);
  }

  Future<void> _read({bool reset = false}) async {
    if (_busy && !reset) return;
    final generation = ++_generation;
    setState(() {
      if (reset) {
        _items.clear();
        _cursor = null;
      }
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref.read(historyPageProvider)(_day, _cursor);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(result.items);
        _cursor = result.next;
        _busy = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Future<void> _select() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year + 100),
      initialDate: _day ?? now,
    );
    if (day == null || !mounted) return;
    _day = day;
    await _read(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(historyRevisionProvider, (a, b) {
      if (a?.valueOrNull != null && b.valueOrNull != a?.valueOrNull) {
        _read(reset: true);
      }
    });
    final s = context.strings;
    final local = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.todoHistoryTitle),
        actions: [
          TextButton.icon(
            key: const ValueKey('todo-history-open-timeline'),
            onPressed: () {
              final router = GoRouter.of(context);
              if (ModalRoute.of(context)?.settings is! Page &&
                  Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
              router.push(AppRoutes.activityTimeline);
            },
            icon: const Icon(LucideIcons.clock3, size: 18),
            label: Text(s.activityTimelineTitle),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: _select,
                  icon: const Icon(LucideIcons.calendar),
                  label: Text(
                    _day == null
                        ? s.todoHistoryAllTime
                        : local.formatMediumDate(_day!),
                  ),
                ),
                if (_day != null)
                  IconButton(
                    onPressed: () {
                      _day = null;
                      _read(reset: true);
                    },
                    tooltip: s.todoHistoryAllTime,
                    icon: const Icon(Icons.clear),
                  ),
              ],
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _read(reset: true),
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: _items.length + 1,
                  itemBuilder: (context, i) {
                    if (i == _items.length) {
                      if (_busy) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (_error != null) {
                        return Column(
                          children: [
                            Text(
                              _error is HistoryChanged
                                  ? s.todoHistoryUpdated
                                  : s.todoHistoryLoadFailed,
                            ),
                            TextButton(
                              onPressed: () => _read(reset: true),
                              child: Text(s.retry),
                            ),
                          ],
                        );
                      }
                      if (i == 0) {
                        return Center(child: Text(s.todoHistoryEmpty));
                      }
                      if (_cursor == null) return const SizedBox.shrink();
                      return TextButton(
                        onPressed: () => _read(),
                        child: Text(s.loadMore),
                      );
                    }
                    final todo = _items[i];
                    final date =
                        todo.completedAt ?? todo.cancelledAt ?? todo.updatedAt;
                    return ListTile(
                      key: ValueKey(todo.id),
                      onTap: () => showTodoDetailSheet(context, todo.id),
                      title: Text(todo.title),
                      subtitle: Text(
                        [
                          todo.status == TodoStatus.done
                              ? s.completed
                              : s.canceled,
                          if (date != null)
                            local.formatMediumDate(date.toLocal()),
                          if (todo.note?.isNotEmpty == true) todo.note!,
                        ].join('  '),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
