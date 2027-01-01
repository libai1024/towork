import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../domain/ai/model_gateway.dart';
import '../../l10n/strings.dart';
import '../widgets/choice_answer_summary.dart';
import 'agent_row_preview.dart';

class ApprovalChoiceSummary extends StatelessWidget {
  const ApprovalChoiceSummary({
    super.key,
    required this.choices,
    this.undone = false,
  });
  final bool undone;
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
      final name =
          choice['title'] as String? ??
          (choice['table'] == null ? s.record(choice['id'] ?? '') : s.thisRow);
      final label = [
        operation,
        if (choice['table'] case final String table) table,
        if (choice['title_label'] case final String field)
          approvalCellName(
            context,
            name,
            field,
            choice['title_type'] as String?,
            choice['title_unit'] as String?,
          )
        else
          name,
        if (choice['scope'] case final String scope)
          scope == 'current' ? s.thisOccurrence : s.thisAndFutureOccurrences,
      ].join(' ');
      final (text, icon) = switch (choice) {
        {'skipped': true} => (s.skippedMissingChoice(label), LucideIcons.minus),
        {'rejected': true} => (s.rejectedChoice(label), LucideIcons.x),
        _ when undone => (s.undoneChoice(label), LucideIcons.undo2),
        _ => (s.confirmedChoice(label), LucideIcons.check),
      };
      lines.add(ChoiceAnswerSummary(text, icon: icon));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: lines,
    );
  }
}
