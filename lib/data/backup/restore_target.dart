import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../local/app_database.dart';

/// The confirmation is valid for one identity and one business snapshot.
/// Include content, not just counts: editing a title in a second window must
/// also invalidate the preview. Exclude volatile job leases and system IDs.
class RestoreTarget {
  const RestoreTarget(
    this.userId,
    this.nickname,
    this.counts,
    this.digest,
    this.empty,
  );
  final String userId, nickname, digest;
  final Map<String, int> counts;
  final bool empty;

  static const _tables = [
    'capture_log',
    'capture_todo_links',
    'work_todos',
    'work_categories',
    'work_todo_series',
    'work_table_types',
    'work_data_tables',
    'work_data_rows',
    'local_reports',
    'report_periods',
    'report_revisions',
    'chat_conversations',
    'chat_turns',
    'agent_run_rows',
    'agent_run_events',
    'local_memories',
    'memory_reviews',
    'memory_entities',
    'local_memory_state',
    'local_attachments',
    'workspace_operations',
    'local_profiles',
    'app_preference_rows',
    'provider_accounts',
    'provider_configurations',
  ];

  static Future<RestoreTarget> read(AppDatabase db) => db.transaction(() async {
    final profile = await db.select(db.localProfiles).getSingle();
    final counts = <String, int>{};
    final checksum = StringBuffer();
    for (final table in _tables) {
      var rows = 0;
      int? cursor;
      do {
        final page = await db
            .customSelect(
              'SELECT rowid AS _key,* FROM $table '
              '${cursor == null ? "" : "WHERE rowid > $cursor"} ORDER BY rowid LIMIT 100',
            )
            .get();
        // Only a digest is kept. Never serialize local credentials to disk.
        checksum.write(
          sha256.convert(
            utf8.encode(jsonEncode([table, for (final row in page) row.data])),
          ),
        );
        rows += page.length;
        if (page.length < 100) break;
        cursor = page.last.read<int>('_key');
      } while (true);
      counts[table] = rows;
    }
    // Only setup defaults can be silently replaced. A user may change
    // preferences, pause memory or set up a model before creating any todos.
    final customized = await db
        .customSelect(
          'SELECT 1 FROM app_preference_rows WHERE singleton_id != 1 OR version != 1 LIMIT 1',
        )
        .getSingleOrNull();
    final empty =
        profile.version == 1 &&
        customized == null &&
        counts.entries.every(
          (entry) =>
              entry.value == 0 ||
              entry.key == 'local_profiles' ||
              entry.key == 'app_preference_rows',
        );
    return RestoreTarget(
      profile.localUserId,
      profile.nickname,
      counts,
      sha256.convert(utf8.encode(checksum.toString())).toString(),
      empty,
    );
  });
}

/// Record only this device's obsolete registrations in the new local cleanup
/// queue. This runs after import validation and before publishing. The normal
/// notification coordinator cancels them on restart, including after a crash.
/// New registrations get fresh AUTOINCREMENT values, avoiding a stale click.
Future<void> retireReplacedNotifications(
  AppDatabase old,
  AppDatabase staged,
) async {
  final attempts = await old
      .customSelect('SELECT id FROM notification_attempts WHERE cancelled=0')
      .get();
  await staged.transaction(() async {
    for (final row in attempts) {
      final id = row.read<int>('id');
      await staged.customStatement(
        'INSERT INTO notification_attempts (id,job_id,lease_epoch,payload,cancelled) VALUES(?,?,0,?,0)',
        [id, 'retired/$id', '{}'],
      );
    }
  });
}
