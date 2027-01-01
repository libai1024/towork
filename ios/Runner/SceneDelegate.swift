import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
  ) {
    for context in connectionOptions.urlContexts {
      // Only authenticated App Intents may enqueue a microphone request.
      WidgetOpenTodayBridge.offer(context.url)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    let unhandled = URLContexts.filter {
      !WidgetOpenTodayBridge.offer($0.url)
    }
    if !unhandled.isEmpty {
      super.scene(scene, openURLContexts: unhandled)
    }
  }
}

@MainActor
enum VoiceCaptureBridge {
  private static var channel: FlutterMethodChannel?

  static func bind(to messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "towork/ios-voice-shortcut-entry",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "takeVoiceCapture":
        result(VoiceCaptureLaunchCenter.take()?.toWire())
      case "acknowledgeVoiceCapture":
        if let args = call.arguments as? [String: Any],
           let requestId = args["requestId"] as? String {
          VoiceCaptureLaunchCenter.acknowledge(requestId)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
    VoiceCaptureLaunchCenter.onAvailable = {
      self.channel?.invokeMethod("voiceCaptureAvailable", arguments: nil)
    }
    if VoiceCaptureLaunchCenter.hasPending {
      channel.invokeMethod("voiceCaptureAvailable", arguments: nil)
    }
  }
}

enum WidgetOpenTodayBridge {
  private static var inbox = WidgetOpenTodayInbox()
  private static var channel: FlutterMethodChannel?

  static func bind(to messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "towork/ios-today-widget-entry", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "takeOpenToday" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(inbox.take())
    }
    self.channel = channel
  }

  @discardableResult
  static func offer(_ url: URL) -> Bool {
    guard inbox.offer(url) else { return false }
    // Dart installs its handler before draining the inbox once at startup.
    channel?.invokeMethod("openTodayAvailable", arguments: nil)
    return true
  }
}
