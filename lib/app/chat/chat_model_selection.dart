import '../../domain/settings/app_preferences.dart';
import '../../domain/settings/model_account_service.dart';
import '../../domain/settings/model_accounts.dart';
import '../app_preferences_provider.dart';

/// Signals that selecting a model failed and automatic routing could not be
/// restored. The UI must expose the remaining manual-routing state.
class ModelSelectionRestoreFailure implements Exception {}

/// Commit the manual preference and activation together for all engines.
Future<void> selectChatModel({
  required ModelAccountService accounts,
  required AppPreferencesController preferences,
  required String accountId,
  ModelAccountsSnapshot? expected,
  String? model,
}) async {
  if (preferences.store() != null) {
    await preferences.selectManual(
      (version) => accounts.selectManual(
        accountId,
        preferenceVersion: version,
        model: model,
        expected: expected,
      ),
    );
    return;
  }
  // In-memory sessions have no shared transaction or peer engine.
  final before = await preferences.refresh();
  final disabled = before.autoRoute
      ? await preferences.save({
          'auto_route': false,
        }, expectedVersion: before.version)
      : before;
  try {
    await accounts.activate(accountId, model: model, expected: expected);
  } catch (_) {
    if (before.autoRoute) {
      try {
        await preferences.save({
          'auto_route': true,
        }, expectedVersion: disabled.version);
      } on PreferenceFailure catch (error) {
        // A newer preference edit belongs to its caller. Leave it untouched.
        if (error.code != PreferenceFailureCode.conflict) {
          throw ModelSelectionRestoreFailure();
        }
      } catch (_) {
        throw ModelSelectionRestoreFailure();
      }
    }
    rethrow;
  }
}
