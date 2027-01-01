import 'package:towork/domain/capture/capture_models.dart';

/// Monday, 28 Dec 2026 at 10:00 in Taipei. Fields are annotated before
/// running either parser. Null means "do not invent a date or a reminder".
final captureAnchor = DateTime.utc(2026, 12, 28, 2);
const captureZone = 'Asia/Taipei';

class ExpectedCapture {
  const ExpectedCapture(
    this.title, [
    this.day,
    this.hour = 18,
    this.reminder,
    this.minute = 0,
  ]);
  final String title;
  final int? day, reminder;
  final int hour, minute;
  DateTime? get due =>
      day == null ? null : DateTime.utc(2026, 12, day!, hour - 8, minute);
}

class CaptureSample {
  const CaptureSample(this.group, this.text, this.items, {this.ask = false});
  final String group, text;
  final List<ExpectedCapture> items;
  final bool ask;
  bool matches(CaptureParseResult result) {
    if (result.candidates.length != items.length) return false;
    if (result.candidates.any((c) => c.clarification != null) != ask) {
      return false;
    }
    for (final (i, item) in items.indexed) {
      final actual = result.candidates[i];
      if (actual.title != item.title ||
          actual.dueAt?.microsecondsSinceEpoch !=
              item.due?.microsecondsSinceEpoch ||
          actual.remindOffsetMinutes != item.reminder) {
        return false;
      }
    }
    return true;
  }
}

const captureCorpus = [
  CaptureSample('single', '明天下午三点开会', [ExpectedCapture('开会', 29, 15)]),
  CaptureSample('single', '后天上午九点取快递', [ExpectedCapture('取快递', 30, 9)]),
  CaptureSample('single', '今天晚上八点读书', [ExpectedCapture('读书', 28, 20)]),
  CaptureSample('single', '明天早上八点去跑步', [ExpectedCapture('去跑步', 29, 8)]),
  CaptureSample('single', '周三交稿', [ExpectedCapture('交稿', 30)]),
  CaptureSample('single', '周四交房租', [ExpectedCapture('交房租', 31)]),
  CaptureSample('single', '下周五体检', [ExpectedCapture('体检', 39)]),
  CaptureSample('single', '明天交周报', [ExpectedCapture('交周报', 29)]),
  CaptureSample('single', '后天寄合同', [ExpectedCapture('寄合同', 30)]),
  CaptureSample('single', '今天下午两点给客户打电话', [ExpectedCapture('给客户打电话', 28, 14)]),
  CaptureSample('single', '提醒我明天下午四点开会', [ExpectedCapture('开会', 29, 16, 0)]),
  CaptureSample('single', '明天中午十二点提醒我吃药', [ExpectedCapture('吃药', 29, 12, 0)]),
  CaptureSample('single', '半小时后提醒我喝水', [ExpectedCapture('喝水', 28, 10, 0, 30)]),
  CaptureSample('single', '明天上午十点培训提前十分钟提醒我', [
    ExpectedCapture('培训', 29, 10, 10),
  ]),
  CaptureSample('single', '买牛奶', [ExpectedCapture('买牛奶')]),
  CaptureSample('single', '整理照片', [ExpectedCapture('整理照片')]),
  CaptureSample('single', '预约牙医', [ExpectedCapture('预约牙医')]),
  CaptureSample('single', '给妈妈打电话', [ExpectedCapture('给妈妈打电话')]),
  CaptureSample('single', '检查行李', [ExpectedCapture('检查行李')]),
  CaptureSample('single', '提交申请', [ExpectedCapture('提交申请')]),
  CaptureSample('correction', '周三交稿，不对，改到周四，再买牛奶', [
    ExpectedCapture('交稿', 31),
    ExpectedCapture('买牛奶'),
  ]),
  CaptureSample('correction', '明天交房租，不对，改到后天', [ExpectedCapture('交房租', 30)]),
  CaptureSample('multiple', '买面包，再买牛奶', [
    ExpectedCapture('买面包'),
    ExpectedCapture('买牛奶'),
  ]),
  CaptureSample('multiple', '今天交稿，然后明天开会', [
    ExpectedCapture('交稿', 28),
    ExpectedCapture('开会', 29),
  ]),
  CaptureSample('ambiguous', '明天三点开会', [ExpectedCapture('明天三点开会')], ask: true),
  CaptureSample('ambiguous', '后天五点取票', [ExpectedCapture('后天五点取票')], ask: true),
  CaptureSample('vague', '改天买花', [ExpectedCapture('改天买花')]),
  CaptureSample('vague', '有空整理 PDF', [ExpectedCapture('有空整理 PDF')]),
];
