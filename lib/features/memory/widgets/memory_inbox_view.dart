import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../domain/models/memory.dart';
import '../../../domain/repositories/memory_persistence.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import 'memory_inbox_item_card.dart';

typedef MemoryConflictLine = ({
  String id,
  String before,
  MemoryConflictReason reason,
  String? after,
});

class MemoryBatchConflictBannerData {
  const MemoryBatchConflictBannerData({
    this.epochChanged = false,
    this.items = const [],
  });

  final bool epochChanged;
  final List<MemoryConflictLine> items;
}

class MemoryInboxBanner extends StatelessWidget {
  const MemoryInboxBanner({
    super.key,
    required this.pendingCount,
    required this.onOpenInbox,
  });

  final int pendingCount;
  final VoidCallback onOpenInbox;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: AppPressable(
        key: const ValueKey('memory-open-inbox-banner'),
        onTap: onOpenInbox,
        borderRadius: AppRadii.brPanel,
        semanticLabel:
            '${l.memoryInboxPendingBanner(pendingCount)} ${l.memoryInboxOpenAction}',
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: c.bgSecondary,
            borderRadius: AppRadii.brPanel,
          ),
          child: Row(
            children: [
              Icon(LucideIcons.inbox, size: 18, color: c.labelPrimary),
              const SizedBox(width: 10),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      l.memoryInboxPendingBanner(pendingCount),
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelPrimary,
                      ),
                    ),
                    Text(
                      l.memoryInboxOpenAction,
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(LucideIcons.chevronRight, size: 15, color: c.labelSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

class MemoryInboxView extends StatelessWidget {
  const MemoryInboxView({
    super.key,
    required this.entries,
    required this.totalPendingCount,
    required this.selectedIds,
    required this.paused,
    required this.busy,
    required this.filtered,
    required this.query,
    required this.clearance,
    required this.conflict,
    required this.onDismissConflict,
    required this.onToggleSelect,
    required this.onToggleSelectAll,
    required this.onBatchConfirm,
    required this.onBatchDiscard,
    required this.onConfirmOne,
    required this.onDiscardOne,
    required this.onEdit,
    required this.onOpenDetail,
    required this.onOpenSource,
    required this.onClearFilters,
  });

  final List<MemoryEntry> entries;
  final int totalPendingCount;
  final Set<String> selectedIds;
  final bool paused;
  final bool busy;
  final bool filtered;
  final String query;
  final double clearance;
  final MemoryBatchConflictBannerData? conflict;
  final VoidCallback onDismissConflict;
  final ValueChanged<String> onToggleSelect;
  final VoidCallback onToggleSelectAll;
  final VoidCallback onBatchConfirm;
  final VoidCallback onBatchDiscard;
  final ValueChanged<MemoryEntry> onConfirmOne;
  final ValueChanged<MemoryEntry> onDiscardOne;
  final ValueChanged<MemoryEntry> onEdit;
  final ValueChanged<MemoryEntry> onOpenDetail;
  final ValueChanged<MemoryEntry> onOpenSource;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    final l = context.strings;
    final c = AppColors.of(context);
    if (entries.isEmpty) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, clearance),
        child: Column(
          children: [
            if (conflict case final data?)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: _ConflictCard(data: data, onDismiss: onDismissConflict),
              ),
            Expanded(
              child: AppEmptyState(
                icon: totalPendingCount == 0
                    ? LucideIcons.inbox
                    : LucideIcons.searchX,
                title: totalPendingCount == 0
                    ? l.memoryInboxEmpty
                    : l.noMatchingMemories,
                actionLabel: filtered && totalPendingCount > 0
                    ? l.clearFilters
                    : null,
                onAction: filtered && totalPendingCount > 0
                    ? onClearFilters
                    : null,
              ),
            ),
          ],
        ),
      );
    }

    final visibleSelected = entries
        .where((entry) => selectedIds.contains(entry.id))
        .length;
    final allSelected = entries.isNotEmpty && visibleSelected == entries.length;

    return ListView(
      key: const ValueKey('memory-inbox-list'),
      padding: EdgeInsets.fromLTRB(16, 4, 16, clearance),
      children: [
        if (conflict case final data?) ...[
          _ConflictCard(data: data, onDismiss: onDismissConflict),
          const SizedBox(height: AppSpacing.xs),
        ],
        Text(
          paused ? l.memoryInboxPausedNotice : l.memoryInboxHint,
          style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppButton(
              key: const ValueKey('memory-inbox-select-all'),
              label: allSelected
                  ? l.memoryReviewClearSelection
                  : l.memoryReviewSelectAll,
              type: AppButtonType.secondary,
              enabled: !busy,
              onPressed: onToggleSelectAll,
            ),
            if (visibleSelected > 0) ...[
              Text(
                l.memoryReviewSelectedCount(visibleSelected),
                style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
              ),
              AppButton(
                key: const ValueKey('memory-inbox-batch-confirm'),
                label: l.memoryReviewConfirmCount(visibleSelected),
                enabled: !busy && !paused,
                onPressed: onBatchConfirm,
              ),
              AppButton(
                key: const ValueKey('memory-inbox-batch-discard'),
                label: l.memoryReviewDiscardCount(visibleSelected),
                type: AppButtonType.destructive,
                enabled: !busy,
                onPressed: onBatchDiscard,
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final entry in entries)
          MemoryInboxItemCard(
            key: ValueKey('inbox_${entry.id}'),
            entry: entry,
            selected: selectedIds.contains(entry.id),
            paused: paused,
            busy: busy,
            query: query,
            onToggleSelect: () => onToggleSelect(entry.id),
            onConfirm: () => onConfirmOne(entry),
            onDiscard: () => onDiscardOne(entry),
            onEdit: () => onEdit(entry),
            onOpenDetail: () => onOpenDetail(entry),
            onOpenSource: () => onOpenSource(entry),
          ),
      ],
    );
  }
}

class _ConflictCard extends StatelessWidget {
  const _ConflictCard({required this.data, required this.onDismiss});

  final MemoryBatchConflictBannerData data;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: const ValueKey('memory-review-conflict-card'),
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: c.overdueSurface,
          borderRadius: AppRadii.brPanel,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    data.epochChanged
                        ? l.memoryReviewConflictEpoch
                        : l.memoryReviewConflictHeading,
                    style: AppTextStyles.footnote.copyWith(color: c.red),
                  ),
                ),
                AppPressable(
                  key: const ValueKey('memory-review-conflict-dismiss'),
                  semanticLabel: l.close,
                  onTap: onDismiss,
                  child: SizedBox(
                    width: 44,
                    height: 32,
                    child: Icon(LucideIcons.x, size: 16, color: c.red),
                  ),
                ),
              ],
            ),
            for (final line in data.items) ...[
              const SizedBox(height: 4),
              Text(switch (line.reason) {
                MemoryConflictReason.modified => l.memoryReviewConflictModified(
                  line.before,
                  line.after ?? '',
                ),
                MemoryConflictReason.sourceUnavailable =>
                  l.memoryReviewConflictSourceLost(line.before),
                MemoryConflictReason.deletedOrReviewed =>
                  l.memoryReviewConflictRemoved(line.before),
              }, style: AppTextStyles.caption.copyWith(color: c.labelPrimary)),
            ],
          ],
        ),
      ),
    );
  }
}
