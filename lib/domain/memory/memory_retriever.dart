import 'dart:math' as math;

import '../repositories/memory_persistence.dart';

/// Todo-domain standing workflow kinds eligible for Tier-0 planning recall
/// alongside explicitly [PersistedMemory.pinned] rules.
const Set<String> todoWorkflowMemoryKinds = {
  'rhythm',
  'routing',
  'procedure',
  'boundary',
};

/// Canonical topic-key format (e.g. `rhythm.morning_floor`, `alias.jlc`).
final RegExp _topicKeyPattern = RegExp(r'^[a-z0-9]+(?:[._:-][a-z0-9]+)*$');

/// Scope format: `global`, `category:<id>`, or `table:<id>`.
final RegExp _scopePattern = RegExp(
  r'^(?:global|(?:category|table):[A-Za-z0-9_-]{1,64})$',
);

/// Pure-Dart trilingual (`zh` / `ja` / `en`) tokenizer, write-hygiene helper,
/// and Field-Weighted Okapi BM25 + ACT-R Base-Level Activation ranker.
///
/// Runs deterministically across Android, iOS, macOS, Windows, and Linux tests
/// without depending on platform-specific SQLite FTS5 tokenizer builds.
class MemoryTokenizer {
  static const _hanStopChars = {
    '的',
    '了',
    '我',
    '你',
    '他',
    '她',
    '它',
    '们',
    '吗',
    '呢',
    '吧',
    '啊',
    '么',
    '很',
    '这',
    '那',
  };

  /// Conversational filler bigrams that carry near-zero topical signal in a
  /// Todo assistant ("帮我看一下明天还有什么待办" -> empty lexical query).
  static const _stopTokens = {
    '帮我',
    '给我',
    '我的',
    '你的',
    '我们',
    '一下',
    '一个',
    '这个',
    '那个',
    '什么',
    '怎么',
    '今天',
    '明天',
    '后天',
    '昨天',
    '现在',
    '时候',
    '然后',
    '还有',
    '可以',
    '需要',
    '已经',
    '就是',
    '不是',
    '没有',
    '是不',
    '提醒',
    '待办',
    '记得',
    '记住',
    '还记',
    '知道',
    '一条',
    '一些',
    '所有',
    '这些',
    '那些',
    '的话',
    '但是',
    '因为',
    '所以',
    '如果',
    '或者',
    '以及',
    '关于',
    '进行',
    '看看',
    '看一',
    '告诉',
    '我要',
    '我想',
    '早点',
    'です',
    'ます',
    'した',
    'して',
    'から',
    'ので',
    'こと',
    'もの',
    'これ',
    'それ',
    'あれ',
    'ため',
    'the',
    'and',
    'for',
    'with',
    'that',
    'this',
    'from',
    'have',
    'todo',
    'task',
  };

