part of 'app_database.dart';

/// Only opaque references are kept here. Slot 4 guards a write to the system
/// vault while another engine is free to sweep the persistent cleanup queue.
/// Its version is the deadline in microseconds, its payload the reference.
/// Holding a SQLite transaction across a platform dialog would block all work.
class _CredentialQueue {
  _CredentialQueue(this.db);
  final AppDatabase db;
  static const _slot = 4;

  int get _now => DateTime.now().microsecondsSinceEpoch;

  Future<void> stage(String reference, Duration? protection) =>
      db.transaction(() async {
        await db
            .into(db.credentialCleanup)
            .insert(CredentialCleanupCompanion.insert(reference: reference));
        if (protection == null) return;
        final now = _now;
        final previous = await _reservation();
        if (previous != null && previous.version > now) {
          throw const SettingsFailure(SettingsFailureCode.conflict);
        }
        await db
            .into(db.appPreferenceRows)
            .insertOnConflictUpdate(
              AppPreferenceRowsCompanion.insert(
                singletonId: const Value(_slot),
                version: now + protection.inMicroseconds,
                payload: reference,
              ),
            );
      });

  Future<AppPreferenceRow?> _reservation() => (db.select(
    db.appPreferenceRows,
  )..where((r) => r.singletonId.equals(_slot))).getSingleOrNull();

  /// Must run inside the transaction adopting a *new* reference. Never let
  /// a late vault result commit after another engine could have swept it.
  Future<void> requireLive(String reference) async {
    final row = await _reservation();
    if (row == null || row.payload != reference || row.version <= _now) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
  }

  Future<List<String>> pending() async {
    final rows = await db
        .customSelect(
          'SELECT reference FROM credential_cleanup c '
          'WHERE NOT EXISTS (SELECT 1 FROM app_preference_rows '
          'WHERE singleton_id = ? AND payload = c.reference AND version > ?) '
          'AND NOT EXISTS (SELECT 1 FROM provider_accounts WHERE credential_ref = c.reference) '
          'AND NOT EXISTS (SELECT 1 FROM provider_configurations WHERE credential_ref = c.reference)',
          variables: [Variable.withInt(_slot), Variable.withInt(_now)],
        )
        .get();
    return rows.map((row) => row.read<String>('reference')).toList();
  }

  Future<void> _unlock(String reference) async {
    await (db.delete(db.appPreferenceRows)..where(
          (r) => r.singletonId.equals(_slot) & r.payload.equals(reference),
        ))
        .go();
  }

  Future<void> finish(String reference) async {
    await _unlock(reference);
    await (db.delete(
      db.credentialCleanup,
    )..where((r) => r.reference.equals(reference))).go();
  }

  /// Requeue even if a stalled platform write finished after recovery.
  Future<void> abandon(String reference) => db.transaction(() async {
    await _unlock(reference);
    await release(reference);
  });

  Future<void> release(String? reference) async {
    if (reference == null) return;
    await db.customInsert(
      'INSERT OR IGNORE INTO credential_cleanup (reference) SELECT ? '
      'WHERE NOT EXISTS (SELECT 1 FROM provider_accounts WHERE credential_ref = ?) '
      'AND NOT EXISTS (SELECT 1 FROM provider_configurations WHERE credential_ref = ?)',
      variables: List.generate(3, (_) => Variable.withString(reference)),
      updates: {db.credentialCleanup},
    );
  }
}
