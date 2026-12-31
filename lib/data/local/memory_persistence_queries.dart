part of 'memory_persistence.dart';

extension SqliteMemoryQueries on SqliteMemoryPersistence {
  /// Returns active Tier-0 standing rules (explicitly pinned rules, plus
  /// Todo-workflow rules when [includeWorkflowKinds] is enabled).
  Future<List<PersistedMemory>> listCoreRules({
    bool includeWorkflowKinds = false,
    Set<String> activeScopes = const {},
    int limit = 8,
  }) async {
    if (limit < 1) return const [];
    final now = _now();
    final rows =
        await (_db.select(_db.localMemories)
              ..where(
                (r) =>
                    r.deletedAt.isNull() &
                    r.supersededBy.isNull() &
                    (r.expiresAt.isNull() | r.expiresAt.isBiggerThanValue(now)),
              )
              ..orderBy([
                (r) => OrderingTerm.desc(r.pinned),
                (r) => OrderingTerm.desc(r.confidence),
                (r) => OrderingTerm.desc(r.updatedAt),
              ]))
            .get();
    final selected = <PersistedMemory>[];
    for (final row in rows) {
      final eligible =
          row.pinned ||
          (includeWorkflowKinds &&
              todoWorkflowMemoryKinds.contains(row.kindId));
      if (!eligible) continue;
      if (row.scope != 'global' && !activeScopes.contains(row.scope)) continue;
      selected.add(_record(row));
      if (selected.length >= limit) break;
    }
    return selected;
  }

  /// Collects canonical ASR terms from active `alias` memories and alias lists.
  Future<List<String>> listVocabularyTerms({int limit = 30}) async {
    if (limit < 1) return const [];
    final now = _now();
    final rows =
        await (_db.select(_db.localMemories)
              ..where(
                (r) =>
                    r.deletedAt.isNull() &
                    r.supersededBy.isNull() &
                    (r.expiresAt.isNull() | r.expiresAt.isBiggerThanValue(now)),
              )
              ..orderBy([(r) => OrderingTerm.desc(r.updatedAt)]))
            .get();
    final terms = <String>[];
    final seen = <String>{};
    void push(String term) {
      final t = term.trim();
      if (t.isEmpty || t.runes.length > 36) return;
      if (seen.add(MemoryTokenizer.fold(t))) terms.add(t);
    }

    for (final row in rows) {
      for (final a in SqliteMemoryPersistence._decodeAliases(row.aliases)) {
        push(a);
        if (terms.length >= limit) return terms;
      }
      if (row.kindId == 'alias' && row.content.runes.length <= 36) {
        push(row.content);
        if (terms.length >= limit) return terms;
      }
    }
    return terms;
  }
}
