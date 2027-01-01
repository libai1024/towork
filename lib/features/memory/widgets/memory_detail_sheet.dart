import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/workspace_clock.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../domain/models/memory.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import 'memory_dates.dart';
import 'memory_source_navigation.dart';

enum MemoryDetailAction { edit, copy, delete, source, confirm, discard }

Future<MemoryDetailAction?> showMemoryDetailSheet(
  BuildContext context, {
  required MemoryEntry entry,
  required String typeLabel,
  bool paused = false,
}) {
  final c = AppColors.of(context);
  final l = context.strings;
  final large = MediaQuery.textScalerOf(context).scale(14) >= 21;
  final sourceTarget = effectiveMemorySource(entry);
  final sourceLabel = memorySourceDetailLabel(l, entry);
  final quote = sourceTarget.available ? sourceTarget.utterance?.trim() : null;

  Widget detail(String label, String value) {
    final caption = Text(
      label,
      style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
    );
    final text = Text(
      value,
      style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [caption, text],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 80, child: caption),
                Expanded(child: text),
              ],
            ),
    );
  }

  return AppSheet.show<MemoryDetailAction>(
    context,
    title: context.strings.memoryDetails,
    child: Builder(
      builder: (sheetContext) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              entry.content,
              style: AppTextStyles.body.copyWith(color: c.labelPrimary),
            ),
            const SizedBox(height: 10),
            detail(context.strings.type, switch (entry.customTypeId) {
              'rhythm' => l.memoryRhythm,
              'routing' => l.memoryRouting,
              'alias' => l.memoryAliasKind,
              'procedure' => l.memoryProcedure,
              'boundary' => l.memoryBoundary,
              _ => typeLabel,
            }),
            if (entry.pinned) detail(l.standingMemory, l.yes),
            if (entry.topicKey case final topic?)
              detail(l.memoryTopicLabel, topic),
            if (entry.scope != 'global')
              detail(l.memoryScopeLabel, entry.scope),
            if (entry.aliases.isNotEmpty)
              detail(l.memoryAliasLabel, entry.aliases.join('、')),
            if (entry.useCount > 0)
              detail(l.memoryRecallLabel, entry.useCount.toString()),
            detail(
              context.strings.source,
              entry.source == MemorySource.manual
                  ? context.strings.addedManually
                  : context.strings.extractedByAi,
            ),
            detail(
              l.memoryOccurredAtLabel,
              entry.occurredAt == null
                  ? l.memoryOccurredUnknown
                  : memoryDate(l, entry.occurredAt!),
            ),
            if (entry.entities.isNotEmpty)
              detail(
                l.memoryEntitiesLabel,
                [
                  for (final entity in entry.entities)
                    memoryEntityDisplayLabel(l, entity),
                ].join('  '),
              ),
            detail(
              context.strings.confidenceShowmemorydetailsheet,
              '${localizedBuiltin(entry.confidenceLabel)} ${(entry.confidence * 100).round()}%',
            ),
            if (entry.expiresAt case final expiry?)
              Consumer(
                builder: (_, ref, _) => detail(
                  l.retention,
                  memoryExpiry(
                    l,
                    expiry,
                    ref.watch(workspaceClockProvider).now,
                  ),
                ),
              )
            else
              detail(l.retention, l.noExpiration),
            detail(l.create, memoryDate(l, entry.createdAt)),
            detail(l.update, memoryDate(l, entry.updatedAt)),
            if (quote != null && quote.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.fill1,
                  borderRadius: AppRadii.brSm,
                ),
                child: Text(
                  quote,
                  style: AppTextStyles.caption.copyWith(
                    color: c.labelSecondary,
                  ),
                ),
              ),
            ],
            if (sourceTarget.hasSource && sourceLabel.isNotEmpty)
              AppPressable(
                key: const ValueKey('memory-detail-source-link'),
                semanticLabel: sourceLabel,
                onTap: () =>
                    Navigator.pop(sheetContext, MemoryDetailAction.source),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      Icon(
                        memorySourceIcon(sourceTarget.kind),
                        size: 17,
                        color: sourceTarget.available
                            ? c.labelSecondary
                            : c.labelTertiary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          sourceLabel,
                          style: AppTextStyles.footnote.copyWith(
                            color: sourceTarget.available
                                ? c.labelPrimary
                                : c.labelTertiary,
                          ),
                        ),
                      ),
                      if (sourceTarget.available)
                        Icon(
                          LucideIcons.chevronRight,
                          size: 16,
                          color: c.labelSecondary,
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, box) {
                final items = entry.isPendingReview
                    ? [
                        if (!paused)
                          (
                            MemoryDetailAction.confirm,
                            l.confirm,
                            LucideIcons.check,
                          ),
                        (MemoryDetailAction.edit, l.edit, LucideIcons.pencil),
                        (
                          MemoryDetailAction.copy,
                          l.copyShowmemorydetailsheet,
                          LucideIcons.copy,
                        ),
                        (
                          MemoryDetailAction.discard,
                          l.discard,
                          LucideIcons.trash2,
                        ),
                      ]
                    : [
                        (MemoryDetailAction.edit, l.edit, LucideIcons.pencil),
                        (
                          MemoryDetailAction.copy,
                          l.copyShowmemorydetailsheet,
                          LucideIcons.copy,
                        ),
                        (
                          MemoryDetailAction.delete,
                          l.deleteLabel,
                          LucideIcons.trash2,
                        ),
                      ];
                final actions = [
                  for (final (action, label, icon) in items)
                    AppPressable(
                      semanticLabel: label,
                      onTap: () => Navigator.pop(sheetContext, action),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(icon, size: 18, color: c.labelPrimary),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              label,
                              style: AppTextStyles.footnote.copyWith(
                                color: c.labelPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ];
                if (large || box.maxWidth < 276) {
                  return Column(children: actions);
                }
                return Row(
                  children: [
                    for (final action in actions) Expanded(child: action),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
}
