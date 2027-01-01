import 'package:drift/drift.dart';

class WorkspaceTrace extends QueryInterceptor {
  int sql = 0, decoded = 0;
  void reset() {
    sql = 0;
    decoded = 0;
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor e,
    String s,
    List<Object?> a,
  ) async {
    sql++;
    final rows = await e.runSelect(s, a);
    if (rows.isNotEmpty &&
        rows.first.containsKey('kind') &&
        rows.first.containsKey('payload')) {
      decoded += rows.length;
    }
    return rows;
  }

  @override
  Future<void> runCustom(QueryExecutor e, String s, List<Object?> a) {
    sql++;
    return e.runCustom(s, a);
  }

  @override
  Future<int> runInsert(QueryExecutor e, String s, List<Object?> a) {
    sql++;
    return e.runInsert(s, a);
  }

  @override
  Future<int> runUpdate(QueryExecutor e, String s, List<Object?> a) {
    sql++;
    return e.runUpdate(s, a);
  }

  @override
  Future<int> runDelete(QueryExecutor e, String s, List<Object?> a) {
    sql++;
    return e.runDelete(s, a);
  }
}
