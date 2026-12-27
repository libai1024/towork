import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
  ) {
    for context in connectionOptions.urlContexts {
      WidgetOpenTodayBridge.offer(context.url)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    let unhandled = URLContexts.filter { !WidgetOpenTodayBridge.offer($0.url) }
    if !unhandled.isEmpty {
      super.scene(scene, openURLContexts: unhandled)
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
