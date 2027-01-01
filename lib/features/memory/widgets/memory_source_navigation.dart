import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/memory_persistence_provider.dart';
import '../../../app/navigation_requests.dart';
import '../../../app/providers.dart';
import '../../../app/routes.dart';
import '../../../app/workspace_state.dart';
import '../../../core/data_tables/table_navigation.dart';
import '../../../core/todo/todo_detail_sheet.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../domain/models/memory.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import 'memory_dates.dart';

String localizedMemoryEntityType(AppLocalizations l, String type) =>
    switch (type) {
      'person' => l.memoryEntityPerson,
      'project' => l.memoryEntityProject,
      'topic' => l.memoryEntityTopic,
      'organization' => l.memoryEntityOrganization,
      'todo' => l.memoryEntityTodo,
      'category' => l.memoryEntityCategory,
      'table' => l.memoryEntityTable,
      'record' => l.memoryEntityRecord,
      _ => type,
    };

String memoryEntityDisplayLabel(AppLocalizations l, MemoryEntityRef entity) =>
    '${localizedMemoryEntityType(l, entity.type)} ${entity.label}';

MemorySourceTarget effectiveMemorySource(MemoryEntry entry) {
  final target = entry.sourceTarget;
  if (target != null && target.hasSource) return target;
  if (entry.sourceTodoId != null) {
    return MemorySourceTarget(
      kind: MemorySourceKind.todo,
      available: true,
      todoId: entry.sourceTodoId,
    );
  }
  if (entry.sourceCaptureId != null) {
    return MemorySourceTarget(
      kind: MemorySourceKind.utterance,
      available: false,
      captureId: entry.sourceCaptureId,
    );
  }
  if (entry.sourceRecordId != null &&
      entry.sourceMessageId == null &&
      entry.sourceSessionId == null) {
    return MemorySourceTarget(
      kind: MemorySourceKind.dataRow,
      available: true,
      recordId: entry.sourceRecordId,
    );
  }
  if (entry.sourceMessageId != null ||
      entry.sourceSessionId != null ||
      entry.sourceSessionTitle != null) {
    return MemorySourceTarget(
      kind: MemorySourceKind.chatMessage,
      available: true,
      sessionId: entry.sourceSessionId,
      sessionTitle: entry.sourceSessionTitle,
      messageId: entry.sourceMessageId,
    );
  }
  return MemorySourceTarget.none;
}

IconData memorySourceIcon(MemorySourceKind kind) => switch (kind) {
  MemorySourceKind.todo => LucideIcons.circleCheck,
  MemorySourceKind.dataRow => LucideIcons.table,
  MemorySourceKind.utterance => LucideIcons.quote,
  MemorySourceKind.chatMessage ||
  MemorySourceKind.none => LucideIcons.messageCircle,
};

String memorySourceDetailLabel(AppLocalizations l, MemoryEntry entry) {
  final target = effectiveMemorySource(entry);
  if (!target.hasSource) return '';
  if (!target.available) return l.memorySourceUnavailable;
  return switch (target.kind) {
    MemorySourceKind.todo =>
      target.todoTitle != null && target.todoTitle!.trim().isNotEmpty
          ? l.memorySourceFromTodo(target.todoTitle!.trim())
          : l.memorySourceViewTodo,
    MemorySourceKind.dataRow => l.memorySourceViewRecord,
    MemorySourceKind.utterance => l.memorySourceViewUtterance,
    MemorySourceKind.chatMessage =>
      (target.sessionTitle ?? entry.sourceSessionTitle) != null &&
              (target.sessionTitle ?? entry.sourceSessionTitle)!
                  .trim()
                  .isNotEmpty
          ? l.fromChatShowmemorydetailsheet(
              (target.sessionTitle ?? entry.sourceSessionTitle)!.trim(),
            )
          : l.memorySourceViewMessage,
    MemorySourceKind.none => '',
  };
}

