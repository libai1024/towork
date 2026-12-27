import '../ai/model_gateway.dart';
import '../workspace/workspace_validation.dart';

/// The local record selected by a person for this turn. Only identifiers enter
/// the system context. User text and fields remain in ordinary messages.
typedef RecordTarget = ({String id, String? tableId});

const _marker = 'ToWork selected record: ';

JsonObject recordContext(RecordTarget target) {
  validateWorkspaceId(target.id);
  if (target.tableId case final id?) validateWorkspaceId(id);
  final parts = [target.tableId ?? '', target.id];
  return {'role': 'system', 'content': '$_marker${parts.join("/")}'};
}

RecordTarget? selectedRecord(List<JsonObject> history) {
  final user = history.lastIndexWhere((m) => m['role'] == 'user');
  if (user < 1) return null;
  final message = history[user - 1];
  final content = message['content'];
  if (message['role'] != 'system' ||
      content is! String ||
      !content.startsWith(_marker)) {
    return null;
  }
  final parts = content.substring(_marker.length).split('/');
  if (parts.length != 2) return null;
  return (id: parts.last, tableId: parts.first.isEmpty ? null : parts.first);
}