  /// Folds full-width ASCII (`Ａ-Ｚ`, `０-９`, `％`) to half-width lowercase.
  static String fold(String input) {
    if (input.isEmpty) return '';
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      if (rune == 0x3000) {
        buffer.writeCharCode(0x20);
      } else if (rune >= 0xFF01 && rune <= 0xFF5E) {
        buffer.writeCharCode(rune - 0xFEE0);
      } else {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString().toLowerCase();
  }

  /// Extracts normalized indexing / query tokens (preserving frequency for BM25).
  static List<String> tokenize(String raw) {
    final text = fold(raw).trim();
    if (text.isEmpty) return const [];
    final tokens = <String>[];

    // 1. Explicit symbols that users search literally (e.g. `%` in `50%_off`).
    if (text.contains('%')) tokens.add('%');

    // 2. ASCII identifiers, model codes, versions, and compound tokens.
    for (final match in RegExp(
      r'[a-z0-9]+(?:[%._/-][a-z0-9]+)+|[a-z0-9]{2,}',
    ).allMatches(text)) {
      final whole = match.group(0)!;
      if (!_stopTokens.contains(whole)) tokens.add(whole);
      for (final sub in whole.split(RegExp(r'[%._/-]+'))) {
        if (sub.length >= 2 && sub != whole && !_stopTokens.contains(sub)) {
          tokens.add(sub);
        }
      }
    }

    // 3. Japanese Katakana runs (loanwords / product & project terms).
    for (final match in RegExp(r'[\u30a0-\u30ffー]{2,}').allMatches(text)) {
      final kata = match.group(0)!;
      if (!_stopTokens.contains(kata)) tokens.add(kata);
      if (kata.length >= 4) {
        for (var i = 0; i + 2 <= kata.length; i++) {
          tokens.add(kata.substring(i, i + 2));
        }
      }
    }

    // 4. Japanese Hiragana runs (2-grams excluding grammatical particles).
    for (final match in RegExp(r'[\u3040-\u309f]{2,}').allMatches(text)) {
      final hira = match.group(0)!;
      for (var i = 0; i + 2 <= hira.length; i++) {
        final pair = hira.substring(i, i + 2);
        if (!_stopTokens.contains(pair)) tokens.add(pair);
      }
    }

    // 5. Mixed Kanji + Kana compounds (e.g. `週報`, `締め切り`, `田中さん`).
    for (final match in RegExp(
      r'[\u4e00-\u9fff\u3400-\u4dbf]+[\u3040-\u30ffー]+|[\u30a0-\u30ffー]+[\u4e00-\u9fff\u3400-\u4dbf]+',
    ).allMatches(text)) {
      final compound = match.group(0)!;
      if (compound.length >= 2 && !_stopTokens.contains(compound)) {
        tokens.add(compound);
      }
    }

    // 6. CJK Unified Ideograph runs (Chinese Han & Japanese Kanji bigrams).
    // Split across conversational filler phrases first so cross-boundary junk
    // bigrams ("一下|明天" -> "下明", "明天|还有" -> "天还") are never emitted.
    final cleanedHan = text.replaceAll(
      RegExp(r'帮我|给我|看一下|看看|一下|今天|明天|后天|昨天|现在|还有|什么|怎么|提醒|待办|记得|记住'),
      ' ',
    );
    for (final match in RegExp(
      r'[\u4e00-\u9fff\u3400-\u4dbf]{2,}',
    ).allMatches(cleanedHan)) {
      final run = match.group(0)!;
      for (var i = 0; i + 2 <= run.length; i++) {
        final pair = run.substring(i, i + 2);
        if (_stopTokens.contains(pair)) continue;
        if (_hanStopChars.contains(pair[0]) ||
            _hanStopChars.contains(pair[1])) {
          continue;
        }
        tokens.add(pair);
      }
    }

    return tokens;
  }

  /// Detects whether a user turn asks for planning, scheduling, or triage.
  static bool isPlanningIntent(String raw) {
    final text = fold(raw);
    if (text.isEmpty) return false;
    return RegExp(
      r'安排|规划|排期|日程|计划|整理.*待办|待办.*整理|优先级|今天做|明天做|本周|下周|'
      r'予定|スケジュール|計画|優先|今日やる|明日やる|'
      r'\b(?:plan|schedule|prioritize|agenda|triage|routine)\b',
    ).hasMatch(text);
  }
}

/// Write-time normalization, topic-key validation, and duplicate detection.
class MemoryHygiene {
  static String? normalizeTopicKey(String? raw) {
    if (raw == null) return null;
    final cleaned = MemoryTokenizer.fold(raw).trim();
    if (cleaned.isEmpty) return null;
    if (cleaned.length > 80 || !_topicKeyPattern.hasMatch(cleaned)) {
      throw const MemoryPersistenceFailure(
        MemoryPersistenceFailureCode.validation,
      );
    }
    return cleaned;
  }

