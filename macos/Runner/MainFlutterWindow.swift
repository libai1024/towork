import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var consentGeneration = 0
  private var speech: SpeechBridge?
  private var originalTitleChrome: (NSAppearance?, NSColor, Bool)?
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(NSRect(x: windowFrame.origin.x, y: windowFrame.origin.y,
                         width: 1280, height: 840), display: true)
    self.minSize = NSSize(width: 760, height: 600)
    self.title = "ToWork"
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    FlutterMethodChannel(name: "towork/time-zone", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler { call, result in
        guard call.method == "current" else { result(FlutterMethodNotImplemented); return }
        result(TimeZone.autoupdatingCurrent.identifier)
      }
    FlutterMethodChannel(name: "towork/apple-distribution", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler { [weak self] call, result in
        guard let window = self else { result(false); return }
        window.handleStoreCall(call, result: result)
      }
    speech = SpeechBridge(messenger: flutterViewController.engine.binaryMessenger)
    FlutterMethodChannel(name: "towork/window-appearance", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "winterHome", let window = self else {
          result(FlutterMethodNotImplemented); return
        }
        if let legacy = call.arguments as? Bool {
          window.setWinterTitleChrome(legacy ? "dark" : nil)
        } else if call.arguments == nil || call.arguments is NSNull {
          window.setWinterTitleChrome(nil)
        } else if let scheme = call.arguments as? String, scheme == "dark" || scheme == "light" {
          window.setWinterTitleChrome(scheme)
        } else {
          result(FlutterMethodNotImplemented); return
        }
        result(nil)
      }

    FlutterMethodChannel(name: "towork/update", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler { call, result in
        guard call.method == "info" else { result(FlutterMethodNotImplemented); return }
        result([
          "versionName": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
          "versionCode": Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0,
          "supported": false,
        ])
      }

    super.awakeFromNib()
  }

  /// This affects only this window; keep the system appearance and the real
  /// window buttons. Restore all changed properties upon leaving the skin.
  private func setWinterTitleChrome(_ scheme: String?) {
    if let scheme = scheme {
      if originalTitleChrome == nil {
        originalTitleChrome = (appearance, backgroundColor ?? .windowBackgroundColor,
                               titlebarAppearsTransparent)
      }
      if scheme == "dark" {
        appearance = NSAppearance(named: .darkAqua)
        backgroundColor = NSColor(srgbRed: 32 / 255.0, green: 32 / 255.0,
                                  blue: 33 / 255.0, alpha: 1)
      } else {
        appearance = NSAppearance(named: .aqua)
        backgroundColor = NSColor(srgbRed: 253 / 255.0, green: 251 / 255.0,
                                  blue: 250 / 255.0, alpha: 1)
      }
      titlebarAppearsTransparent = true
    } else if let original = originalTitleChrome {
      appearance = original.0
      backgroundColor = original.1
      titlebarAppearsTransparent = original.2
      originalTitleChrome = nil
    }
  }

  private func handleStoreCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let defaults = UserDefaults.standard
    let permissionKey = "ToWork.AllowedAIOrigins.v1"
    switch call.method {
    case "isTestFlight":
      result(Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt")
    case "openPrivacyPolicy":
      result(NSWorkspace.shared.open(URL(string: "https://zhaozhaoyue.top/towork/privacy.html")!))
    case "resetModelConsent":
      consentGeneration += 1
      defaults.removeObject(forKey: permissionKey)
      result(nil)
    case "authorizeModel":
      guard let args = call.arguments as? [String: String],
            let origin = args["origin"], let provider = args["provider"] else { result(false); return }
      if defaults.stringArray(forKey: permissionKey)?.contains(origin) == true { result(true); return }
      guard attachedSheet == nil else { result(false); return }
      let language: String
      switch args["language"] {
      case "ja": language = "ja"
      case "en": language = "en"
      default: language = "zh-Hans"
      }
      let bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
      func copy(_ key: String) -> String { bundle.localizedString(forKey: key, value: nil, table: nil) }
      let alert = NSAlert()
      alert.messageText = String(format: copy("consentTitle"), provider)
      alert.informativeText = String(format: copy("consentBody"), origin)
      alert.addButton(withTitle: copy("deny"))
      alert.addButton(withTitle: copy("allow"))
      let generation = consentGeneration
      alert.beginSheetModal(for: self) { [weak self] response in
        let accepted = self?.consentGeneration == generation && response == .alertSecondButtonReturn
        if accepted {
          var allowed = Set(defaults.stringArray(forKey: permissionKey) ?? [])
          allowed.insert(origin)
          defaults.set(Array(allowed), forKey: permissionKey)
        }
        result(accepted)
      }
    default: result(FlutterMethodNotImplemented)
    }
  }
}
