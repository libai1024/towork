import 'chinese_numerals.dart';

export 'capture_corpus_evaluator.dart';

enum CaptureCorpusCategory {
  explicitTime,
  twentyFourHour,
  dateOnly,
  recurring,
  explicitReminder,
  noTime,
  vagueFallback,
  timeAmbiguous,
  multiTask,
  selfCorrection,
}

class ExpectedCaptureItem {
  const ExpectedCaptureItem({
    required this.title,
    this.dueUtc,
    this.hasReminder = false,
    this.repeatRule,
    this.needsReview = false,
  });

  final String title;
  final DateTime? dueUtc;
  final bool hasReminder;
  final String? repeatRule;
  final bool needsReview;
}

class CaptureCorpusSample {
  CaptureCorpusSample({
    required this.id,
    required this.category,
    required this.utterance,
    required List<ExpectedCaptureItem> expectedItems,
    this.expectsClarification = false,
  }) : expectedItems = List.unmodifiable(expectedItems);

  final String id;
  final CaptureCorpusCategory category;
  final String utterance;
  final List<ExpectedCaptureItem> expectedItems;
  final bool expectsClarification;
}

/// Fixed reference clock for corpus evaluation: Monday 2026-11-02 09:30+08:00.
final DateTime captureCorpusReferenceNow = DateTime.utc(2026, 11, 2, 1, 30);
const String captureCorpusReferenceZone = 'Asia/Shanghai';

DateTime _sh(int year, int month, int day, [int hour = 18, int min = 0]) =>
    CivilWallClock(
      year,
      month,
      day,
      hour,
      min,
    ).toInstant(captureCorpusReferenceZone);

CaptureCorpusSample _single(
  String id,
  CaptureCorpusCategory cat,
  String utterance,
  String title, {
  DateTime? due,
  bool remind = false,
  String? repeat,
  bool review = false,
  bool clarify = false,
}) => CaptureCorpusSample(
  id: id,
  category: cat,
  utterance: utterance,
  expectsClarification: clarify,
  expectedItems: [
    ExpectedCaptureItem(
      title: title,
      dueUtc: due,
      hasReminder: remind,
      repeatRule: repeat,
      needsReview: review,
    ),
  ],
);

/// Twenty deterministic single-task utterances for V1 3.3 offline flight-mode
/// acceptance (no network, no model key).
final List<CaptureCorpusSample> offlineTwentySingleTaskCorpus =
    List.unmodifiable([
      _single(
        'v1_01',
        CaptureCorpusCategory.explicitTime,
        '明天下午三点开会',
        '开会',
        due: _sh(2026, 11, 3, 15),
      ),
      _single(
        'v1_02',
        CaptureCorpusCategory.dateOnly,
        '下周五交稿',
        '交稿',
        due: _sh(2026, 11, 13, 18),
      ),
      _single(
        'v1_03',
        CaptureCorpusCategory.recurring,
        '每月 10 号交房租',
        '交房租',
        due: _sh(2026, 11, 10, 18),
        repeat: 'FREQ=MONTHLY;BYMONTHDAY=10',
      ),
      _single(
        'v1_04',
        CaptureCorpusCategory.twentyFourHour,
        '明天 15 点开会',
        '开会',
        due: _sh(2026, 11, 3, 15),
      ),
      _single(
        'v1_05',
        CaptureCorpusCategory.explicitReminder,
        '提醒我明天上午九点半发周报',
        '发周报',
        due: _sh(2026, 11, 3, 9, 30),
        remind: true,
      ),
      _single(
        'v1_06',
        CaptureCorpusCategory.explicitReminder,
        '提前半小时提醒我后天下午两点面试',
        '面试',
        due: _sh(2026, 11, 4, 14),
        remind: true,
      ),
      _single(
        'v1_07',
        CaptureCorpusCategory.recurring,
        '每个月 10 号提醒我交房租',
        '交房租',
        due: _sh(2026, 11, 10, 18),
        remind: true,
        repeat: 'FREQ=MONTHLY;BYMONTHDAY=10',
      ),
      _single(
        'v1_08',
        CaptureCorpusCategory.recurring,
        '每周三下午四点同步进度',
        '同步进度',
        due: _sh(2026, 11, 4, 16),
        repeat: 'FREQ=WEEKLY;BYDAY=WE',
      ),
      _single(
        'v1_09',
        CaptureCorpusCategory.recurring,
        '每天早上八点晨读',
        '晨读',
        due: _sh(2026, 11, 3, 8),
        repeat: 'FREQ=DAILY',
      ),
      _single(
        'v1_10',
        CaptureCorpusCategory.recurring,
        '每月月底核对账单',
        '核对账单',
        due: _sh(2026, 11, 30, 18),
        repeat: 'FREQ=MONTHLY;BYMONTHDAY=31',
      ),
      _single(
        'v1_11',
        CaptureCorpusCategory.explicitTime,
        '今晚八点复盘需求',
        '复盘需求',
        due: _sh(2026, 11, 2, 20),
      ),
      _single(
        'v1_12',
        CaptureCorpusCategory.explicitTime,
        '明早八点半取早餐',
        '取早餐',
        due: _sh(2026, 11, 3, 8, 30),
      ),
      _single(
        'v1_13',
        CaptureCorpusCategory.twentyFourHour,
        '周四 14:30 评审设计稿',
        '评审设计稿',
        due: _sh(2026, 11, 5, 14, 30),
      ),
      _single(
        'v1_14',
        CaptureCorpusCategory.dateOnly,
        '后天寄合同',
        '寄合同',
        due: _sh(2026, 11, 4, 18),
      ),
      _single(
        'v1_15',
        CaptureCorpusCategory.dateOnly,
        '11月20号续费服务器',
        '续费服务器',
        due: _sh(2026, 11, 20, 18),
      ),
      _single(
        'v1_16',
        CaptureCorpusCategory.dateOnly,
        '月底整理报销发票',
        '整理报销发票',
        due: _sh(2026, 11, 30, 18),
      ),
      _single('v1_17', CaptureCorpusCategory.noTime, '买牛奶和全麦面包', '买牛奶和全麦面包'),
      _single('v1_18', CaptureCorpusCategory.noTime, '备份开发机密钥说明', '备份开发机密钥说明'),
      _single(
        'v1_19',
        CaptureCorpusCategory.vagueFallback,
        '过阵子去看看新办公室',
        '过阵子去看看新办公室',
        review: true,
      ),
      _single(
        'v1_20',
        CaptureCorpusCategory.vagueFallback,
        '改天约设计师聊配色',
        '改天约设计师聊配色',
        review: true,
      ),
    ]);

