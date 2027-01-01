import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/workspace_backup_contract.dart';
import 'package:towork/app/workspace_host.dart';
import 'package:towork/l10n/strings.dart';

void main() {
  for (final busy in [false, true]) {
    testWidgets('切换时先卸载旧工作区，再显示结果和新入口 busy=$busy', (tester) async {
      final events = <String>[];
      final marker = Provider<int>((ref) {
        final index = events.length;
        events.add('open');
        ref.onDispose(() => events.add('close'));
        return index;
      });
      late RestartWorkspace restart;
      await tester.pumpWidget(
        WorkspaceHost(
          builder: (action) {
            restart = action;
            return ProviderScope(
              child: Consumer(
                builder: (context, ref, child) {
                  return Text(
                    'app ${ref.watch(marker)}',
                    textDirection: TextDirection.ltr,
                  );
                },
              ),
            );
          },
        ),
      );
      expect(find.text('app 0'), findsOneWidget);
      final future = restart(() async {
        events.add('commit');
        if (busy) {
          throw const WorkspaceBackupException(WorkspaceBackupErrorCode.busy);
        }
        return BackupRestoreReceipt(
          backupId: 'test',
          restoredAt: DateTime(2026),
          restoredIdentity: const BackupIdentity(userId: 'example'),
          counts: const BackupCounts(todos: 1),
        );
      });
      final outcome = future.then<Object>(
        (receipt) => receipt,
        onError: (Object e) => e,
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(
        await outcome,
        busy ? isA<WorkspaceBackupException>() : isA<BackupRestoreReceipt>(),
      );
      expect(
        find.text(
          busy
              ? strings.workspaceBackupErrBusy
              : strings.workspaceBackupCompletedHeading,
        ),
        findsOneWidget,
      );
      await tester.tap(find.text(strings.workspaceBackupDoneAction));
      await tester.pumpAndSettle();
      expect(find.text('app 3'), findsOneWidget);
      expect(events, ['open', 'close', 'commit', 'open']);
    });
  }
}
