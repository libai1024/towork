import '../ai/model_gateway.dart';

/// The local attachment chooses the allowed operations for the current
/// message. Neither an image caption nor model-supplied arguments set a scope.
class ImageToolScope {
  const ImageToolScope(this.tableId);

  /// The app inserts this system instruction only when a person answers the
  /// question card for a chat image. Do not infer permissions from user text.
  static const _answerMarker = 'ToWork image clarification: ';
  static const clarification = <String, Object?>{
    'role': 'system',
    'content':
        '$_answerMarker用户正在回答聊天图片的澄清卡。沿用原图的工具范围。只在用户明确要求且提供了 todo_create 时提出新待办，仍须经用户确认。看不到原图时不要猜测。',
  };

  static bool isClarification(List<JsonObject> messages) {
    final index = messages.lastIndexWhere((m) => m['role'] == 'user');
    if (index < 1) return false;
    return isAnswerContext(messages[index - 1]);
  }

  static bool isAnswerContext(JsonObject message) {
    final content = message['content'];
    return message['role'] == 'system' &&
        content is String &&
        content.startsWith(_answerMarker);
  }

  final String tableId;
  bool get isImport => tableId.isNotEmpty;

  static const _chat = {
    'calculate',
    'calendar_lookup',
    'show_question',
    'todo_create',
  };

  static const _rowWrites = {'data_row_create', 'data_row_update'};
  static const _table = {
    'data_table_get',
    'data_row_list',
    'data_row_get',
    ..._rowWrites,
  };

  bool allows(Object? name) => (isImport ? _table : _chat).contains(name);
  bool requiresUncertainty(Object? name) =>
      isImport && _rowWrites.contains(name);

  bool accepts(Object? name, Map<String, Object?> arguments) =>
      allows(name) &&
      (!isImport || arguments['table_id'] == tableId) &&
      (!requiresUncertainty(name) || arguments['uncertain_field_ids'] is List);
}
