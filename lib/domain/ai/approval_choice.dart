import '../text_limits.dart';
import 'model_gateway.dart';

/// Use the same text field for the row preview and its saved choice.
({String field, String title, String? label})? approvalRowIdentity(
  JsonObject change,
) {
  final table = change['business_table'] as JsonObject;
  final snapshot = change['operation'] == 'create'
      ? change['after'] as Map?
      : (change['before'] as Map?)?['data'] as Map?;
  final values = snapshot?['values'] as Map? ?? const {};
  final fields = (table['fields'] as List).cast<JsonObject>();
  for (final (index, field) in fields.indexed) {
    final id = field['id'] as String;
    final value = values[id];
    if (field['type'] == 'text' && value is String && value.trim().isNotEmpty) {
      return (
        field: id,
        title: shortenLabel(value.trim(), 48),
        label: index == 0 ? null : field['name'] as String?,
      );
    }
  }
  return null;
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
    if (title == null)
      'id': (call['mutation'] as Map?)?['entity_id'] ?? call['target_id'],
    if (table != null) 'table': table['name'],
    if (call['scope'] != null) 'scope': call['scope'],
  };
}
