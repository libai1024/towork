import 'package:flutter/material.dart' show MaterialLocalizations;
import 'package:intl/intl.dart';

import '../../../domain/models/models.dart';
import '../../../l10n/strings.dart';

/// The same fields determine the visible choice and the answer sent to chat.
class RecordChoiceLabels {
  const RecordChoiceLabels(
    this.todo,
    this.letter,
    this.title,
    this.detail,
    this.trailing,
  );
  final Todo todo;
  final String letter, title, detail, trailing;

  String get answer => [
    letter,
    title,
    if (detail.isNotEmpty) detail,
    if (trailing.isNotEmpty) trailing,
  ].join('  ');

  static List<RecordChoiceLabels> forTodos(
    List<Todo> todos,
    Map<String, String> categories,
    AppLocalizations l,
    MaterialLocalizations dates,
  ) {
    if (todos.isEmpty) return [];
    final sameTitle = todos.every(
      (t) => t.title.trim() == todos.first.title.trim(),
    );
    String category(Todo t) => categories[t.categoryId]?.trim() ?? '';
    String note(Todo t) => t.note?.trim() ?? '';
    final times = todos.map((t) => t.dueAt?.toLocal()).toList();
    final acrossYears = times.nonNulls.map((d) => d.year).toSet().length > 1;
    final compactDate = DateFormat(
      acrossYears ? 'yyyy/MM/dd HH:mm' : 'MM/dd HH:mm',
    );
    final hasDeadline = times.any((date) => date != null);
    final clock = DateFormat('HH:mm');
    final categoryDiffers = todos.map(category).toSet().length > 1;
    final noteDiffers = todos.map(note).toSet().length > 1;

    final labels = <RecordChoiceLabels>[];
    for (final (i, todo) in todos.indexed) {
      final cat = category(todo), memo = note(todo), due = times[i];
      final when = due == null ? '' : compactDate.format(due);
      String title = todo.title,
          detail = [
            if (cat.isNotEmpty) cat,
            if (memo.isNotEmpty) memo,
          ].join('  '),
          trailing = when;
      if (sameTitle) {
        if (categoryDiffers) {
          title = cat.isEmpty ? l.uncategorized : cat;
          detail = memo;
        } else if (noteDiffers && memo.isNotEmpty) {
          title = memo;
          detail = cat;
        } else if (hasDeadline) {
          title = due == null
              ? l.noDueDate
              : acrossYears
              ? dates.formatShortDate(due)
              : dates.formatShortMonthDay(due);
          trailing = due == null ? '' : clock.format(due);
        } else {
          title =
              [cat, memo].where((s) => s.isNotEmpty).firstOrNull ?? l.noDueDate;
          detail = title == cat ? memo : '';
        }
        final sameDetails = todos.where(
          (t) =>
              category(t) == cat &&
              note(t) == memo &&
              (t.dueAt == null ? '' : compactDate.format(t.dueAt!.toLocal())) ==
                  when,
        );
        if (sameDetails.length > 1) {
          final created = DateFormat('yyyy/MM/dd HH:mm')
              .format(todo.createdAt.toLocal());
          detail = [
            if (detail.isNotEmpty) detail,
            l.createdBuildmeta(created),
          ].join('  ');
        }
      }
      labels.add(
        RecordChoiceLabels(
          todo,
          String.fromCharCode(65 + i),
          title,
          detail,
          trailing,
        ),
      );
    }
    return labels;
  }
}
