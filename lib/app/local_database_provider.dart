import 'dart:io';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../data/backup/workspace_generations.dart';
import '../data/local/app_database.dart';

final workspaceConnectionProvider = FutureProvider<WorkspaceConnection>((
  ref,
) async {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  final directory = await getApplicationSupportDirectory();
  if (disposed) throw const WorkspaceBusy();
  final connection = WorkspaceConnection.open(directory);
  ref.onDispose(() => unawaited(connection.close()));
  return connection;
});

/// One application-owned connection shared by settings and business modules.
final localDatabaseProvider = FutureProvider<AppDatabase>((ref) async {
  final connection = await ref.watch(workspaceConnectionProvider.future);
  return connection.db;
});

class WorkspaceConnection {
  WorkspaceConnection.open(Directory root) : lease = WorkspaceLease.open(root) {
    try {
      db = AppDatabase.background(lease.active.database);
    } catch (_) {
      lease.close();
      rethrow;
    }
  }
  final WorkspaceLease lease;
  late final AppDatabase db;
  Future<void>? _closing;

  Future<void> close() => _closing ??= db.close().whenComplete(lease.close);
}
