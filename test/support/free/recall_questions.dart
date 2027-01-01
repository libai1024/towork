/// Fixed local corpus. All times are device-local, anchored at 2026-12-29.
/// October's exam is valid. November's later completion was undone.
const recallQuestions = <({String text, String intent, String? source})>[
  (text: '上次交房租是哪天', intent: 'completion', source: 'rent_nov'),
  (text: '查上次交房租的时间', intent: 'completion', source: 'rent_nov'),
  (text: '上月我哪天交了房租？', intent: 'completion', source: 'rent_nov'),
  (text: '我上次什么时候体检的', intent: 'completion', source: 'exam_oct'),
  (text: '上次体检是什么时候', intent: 'completion', source: 'exam_oct'),
  (text: '上月哪天体检的', intent: 'completion', source: null),
  (text: '我上次洗牙是什么时候？', intent: 'completion', source: null),
  (text: '我喜欢什么咖啡？', intent: 'memory', source: 'coffee'),
  (text: '我对什么过敏？', intent: 'memory', source: 'allergy'),
  (text: '我喜欢什么红茶？', intent: 'memory', source: null),
  (text: '上个月完成了多少项？', intent: 'period', source: 'month_nov'),
  (text: '提醒我交房租', intent: 'reminder', source: null),
  (text: '记住我喜欢美式咖啡', intent: 'remember', source: null),
  (text: '记住我的房租金额', intent: 'remember', source: null),
  (text: '总结一下上个月', intent: 'monthlyReview', source: null),
  (text: '上次体检再提醒我一下', intent: 'clarify', source: null),
  (text: '帮我记一下上次交房租', intent: 'clarify', source: null),
  (text: '上次是什么时候？', intent: 'clarify', source: null),
  (text: '帮我润色一段话', intent: 'chat', source: null),
];
