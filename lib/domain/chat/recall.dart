enum RecallIntent {
  completion,
  memory,
  period,
  clarify,
  reminder,
  remember,
  monthlyReview,
  chat,
}

enum RecallKind { completion, memory, period }

/// Transient display data. Only the identity and version survive the turn.
/// Text is resolved again from the live workspace when the card is opened.
class RecallEvidence {
  const RecallEvidence({
    required this.kind,
    required this.id,
    required this.version,
    this.date,
    this.label = '',
    this.completed,
    this.total,
  });
  final RecallKind kind;
  final String id, version, label;
  final DateTime? date;
  final int? completed, total;
  String get key => '${kind.name}/$id/$version';
}

class RecallQuery {
  RecallQuery(
    this.intent, {
    String query = '',
    this.from,
    this.before,
    this.limit = 1,
  }) : query = query.trim() {
    if (limit < 1 ||
        limit > 5 ||
        this.query.runes.length > 80 ||
        ((intent == RecallIntent.completion || intent == RecallIntent.memory) &&
            this.query.isEmpty) ||
        (intent == RecallIntent.period && (from == null || before == null)) ||
        (before != null &&
            from != null &&
            (!from!.isBefore(before!) ||
                before!.difference(from!).inDays > 366))) {
      throw const FormatException('Invalid recall query');
    }
  }
  final RecallIntent intent;
  final DateTime? from, before;
  final String query;
  final int limit;
  bool get local => const {
    RecallIntent.completion,
    RecallIntent.memory,
    RecallIntent.period,
    RecallIntent.clarify,
  }.contains(intent);
}

abstract interface class RecallReader {
  Future<List<RecallEvidence>> search(RecallQuery query);
}
