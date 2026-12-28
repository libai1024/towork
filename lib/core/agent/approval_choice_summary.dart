import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../domain/ai/model_gateway.dart';
import '../../l10n/strings.dart';
import '../widgets/choice_answer_summary.dart';

class ApprovalChoiceSummary extends StatelessWidget {
  const ApprovalChoiceSummary({super.key, required this.choices});
  final List<JsonObject> choices;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final lines = <Widget>[];
    for (final choice in choices) {
      final operation = switch (choice['operation']) {
        'create' => s.add,
        'edit' => s.edit,
        'complete' => s.complete,
        'delete' => s.deleteLabel,
        _ => s.change,
      };
      final name = choice['title'] as String? ?? s.record(choice['id'] ?? '');
      final label = [
        operation,
        if (choice['table'] case final String table) table,
        if (choice['title_label'] case final String field)
          s.approvalFieldValue(field, name)
        else
          name,
        if (choice['scope'] case final String scope)
          scope == 'current' ? s.thisOccurrence : s.thisAndFutureOccurrences,
      ].join(' ');
      final rejected = choice['rejected'] == true;
      lines.add(
        ChoiceAnswerSummary(
          rejected ? s.rejectedChoice(label) : s.confirmedChoice(label),
          icon: rejected ? LucideIcons.x : LucideIcons.check,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: lines,
    );
  }
}