/// Full V2 1.1 annotated benchmark corpus combining all 20 V1 single-task
/// samples with time-ambiguity, multi-task, and self-correction samples.
final List<CaptureCorpusSample> voiceCaptureBenchmarkCorpus = List.unmodifiable(
  [
    ...offlineTwentySingleTaskCorpus,
    _single(
      'v2_amb_01',
      CaptureCorpusCategory.timeAmbiguous,
      '明天三点开会',
      '明天三点开会',
      review: true,
      clarify: true,
    ),
    _single(
      'v2_amb_02',
      CaptureCorpusCategory.timeAmbiguous,
      '周五八点半客户电话',
      '周五八点半客户电话',
      review: true,
      clarify: true,
    ),
    CaptureCorpusSample(
      id: 'v2_multi_01',
      category: CaptureCorpusCategory.multiTask,
      utterance: '明天上午十点评审方案，再买咖啡豆',
      expectedItems: [
        ExpectedCaptureItem(title: '评审方案', dueUtc: _sh(2026, 11, 3, 10)),
        const ExpectedCaptureItem(title: '买咖啡豆'),
      ],
    ),
    CaptureCorpusSample(
      id: 'v2_multi_02',
      category: CaptureCorpusCategory.multiTask,
      utterance: '下周一交预算表，另外周三下午两点客户回访',
      expectedItems: [
        ExpectedCaptureItem(title: '交预算表', dueUtc: _sh(2026, 11, 9, 18)),
        ExpectedCaptureItem(title: '客户回访', dueUtc: _sh(2026, 11, 4, 14)),
      ],
    ),
    CaptureCorpusSample(
      id: 'v2_corr_01',
      category: CaptureCorpusCategory.selfCorrection,
      utterance: '周三交稿，不对，改到周四，再买牛奶',
      expectedItems: [
        ExpectedCaptureItem(title: '交稿', dueUtc: _sh(2026, 11, 5, 18)),
        const ExpectedCaptureItem(title: '买牛奶'),
      ],
    ),
    _single(
      'v2_corr_02',
      CaptureCorpusCategory.selfCorrection,
      '明天下午两点开会，不对，改到四点',
      '开会',
      due: _sh(2026, 11, 3, 16),
    ),
    _single(
      'v2_corr_03',
      CaptureCorpusCategory.selfCorrection,
      '买苹果，不对，买香蕉',
      '买香蕉',
    ),
  ],
);
