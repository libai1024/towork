import '../ai/model_gateway.dart';
import '../workspace/workspace_commands.dart';
import '../workspace/workspace_validation.dart';
import 'tool_ui_result.dart';

/// Durable query intent. Cells and counts are read from the current workspace.
class BusinessPanel {
  BusinessPanel._(JsonObject query, this.actionField, this.actionValue)
    : query = immutableJson(query);
  final JsonObject query;
  final String? actionField;
  final Object? actionValue;
  String get tableId => query['table_id']! as String;
  List<String> get fields => (query['field_ids']! as List).cast<String>();
  Map<String, Object?> toJson() => {
    'type': 'business_rows',
    'version': 1,
    'query': query,
    if (actionField != null)
      'action': {'field_id': actionField, 'value': actionValue},
  };
  static BusinessPanel? decode(Object? value) {
    if (value is! Map ||
        value['type'] != 'business_rows' ||
        value['version'] != 1) {
      return null;
    }
    final args = value['query'];
    if (args is! JsonObject ||
        args.keys.any(
          (k) => !{
            'table_id',
            'field_ids',
            'filters',
            'query',
            'sort_field_id',
            'sort_desc',
          }.contains(k),
        )) {
      return null;
    }
    final filters = args['filters'];
    if (args['query'] != null &&
            (args['query'] is! String ||
                (args['query'] as String).length > 200) ||
        args['sort_field_id'] != null && args['sort_field_id'] is! String ||
        args['sort_desc'] != null && args['sort_desc'] is! bool ||
        filters != null &&
            (filters is! List ||
                filters.length > 4 ||
                filters.any(
                  (f) =>
                      f is! Map<String, Object?> ||
                      f['field_id'] is! String ||
                      f['op'] is! String ||
                      !{
                        'contains',
                        'eq',
                        'ge',
                        'gt',
                        'lt',
                        'le',
                      }.contains(f['op']) ||
                      f['value'] == null,
                ))) {
      return null;
    }
    final ids = args['field_ids'];
    if (args['table_id'] is! String ||
        ids is! List ||
        ids.isEmpty ||
        ids.length > 3 ||
        ids.any((id) => id is! String) ||
        ids.toSet().length != ids.length) {
      return null;
    }
    final action = value['action'];
    if (action != null &&
        (action is! Map ||
            action.length != 2 ||
            action['field_id'] is! String ||
            !(action['value'] is bool || action['value'] is String))) {
      return null;
    }
    try {
      for (final id in [
        args['table_id'] as String,
        ...ids.cast<String>(),
        if (action != null) action['field_id'] as String,
      ]) {
        validateWorkspaceId(id);
      }
    } on WorkspaceFailure {
      return null;
    }
    return BusinessPanel._(
      args,
      action?['field_id'] as String?,
      action?['value'],
    );
  }
}

Map<int, BusinessPanel> businessPanelsFromHistory(
  List<JsonObject> history,
  int start,
) => {
  for (final e in toolUiResults(history, start, {'show_data_rows'}).entries)
    e.key: ?BusinessPanel.decode(e.value.ui),
};
