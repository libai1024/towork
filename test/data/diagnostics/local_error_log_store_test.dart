import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/diagnostics/local_error_log_store.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/local/workspace_data_export.dart';
import 'package:towork/domain/diagnostics/error_log_sanitizer.dart';
import 'package:towork/domain/diagnostics/local_error_log.dart';
import 'package:towork/domain/workspace/export_section.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

class _FailingFileOps extends LocalErrorLogFileOps {
  _FailingFileOps({required this.failWrites, required this.error});

  bool failWrites;
  final Object error;

  @override
  void appendBytes(File file, Uint8List bytes) {
    if (failWrites) throw error;
    super.appendBytes(file, bytes);
  }

  @override
  void rotate(File active, File archive) {
    if (failWrites) throw error;
    super.rotate(active, archive);
  }
}

class _SensitiveException implements Exception {
  const _SensitiveException(this.secretMessage);
  final String secretMessage;

  @override
  String toString() => 'SensitiveException: $secretMessage';
}

int _totalLogBytes(Directory dir) {
  if (!dir.existsSync()) return 0;
  var total = 0;
  for (final entity in dir.listSync()) {
    if (entity is File && entity.path.endsWith('.ndjson')) {
      total += entity.lengthSync();
    }
  }
  return total;
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('towork_error_log_store_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      // Restore permissions in case a test marked the directory read-only.
      if (!Platform.isWindows) {
        Process.runSync('chmod', <String>['-R', 'u+rwx', tempDir.path]);
      }
      tempDir.deleteSync(recursive: true);
    }
  });

  test('rotates per entrypoint, evicts oldest records, and enforces total byte cap', () async {
    const policy = LocalErrorLogPolicy(
      maxTotalBytes: 2048,
      maxRecordBytes: 512,
      maxFrames: 12,
    );
    final mainStore = LocalErrorLogStore(directory: tempDir, policy: policy);
    final assistStore = LocalErrorLogStore(directory: tempDir, policy: policy);
    final base = DateTime.utc(2026, 12, 29, 10, 0, 0);

    // Concurrently flood both entrypoints beyond the 2048-byte total limit.
    final writes = <Future<bool>>[];
    for (var i = 0; i < 20; i++) {
      writes.add(
        mainStore.append(
          ErrorLogRecord(
            recordedAt: base.add(Duration(seconds: i * 2)),
            entrypoint: ErrorLogEntrypoint.main,
            source: ErrorLogSource.flutterFramework,
            appVersion: '1.3.2+28',
            errorType: 'MainError_$i',
            stackFrames: <String>[
              '#0 mainFn (package:towork/main.dart:${10 + i}:5)',
            ],
          ),
        ),
      );
      writes.add(
        assistStore.append(
          ErrorLogRecord(
            recordedAt: base.add(Duration(seconds: i * 2 + 1)),
            entrypoint: ErrorLogEntrypoint.quickAssist,
            source: ErrorLogSource.platformAsync,
            appVersion: '1.3.2+28',
            errorType: 'AssistError_$i',
            stackFrames: <String>[
              '#0 assistFn (package:towork/shell/quick_assist_panel.dart:${20 + i}:3)',
            ],
          ),
        ),
      );
    }
    final results = await Future.wait<bool>(writes);
    expect(results.every((ok) => ok), isTrue);

    expect(_totalLogBytes(tempDir), lessThanOrEqualTo(policy.maxTotalBytes));
    final records = await mainStore.readAll();
    expect(records, isNotEmpty);
    final mainTypes = records
        .where((r) => r.entrypoint == ErrorLogEntrypoint.main)
        .map((r) => r.errorType)
        .toList();
    final assistTypes = records
        .where((r) => r.entrypoint == ErrorLogEntrypoint.quickAssist)
        .map((r) => r.errorType)
        .toList();

    expect(mainTypes, isNotEmpty);
    expect(assistTypes, isNotEmpty);
    // Oldest entries were evicted; newest entries remain intact.
    expect(mainTypes, isNot(contains('MainError_0')));
    expect(mainTypes, contains('MainError_19'));
    expect(assistTypes, isNot(contains('AssistError_0')));
    expect(assistTypes, contains('AssistError_19'));

    // Merged read is ordered chronologically.
    for (var i = 1; i < records.length; i++) {
      expect(
        records[i].recordedAt.isBefore(records[i - 1].recordedAt),
        isFalse,
      );
    }
  });

  test('clamps oversized single records within effectiveMaxRecordBytes', () async {
    const policy = LocalErrorLogPolicy(
      maxTotalBytes: 4096,
      maxRecordBytes: 384,
      maxFrames: 24,
    );
    final store = LocalErrorLogStore(directory: tempDir, policy: policy);
    final hugeStack = StackTrace.fromString(
      <String>[
        for (var i = 0; i < 40; i++)
          '#$i DeepCaller.step$i (package:towork/features/chat/very_long_module_name_$i.dart:${100 + i}:12)',
      ].join('\n'),
    );

    final record = ErrorLogSanitizer.buildRecord(
      entrypoint: ErrorLogEntrypoint.main,
      source: ErrorLogSource.platformAsync,
      error: StateError('ignored'),
      stackTrace: hugeStack,
      appVersion: '1.3.2+28',
      recordedAt: DateTime.utc(2026, 12, 29, 10, 5),
      policy: policy,
    );
    final lineBytes = utf8.encode('${jsonEncode(record.toJson())}\n');
    expect(lineBytes.length, lessThanOrEqualTo(policy.effectiveMaxRecordBytes));

    expect(await store.append(record), isTrue);
    final loaded = await store.readAll();
    expect(loaded, hasLength(1));
    expect(loaded.single.errorType, 'StateError');
    expect(loaded.single.stackFrames, isNotEmpty);
  });

  test('ignores corrupted tail lines and malformed UTF-8 while preserving intact records', () async {
    final store = LocalErrorLogStore(directory: tempDir);
    final first = ErrorLogRecord(
      recordedAt: DateTime.utc(2026, 12, 29, 9, 0),
      entrypoint: ErrorLogEntrypoint.main,
      source: ErrorLogSource.startup,
      appVersion: '1.3.2+28',
      errorType: 'FirstError',
      stackFrames: const <String>['#0 main (package:towork/main.dart:10:3)'],
    );
    expect(await store.append(first), isTrue);

    // Append broken JSON + invalid UTF-8 bytes without a trailing newline.
    final active = LocalErrorLogStore.activeFile(
      tempDir,
      ErrorLogEntrypoint.main,
    );
    final raf = active.openSync(mode: FileMode.append);
    try {
      raf.writeFromSync(<int>[
        ...utf8.encode('{"schema":1,"error_type":"Broken'),
        0xFF,
        0xFE,
      ]);
    } finally {
      raf.closeSync();
    }

    // A subsequent write must start cleanly on a new line and stay readable.
    final second = ErrorLogRecord(
      recordedAt: DateTime.utc(2026, 12, 29, 9, 1),
      entrypoint: ErrorLogEntrypoint.main,
      source: ErrorLogSource.platformAsync,
      appVersion: '1.3.2+28',
      errorType: 'SecondError',
      stackFrames: const <String>[
        '#0 run (package:towork/app/bootstrap.dart:8:5)',
      ],
    );
    expect(await store.append(second), isTrue);

    final loaded = await store.readAll();
    expect(loaded.map((r) => r.errorType).toList(), <String>[
      'FirstError',
      'SecondError',
    ]);
  });

  test('strict allowlist strips keys, request bodies, local paths, voice text, and re-filters export', () async {
    const secrets = <String>[
      'sk-proj-secret-99998888',
      'sk_live_secret_token_42',
      'Bearer eyJhbGciOiJIUzI1NiJ9.secret',
      'AIzaSyFakeSecretApiKey12345',
      '/Users/alice/Library/Application Support/towork/secret.sqlite',
      'alice',
      r'C:\Users\bob\Documents\private_notes.dart',
      'private_notes.dart',
      '明天下午三点提醒我给王总回电话',
      '机密待办标题_季度融资方案',
      '银行卡密码记忆原文_8888',
      'https://private.gateway.internal/v1/chat',
      'injected_extra_secret',
    ];

    final dirtyStack = StackTrace.fromString('''
#0      _Gateway.send (file:///Users/alice/project/lib/data/ai/openai_compatible_gateway.dart:88:9)
#1      sk_live_secret_token_42 (file:///Users/alice/Documents/private_notes.dart:12:3)
#2      winLeak (C:\\Users\\bob\\Documents\\private_notes.dart:19:4)
#3      httpCall (https://private.gateway.internal/v1/chat?api_key=sk-proj-secret-99998888:1:1)
Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.secret
{"messages":[{"role":"user","content":"明天下午三点提醒我给王总回电话"}]}
#4      _rootRun (dart:async/zone.dart:1407:13)
<asynchronous suspension>
#5      main (package:towork/main.dart:42:5)
''');

    final store = LocalErrorLogStore(directory: tempDir);
    final record = ErrorLogSanitizer.buildRecord(
      entrypoint: ErrorLogEntrypoint.main,
      source: ErrorLogSource.platformAsync,
      error: const _SensitiveException(
        'key=sk-proj-secret-99998888 AIzaSyFakeSecretApiKey12345 '
        'auth=Bearer eyJhbGciOiJIUzI1NiJ9.secret '
        'path=/Users/alice/Library/Application Support/towork/secret.sqlite '
        'todo=机密待办标题_季度融资方案 memory=银行卡密码记忆原文_8888 '
        'voice=明天下午三点提醒我给王总回电话',
      ),
      stackTrace: dirtyStack,
      appVersion: '1.3.2+28',
      recordedAt: DateTime.utc(2026, 12, 29, 10, 10),
    );

    final stringThrowRecord = ErrorLogSanitizer.buildRecord(
      entrypoint: ErrorLogEntrypoint.quickAssist,
      source: ErrorLogSource.flutterFramework,
      error: 'sk-proj-secret-99998888 明天下午三点提醒我给王总回电话',
      stackTrace: dirtyStack,
      appVersion: 'sk-proj-secret-99998888',
      recordedAt: DateTime.utc(2026, 12, 29, 10, 11),
    );

    expect(await store.append(record), isTrue);
    expect(await store.append(stringThrowRecord), isTrue);

    // Simulate tampered extra fields on disk to verify export re-sanitization.
    final active = LocalErrorLogStore.activeFile(
      tempDir,
      ErrorLogEntrypoint.main,
    );
    active.writeAsStringSync(
      '${jsonEncode(<String, Object?>{
        'schema': 1,
        'recorded_at': '2026-12-29T10:12:00.000Z',
        'entrypoint': 'main',
        'source': 'startup',
        'app_version': 'sk-proj-secret-99998888',
        'error_type': 'StateError',
        'message': 'injected_extra_secret',
        'stack_frames': <String>['#0 ok (package:towork/main.dart:50:1)', 'raw body injected_extra_secret'],
      })}\n',
      mode: FileMode.append,
    );

    // Check on-disk log files written by the store (first two records).
    final assistDiskText = LocalErrorLogStore.activeFile(
      tempDir,
      ErrorLogEntrypoint.quickAssist,
    ).readAsStringSync();
    for (final secret in secrets) {
      expect(assistDiskText, isNot(contains(secret)));
    }
    expect(
      assistDiskText,
      contains('app:lib/data/ai/openai_compatible_gateway.dart:88:9'),
    );
    expect(assistDiskText, contains('dart:async/zone.dart:1407:13'));
    expect(assistDiskText, contains('package:towork/main.dart:42:5'));
    expect(assistDiskText, contains('<async>'));

    // Check exported JSON after full merge + allowlist re-filtering.
    final exportDir = Directory.systemTemp.createTempSync('towork_err_exp_');
    addTearDown(() => exportDir.deleteSync(recursive: true));
    final loaded = await store.readAll();
    expect(loaded, hasLength(3));
    final exportedFile = writeLocalErrorLogExport(
      exportDir,
      loaded,
      appVersion: '1.3.2+28',
      at: DateTime.utc(2026, 12, 29, 10, 20),
    );
    final exportText = exportedFile.readAsStringSync();
    for (final secret in secrets) {
      expect(
        exportText,
        isNot(contains(secret)),
        reason: 'Export leaked sensitive value: $secret',
      );
    }
    final decoded = jsonDecode(exportText) as Map<String, Object?>;
    expect(decoded['format'], 'towork_local_error_log');
    expect(decoded['count'], 3);
    final exportedRecords = decoded['records']! as List<Object?>;
    final firstExported = exportedRecords.first! as Map<String, Object?>;
    expect(firstExported['error_type'], '_SensitiveException');
    expect(firstExported['app_version'], '1.3.2+28');
    expect(firstExported.containsKey('message'), isFalse);
  });

  test('degrades once on disk full or read-only directory while keeping prior records readable and zero network calls', () async {
    await HttpOverrides.runZoned(() async {
      final ops = _FailingFileOps(
        failWrites: false,
        error: const FileSystemException('No space left on device'),
      );
      const policy = LocalErrorLogPolicy(
        maxTotalBytes: 2048,
        maxRecordBytes: 512,
      );
      var degradedCallbacks = 0;
      final store = LocalErrorLogStore(
        directory: tempDir,
        policy: policy,
        fileOps: ops,
        onDegraded: () => degradedCallbacks++,
      );

      final base = DateTime.utc(2026, 12, 29, 11, 0);
      for (var i = 0; i < 12; i++) {
        expect(
          await store.append(
            ErrorLogRecord(
              recordedAt: base.add(Duration(seconds: i)),
              entrypoint: i.isEven
                  ? ErrorLogEntrypoint.main
                  : ErrorLogEntrypoint.quickAssist,
              source: ErrorLogSource.platformAsync,
              appVersion: '1.3.2+28',
              errorType: 'BeforeFull_$i',
              stackFrames: const <String>[
                '#0 f (package:towork/main.dart:1:1)',
              ],
            ),
          ),
          isTrue,
        );
      }

      // Now simulate disk full / read-only failures repeatedly.
      ops.failWrites = true;
      expect(
        await store.append(
          ErrorLogRecord(
            recordedAt: base.add(const Duration(minutes: 1)),
            entrypoint: ErrorLogEntrypoint.main,
            source: ErrorLogSource.flutterFramework,
            appVersion: '1.3.2+28',
            errorType: 'AfterFull_1',
            stackFrames: const <String>[],
          ),
        ),
        isFalse,
      );
      expect(
        await store.append(
          ErrorLogRecord(
            recordedAt: base.add(const Duration(minutes: 2)),
            entrypoint: ErrorLogEntrypoint.quickAssist,
            source: ErrorLogSource.flutterFramework,
            appVersion: '1.3.2+28',
            errorType: 'AfterFull_2',
            stackFrames: const <String>[],
          ),
        ),
        isFalse,
      );

      expect(store.isDegraded, isTrue);
      expect(store.degradationCount, 1);
      expect(degradedCallbacks, 1);

      // Prior intact records remain readable and bounded.
      final summary = await store.loadSummary();
      expect(summary.degraded, isTrue);
      expect(summary.records, isNotEmpty);
      expect(summary.totalBytes, lessThanOrEqualTo(policy.maxTotalBytes));
    }, createHttpClient: (_) => throw StateError('Unexpected network call'));
  });

  test(
    'all sections of the plain workspace export exclude local error logs',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final logDir = Directory(
        '${tempDir.path}/${LocalErrorLogStore.directoryName}',
      );
      final logStore = LocalErrorLogStore(directory: logDir);
      expect(
        await logStore.append(
          ErrorLogRecord(
            recordedAt: DateTime.utc(2026, 12, 29, 12, 0),
            entrypoint: ErrorLogEntrypoint.main,
            source: ErrorLogSource.startup,
            appVersion: '1.3.2+28',
            errorType: 'UniqueDiagnosticSentinelError',
            stackFrames: const <String>[
              '#0 boot (package:towork/main.dart:28:3)',
            ],
          ),
        ),
        isTrue,
      );

      final commands = SqliteWorkspaceCommandStore(db);
      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_backup_check',
          actions: <WorkspaceMutation>[
            WorkspaceMutation(
              actionId: 'a1',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_backup_1',
              mutation: WorkspaceMutationKind.create,
              patch: <String, Object?>{'title': '普通待办'},
            ),
          ],
        ),
      );

      final exportDir = Directory('${tempDir.path}/backup_out')..createSync();
      final exportFile = await WorkspaceDataExport(db).write(
        exportDir,
        sections: ExportSection.values.toSet(),
        at: DateTime.utc(2026, 12, 29, 12, 5),
      );
      final exportText = exportFile.readAsStringSync();
      expect(exportText, contains('普通待办'));
      expect(exportText, isNot(contains('UniqueDiagnosticSentinelError')));
      expect(exportText, isNot(contains('towork_local_error_log')));
      expect(exportText, isNot(contains('local_error_logs')));
      expect(exportText, isNot(contains('stack_frames')));
    },
  );
}
