import 'dart:convert';

import '../../domain/memory/memory_retriever.dart';
import '../../domain/repositories/memory_persistence.dart';
import 'app_database.dart';
import 'memory_persistence.dart';
import 'todo_rhythm_digest.dart';

/// Dual-Tier Progressive Memory Assembly + ASR Vocabulary Bridge:
/// - Tier 0: Pinned Core Rules & Planning-Intent Workflow Rules (`<= 600` runes)
/// - Tier 1: Trilingual (`zh`/`ja`/`en`) BM25 + ACT-R + Scope Affinity (`<= 5` items)
/// - Tier 2: Zero-Token SQLite `work_todos` 30-day Rhythm Digest (on planning turns)
extension MemoryPromptAssembly on SqliteMemoryPersistence {
  static String _clipRunes(String text, int limit) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = flat.runes;
    return runes.length <= limit
        ? flat
        : '${String.fromCharCodes(runes.take(limit))}…';
  }

  /// Resolves active `category:<id>` scopes from open todos and categories
  /// explicitly mentioned in [userText].
  Future<Set<String>> resolveActiveScopes(
    AppDatabase db,
    String userText,
  ) async {
    final scopes = <String>{};
    final foldedText = MemoryTokenizer.fold(userText);
    try {
      final openCatRows = await db
          .customSelect(
            'SELECT DISTINCT category_id FROM work_todos '
            "WHERE deleted_at IS NULL AND status IN ('pending', 'inProgress') "
            'AND category_id IS NOT NULL LIMIT 40',
            readsFrom: {db.workTodos},
          )
          .get();
      for (final row in openCatRows) {
        scopes.add('category:${row.read<String>('category_id')}');
      }
      final catRows = await db
          .customSelect(
            'SELECT id, payload FROM work_categories '
            'WHERE deleted_at IS NULL AND archived = 0 LIMIT 100',
            readsFrom: {db.workCategories},
          )
          .get();
      for (final row in catRows) {
        final decoded = jsonDecode(row.read<String>('payload'));
        if (decoded is Map && decoded['name'] is String) {
          final name = MemoryTokenizer.fold((decoded['name'] as String).trim());
          if (name.isNotEmpty && foldedText.contains(name)) {
            scopes.add('category:${row.read<String>('id')}');
          }
        }
      }
    } catch (_) {}
    return scopes;
  }

  /// Builds the system memory message content (or `null` when nothing relevant
  /// matches, keeping unrelated turns completely clean).
  Future<String?> assembleTurnMemory({
    required AppDatabase db,
    required String userText,
    required DateTime now,
  }) async {
    final planning = MemoryTokenizer.isPlanningIntent(userText);
    final activeScopes = await resolveActiveScopes(db, userText);

    // Tier 0: Pinned standing rules + (on planning turns) Todo workflow kinds.
    final tier0 = await listCoreRules(
      includeWorkflowKinds: planning,
      activeScopes: activeScopes,
      limit: 6,
    );
    final tier0Lines = <String>[];
    final injectedIds = <String>{};
    var tier0Runes = 0;
    for (final rule in tier0) {
      final line = '- [常驻规则] ${_clipRunes(rule.content, 120)}';
      if (tier0Runes + line.runes.length > 600 && tier0Lines.isNotEmpty) break;
      tier0Runes += line.runes.length;
      tier0Lines.add(line);
      injectedIds.add(rule.id);
    }

    // Tier 1: Contextual trilingual BM25 + ACT-R + Scope Affinity retrieval.
    final searched = await search(
      userText,
      limit: 5,
      activeScopes: activeScopes,
    );
    final tier1Lines = <String>[];
    for (final PersistedMemory item in searched) {
      if (!injectedIds.add(item.id)) continue;
      tier1Lines.add('- ${_clipRunes(item.content, 120)}');
    }

    // Tier 2: Zero-LLM-token behavioral rhythm digest on planning intents.
    String? rhythmLine;
    if (planning) {
      try {
        rhythmLine = await buildTodoRhythmDigest(db, now);
      } catch (_) {}
    }

    if (tier0Lines.isEmpty && tier1Lines.isEmpty && rhythmLine == null) {
      return null;
    }

    if (injectedIds.isNotEmpty) {
      await recordRecall(injectedIds);
    }

    final sections = <String>[
      '已记忆的用户信息（双层召回：常驻规则与混合关键词激活，可能缺失或过时，不代表当前事实）：',
      ...tier0Lines,
      ...tier1Lines,
      if (rhythmLine != null) '- $rhythmLine',
      '优先级约定：用户本轮明确表述 > 临时/分类专属规则 > 常驻规则 > 历史检索事实；冲突时以用户当前说法为准。',
    ];
    return sections.join('\n');
  }

  /// Merges Settings speech vocabulary with active `alias` memory terms so
  /// SenseVoice voice turns automatically disambiguate user proper nouns.
  Future<List<String>> mergedSpeechVocabulary(
    List<String> baseVocabulary, {
    int maxTotal = 60,
  }) async {
    final merged = <String>[];
    final seen = <String>{};
    void addTerm(String raw) {
      final t = raw.trim();
      if (t.isEmpty) return;
      if (seen.add(MemoryTokenizer.fold(t))) merged.add(t);
    }

    for (final w in baseVocabulary) {
      addTerm(w);
      if (merged.length >= maxTotal) return merged;
    }
    try {
      final aliasTerms = await listVocabularyTerms(
        limit: maxTotal - merged.length,
      );
      for (final w in aliasTerms) {
        addTerm(w);
        if (merged.length >= maxTotal) break;
      }
    } catch (_) {}
    return merged;
  }
}
