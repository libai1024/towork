import AppIntents
import Foundation

/// Exposes "语音记一条" to Shortcuts (iOS 16+) and Action Button / Spotlight (iOS 17+).
/// Always requires authentication and opens ToWork into the foreground before
/// Dart verifies microphone permission and starts local offline capture.
@available(iOS 16.0, *)
struct VoiceCaptureAppIntent: AppIntent {
  static var title: LocalizedStringResource = "shortcut.voiceCapture.title"
  static var description = IntentDescription("shortcut.voiceCapture.description")
  static var openAppWhenRun: Bool = true
  static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

  init() {}

  func perform() async throws -> some IntentResult {
    await MainActor.run {
      _ = VoiceCaptureLaunchCenter.submit(source: .iosAppIntent)
    }
    return .result()
  }
}

@available(iOS 17.0, *)
struct ToWorkAppShortcuts: AppShortcutsProvider {
  static var shortcutTileColor: ShortcutTileColor { .navy }

  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: VoiceCaptureAppIntent(),
      phrases: [
        "Voice capture in \(.applicationName)",
        "Record a task in \(.applicationName)",
      ],
      shortTitle: "shortcut.voiceCapture.shortTitle",
      systemImageName: "mic.fill"
    )
  }
}
