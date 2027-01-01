import '../domain/ai/model_gateway.dart';
import '../domain/chat/record_target.dart';
import '../domain/data_tables/business_queries.dart';
import 'agent_tool_registry.dart';

/// Narrow both the model's tool list and the operations the executor accepts.
/// Even a tool returned outside the offered schemas must pass the target check.
abstract final class RecordToolScope {
  static bool allows(
    RecordTarget record,
    Object? name, {
    JsonObject? arguments,
  }) {
    if (AgentToolRegistry.read(name) != null ||
        BusinessQueries.names.contains(name) ||
        const {'todo_get', 'todo_list', 'category_list'}.contains(name)) {
      return true;
    }
    if (record.id == null ||
        arguments != null && arguments['id'] != record.id) {
      return false;
    }
    if (record.tableId != null) {
      return const {'data_row_update', 'data_row_delete'}.contains(name) &&
          (arguments == null || arguments['table_id'] == record.tableId);
    }
    return const {
      'todo_update',
      'todo_complete',
      'todo_delete',
      'todo_repeat_update',
      'todo_repeat_delete',
      'todo_repeat_start',
    }.contains(name);
  }

  static List<JsonObject> schemasFor(
    List<JsonObject> history,
    List<JsonObject> all,
  ) {
    final record = selectedRecord(history);
    if (record == null) return all;
    return [
      for (final schema in all)
        if (schema['function'] case {'name': final name})
          if (allows(record, name)) schema,
    ];
  }
}
