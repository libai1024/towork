import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../domain/models/memory.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import 'memory_dates.dart';
import 'memory_source_navigation.dart';

class MemoryInboxItemCard extends StatelessWidget {
  const MemoryInboxItemCard({
    super.key,
    required this.entry,
    required this.selected,
    required this.paused,
    required this.busy,
    required this.query,
    required this.onToggleSelect,
    required this.onConfirm,
    required this.onDiscard,
    required this.onEdit,
    required this.onOpenDetail,
    required this.onOpenSource,
  });

  final MemoryEntry entry;
  final bool selected;
  final bool paused;
  final bool busy;
  final String query;
  final VoidCallback onToggleSelect;
  final VoidCallback onConfirm;
  final VoidCallback onDiscard;
  final VoidCallback onEdit;
  final VoidCallback onOpenDetail;
  final VoidCallback onOpenSource;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    final source = effectiveMemorySource(entry);
    final occurredText = entry.occurredAt == null
        ? '${l.memoryOccurredAtLabel} ${l.memoryOccurredUnknown}'
        : l.memoryOccurredWithValue(memoryDate(l, entry.occurredAt!));
    final quote = source.available ? source.utterance?.trim() : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      decoration: BoxDecoration(
        color: selected ? c.accentSoft : Colors.transparent,
        borderRadius: selected ? AppRadii.brPanel : null,
        border: selected
            ? Border.all(color: c.accentText)
            : Border(bottom: BorderSide(color: c.separator, width: .5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                checked: selected,
                button: true,
                label: l.memoryReviewSelectItemSemantics(entry.content),
                child: ExcludeSemantics(
                  child: GestureDetector(
                    key: ValueKey('inbox_select_${entry.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: busy ? null : onToggleSelect,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            selected
                                ? LucideIcons.circleCheck
                                : LucideIcons.circle,
                            size: 20,
                            color: selected ? c.brand : c.labelSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: AppPressable(
                  onTap: onOpenDetail,
                  semanticLabel: entry.content,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.content,
                        style: AppTextStyles.body.copyWith(
                          color: c.labelPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            localizedBuiltin(entry.typeLabel),
                            style: AppTextStyles.caption.copyWith(
                              color: c.labelSecondary,
                            ),
                          ),
                          Text(
                            occurredText,
                            style: AppTextStyles.caption.copyWith(
                              color: c.labelSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (entry.correction) Text(l.memoryReplacesRule),
          if (entry.pinned ||
              entry.topicKey != null ||
              entry.scope != 'global' ||
              entry.aliases.isNotEmpty)
            Text(
              [
                if (entry.pinned) l.standingMemory,
                ?entry.topicKey,
                if (entry.scope != 'global') entry.scope,
                ...entry.aliases,
              ].join('  '),
              style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
            ),
          if (entry.entities.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entity in entry.entities)
                  _Tag(
                    label: memoryEntityDisplayLabel(l, entity),
                    background: c.fill1,
                    foreground: c.labelPrimary,
                  ),
              ],
            ),
          ],
          if (quote != null && quote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                border: BorderDirectional(
                  start: BorderSide(color: c.accentText, width: 2),
                ),
              ),
              child: Text(
                quote,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (source.hasSource)
                AppPressable(
                  key: ValueKey('inbox_source_${entry.id}'),
                  onTap: onOpenSource,
                  semanticLabel: memorySourceButtonLabel(l, source),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            memorySourceIcon(source.kind),
                            size: 14,
                            color: source.available
                                ? c.labelPrimary
                                : c.labelTertiary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              memorySourceButtonLabel(l, source),
                              style: AppTextStyles.caption.copyWith(
                                color: source.available
                                    ? c.labelPrimary
                                    : c.labelTertiary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              AppButton(
                key: ValueKey('inbox_edit_${entry.id}'),
                label: l.edit,
                type: AppButtonType.ghost,
                enabled: !busy && !paused,
                onPressed: onEdit,
              ),
              AppButton(
                key: ValueKey('inbox_confirm_${entry.id}'),
                label: l.confirm,
                type: AppButtonType.primary,
                enabled: !busy && !paused,
                onPressed: onConfirm,
              ),
              AppButton(
                key: ValueKey('inbox_discard_${entry.id}'),
                label: l.discard,
                type: AppButtonType.ghost,
                enabled: !busy,
                onPressed: onDiscard,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppRadii.brFull,
      ),
      child: Text(
        label,
        style: AppTextStyles.caption.copyWith(color: foreground),
      ),
    );
  }
}
