import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/chat/recall_results.dart';
import '../../../app/local_chat_runtime.dart';
import '../../../app/routes.dart';
import '../../../core/todo/todo_detail_sheet.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../domain/chat/recall.dart';
import '../../../l10n/strings.dart';

class RecallCard extends ConsumerWidget {
  const RecallCard({super.key, required this.runId});
  final String runId;
  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    RecallEvidence item,
  ) async {
    try {
      final fresh = await resolveRecall(
        ref.read(localChatRuntimeProvider),
        runId,
      );
      if (!context.mounted) return;
      if (!fresh.evidence.any((e) => e.key == item.key)) {
        ref.invalidate(recallResultProvider(runId));
        AppToast.show(context, message: context.strings.recallExpired);
        return;
      }
      switch (item.kind) {
        case RecallKind.completion:
          await showTodoDetailSheet(context, item.id);
        case RecallKind.period:
          await context.push(AppRoutes.report(item.id));
        case RecallKind.memory:
          await AppSheet.show<void>(
            context,
            title: context.strings.memoryDetails,
            child: Consumer(
              builder: (context, ref, _) {
                final text = ref.watch(
                  recallMemoryTextProvider((run: runId, key: item.key)),
                );
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: text.isLoading
                      ? const LinearProgressIndicator()
                      : SelectableText(
                          text.asData?.value ?? context.strings.recallExpired,
                        ),
                );
              },
            ),
          );
      }
    } on Object {
      if (context.mounted) {
        AppToast.show(context, message: context.strings.recallReadFailed);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(recallResultProvider(runId));
    final strings = context.strings;
    final local = MaterialLocalizations.of(context);
    final data = value.asData?.value;
    if (value.isLoading) return const LinearProgressIndicator();
    if (data == null) {
      return TextButton(
        onPressed: () => ref.invalidate(recallResultProvider(runId)),
        child: Text(strings.recallReadFailed),
      );
    }
    if (data.clarify) return Text(strings.recallClarify);
    String headline(RecallEvidence e) => switch (e.kind) {
      RecallKind.completion => strings.recallDoneOn(
        local.formatFullDate(e.date!),
      ),
      RecallKind.memory => strings.recallConfirmed,
      RecallKind.period => strings.recallPeriod(
        local.formatMonthYear(e.date!),
        e.completed!,
      ),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.recallLocal,
              style: Theme.of(context).textTheme.labelMedium,
            ),
            if (data.missing || data.evidence.isEmpty)
              Text(data.missing ? strings.recallExpired : strings.recallEmpty),
            for (final item in data.evidence)
              ListTile(
                key: ValueKey(item.key),
                contentPadding: EdgeInsets.zero,
                title: Text(headline(item)),
                subtitle: item.label.isEmpty ? null : Text(item.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, ref, item),
              ),
          ],
        ),
      ),
    );
  }
}
