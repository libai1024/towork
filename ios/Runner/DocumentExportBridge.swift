import Flutter
import UIKit

/// Keep the source in the app's export cache. Files chooses the destination
/// and copies the document before the Dart side removes its temporary batch.
final class DocumentExportBridge: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private weak var active: UIDocumentPickerViewController?
  private var reply: FlutterResult?

  func bind(to messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "towork/document-export", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "save" else { result(FlutterMethodNotImplemented); return }
        guard let self = self else {
          result(FlutterError(code: "export_unavailable", message: nil, details: nil))
          return
        }
        self.save(call.arguments, result: result)
      }
  }

  private func save(_ arguments: Any?, result: @escaping FlutterResult) {
    guard let args = arguments as? [String: String],
          let batch = args["batch"], let name = args["name"],
          batch.range(of: #"^item_[A-Za-z0-9_-]{1,64}\z"#, options: .regularExpression) != nil,
          !name.hasPrefix("."), !name.contains("/"), !name.contains("\\"),
          name.rangeOfCharacter(from: .controlCharacters) == nil,
          ["json", "csv", "md", "png", "pdf", "zip"].contains((name as NSString).pathExtension),
          let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    else {
      result(FlutterError(code: "export_invalid", message: nil, details: nil))
      return
    }
    let file = cache.resolvingSymlinksInPath()
      .appendingPathComponent("towork-exports", isDirectory: true)
      .appendingPathComponent(batch, isDirectory: true)
      .appendingPathComponent(name, isDirectory: false)
    guard file.resolvingSymlinksInPath().path == file.path,
          (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    else {
      result(FlutterError(code: "export_missing", message: nil, details: nil))
      return
    }
    guard reply == nil,
          let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
          let parent = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController,
          parent.presentedViewController == nil, !parent.isBeingDismissed
    else {
      result(FlutterError(code: "export_unavailable", message: nil, details: nil))
      return
    }
    let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    reply = result
    active = picker
    picker.delegate = self
    picker.presentationController?.delegate = self
    parent.present(picker, animated: true)
  }

  private func finish(_ picker: UIViewController, saved: Bool) {
    guard picker === active else { return }
    let result = reply
    active = nil
    reply = nil
    result?(saved)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finish(controller, saved: !urls.isEmpty)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(controller, saved: false)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finish(presentationController.presentedViewController, saved: false)
  }
}
