import 'package:flutter/material.dart';

import '../../domain/ai/model_gateway.dart';
import '../../domain/ai/approval_choice.dart';
import '../../l10n/strings.dart';
import '../../theme/app_text_styles.dart';

String approvalRowName(BuildContext context, JsonObject change) =>
    approvalRowIdentity(change)?.title ??
    context.strings.record((change['mutation'] as Map)['entity_id'].toString());

class AgentRowPreview extends StatelessWidget {
  const AgentRowPreview({
    super.key,
    required this.change,
    required this.operation,
  });
  final JsonObject change;
  final String operation;

  @override
  Widget build(BuildContext context) {
    final table = change['business_table'] as JsonObject;
    final oldValues =
        ((change['before'] as Map?)?['data'] as Map?)?['values'] as Map? ??
        const {};
    final newValues = (change['after'] as Map?)?['values'] as Map? ?? const {};
    final create = change['operation'] == 'create';
    final delete = change['operation'] == 'delete';
    final nameField = approvalRowIdentity(change)?.field;
    final s = context.strings;
    String cell(Map<Object?, Object?> values, String id) =>
        !values.containsKey(id)
        ? s.notSet
        : switch (values[id]) {
            null => s.cleared,
            true => s.yes,
            false => s.no,
            final v => v.toString(),
          };
    final details = <String>[];
    for (final field in (table['fields'] as List).cast<JsonObject>()) {
      final id = field['id'] as String;
      final unit = field['unit'];
      final name = field['name'] as String;
      final label = unit == null ? name : s.fieldWithUnit(name, unit as String);
      if (create || delete) {
        final values = create ? newValues : oldValues;
        if (id != nameField && values[id] != null) {
          details.add(s.approvalFieldValue(label, cell(values, id)));
        }
      } else if (oldValues.containsKey(id) != newValues.containsKey(id) ||
          oldValues[id] != newValues[id]) {
        details.add(
          s.approvalFieldValue(
            label,
            '${cell(oldValues, id)} → ${cell(newValues, id)}',
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(approvalRowName(context, change), style: AppTextStyles.subhead),
        Text('$operation ${table['name']}', style: AppTextStyles.caption),
        if ((change['uncertain_field_ids'] as List?)?.isNotEmpty == true)
          Text(
            s.someFieldsAreUncertainCheckThemAgainst,
            style: AppTextStyles.footnote,
          ),
        for (final line in details)
          SelectableText(line, style: AppTextStyles.footnote),
      ],
    );
  }
}
