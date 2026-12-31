import 'package:flutter_test/flutter_test.dart';
import 'package:towork/domain/memory/memory_retriever.dart';
import 'package:towork/domain/repositories/memory_persistence.dart';

void main() {
  final now = DateTime.utc(2026, 12, 31, 10);

  PersistedMemory mem({
    required String id,
    required String content,
    String kindId = 'fact',
    String? topicKey,
    String scope = 'global',
    List<String> aliases = const [],
    bool pinned = false,
    String? supersededBy,
    int useCount = 0,
    DateTime? lastUsedAt,
    DateTime? updatedAt,
    double confidence = 1.0,
  }) => PersistedMemory(
    id: id,
    epoch: 0,
    kindId: kindId,
    content: content,
    source: MemoryPersistSource.ai,
    confidence: confidence,
    topicKey: topicKey,
    scope: scope,
    aliases: aliases,
    pinned: pinned,
    supersededBy: supersededBy,
    useCount: useCount,
    lastUsedAt: lastUsedAt,
    version: 1,
    createdAt: updatedAt ?? now.subtract(const Duration(days: 7)),
    updatedAt: updatedAt ?? now.subtract(const Duration(days: 1)),
  );

  test('trilingual tokenizer extracts zh bigrams, ja kana/kanji, and full-width ASCII', () {
    final zhEn = MemoryTokenizer.tokenize('我那台Ｍａｔｅ８０周报发给JLC');
    expect(zhEn, containsAll(['mate80', 'jlc', '周报']));

    final ja = MemoryTokenizer.tokenize('来週のミーティングで田中さんに週報を共有します');
    expect(ja, containsAll(['ミーティング', '田中', '週報']));
    expect(ja, isNot(contains('ます')));

    // Conversational todo filler collapses to empty query tokens.
    expect(MemoryTokenizer.tokenize('帮我看一下明天还有什么待办'), isEmpty);
  });

  test(
    'planning intent detector recognizes zh, ja, and en scheduling requests',
    () {
      expect(MemoryTokenizer.isPlanningIntent('帮我安排明天的待办'), isTrue);
      expect(MemoryTokenizer.isPlanningIntent('明日の予定とスケジュールを整理して'), isTrue);
      expect(
        MemoryTokenizer.isPlanningIntent('Help me plan and prioritize my week'),
        isTrue,
      );
      expect(MemoryTokenizer.isPlanningIntent('我喝咖啡只要拿铁不加糖'), isFalse);
    },
  );

  test('field-weighted BM25 prioritizes topicKey and aliases over plain body mentions', () {
    final candidates = [
      mem(id: 'body_only', content: '上周顺便提到了嘉立创打样报销的事，后面再看'),
      mem(
        id: 'alias_hit',
        kindId: 'alias',
        topicKey: 'alias.jlc',
        aliases: const ['嘉立创', 'JLC', '加力创'],
        content: 'PCB 打样供应商统一写作「嘉立创」',
      ),
    ];

    final ranked = MemoryRetriever.rank(
      query: '帮我记个加力创打样待办',
      candidates: candidates,
      nowUtc: now,
    );
    expect(ranked.first.memory.id, 'alias_hit');
  });

  test('ACT-R activation and scope affinity break lexical ties without leaking unrelated rows', () {
    final stale = mem(
      id: 'stale',
      content: '项目周报需附带风险清单',
      useCount: 0,
      updatedAt: now.subtract(const Duration(days: 60)),
    );
    final reinforced = mem(
      id: 'reinforced',
      content: '项目周报需附带核心指标',
      scope: 'category:cat_weekly',
      useCount: 12,
      lastUsedAt: now.subtract(const Duration(hours: 2)),
      updatedAt: now.subtract(const Duration(days: 30)),
    );
    final unrelated = mem(
      id: 'unrelated',
      content: '用户偏好冰美式',
      pinned: true,
      useCount: 50,
    );

    final ranked = MemoryRetriever.rank(
      query: '准备项目周报',
      candidates: [stale, reinforced, unrelated],
      nowUtc: now,
      activeScopes: const {'category:cat_weekly'},
    );
    expect(ranked.map((r) => r.memory.id), ['reinforced', 'stale']);
    expect(
      MemoryRetriever.actrActivation(reinforced, now),
      greaterThan(MemoryRetriever.actrActivation(stale, now)),
    );
  });

  test('MemoryHygiene detects punctuation/near-duplicate content and validates topic keys', () {
    expect(
      MemoryHygiene.isNearDuplicate('每周五 17:00 提交周报', '每周五17:00提交周报！'),
      isTrue,
    );
    expect(MemoryHygiene.isNearDuplicate('上午10点前不排会', '下午3点后不喝咖啡'), isFalse);
    expect(
      MemoryHygiene.normalizeTopicKey(' Rhythm.Morning_Floor '),
      'rhythm.morning_floor',
    );
    expect(
      () => MemoryHygiene.normalizeTopicKey('bad key with spaces'),
      throwsA(isA<MemoryPersistenceFailure>()),
    );
  });
}