  static String normalizeScope(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'global';
    final cleaned = raw.trim();
    if (!_scopePattern.hasMatch(cleaned)) {
      throw const MemoryPersistenceFailure(
        MemoryPersistenceFailureCode.validation,
      );
    }
    return cleaned;
  }

  static List<String> normalizeAliases(Iterable<String>? raw) {
    if (raw == null) return const [];
    final seen = <String>{};
    final result = <String>[];
    for (final item in raw) {
      final trimmed = item.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (trimmed.isEmpty || trimmed.contains('\u0000')) continue;
      if (trimmed.runes.length > 48) {
        throw const MemoryPersistenceFailure(
          MemoryPersistenceFailureCode.validation,
        );
      }
      final key = MemoryTokenizer.fold(trimmed);
      if (seen.add(key)) result.add(trimmed);
      if (result.length >= 12) break;
    }
    return List.unmodifiable(result);
  }

  /// Canonical fingerprint ignoring whitespace and punctuation so repeated AI
  /// writes of the same fact deduplicate instead of bloating the vault.
  static String canonicalContent(String content) =>
      MemoryTokenizer.fold(content)
          .replaceAll(RegExp(r'[\s\p{P}\p{S}]+', unicode: true), '');

  static bool isNearDuplicate(String a, String b) {
    final ca = canonicalContent(a);
    final cb = canonicalContent(b);
    if (ca.isEmpty || cb.isEmpty) return false;
    if (ca == cb) return true;
    final ta = MemoryTokenizer.tokenize(a).toSet();
    final tb = MemoryTokenizer.tokenize(b).toSet();
    if (ta.length < 3 || tb.length < 3) return false;
    final intersection = ta.intersection(tb).length;
    final union = ta.union(tb).length;
    return union > 0 && (intersection / union) >= 0.90;
  }
}

/// Ranked retrieval candidate with transparent score decomposition.
class ScoredMemory {
  const ScoredMemory({
    required this.memory,
    required this.score,
    required this.bm25,
    required this.activation,
    required this.matchedTerms,
  });

  final PersistedMemory memory;
  final double score;
  final double bm25;
  final double activation;
  final int matchedTerms;
}

/// Field-Weighted Okapi BM25 + ACT-R Base-Level Activation ranker.
class MemoryRetriever {
  static const double _k1 = 1.2;
  static const double _b = 0.75;
  static const double _topicWeight = 4.0;
  static const double _aliasWeight = 3.0;
  static const double _contentWeight = 1.0;

  /// Closed-form ACT-R base-level activation ($d = 0.5$) mapped to $(0, 1)$:
  /// $B_i = \ln(2 \max(n, 1)) - 0.5 \ln(\max(L_{\text{hours}}, 1))$.
  static double actrActivation(PersistedMemory memory, DateTime nowUtc) {
    final n = math.max(memory.useCount, 1);
    final anchor = memory.lastUsedAt ?? memory.updatedAt;
    final ageHours = math.max(
      nowUtc.difference(anchor.toUtc()).inMinutes / 60.0,
      1.0,
    );
    final b = math.log(2.0 * n) - 0.5 * math.log(ageHours);
    return 1.0 / (1.0 + math.exp(-b));
  }