String memorySourceButtonLabel(AppLocalizations l, MemorySourceTarget target) {
  if (!target.hasSource) return '';
  if (!target.available) return l.memorySourceUnavailable;
  return switch (target.kind) {
    MemorySourceKind.todo => l.memorySourceViewTodo,
    MemorySourceKind.dataRow => l.memorySourceViewRecord,
    MemorySourceKind.utterance => l.memorySourceViewUtterance,
    MemorySourceKind.chatMessage => l.memorySourceViewMessage,
    MemorySourceKind.none => '',
  };
}

Future<void> showMemoryUtteranceSheet(
  BuildContext context,
  MemorySourceTarget target,
) {
  final c = AppColors.of(context);
  final l = context.strings;
  return AppSheet.show<void>(
    context,
    title: l.memorySourceUtteranceTitle,
    child: Builder(
      builder: (sheetContext) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: c.fill1,
                borderRadius: AppRadii.brMd,
              ),
              child: SelectableText(
                target.utterance ?? '',
                style: AppTextStyles.body.copyWith(color: c.labelPrimary),
              ),
            ),
            if (target.recordedAt case final recordedAt?) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                memoryDate(l, recordedAt, withTime: true),
                style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
              ),
            ],
            if (target.todoId case final todoId?) ...[
              const SizedBox(height: AppSpacing.sm),
              AppButton(
                label: l.memorySourceViewTodo,
                type: AppButtonType.secondary,
                expand: true,
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  showTodoDetailSheet(context, todoId);
                },
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Re-verifies source availability at activation time before navigating to
/// the original message, original todo (supporting history via
/// [showTodoDetailSheet]), original table row, or verbatim capture utterance.
Future<void> openMemorySource(
  BuildContext context,
  WidgetRef ref,
  MemoryEntry entry, {
  MemoryVaultController? vault,
}) async {
  if (vault == null) {
    final sessionId = entry.sourceSessionId;
    final sessions = ref.read(sessionListProvider);
    final exists = sessionId != null && sessions.any((s) => s.id == sessionId);
    if (exists) {
      final scope = ProviderScope.containerOf(context, listen: false);
      ChatLocation(sessionId, entry.sourceMessageId).select(scope);
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.go(AppRoutes.home);
      } else {
        ref.read(appNavigationRequestsProvider).go(AppRoutes.home);
      }
    } else {
      AppToast.show(
        context,
        message: context.strings.originalChatNoLongerExists,
      );
    }
    return;
  }

  final resolved = await vault.resolveSource(entry.id);
  if (!context.mounted) return;
  if (!resolved.hasSource || !resolved.available) {
    AppToast.show(context, message: context.strings.memorySourceUnavailable);
    return;
  }

  switch (resolved.kind) {
    case MemorySourceKind.chatMessage:
      final sessionId = resolved.sessionId;
      if (sessionId == null) {
        AppToast.show(
          context,
          message: context.strings.memorySourceUnavailable,
        );
        return;
      }
      final scope = ProviderScope.containerOf(context, listen: false);
      ChatLocation(sessionId, resolved.messageId).select(scope);
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.go(AppRoutes.home);
      } else {
        ref.read(appNavigationRequestsProvider).go(AppRoutes.home);
      }
    case MemorySourceKind.todo:
      final todoId = resolved.todoId;
      if (todoId == null) {
        AppToast.show(
          context,
          message: context.strings.memorySourceUnavailable,
        );
        return;
      }
      await showTodoDetailSheet(context, todoId);
    case MemorySourceKind.dataRow:
      final tableId = resolved.tableId;
      if (tableId == null) {
        AppToast.show(
          context,
          message: context.strings.memorySourceUnavailable,
        );
        return;
      }
      openChatTable(context, ref, tableId, rowId: resolved.recordId);
    case MemorySourceKind.utterance:
      final utterance = resolved.utterance?.trim();
      if (utterance == null || utterance.isEmpty) {
        AppToast.show(
          context,
          message: context.strings.memorySourceUnavailable,
        );
        return;
      }
      await showMemoryUtteranceSheet(context, resolved);
    case MemorySourceKind.none:
      AppToast.show(context, message: context.strings.memorySourceUnavailable);
  }
}
