import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../domain/ai/model_gateway.dart';
import '../../domain/ai/approval_choice.dart';
import '../../l10n/strings.dart';
import '../../theme/app_text_styles.dart';

String approvalRowName(BuildContext context, JsonObject change) {
  final row = approvalRowIdentity(change);
  if (row == null) return context.strings.thisRow;
  return approvalCellName(context, row.title, row.label, row.type, row.unit);
}

String approvalCellName(
  BuildContext context,
  String title,
  String? field,
  String? type,
  String? unit,
) {
  final s = context.strings;
  final value = switch (type) {
    'datetime' => _localInstant(title),
    'boolean' => title == 'true' ? s.yes : s.no,
    _ => title,
  };
  if (field == null) return value;
  final label = unit == null || unit.isEmpty
      ? field
      : s.fieldWithUnit(field, unit);
  return s.approvalFieldValue(label, value);
}

/// A calendar date has no time zone. A datetime is a stored instant.
/// Retain sub-minute precision so a real edit cannot appear unchanged.
String _localInstant(String raw) {
  final date = DateTime.tryParse(raw)?.toLocal();
  if (date == null) return raw;
  final micros = date.millisecond * 1000 + date.microsecond;
  if (micros == 0 && date.second == 0) {
    return DateFormat('yyyy-MM-dd HH:mm').format(date);
  }
  final seconds = DateFormat('yyyy-MM-dd HH:mm:ss').format(date);
  if (micros == 0) return seconds;
  final digits = micros
      .toString()
      .padLeft(6, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '$seconds.$digits';
}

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
    final identity = approvalRowIdentity(change);
    final s = context.strings;
    final details = <String>[];
    for (final field in (table['fields'] as List).cast<JsonObject>()) {
      final id = field['id'] as String;
      String cell(Map<Object?, Object?> values) => !values.containsKey(id)
          ? s.notSet
          : switch (values[id]) {
              null => s.cleared,
              true => s.yes,
              false => s.no,
              final String value when field['type'] == 'datetime' =>
                _localInstant(value),
              final v => v.toString(),
            };
      final unit = field['unit'];
      final name = field['name'] as String;
      final label = unit == null ? name : s.fieldWithUnit(name, unit as String);
      if (create || delete) {
        final values = create ? newValues : oldValues;
        final shownInFull =
            id == identity?.field && identity?.title == values[id]?.toString();
        if (!shownInFull && values[id] != null) {
          details.add(s.approvalFieldValue(label, cell(values)));
        }
      } else if (oldValues.containsKey(id) != newValues.containsKey(id) ||
          oldValues[id] != newValues[id]) {
        details.add(
          s.approvalFieldValue(
            label,
            '${cell(oldValues)} → ${cell(newValues)}',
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
