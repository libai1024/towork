import '../ai/model_gateway.dart';
import '../chat/business_panel.dart';
import '../workspace/workspace_commands.dart';
import 'business_queries.dart';

/// Validates a display descriptor against the current schema before SQLite reads the first page.
class BusinessPanelQuery {
  static BusinessPanel prepare(WorkspaceSnapshot snapshot, JsonObject args) {
    final query = {...args}..remove('action');
    final panel = BusinessPanel.decode({
      'version': 1,
      'type': 'business_rows',
      'query': query,
      'action': args['action'],
    });
    if (panel == null) {
      throw const WorkspaceFailure(WorkspaceFailureCode.validation);
    }
    final table = BusinessQueries.table(snapshot, panel.tableId, null);
    if (table.data['archived'] == true) {
      throw const WorkspaceFailure(WorkspaceFailureCode.notFound);
    }
    if (panel.actionField != null) {
      final field = BusinessQueries.fields(table)
          .where((f) => f['id'] == panel.actionField)
          .firstOrNull;
      final valid =
          field != null &&
          switch (field['type']) {
            'boolean' => panel.actionValue is bool,
            'selection' => (field['options'] as List).contains(
              panel.actionValue,
            ),
            _ => false,
          };
      if (!valid) throw const WorkspaceFailure(WorkspaceFailureCode.validation);
    }
    return panel;
  }

  static JsonObject result(BusinessPanel panel, JsonObject page) => {
    'ui': panel.toJson(),
    'total': page['total'],
    'table': page['table'],
  };
}
