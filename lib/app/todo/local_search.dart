import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/local_text_search.dart';
import '../../data/local/workspace_command_store.dart';
import '../../data/local/workspace_model_codec.dart';
import '../../data/local/workspace_snapshot_reader.dart';
import '../../domain/models/todo.dart';
import '../local_workspace_session.dart';
import 'history.dart';

/// Resolve only the current page, without retaining historic rows in the
/// session. A concurrent edit invalidates both the hit and its excerpt.
final indexedTodosProvider = FutureProvider.autoDispose
    .family<List<Todo>, String>((ref, query) async {
      final session = ref.watch(localWorkspaceSessionProvider);
      final source = session?.store;
      if (session?.activeOnly != true ||
          source is! SqliteWorkspaceCommandStore ||
          query.trim().isEmpty) {
        return [];
      }
      ref.watch(historyRevisionProvider);
      final results = await LocalTextSearch(source.db)
          .search(query, kinds: {'todo'}, limit: 50);
      if (results.hits.isEmpty) return [];
      final found = await WorkspaceSnapshotReader(source.db)
          .todosById(results.hits.map((h) => h.id))
          .get();
      final rows = {
        for (final e in WorkspaceSnapshotReader.decode(found).todos) e.id: e,
      };
      return [
        for (final hit in results.hits)
          if (rows[hit.id] case final e? when e.version == hit.version)
            workspaceTodo(e),
      ];
    });
