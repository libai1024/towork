import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:towork/app/workspace_backup_contract.dart';
import 'package:towork/data/backup/workspace_generations.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/features/reports/report_export.dart';

import '../test/support/free/backup_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('本机 SQLite 报告修订、离线 PDF、整库替换、去重与回退', (tester) async {
    final old = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    final dir = await (await getTemporaryDirectory()).createTemp(
      'towork-report-test-',
    );
    final f = BackupFixture(dir);
    await f.open('source');
    try {
      await f.add('source_item');
      final doc = await f.report();
      expect((await exportReportPdf(doc, dir)).lengthSync(), greaterThan(1000));
      expect((await f.runtime.exportBackup())!.counts.reports, 1);
      await f.close();
      await f.open('target');
      await f.add('old_item');
      final peer = WorkspaceLease.open(f.connection.lease.active.root);
      try {
        final p = (await f.runtime.selectAndValidateBackup())!;
        await expectLater(
          f.runtime.confirmRestore(p, allowReplace: true),
          throwsA(
            isA<WorkspaceBackupException>().having(
              (e) => e.code,
              'code',
              WorkspaceBackupErrorCode.busy,
            ),
          ),
        );
      } finally {
        peer.close();
      }
      await f.open('target');
      expect(await f.ids(), ['old_item']);
      final preview = (await f.runtime.selectAndValidateBackup())!;
      await f.runtime.confirmRestore(preview, allowReplace: true);
      await f.open('target');
      expect(await f.ids(), ['source_item']);
      final reports = SqliteReportStore(f.connection.db);
      expect((await reports.read(doc.id))!.metricsHash, doc.metricsHash);
      expect((await reports.revisions(doc.id)).single.revision, 1);
      final again = (await f.runtime.selectAndValidateBackup())!;
      expect(
        (await f.runtime.confirmRestore(
          again,
          allowReplace: true,
        )).deduplicated,
        isTrue,
      );
      final point = (await f.runtime.loadStatus()).latestRecoveryPoint!;
      final revert = await f.runtime.previewRecoveryPoint(point);
      await f.runtime.confirmRestore(revert, allowReplace: true);
      await f.open('target');
      expect(await f.ids(), ['old_item']);
      expect(await SqliteReportStore(f.connection.db).list(), isEmpty);
    } finally {
      await f.close();
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = old;
      await dir.delete(recursive: true);
    }
  });
}
