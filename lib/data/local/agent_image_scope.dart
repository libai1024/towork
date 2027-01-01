part of 'agent_tool_executor.dart';

extension _ImageScope on SqliteAgentToolExecutor {
  /// Validate the entire batch before looking up any workspace rows or
  /// running inline memory operations. Use the durable input, even on retry.
  Future<bool> _validateImageCalls(AgentRun persisted, Object? calls) async {
    final index = persisted.history.lastIndexWhere((m) => m['role'] == 'user');
    if (index < 0) return false;
    final id = persisted.history[index]['_towork_attachment_id'];
    final ImageToolScope scope;
    if (id == null) {
      if (!ImageToolScope.isClarification(persisted.history)) return false;
      scope = const ImageToolScope('');
    } else {
      final image = await (db.select(
        db.localAttachments,
      )..where((r) => r.inputId.equals(persisted.inputId))).getSingleOrNull();
      if (image == null || image.id != id || image.state != 'ready') {
        throw const AgentFailure(AgentFailureCode.invalid);
      }
      scope = ImageToolScope(image.tableId);
    }
    if (calls is! List || calls.length > TodoAgentTools.maxCallsPerBatch) {
      throw const AgentFailure(AgentFailureCode.invalid);
    }
    for (final raw in calls) {
      final function = raw is Map ? raw['function'] : null;
      if (function is! Map ||
          function['arguments'] is! String ||
          !scope.allows(function['name'])) {
        throw const AgentFailure(AgentFailureCode.invalid);
      }
      final args = jsonDecode(function['arguments'] as String);
      if (args is! JsonObject || !scope.accepts(function['name'], args)) {
        throw const AgentFailure(AgentFailureCode.invalid);
      }
    }
    return true;
  }
}