  /// Ranks live, non-deleted, non-expired, non-superseded memories against
  /// [query]. Returns empty if no lexical term matches (`bm25 == 0`), ensuring
  /// unrelated memories never leak into Tier-1 prompt context.
  static List<ScoredMemory> rank({
    required String query,
    required List<PersistedMemory> candidates,
    required DateTime nowUtc,
    Set<String> activeScopes = const {},
    int limit = 20,
  }) {
    if (limit < 1 || candidates.isEmpty) return const [];
    final queryTerms = MemoryTokenizer.tokenize(query)
        .toSet()
        .take(32)
        .toList();
    if (queryTerms.isEmpty) return const [];

    final live = [
      for (final m in candidates)
        if (!m.isDeleted &&
            !m.isSuperseded &&
            (m.expiresAt == null || m.expiresAt!.isAfter(nowUtc)))
          m,
    ];
    if (live.isEmpty) return const [];

    final docs = <_IndexedDoc>[];
    final df = <String, int>{};
    var totalWeightedLen = 0.0;

    for (final m in live) {
      final weightedTf = <String, double>{};
      var docLen = 0.0;

      void addField(Iterable<String> tokens, double weight) {
        for (final t in tokens) {
          weightedTf[t] = (weightedTf[t] ?? 0.0) + weight;
          docLen += weight;
        }
      }

      if (m.topicKey != null) {
        addField(MemoryTokenizer.tokenize(m.topicKey!), _topicWeight);
      }
      for (final alias in m.aliases) {
        addField(MemoryTokenizer.tokenize(alias), _aliasWeight);
      }
      addField(MemoryTokenizer.tokenize(m.content), _contentWeight);

      final effectiveLen = math.max(docLen, 1.0);
      totalWeightedLen += effectiveLen;
      final uniqueTerms = weightedTf.keys.toSet();
      for (final term in queryTerms) {
        if (uniqueTerms.contains(term)) {
          df[term] = (df[term] ?? 0) + 1;
        }
      }
      docs.add(_IndexedDoc(m, weightedTf, effectiveLen));
    }

    final avgDl = totalWeightedLen / docs.length;
    final nDocs = docs.length;
    final rawHits = <(_IndexedDoc, double, int)>[];
    var maxBm25 = 0.0;

    for (final doc in docs) {
      var bm25 = 0.0;
      var matchedCount = 0;
      for (final term in queryTerms) {
        final tf = doc.tf[term] ?? 0.0;
        if (tf <= 0) continue;
        matchedCount += 1;
        final docFreq = df[term] ?? 0;
        final idf = math.log(1.0 + (nDocs - docFreq + 0.5) / (docFreq + 0.5));
        final norm = _k1 * (1.0 - _b + _b * (doc.length / avgDl));
        bm25 += idf * ((tf * (_k1 + 1.0)) / (tf + norm));
      }
      if (matchedCount == 0 || bm25 <= 0) continue;
      if (bm25 > maxBm25) maxBm25 = bm25;
      rawHits.add((doc, bm25, matchedCount));
    }

    if (rawHits.isEmpty) return const [];

    final scored = <ScoredMemory>[];
    for (final (doc, bm25, matchedCount) in rawHits) {
      final m = doc.memory;
      final normBm25 = maxBm25 > 0 ? bm25 / maxBm25 : 0.0;
      final activation = actrActivation(m, nowUtc);
      final scopeAffinity =
          m.scope != 'global' && activeScopes.contains(m.scope)
          ? 1.0
          : (m.pinned ? 0.5 : 0.0);
      final composite =
          m.confidence *
          (0.72 * normBm25 + 0.18 * activation + 0.10 * scopeAffinity);
      scored.add(
        ScoredMemory(
          memory: m,
          score: composite,
          bm25: bm25,
          activation: activation,
          matchedTerms: matchedCount,
        ),
      );
    }

    scored.sort((a, b) {
      // Preserve crisp multi-term dominance when BM25 differs meaningfully,
      // then composite score, then recency.
      final termCmp = b.matchedTerms.compareTo(a.matchedTerms);
      if (termCmp != 0 && (a.bm25 - b.bm25).abs() > 0.35) return termCmp;
      final scoreCmp = b.score.compareTo(a.score);
      if (scoreCmp != 0 && (a.score - b.score).abs() > 1e-6) return scoreCmp;
      return b.memory.updatedAt.compareTo(a.memory.updatedAt);
    });

    return scored.take(limit).toList();
  }
}

class _IndexedDoc {
  const _IndexedDoc(this.memory, this.tf, this.length);
  final PersistedMemory memory;
  final Map<String, double> tf;
  final double length;
}
