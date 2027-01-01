import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipEncoder;
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/backup/portable_backup.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';

import '../../support/free/image_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final previousMultipleDbWarning =
      driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(
    () => driftRuntimeOptions.dontWarnAboutMultipleDatabases =
        previousMultipleDbWarning,
  );

  late Directory dir;
  late Uint8List pngBytes;
  var zipCounter = 0;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('portable_backup_failures_');
    pngBytes = await syntheticImage(width: 64, height: 64);
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  Map<String, Object?> baseProfileRow() => <String, Object?>{
    'singleton_id': 1,
    'local_user_id': 'local_fixture_user',
    'nickname': '测试人员',
    'version': 1,
    'created_at': 1700000000,
  };

  File buildCustomZip({
    int formatVersion = 1,
    int schemaVersion = 14,
    bool encrypted = false,
    bool credentialsIncluded = false,
    String? omitField,
    bool conversations = true,
    bool memories = true,
    Map<String, List<Map<String, Object?>>>? tables,
    Map<String, Uint8List> rawEntries = const <String, Uint8List>{},
    List<ArchiveFile> extraArchiveFiles = const <ArchiveFile>[],
    Map<String, int>? overrideCounts,
    Map<String, Map<String, Object?>>? overrideFiles,
  }) {
    final tableMap = <String, List<Map<String, Object?>>>{
      'local_profiles': <Map<String, Object?>>[baseProfileRow()],
      ...?tables,
    };
    final archive = Archive();
    final files = <String, Map<String, Object?>>{};
    final counts = <String, int>{};

    for (final entry in tableMap.entries) {
      final path = 'tables/${entry.key}.json';
      final bytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'table': entry.key,
            'schema_version': schemaVersion,
            'rows': entry.value,
          }),
        ),
      );
      archive.add(ArchiveFile.bytes(path, bytes));
      files[path] = <String, Object?>{
        'size': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
      };
      counts[entry.key] = entry.value.length;
    }

    for (final entry in rawEntries.entries) {
      archive.add(ArchiveFile.bytes(entry.key, entry.value));
      files[entry.key] = <String, Object?>{
        'size': entry.value.length,
        'sha256': sha256.convert(entry.value).toString(),
      };
    }

    for (final extra in extraArchiveFiles) {
      archive.add(extra);
    }

    final manifest = <String, Object?>{
      'app': 'ToWork',
      'format': 'towork_portable_backup',
      'format_version': formatVersion,
      'backup_id': 'backup_fixture_${++zipCounter}',
      'schema_version': schemaVersion,
      'app_version': '1.3.2+28',
      'created_at': '2026-12-29T03:30:00.000Z',
      'local_user_id': 'local_fixture_user',
      'encrypted': encrypted,
      'credentials_included': credentialsIncluded,
      'scope': <String, Object?>{
        'conversations': conversations,
        'memories': memories,
      },
      'counts': overrideCounts ?? counts,
      'files': overrideFiles ?? files,
    };
    if (omitField != null) manifest.remove(omitField);
    archive.add(
      ArchiveFile.bytes('manifest.json', utf8.encode(jsonEncode(manifest))),
    );

    final out = File('${dir.path}/case_$zipCounter.zip')
      ..writeAsBytesSync(ZipEncoder().encodeBytes(archive));
    return out;
  }

  Future<void> expectRejected(File zip, String expectedCode) async {
    await expectLater(
      PortableBackup.inspect(zip),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.code,
          'code',
          expectedCode,
        ),
      ),
    );
    final stageDest = Directory('${dir.path}/stage_${++zipCounter}')
      ..createSync(recursive: true);
    await expectLater(
      PortableBackup.stage(zip, stageDest),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.code,
          'code',
          expectedCode,
        ),
      ),
    );
    expect(
      stageDest.listSync(followLinks: false),
      isEmpty,
      reason: 'Failed stage must leave zero partial database/attachment files',
    );
  }

  test(
    'rejects unsupported format/schema versions and encrypted packages',
    () async {
      await expectRejected(
        buildCustomZip(schemaVersion: 999),
        BackupFormatException.unsupportedVersion,
      );
      await expectRejected(
        buildCustomZip(schemaVersion: 12),
        BackupFormatException.unsupportedVersion,
      );
      await expectRejected(
        buildCustomZip(formatVersion: 2),
        BackupFormatException.unsupportedVersion,
      );
      await expectRejected(
        buildCustomZip(encrypted: true),
        BackupFormatException.unsupportedVersion,
      );
    },
  );

  test('清单必须明确声明加密和凭据范围', () async {
    for (final key in ['encrypted', 'credentials_included']) {
      await expectRejected(
        buildCustomZip(omitField: key),
        BackupFormatException.invalidFormat,
      );
    }
    await expectRejected(
      buildCustomZip(credentialsIncluded: true),
      BackupFormatException.invalidFormat,
    );
  });

  test(
    'rejects decompression bombs and oversized entry declarations',
    () async {
      // 2 MiB of zeros compresses to ~2 KiB (> 100x inflation ratio).
      final bombBytes = Uint8List(2 * 1024 * 1024);
      final bombZip = buildCustomZip(
        rawEntries: <String, Uint8List>{
          'attachments/image_bomb.model.png': bombBytes,
        },
      );
      await expectRejected(bombZip, BackupFormatException.sizeLimit);

      // Oversized declared model PNG (> 4 MiB) in manifest.json.
      final oversizedManifestZip = buildCustomZip(
        overrideFiles: <String, Map<String, Object?>>{
          'attachments/image_huge.model.png': <String, Object?>{
            'size': 4 * 1024 * 1024 + 1,
            'sha256': 'a' * 64,
          },
        },
      );
      await expectRejected(
        oversizedManifestZip,
        BackupFormatException.sizeLimit,
      );
    },
  );

  test('rejects path traversal, forbidden namespaces, symlinks and non-empty destinations', () async {
    for (final unsafePath in <String>[
      '../escape.json',
      'attachments/../../outside.png',
      '/etc/passwd',
      'local_error_logs/error_log_main.0.ndjson',
      'attachments/.lock',
      'attachments/image_1.model.png.tmp',
    ]) {
      final badZip = buildCustomZip(
        extraArchiveFiles: <ArchiveFile>[
          ArchiveFile.bytes(unsafePath, utf8.encode('forbidden')),
        ],
      );
      await expectRejected(badZip, BackupFormatException.invalidPath);
    }

    // Unix symlink entry inside ZIP archive.
    final symlinkEntryZip = buildCustomZip(
      extraArchiveFiles: <ArchiveFile>[
        ArchiveFile.symlink('attachments/image_link.model.png', '/etc/passwd'),
      ],
    );
    await expectRejected(symlinkEntryZip, BackupFormatException.invalidPath);

    // Symlink pointing to a valid ZIP file on disk.
    final validZip = buildCustomZip();
    final zipLink = Link('${dir.path}/linked_backup.zip')
      ..createSync(validZip.path);
    await expectLater(
      PortableBackup.inspect(File(zipLink.path)),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.code,
          'code',
          BackupFormatException.invalidPath,
        ),
      ),
    );

    // Non-empty destination passed to stage preserves existing file untouched.
    final nonEmpty = Directory('${dir.path}/existing_workspace')
      ..createSync(recursive: true);
    final sentinel = File('${nonEmpty.path}/keep.txt')
      ..writeAsStringSync('must-survive');
    await expectLater(
      PortableBackup.stage(validZip, nonEmpty),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.code,
          'code',
          BackupFormatException.invalidPath,
        ),
      ),
    );
    expect(sentinel.readAsStringSync(), 'must-survive');
    expect(nonEmpty.listSync(), hasLength(1));
  });

  test('rejects tampered checksums and missing attachments', () async {
    final hash = sha256.convert(pngBytes).toString();
    final tamperedPng = Uint8List.fromList(<int>[
      ...pngBytes.take(pngBytes.length - 1),
      pngBytes.last ^ 0x01,
    ]);

    // Attachment binary bytes do not match local_attachments / manifest hash.
    final badAttachmentHashZip = buildCustomZip(
      tables: <String, List<Map<String, Object?>>>{
        'local_attachments': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'image_01',
            'input_id': 'input_01',
            'table_id': '',
            'display_name': '测试图.png',
            'mime': 'image/png',
            'original_hash': hash,
            'original_size': pngBytes.length,
            'model_hash': hash,
            'model_size': pngBytes.length,
            'width': 64,
            'height': 64,
            'state': 'ready',
            'created_at': 1700000000,
          },
        ],
      },
      rawEntries: <String, Uint8List>{
        'attachments/image_01.original.png': pngBytes,
        'attachments/image_01.model.png': tamperedPng,
      },
    );
    await expectRejected(badAttachmentHashZip, BackupFormatException.checksum);

    // Table JSON tampered after manifest digest calculation.
    final badTableDigestZip = buildCustomZip(
      overrideFiles: <String, Map<String, Object?>>{
        'tables/local_profiles.json': <String, Object?>{
          'size': 12,
          'sha256': 'f' * 64,
        },
      },
    );
    await expectRejected(badTableDigestZip, BackupFormatException.checksum);

    // Missing model.png attachment entry in archive.
    final missingModelZip = buildCustomZip(
      tables: <String, List<Map<String, Object?>>>{
        'local_attachments': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'image_missing',
            'input_id': 'input_missing',
            'table_id': '',
            'display_name': '缺图.png',
            'mime': 'image/png',
            'original_hash': hash,
            'original_size': pngBytes.length,
            'model_hash': hash,
            'model_size': pngBytes.length,
            'width': 64,
            'height': 64,
            'state': 'ready',
            'created_at': 1700000000,
          },
        ],
      },
      rawEntries: <String, Uint8List>{
        'attachments/image_missing.original.png': pngBytes,
      },
    );
    await expectRejected(
      missingModelZip,
      BackupFormatException.missingAttachment,
    );
  });

  test('rejects broken foreign keys across entities, chats, memories, reports and orphan attachments', () async {
    // Todo referencing nonexistent category_id.
    final badTodoCatZip = buildCustomZip(
      tables: <String, List<Map<String, Object?>>>{
        'work_todos': <Map<String, Object?>>[
          <String, Object?>{
            'series_id': null,
            'occurrence_key': null,
            'occurrence_index': null,
            'id': 'todo_orphan',
            'version': 1,
            'category_id': 'cat_does_not_exist',
            'status': 'pending',
            'due_at': null,
            'sort_order': 0,
            'payload': jsonEncode(<String, Object?>{
              'title': '孤立分类待办',
              'category_id': 'cat_does_not_exist',
              'status': 'pending',
              'priority': 'none',
              'source': 'manual',
              'sort_order': 0,
              'tags': const <String>[],
              'remind_rules': const <Object?>[],
            }),
            'created_at': 10,
            'updated_at': 10,
            'deleted_at': null,
          },
        ],
      },
    );
    await expectRejected(badTodoCatZip, BackupFormatException.invalidReference);

    // Data row referencing nonexistent table_id.
    final badRowTableZip = buildCustomZip(
      tables: <String, List<Map<String, Object?>>>{
        'work_data_rows': <Map<String, Object?>>[
          <String, Object?>{
            'table_id': 'missing_table',
            'id': 'row_1',
            'version': 1,
            'payload': jsonEncode(<String, Object?>{
              'table_id': 'missing_table',
              'values': const <String, Object?>{},
              'source': 'manual',
              'source_message_id': null,
            }),
            'created_at': 10,
            'updated_at': 10,
            'deleted_at': null,
          },
        ],
      },
    );
    await expectRejected(
      badRowTableZip,
      BackupFormatException.invalidReference,
    );

    // Memory carrying non-null source_message_id when conversations == false.
    final danglingMemZip = buildCustomZip(
      conversations: false,
      memories: true,
      tables: <String, List<Map<String, Object?>>>{
        'local_memory_state': <Map<String, Object?>>[
          <String, Object?>{'id': 1, 'epoch': 1, 'paused': 0, 'updated_at': 10},
        ],
        'local_memories': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'mem_1',
            'epoch': 1,
            'kind_id': 'fact',
            'content': '悬挂会话引用的记忆',
            'source': 'ai',
            'source_message_id': 'turn_excluded',
            'source_session_id': null,
            'source_record_id': null,
            'confidence': 1.0,
            'expires_at': null,
            'version': 1,
            'created_at': 10,
            'updated_at': 10,
            'deleted_at': null,
          },
        ],
      },
    );
    await expectRejected(
      danglingMemZip,
      BackupFormatException.invalidReference,
    );

    // report_periods referencing nonexistent report_id.
    final danglingReportPeriodZip = buildCustomZip(
      tables: <String, List<Map<String, Object?>>>{
        'report_periods': <Map<String, Object?>>[
          <String, Object?>{
            'period_key': 'weekly:2026-12-21',
            'report_id': 'report_missing',
          },
        ],
      },
    );
    await expectRejected(
      danglingReportPeriodZip,
      BackupFormatException.invalidReference,
    );

    // Unreferenced orphan attachment file in archive.
    final orphanAttachmentZip = buildCustomZip(
      rawEntries: <String, Uint8List>{
        'attachments/image_unreferenced.model.png': pngBytes,
      },
    );
    await expectRejected(
      orphanAttachmentZip,
      BackupFormatException.invalidReference,
    );
  });

  test('rejects forbidden tables, scope violations, replayable proposals and invalid domain fields', () async {
    // Non-ZIP random bytes.
    final garbage = File('${dir.path}/not_a_zip.zip')
      ..writeAsStringSync('not a zip archive at all');
    await expectRejected(garbage, BackupFormatException.invalidFormat);

    // Non-whitelisted model credentials table sneaked into archive.
    final forbiddenTableZip = buildCustomZip(
      tables: <String, List<Map<String, Object?>>>{
        'provider_accounts': const <Map<String, Object?>>[],
      },
    );
    await expectRejected(
      forbiddenTableZip,
      BackupFormatException.invalidFormat,
    );

    // Model custom_base_url preference slot (singleton_id = 2) sneaked in.
    final slot2Zip = buildCustomZip(
      tables: <String, List<Map<String, Object?>>>{
        'app_preference_rows': <Map<String, Object?>>[
          <String, Object?>{
            'singleton_id': 2,
            'version': 1,
            'payload': '{"custom_base_url":"https://evil.example/v1"}',
          },
        ],
      },
    );
    await expectRejected(slot2Zip, BackupFormatException.invalidFormat);

    // Chat conversation sneaked into a conversations: false package.
    final leakedChatZip = buildCustomZip(
      conversations: false,
      tables: <String, List<Map<String, Object?>>>{
        'chat_conversations': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'conv_1',
            'title': '偷偷夹带',
            'revision': 1,
            'created_at': 1,
            'updated_at': 1,
            'deleted_at': null,
          },
        ],
      },
    );
    await expectRejected(leakedChatZip, BackupFormatException.invalidFormat);

    // Replayable proposal left inside an AgentRun row.
    final runWithProposal = AgentRun(
      id: 'run_1',
      sessionId: 'conv_1',
      inputId: 'inp_1',
      profile: ModelProfile(model: 'kimi-k2'),
      history: const <Map<String, Object?>>[
        <String, Object?>{'role': 'user', 'content': '执行提案'},
      ],
      status: AgentRunStatus.interrupted,
      proposal: const <String, Object?>{'id': 'ap_1', 'calls': <Object?>[]},
    );
    final proposalZip = buildCustomZip(
      tables: <String, List<Map<String, Object?>>>{
        'chat_conversations': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'conv_1',
            'title': '会话',
            'revision': 1,
            'created_at': 1,
            'updated_at': 1,
            'deleted_at': null,
          },
        ],
        'agent_run_rows': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'run_1',
            'session_id': 'conv_1',
            'input_id': 'inp_1',
            'revision': 1,
            'status': 'interrupted',
            'initial_request': 'a' * 64,
            'payload': jsonEncode(runWithProposal.toJson()),
          },
        ],
        'chat_turns': <Map<String, Object?>>[
          <String, Object?>{
            'input_id': 'inp_1',
            'session_id': 'conv_1',
            'run_id': 'run_1',
            'content': '执行提案',
            'position': 0,
            'history_start': 0,
            'created_at': 1,
            'agent_enabled': 1,
            'undone_at': null,
          },
        ],
      },
    );
    await expectRejected(proposalZip, BackupFormatException.invalidFormat);

    // Invalid domain field: empty todo title.
    final invalidTodoZip = buildCustomZip(
      tables: <String, List<Map<String, Object?>>>{
        'work_todos': <Map<String, Object?>>[
          <String, Object?>{
            'series_id': null,
            'occurrence_key': null,
            'occurrence_index': null,
            'id': 'todo_bad',
            'version': 1,
            'category_id': null,
            'status': 'pending',
            'due_at': null,
            'sort_order': 0,
            'payload': jsonEncode(<String, Object?>{
              'title': '   ',
              'status': 'pending',
              'priority': 'none',
              'source': 'manual',
              'sort_order': 0,
            }),
            'created_at': 1,
            'updated_at': 1,
            'deleted_at': null,
          },
        ],
      },
    );
    await expectRejected(invalidTodoZip, BackupFormatException.invalidFormat);

    // Attachment claiming image/png with non-PNG magic bytes.
    final fakeImageBytes = Uint8List.fromList(
      utf8.encode('not-a-real-png-header'),
    );
    final fakeHash = sha256.convert(fakeImageBytes).toString();
    final badMagicZip = buildCustomZip(
      tables: <String, List<Map<String, Object?>>>{
        'local_attachments': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'image_fake',
            'input_id': 'input_fake',
            'table_id': '',
            'display_name': '伪装图片.png',
            'mime': 'image/png',
            'original_hash': fakeHash,
            'original_size': fakeImageBytes.length,
            'model_hash': fakeHash,
            'model_size': fakeImageBytes.length,
            'width': 10,
            'height': 10,
            'state': 'ready',
            'created_at': 1,
          },
        ],
      },
      rawEntries: <String, Uint8List>{
        'attachments/image_fake.original.png': fakeImageBytes,
        'attachments/image_fake.model.png': fakeImageBytes,
      },
    );
    await expectRejected(badMagicZip, BackupFormatException.invalidFormat);
  });
}
