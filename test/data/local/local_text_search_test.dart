import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/local_text_search.dart';
import 'package:towork/data/local/memory_persistence.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

import '../../support/free/history_seed.dart';

void main() {
  late Directory dir;
  late AppDatabase db, other;
  late LocalTextSearch search, fallback;
  final prior = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('search-sample-');
    final file = File('${dir.path}/index.sqlite');
    db = AppDatabase.background(file);
    other = AppDatabase.background(file);
    search = LocalTextSearch(db, now: () => historyNow);
    fallback = LocalTextSearch(db, enabled: false, now: () => historyNow);
  });
  tearDown(() async {
    await db.close();
    await other.close();
    dir.deleteSync(recursive: true);
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = prior;
  });

  test('双字、单字、空白、符号和无全文模块的可见范围一致', () async {
    await seedHistory(db, 520);
    expect(await search.probe(), isTrue);
    expect(await fallback.probe(), isFalse);
    await search.rebuild();
    for (final query in historyWords) {
      final found = await search.search(query);
      expect(found.fullText, isTrue, reason: query);
      expect(found.hits.length, 2);
      expect(
        found.hits.map((e) => e.id),
        unorderedEquals((await fallback.search(query)).hits.map((e) => e.id)),
      );
      final second = await search.search(query, limit: 1, offset: 1);
      expect(second.hits.single.id, found.hits.last.id);
    }
    expect((await search.search('租')).fullText, isFalse);
    expect((await search.search('租')).hits, hasLength(2));
    for (final q in ['   ', '%', '_', '"', '(', ')', '*', '!']) {
      expect((await search.search(q)).hits, isEmpty, reason: q);
    }
    expect((await search.search('日常', limit: 500)).hits, hasLength(50));
  });
  test('中断重建、其他连接删除和撤销，旧来源不混入结果', () async {
    await seedHistory(db, 1600);
    final early = await search.search('房租');
    expect(early.fullText, isFalse);
    expect(early.hits.map((e) => e.id), contains('prior_00000'));
    await search.rebuild();
    await expectLater(
      search.rebuild(beforeCommit: () => throw StateError('cut')),
      throwsStateError,
    );
    final store = SqliteWorkspaceCommandStore(other, clock: () => historyNow);
    await store.execute(
      WorkspaceCommand(
        operationId: 'delete_item',
        actions: [
          WorkspaceMutation(
            actionId: 'del',
            kind: WorkspaceEntityKind.todo,
            entityId: 'prior_00000',
            mutation: WorkspaceMutationKind.delete,
            expectedVersion: 1,
          ),
        ],
      ),
    );
    for (final source in [search, fallback]) {
      expect(
        (await source.search('房租')).hits.map((e) => e.id),
        isNot(contains('prior_00000')),
      );
    }
    await store.undo('delete_item', operationId: 'restore_item');
    expect(
      (await search.search('房租')).hits.map((e) => e.id),
      contains('prior_00000'),
    );
  });
  test('多来源、过期、暂停和删除，提示摘录最多五条 120 字', () async {
    await seedHistory(db, 30);
    final memory = SqliteMemoryPersistence(other, clock: () => historyNow);
    final expired = await memory.remember(
      content: '房租过期',
      kindId: 'fact',
      expiresAt: historyNow.subtract(const Duration(days: 1)),
    );
    for (int i = 0; i < 8; i++) {
      await memory.remember(content: '房租 $i ${'摘要' * 100}', kindId: 'fact');
    }
    final found = await search.search('房租');
    expect(found.hits.where((e) => e.kind == 'memory'), hasLength(8));
    expect(found.hits.where((e) => e.kind == 'todo'), hasLength(1));
    expect(found.hits.any((e) => e.id == expired.memoryId), isFalse);
    final prompt = await search.search(
      '房租',
      kinds: {'memory'},
      forPrompt: true,
    );
    expect(prompt.hits, hasLength(5));
    expect(prompt.hits.every((e) => e.excerpt.runes.length <= 120), isTrue);
    await memory.setPaused(true);
    expect(
      (await search.search('房租', kinds: {'memory'}, forPrompt: true)).hits,
      isEmpty,
    );
    await memory.setPaused(false);
    await memory.clearAll();
    await search.rebuild();
    expect((await search.search('房租')).hits.single.kind, 'todo');
  });
}
