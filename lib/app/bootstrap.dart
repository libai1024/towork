import '../data/services/input_preferences_service.dart';
import 'workspace_state.dart';

class InputPreferenceBootstrap {
  const InputPreferenceBootstrap(this.mode, {this.error, this.stackTrace});
  final ChatInputMode mode;
  final Object? error;
  final StackTrace? stackTrace;
}

/// A failed local read must not prevent the entire application from starting.
Future<InputPreferenceBootstrap> loadInputPreference(
  InputPreferencesService preferences,
) async {
  try {
    final stored = await preferences.read();
    return InputPreferenceBootstrap(
      stored == ChatInputMode.keyboard.name
          ? ChatInputMode.keyboard
          : ChatInputMode.voice,
    );
  } catch (error, stackTrace) {
    return InputPreferenceBootstrap(
      ChatInputMode.voice,
      error: error,
      stackTrace: stackTrace,
    );
  }
}
