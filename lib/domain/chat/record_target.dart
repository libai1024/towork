import '../ai/model_gateway.dart';
import '../workspace/workspace_validation.dart';

/// The local record selected by a person for this turn. Only identifiers enter
/// the system context. User text and fields remain in ordinary messages.
typedef RecordTarget = ({String? id, String? tableId});

/// A declined list of candidates is a read-only answer. An ordinary turn has
/// no [RecordTarget] at all and follows the usual permission policy.
const RecordTarget noRecordSelected = (id: null, tableId: null);

const _marker = 'ToWork selected record: ';
const _none = '${_marker}none. 用户已排除全部候选，只可查询或请用户补充，不能写入。';

bool isRecordContext(JsonObject message) =>
    message['role'] == 'system' &&
    message['content'] is String &&
    (message['content']! as String).startsWith(_marker);

JsonObject recordContext(RecordTarget target) {
  if (target == noRecordSelected) return {'role': 'system', 'content': _none};
  validateWorkspaceId(target.id ?? '');
  if (target.tableId case final id?) validateWorkspaceId(id);
  final parts = [target.tableId ?? '', target.id];
  return {'role': 'system', 'content': '$_marker${parts.join("/")}'};
}

RecordTarget? selectedRecord(List<JsonObject> history) {
  final user = history.lastIndexWhere((m) => m['role'] == 'user');
  if (user < 1) return null;
  final message = history[user - 1];
  final content = message['content'];
  if (!isRecordContext(message) || content is! String) return null;
  final parts = content.substring(_marker.length).split('/');
  // Unknown or older markers stay read-only, even if explanatory copy changes.
  if (parts.length != 2 || parts.last.isEmpty) return noRecordSelected;
  return (id: parts.last, tableId: parts.first.isEmpty ? null : parts.first);
}
