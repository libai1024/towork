import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/providers.dart';
import '../../../core/widgets/ai_component_card.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../domain/chat/chat_question.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';

class AiRecordChoices extends ConsumerStatefulWidget {
  const AiRecordChoices({
    super.key,
    required this.question,
    required this.enabled,
    required this.answered,
    required this.onChoose,
  });
  final ChatQuestion question;
  final bool enabled, answered;
  final Future<bool> Function(String text, String? todoId) onChoose;
  @override
  ConsumerState<AiRecordChoices> createState() => _ChoicesState();
}

class _ChoicesState extends ConsumerState<AiRecordChoices> {
  bool busy = false, failed = false, reselecting = false;
  Future<void> choose(String text, String? id) async {
    if (busy || !widget.enabled || (widget.answered && !reselecting)) return;
    setState(() {
      busy = true;
      failed = false;
    });
    var ok = false;
    try {
      ok = await widget.onChoose(text, id);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          failed = !ok;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context), l = context.strings;
    final todos = ref.watch(todoListProvider);
    final categories = ref.watch(categoryListProvider);
    final records = [
      for (final id in widget.question.options)
        ?todos.where((t) => t.id == id).firstOrNull,
    ];
    final disabled = busy || !widget.enabled;
    final sameTitle = records.map((t) => t.title).toSet().length == 1;
    final secondary = AppTextStyles.caption.copyWith(
      color: colors.labelSecondary,
    );
    return AiComponentCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.question.displayTitle, style: AppTextStyles.subhead),
          if (widget.answered && !(reselecting && widget.enabled))
            Align(
              alignment: Alignment.centerLeft,
              child: widget.enabled
                  ? AppPressable(
                      onTap: () => setState(() => reselecting = true),
                      child: Text(l.reselectRecord, style: secondary),
                    )
                  : Text(l.answered, style: secondary),
            )
          else ...[
            if (records.length != widget.question.options.length)
              Text(l.recordCandidateRemoved, style: secondary),
            for (final todo in records)
              Builder(
                builder: (context) {
                  final category = categories
                      .where((c) => c.id == todo.categoryId)
                      .firstOrNull
                      ?.name;
                  final label = sameTitle && category != null
                      ? category
                      : todo.title;
                  final description = [
                    if (category != null && label != category) category,
                    if (todo.note?.trim().isNotEmpty == true) todo.note!.trim(),
                  ].join('  ');
                  final date = todo.dueAt == null
                      ? ''
                      : DateFormat('MM/dd HH:mm').format(todo.dueAt!.toLocal());
                  return Column(
                    children: [
                      Divider(height: 1, color: colors.separator),
                      AppPressable(
                        key: ValueKey('record-choice-${todo.id}'),
                        onTap: disabled
                            ? null
                            : () => choose(
                                [
                                  todo.title,
                                  ?category,
                                  if (todo.note?.trim().isNotEmpty == true)
                                    todo.note!.trim(),
                                  if (date.isNotEmpty) date,
                                ].join('  '),
                                todo.id,
                              ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 23,
                              child: Text(
                                String.fromCharCode(
                                  65 + widget.question.options.indexOf(todo.id),
                                ),
                                style: secondary,
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(label, style: AppTextStyles.body),
                                  if (description.isNotEmpty)
                                    Text(
                                      description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: secondary,
                                    ),
                                ],
                              ),
                            ),
                            if (date.isNotEmpty) Text(date, style: secondary),
                            Icon(
                              LucideIcons.chevronRight,
                              size: 15,
                              color: colors.labelSecondary,
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            Divider(height: 1, color: colors.separator),
            Align(
              alignment: Alignment.centerLeft,
              child: AppPressable(
                onTap: disabled
                    ? null
                    : () => choose(l.noneOfTheseRecords, null),
                child: Text(
                  l.noneOfTheseRecords,
                  style: AppTextStyles.footnote,
                ),
              ),
            ),
            if (failed) Text(l.notSentTryAgain, style: secondary),
          ],
        ],
      ),
    );
  }
}
