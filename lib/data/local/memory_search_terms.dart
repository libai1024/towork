import '../../domain/repositories/memory_persistence.dart';

final RegExp _entityTypePattern = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

List<MemoryEntityRef> validateMemoryEntities(
  Iterable<MemoryEntityRef> entities,
) {
  final deduped = <(String, String), MemoryEntityRef>{};
  for (final raw in entities) {
    final type = raw.type.trim().toLowerCase();
    final label = raw.label.trim();
    final id = raw.id.trim().isEmpty ? label.toLowerCase() : raw.id.trim();
    if (!_entityTypePattern.hasMatch(type) ||
        !MemoryEntityRef.supportedTypes.contains(type) ||
        label.isEmpty ||
        label.length > 160 ||
        label.contains('\u0000') ||
        id.isEmpty ||
        id.length > 160 ||
        id.contains('\u0000')) {
      throw const MemoryPersistenceFailure(
        MemoryPersistenceFailureCode.validation,
      );
    }
    if (deduped.length >= 24 && !deduped.containsKey((type, id))) {
      throw const MemoryPersistenceFailure(
        MemoryPersistenceFailureCode.validation,
      );
    }
    deduped[(type, id)] = MemoryEntityRef(type: type, id: id, label: label);
  }
  return List<MemoryEntityRef>.unmodifiable(deduped.values);
}

/// 代词与语气助词。带这些字的二字组合多半是跨词边界切出来的碎片
/// （「提醒我的」→「醒我」），只会带来误命中。只收不构成常用实词的字。
const Set<String> _stopCharacters = {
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

/// 口语里到处都是、对「这条记忆相不相关」没有区分度的二字组合。
/// 不剔除的话，「帮我」「明天」会把无关记忆带进每一轮对话。
const Set<String> _stopBigrams = {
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
  '告诉',
  '我要',
  '我想',
};

/// Extracts lexical terms (whitespace tokens, embedded ASCII identifiers, and
/// filtered CJK bigrams) for FC4/D4 memory search.
List<String> extractMemorySearchTerms(String query) {
  final terms = <String>{};
  for (final chunk in query.split(RegExp(r'\s+'))) {
    final trimmed = chunk.trim();
    if (trimmed.isEmpty) continue;
    final runs = RegExp(r'[\u4e00-\u9fff]{2,}')
        .allMatches(trimmed)
        .map((m) => m.group(0)!)
        .toList();
    if (runs.isEmpty || trimmed.runes.length <= 6) {
      terms.add(trimmed);
    } else {
      terms.addAll(
        RegExp(r'[A-Za-z0-9]{2,}').allMatches(trimmed).map((m) => m.group(0)!),
      );
    }
    for (final run in runs) {
      for (var i = 0; i + 2 <= run.length; i++) {
        final pair = run.substring(i, i + 2);
        if (!_stopBigrams.contains(pair) &&
            !_stopCharacters.contains(pair[0]) &&
            !_stopCharacters.contains(pair[1])) {
          terms.add(pair);
        }
      }
    }
  }
  terms.removeWhere(_stopBigrams.contains);
  return terms.toList(growable: false);
}
