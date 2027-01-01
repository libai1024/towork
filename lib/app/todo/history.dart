import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/todo_history.dart';
import '../../data/local/workspace_model_codec.dart';
import '../../domain/models/todo.dart';
import '../local_database_provider.dart';

export '../../data/local/todo_history.dart'
    show TodoHistoryCursor, HistoryChanged;

typedef HistoryList = ({List<Todo> items, TodoHistoryCursor? next});
final historyRevisionProvider = StreamProvider.autoDispose<int>((ref) async* {
  final db = await ref.watch(localDatabaseProvider.future);
  yield* db
      .customSelect(
        'SELECT revision FROM todo_history_meta WHERE id=1',
        readsFrom: {db.workTodos},
      )
      .watchSingle()
      .map((r) => r.read<int>('revision'))
      .distinct();
});

final historyPageProvider = Provider((ref) {
  final connection = ref.watch(localDatabaseProvider.future);
  return (DateTime? day, TodoHistoryCursor? after) async {
    final store = TodoHistory(await connection);
    final page = await store.page(
      start: day,
      end: day == null ? null : DateTime(day.year, day.month, day.day + 1),
      after: after,
    );
    return (items: page.items.map(workspaceTodo).toList(), next: page.next);
  };
});
