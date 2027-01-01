import '../../domain/chat/recall.dart';

/// Local only. The model never supplies SQL, a write command or citation IDs.
/// Ambiguous questions are held before credential and tool selection.
class LocalRecallTool {
  const LocalRecallTool(this.reader);
  final RecallReader reader;
  static const profile = 'towork-local-recall';

  static RecallQuery route(String raw, DateTime now) {
    final text = raw.trim().toLowerCase().replaceAll(
      RegExp(r'[\s。！？?,，.!]+'),
      '',
    );
    RecallQuery decide(RecallIntent intent) => RecallQuery(intent);
    final reminder = RegExp(r'提醒我|帮我提醒|设个提醒|新增待办|创建待办|^remindme|リマインド')
        .hasMatch(text);
    final remember = RegExp(r'^(请|帮我|麻烦)?(记住|记下|记一下|记录一下|remember)')
        .hasMatch(text);
    final previous = RegExp(r'上个?月|上一个月|lastmonth|先月').hasMatch(text);
    final recent = RegExp(r'上一次|上次|最近一次|最后一次|上回|前一次|when(did)?ilast|前回')
        .hasMatch(text);
    final question = RegExp(r'哪天|几号|何时|什么时候|哪一天|哪一日|多久|时间|日期|在哪|何日|いつ|when')
        .hasMatch(text);
    final preference = RegExp(
      r'我(的)?(喜欢|偏好|对什么过敏|对哪些|平时喝)|我的.*(偏好|过敏)|我对.*过敏|^查(一下)?记忆',
    ).hasMatch(text);
    final monthly =
        previous &&
        RegExp(r'总结|回顾|月报|总结报告|monthlyreview|先月のまとめ').hasMatch(text);
    final aggregate =
        previous &&
        RegExp(r'(完成|做完|完成率).*(多少|几项|几条|如何|怎样)|完成率|多少.*(任务|待办)').hasMatch(text);
    if (((remember || reminder) &&
            (recent || monthly || aggregate || (previous && question))) ||
        (remember && reminder)) {
      return decide(RecallIntent.clarify);
    }
    if (reminder) return decide(RecallIntent.reminder);
    if (remember) return decide(RecallIntent.remember);
    if (monthly && !aggregate) return decide(RecallIntent.monthlyReview);
    final from = previous ? DateTime(now.year, now.month - 1) : null;
    final before = previous
        ? DateTime(now.year, now.month)
        : now.add(const Duration(microseconds: 1));
    if (aggregate) {
      return RecallQuery(RecallIntent.period, from: from, before: before);
    }
    if (!(recent ||
        preference ||
        (previous && question) ||
        text.startsWith('查上次'))) {
      return decide(RecallIntent.chat);
    }
    if (RegExp(r'或者|还是|顺便|并且|删掉|删除|修改|更新|取消|改成|帮我记|不对|不要').hasMatch(text)) {
      return decide(RecallIntent.clarify);
    }
    var term = text.replaceAll(
      RegExp(
        r'查询一下|查一下|帮我查|查查|查找|请问|帮我|记忆|上一个月|上个?月|上一次|上次|最近一次|最后一次|前一次|上回|是哪一天|是什么时候|什么时候|哪一天|哪天|哪一日|何时|几号|时间|日期|什么时候的|平时喝|喜欢|偏好|哪些|什么|哪种|when(did)?ilast|lastmonth|前回|いつ|何日|先月',
      ),
      '',
    );
    // Keep the noun phrase. Do not remove parts of names containing the
    // same characters, e.g. 生日 or 的士.
    term = term
        .replaceFirst(RegExp(r'^[我请查是的在对]+'), '')
        .replaceFirst(RegExp(r'[的了吗呢是来着？]+$'), '');
    term = term.replaceFirst(
      RegExp(r'^(交了?|支付了?|缴了?|付了?)(?=房租|水费|电费|物业费|学费)'),
      '',
    );
    if (term.isEmpty || term.runes.length > 80 || term == '做' || term == '干') {
      return decide(RecallIntent.clarify);
    }
    return RecallQuery(
      preference ? RecallIntent.memory : RecallIntent.completion,
      query: term,
      from: from,
      before: before,
      limit: preference ? 3 : 1,
    );
  }

  Future<List<RecallEvidence>> call(RecallQuery request) async {
    if (!request.local || request.intent == RecallIntent.clarify) return [];
    final seen = <String>{};
    return (await reader.search(request))
        .where(
          (e) =>
              seen.add(e.key) &&
              e.kind.name == request.intent.name &&
              (request.from == null ||
                  e.date != null && !e.date!.isBefore(request.from!)) &&
              (request.before == null ||
                  e.date == null ||
                  e.date!.isBefore(request.before!)),
        )
        .take(request.limit)
        .toList();
  }

  /// Never substitute a newer matching event for the one originally cited.
  Future<List<RecallEvidence>> verify(
    RecallQuery request,
    List<String> keys,
  ) async {
    if (keys.isEmpty || keys.length > request.limit) return [];
    final available = await call(request);
    return available.where((e) => keys.contains(e.key)).toList();
  }
}
