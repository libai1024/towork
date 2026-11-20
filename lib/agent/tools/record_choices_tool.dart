import '../../domain/ai/agent_run.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/chat/chat_question.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../agent_tool_registry.dart';

class RecordChoicesTool implements AgentReadTool {
  const RecordChoicesTool();
  @override
  String get name => 'show_record_choices';
  @override
  JsonObject get schema => agentToolSchema(
    name,
    'Ask which existing todo the user means. Query todos first. Supply distinct real IDs and a short question in the user language. The app displays category, note and deadline locally. Call alone and wait for the user.',
    {
      'question': {'type': 'string', 'maxLength': 200},
      'todo_ids': {
        'type': 'array',
        'items': {'type': 'string'},
        'minItems': 2,
        'maxItems': 6,
        'uniqueItems': true,
      },
    },
    required: ['question', 'todo_ids'],
  );
  @override
  Object? call(JsonObject args, AgentToolContext context) {
    requireToolKeys(
      args,
      {'question', 'todo_ids'},
      required: {'question', 'todo_ids'},
    );
    final question = ChatQuestion.decode({
      'version': 1,
      'type': 'question',
      'record_kind': 'todo',
      'question': args['question'],
      'options': args['todo_ids'],
      'multiple': false,
    });
    if (question == null) throw const AgentFailure(AgentFailureCode.invalid);
    for (final id in question.options) {
      final todo = context.snapshot.find(WorkspaceEntityKind.todo, id);
      if (todo == null || todo.isDeleted) {
        return {'error': 'not_found', 'id': id};
      }
    }
    return {'ui': question.toJson(), 'status': 'awaiting_user_answer'};
  }
}
