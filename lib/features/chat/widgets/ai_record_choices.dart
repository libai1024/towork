import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/providers.dart';
import '../../../core/widgets/ai_component_card.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../domain/chat/chat_question.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import 'record_choice_labels.dart';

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
    } catch (_) {
      // Keep the picker available if the send fails before chat acknowledges it.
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
    final c = AppColors.of(context), l = context.strings;
    final todos = ref.watch(todoListProvider);
    final categories = ref.watch(categoryListProvider);
    final records = [
      for (final id in widget.question.options)
        ?todos.where((t) => t.id == id).firstOrNull,
    ];
    final choices = RecordChoiceLabels.forTodos(
      records,
      {for (final cat in categories) cat.id: cat.name},
      l,
      Localizations.of<MaterialLocalizations>(context, MaterialLocalizations)!,
    );
    final sameTitle =
        records.isNotEmpty &&
        records.every((t) => t.title.trim() == records.first.title.trim());
    final subject = sameTitle ? records.first.title.trim() : '';
    final question = widget.question.displayTitle;
    // If the model gives the action but omits the shared task name, keep both.
    final title = subject.isEmpty
        ? question
        : question.endsWith('要操作哪一条？') && question.contains(subject)
        ? l.chooseNamedTask(subject)
        : question.contains(subject)
        ? question
        : '$question  $subject';
    final secondary = AppTextStyles.caption.copyWith(color: c.labelSecondary);
    final disabled = busy || !widget.enabled;
    Widget rule() => Divider(height: 1, thickness: 1, color: c.separator);
    return AiComponentCard(
      borderWidth: 1,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 7),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: AppTextStyles.subhead.copyWith(
                  fontWeight: FontWeight.w600,
                  color: c.labelPrimary,
                ),
              ),
            ),
          ),
          if (widget.answered && !(reselecting && widget.enabled))
            _Footer(
              icon: widget.enabled ? LucideIcons.rotateCcw : LucideIcons.check,
              label: widget.enabled ? l.reselectRecord : l.answered,
              onTap: widget.enabled
                  ? () => setState(() => reselecting = true)
                  : null,
            )
          else ...[
            if (records.length != widget.question.options.length)
              Text(l.recordCandidateRemoved, style: secondary),
            for (final (index, choice) in choices.indexed) ...[
              rule(),
              _RecordRow(
                key: ValueKey('record-choice-${choice.todo.id}'),
                choice: choice,
                letter: String.fromCharCode(65 + index),
                onTap: disabled
                    ? null
                    : () => choose(choice.answer, choice.todo.id),
              ),
            ],
            rule(),
            _Footer(
              icon: LucideIcons.ellipsis,
              label: l.noneOfTheseRecords,
              onTap: disabled ? null : () => choose(l.noneOfTheseRecords, null),
            ),
            if (failed) Text(l.notSentTryAgain, style: secondary),
          ],
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AppPressable(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: 16, color: c.labelSecondary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({
    super.key,
    required this.choice,
    required this.letter,
    required this.onTap,
  });
  final RecordChoiceLabels choice;
  final String letter;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final caption = AppTextStyles.caption.copyWith(color: c.labelSecondary);
    return AppPressable(
      minSize: 50,
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, box) {
          final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
          final stacked = box.maxWidth / scale < 250;
          final badgeSize = 23 * scale.clamp(1.0, 2.0);
          return Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: badgeSize,
                  height: badgeSize,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.bgTertiary,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    letter,
                    style: caption.copyWith(fontWeight: FontWeight.w500),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        choice.title,
                        style: AppTextStyles.body.copyWith(
                          color: c.labelPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (choice.detail.isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          choice.detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: caption,
                        ),
                      ],
                      if (stacked && choice.trailing.isNotEmpty)
                        Text(choice.trailing, style: caption),
                    ],
                  ),
                ),
              ),
              if (!stacked && choice.trailing.isNotEmpty) ...[
                const SizedBox(width: 9),
                Text(choice.trailing, style: caption),
              ],
              const SizedBox(width: 9),
              Icon(LucideIcons.chevronRight, size: 16, color: c.labelSecondary),
            ],
          );
        },
      ),
    );
  }
}
