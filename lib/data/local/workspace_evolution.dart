import 'app_database.dart';
import 'activity_schema.dart';
import 'capture_schema.dart';
import 'local_text_search.dart';
import 'todo_history.dart';
import 'memory_review_schema.dart';

const currentWorkspaceSchema = 20;

/// Invoked for both a new database and an upgrade inside the version lock.
Future<void> installWorkspaceExtensions(AppDatabase db, int version) async {
  if (version < 15) await installTodoHistory(db);
  if (version >= 15) {
    await db.customStatement(
      'INSERT OR IGNORE INTO todo_history_meta VALUES(1,0)',
    );
  }
  if (version < 16) await installLocalSearch(db);
  if (version < 17) await installCaptureSchema(db);
  if (version < 18) {
    await installMemoryReviewSchema(db);
    await installReviewInvalidation(db);
  }
  if (version < 19) await installActivitySchema(db, backfill: false);
}
