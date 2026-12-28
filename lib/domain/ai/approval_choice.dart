import '../text_limits.dart';
import 'model_gateway.dart';

typedef ApprovalRowIdentity = ({
  String field,
  String title,
  String? label,
  String? type,
  String? unit,
});

/// Prefer readable text. In numeric-only tables keep a real cell with its
/// type and unit so both a live preview and a saved decision can be localized.
ApprovalRowIdentity? approvalRowIdentity(JsonObject change) {
  final table = change['business_table'] as JsonObject;
  final snapshot = change['operation'] == 'create'
      ? change['after'] as Map?
      : (change['before'] as Map?)?['data'] as Map?;
  final values = snapshot?['values'] as Map? ?? const {};
  final fields = (table['fields'] as List).cast<JsonObject>();
  ApprovalRowIdentity? fallback;
  for (final (index, field) in fields.indexed) {
    final id = field['id'] as String;
    final value = values[id];
    if (field['type'] == 'text' && value is String && value.trim().isNotEmpty) {
      return (
        field: id,
        title: shortenLabel(value.trim(), 48),
        label: index == 0 ? null : field['name'] as String?,
        type: null,
        unit: null,
      );
    }
    if (value != null && value.toString().trim().isNotEmpty) {
      fallback ??= (
        field: id,
        title: shortenLabel(value.toString(), 48),
        label: field['name'] as String?,
        type: field['type'] as String?,
        unit: field['unit'] as String?,
      );
    }
  }
  return fallback;
}

JsonObject approvalChoice(JsonObject call, {required bool rejected}) {
  final before = (call['before'] as Map?)?['data'] as Map?;
  final after = call['after'] as Map?;
  final table = call['business_table'] as Map?;
  final row = table == null ? null : approvalRowIdentity(call);
  final title = table == null
      ? (after?['name'] ??
            after?['title'] ??
            before?['name'] ??
            before?['title'])
      : row?.title;
  return {
    'rejected': rejected,
    'operation': call['operation'],
    if (title is String) 'title': title,
    'title_label': ?row?.label,
    'title_type': ?row?.type,
    'title_unit': ?row?.unit,
    if (title == null)
      'id': (call['mutation'] as Map?)?['entity_id'] ?? call['target_id'],
    if (table != null) 'table': table['name'],
    if (call['scope'] != null) 'scope': call['scope'],
  };
}
