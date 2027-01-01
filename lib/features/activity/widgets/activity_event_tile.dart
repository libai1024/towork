import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/activity/activity_providers.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';

String activityEventKindLabel(AppLocalizations s, ActivityEventKind kind) =>
    switch (kind) {
      ActivityEventKind.created => s.activityTimelineKindCreated,
      ActivityEventKind.completed => s.activityTimelineKindCompleted,
      ActivityEventKind.rescheduled => s.activityTimelineKindRescheduled,
      ActivityEventKind.cancelled => s.activityTimelineKindCancelled,
    };

class ActivityEventTile extends StatelessWidget {
  const ActivityEventTile({
    super.key,
    required this.event,
    required this.categoryName,
    required this.onOpenTodo,
    required this.onInspectSource,
  });

  final ActivityEvent event;
  final String? categoryName;
  final VoidCallback onOpenTodo;
  final VoidCallback onInspectSource;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    final kindText = activityEventKindLabel(s, event.kind);
    final timeText = formatActivityLocalTime(event.occurredAt);
    final (icon, color) = _kindVisuals(c);
    final sourceLabel = _sourceActionLabel(s);
    final dueSubtitle = _rescheduleText(s);
    final scale = MediaQuery.textScalerOf(context);
    final time = Text(
      timeText,
      style: AppTextStyles.footnote.copyWith(
        color: c.labelSecondary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final metadata = Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                kindText,
                style: AppTextStyles.caption.copyWith(color: color),
              ),
            ),
          ],
        ),
        if (event.isRawTranscriptCleared)
          Text(
            s.activityTimelineTranscriptCleared,
            style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
          ),
        if (event.isUndone)
          Text(
            s.activityTimelineUndoneBadge,
            key: ValueKey('activity-undone-${event.eventId}'),
            style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
          ),
        if (categoryName != null && categoryName!.isNotEmpty)
          Text(
            categoryName!,
            style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
          ),
      ],
    );
    final sourceIcon = event.hasRawTranscript
        ? LucideIcons.audioLines
        : event.sourceMessageId != null && !event.isRawTranscriptCleared
        ? LucideIcons.messageCircle
        : LucideIcons.info;
    return Container(
      key: ValueKey('activity-event-${event.eventId}'),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.separator, width: .5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: AppPressable(
              key: ValueKey('activity-open-todo-${event.eventId}'),
              minSize: 48,
              behavior: HitTestBehavior.opaque,
              onTap: onOpenTodo,
              child: LayoutBuilder(
                builder: (_, bounds) {
                  final columnWidth = scale.scale(14) * 3.6;
                  final separateTime =
                      bounds.maxWidth >= columnWidth + scale.scale(16) * 8;
                  final summary = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!separateTime) time,
                      Text(
                        event.displayTitle,
                        style: AppTextStyles.body.copyWith(
                          color: event.isUndone
                              ? c.labelSecondary
                              : c.labelPrimary,
                          decoration: event.isUndone
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      const SizedBox(height: 4),
                      metadata,
                      if (dueSubtitle != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          dueSubtitle,
                          style: AppTextStyles.caption.copyWith(
                            color: c.labelSecondary,
                          ),
                        ),
                      ],
                    ],
                  );
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: !separateTime
                        ? summary
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: columnWidth, child: time),
                              const SizedBox(width: 8),
                              Expanded(child: summary),
                            ],
                          ),
                  );
                },
              ),
            ),
          ),
          Tooltip(
            message: sourceLabel,
            excludeFromSemantics: true,
            child: AppPressable(
              key: ValueKey('activity-source-${event.eventId}'),
              minSize: 48,
              borderRadius: BorderRadius.circular(24),
              semanticLabel: '$sourceLabel ${event.displayTitle}',
              onTap: onInspectSource,
              child: Icon(
                sourceIcon,
                size: 18,
                color: event.hasRawTranscript ? c.accentText : c.labelSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  (IconData, Color) _kindVisuals(AppColors c) {
    if (event.isUndone) return (LucideIcons.undo2, c.labelSecondary);
    return switch (event.kind) {
      ActivityEventKind.created => (LucideIcons.plus, c.labelSecondary),
      ActivityEventKind.completed => (LucideIcons.check, c.green),
      ActivityEventKind.rescheduled => (
        LucideIcons.calendarClock,
        c.accentText,
      ),
      ActivityEventKind.cancelled => (LucideIcons.ban, c.labelSecondary),
    };
  }

  String _sourceActionLabel(AppLocalizations s) {
    if (event.hasRawTranscript) return s.activityTimelineViewTranscript;
    if (event.isRawTranscriptCleared) {
      return s.activityTimelineTranscriptCleared;
    }
    if (event.sourceMessageId != null) return s.activityTimelineChatSource;
    return s.activityTimelineNoTranscript;
  }

  String? _rescheduleText(AppLocalizations s) {
    if (event.kind != ActivityEventKind.rescheduled) return null;
    final due = event.dueAt;
    if (due == null) return s.activityTimelineDueCleared;
    return s.activityTimelineDueLabel(formatActivityLocalDateTime(due));
  }
}
