part of 'app_database.dart';

extension _AppDatabaseMigration on AppDatabase {
  // 两个引擎可能同时发现旧版本。拿到 SQLite 写锁后重新读取版本，
  // 并把 schema 与 user_version 放在同一个事务内提交。
  Future<void> _migrate(Migrator m) async {
    await beginWorkspaceMigration(customStatement);
    try {
      final row = await customSelect('PRAGMA user_version').getSingle();
      final version = row.data.values.single as int;
      if (version == 0) {
        await m.createAll();
      } else if (version != schemaVersion) {
        await _upgrade(m, version, schemaVersion);
      }
      await customStatement('PRAGMA user_version = $schemaVersion');
      await customStatement('COMMIT');
    } catch (_) {
      await customStatement('ROLLBACK');
      rethrow;
    }
  }

  Future<void> _upgrade(Migrator m, int from, int to) async {
    if (from < 1 || from > 13 || to != 14) {
      throw const SettingsFailure(SettingsFailureCode.storage);
    }
    final unexpected = from < 5
        ? await customSelect(
            "SELECT name FROM sqlite_master WHERE name IN ('agent_run_rows', 'agent_run_events')",
          ).get()
        : const <QueryRow>[];
    if (unexpected.isNotEmpty) {
      throw const SettingsFailure(SettingsFailureCode.storage);
    }
    if (from < 2) await m.createTable(localProfiles);
    if (from < 3) {
      await m.createTable(workTodos);
      await m.createTable(workCategories);
      await m.createTable(workspaceOperations);
      await customSelect(
        'SELECT operation_id, request_digest, source, undo_of, receipt, changes, '
        'committed_at FROM workspace_operations LIMIT 0',
      ).get();
      for (final index in allSchemaEntities.whereType<Index>()) {
        if (const {
          'work_todos_category',
          'work_todos_due',
          'work_categories_parent',
        }.contains(index.entityName)) {
          await m.createIndex(index);
        }
      }
    }
    if (from < 4) await m.createTable(appPreferenceRows);
    await customSelect(
      'SELECT singleton_id, version, payload FROM app_preference_rows LIMIT 0',
    ).get();
    if (from < 5) {
      await m.createTable(agentRunRows);
      await m.createTable(agentRunEvents);
    }
    await customSelect(
      'SELECT id, session_id, input_id, revision, status, initial_request, '
      'payload FROM agent_run_rows LIMIT 0',
    ).get();
    await customSelect(
      'SELECT run_id, sequence, payload FROM agent_run_events LIMIT 0',
    ).get();
    if (from < 6) {
      final unexpectedChat = await customSelect(
        "SELECT name FROM sqlite_master WHERE name IN ('chat_conversations', 'chat_turns')",
      ).get();
      if (unexpectedChat.isNotEmpty) {
        throw const SettingsFailure(SettingsFailureCode.storage);
      }
      await m.createTable(chatConversations);
      await m.createTable(chatTurns);
    }
    if (from < 7) {
      final unexpectedSeries = await customSelect(
        "SELECT name FROM sqlite_master WHERE name = 'work_todo_series'",
      ).get();
      if (unexpectedSeries.isNotEmpty) {
        throw const SettingsFailure(SettingsFailureCode.storage);
      }
      await m.createTable(workTodoSeries);
      if (from >= 3) {
        await m.addColumn(workTodos, workTodos.seriesId);
        await m.addColumn(workTodos, workTodos.occurrenceKey);
        await m.addColumn(workTodos, workTodos.occurrenceIndex);
      }
      for (final index in allSchemaEntities.whereType<Index>()) {
        if (index.entityName.startsWith('work_todos_occurrence')) {
          await m.createIndex(index);
        }
      }
    }
    if (from < 8) {
      final unexpectedJobs = await customSelect(
        "SELECT name FROM sqlite_master WHERE name IN ('local_job_rows', 'notification_attempts')",
      ).get();
      if (unexpectedJobs.isNotEmpty) {
        throw const SettingsFailure(SettingsFailureCode.storage);
      }
      await m.createTable(localJobRows);
      await m.createTable(notificationAttempts);
    }
    if (from < 9) {
      final unexpectedData = await customSelect(
        "SELECT name FROM sqlite_master WHERE name IN ('work_data_tables', 'work_data_rows', 'work_table_types', 'work_data_tables_type', 'work_data_rows_table')",
      ).get();
      if (unexpectedData.isNotEmpty) {
        throw const SettingsFailure(SettingsFailureCode.storage);
      }
      await m.createTable(workDataTables);
      await m.createTable(workDataRows);
      await m.createTable(workTableTypes);
      for (final index in allSchemaEntities.whereType<Index>()) {
        if (index.entityName.startsWith('work_data_')) {
          await m.createIndex(index);
        }
      }
    }
    if (from < 10) {
      final unexpectedAttachments = await customSelect(
        "SELECT name FROM sqlite_master WHERE name = 'local_attachments'",
      ).get();
      if (unexpectedAttachments.isNotEmpty) {
        throw const SettingsFailure(SettingsFailureCode.storage);
      }
      await m.createTable(localAttachments);
    }
    if (from < 11) {
      final unexpectedMemories = await customSelect(
        "SELECT name FROM sqlite_master WHERE name IN ('local_memories', 'local_memory_state', 'local_memories_active_topic')",
      ).get();
      if (unexpectedMemories.isNotEmpty) {
        throw const SettingsFailure(SettingsFailureCode.storage);
      }
      await m.createTable(localMemories);
      await m.createTable(localMemoryState);
    }
    if (from < 12) {
      final unexpectedReports = await customSelect(
        "SELECT name FROM sqlite_master WHERE name = 'local_reports'",
      ).get();
      if (unexpectedReports.isNotEmpty) {
        throw const SettingsFailure(SettingsFailureCode.storage);
      }
      await m.createTable(localReports);
    }
    if (from < 13) {
      final unexpectedAccounts = await customSelect(
        "SELECT name FROM sqlite_master WHERE name = 'provider_accounts'",
      ).get();
      if (unexpectedAccounts.isNotEmpty) {
        throw const SettingsFailure(SettingsFailureCode.storage);
      }
      await m.createTable(providerAccounts);
      await m.addColumn(
        providerConfigurations,
        providerConfigurations.accountId,
      );
      final existing = await customSelect(
        'SELECT product, region, model, disable_thinking, credential_ref '
        'FROM provider_configurations WHERE id = 1',
      ).getSingleOrNull();
      if (existing != null) {
        await customStatement(
          'INSERT INTO provider_accounts (id, product, region, model, '
          'base_url, disable_thinking, credential_ref, position, '
          'auto_route) VALUES (?, ?, ?, ?, ?, ?, ?, 0, 1)',
          [
            AppDatabase.migratedAccountId,
            existing.read<String>('product'),
            existing.read<String>('region'),
            existing.read<String>('model'),
            await customBaseUrl(),
            existing.read<bool>('disable_thinking') ? 1 : 0,
            existing.readNullable<String>('credential_ref'),
          ],
        );
        await customStatement(
          'UPDATE provider_configurations SET account_id = ? WHERE id = 1',
          [AppDatabase.migratedAccountId],
        );
      }
    }
    if (from < 14) {
      final unexpectedIndex = await customSelect(
        "SELECT name FROM sqlite_master WHERE name = 'local_memories_active_topic'",
      ).get();
      if (unexpectedIndex.isNotEmpty) {
        throw const SettingsFailure(SettingsFailureCode.storage);
      }
      if (from >= 11) {
        final cols = {
          for (final row in await customSelect(
            'PRAGMA table_info(local_memories)',
          ).get())
            row.read<String>('name'),
        };
        const v14Cols = {
          'topic_key',
          'scope',
          'aliases',
          'pinned',
          'superseded_by',
          'use_count',
          'last_used_at',
        };
        if (cols.intersection(v14Cols).isNotEmpty) {
          throw const SettingsFailure(SettingsFailureCode.storage);
        }
        await m.addColumn(localMemories, localMemories.topicKey);
        await m.addColumn(localMemories, localMemories.scope);
        await m.addColumn(localMemories, localMemories.aliases);
        await m.addColumn(localMemories, localMemories.pinned);
        await m.addColumn(localMemories, localMemories.supersededBy);
        await m.addColumn(localMemories, localMemories.useCount);
        await m.addColumn(localMemories, localMemories.lastUsedAt);
      }
      for (final index in allSchemaEntities.whereType<Index>()) {
        if (index.entityName == 'local_memories_active_topic') {
          await m.createIndex(index);
        }
      }
      await customSelect(
        'SELECT id, topic_key, scope, aliases, pinned, superseded_by, '
        'use_count, last_used_at FROM local_memories LIMIT 0',
      ).get();
    }
  }
}
