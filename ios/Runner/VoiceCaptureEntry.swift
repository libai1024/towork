import AppIntents
import Foundation

enum VoiceCaptureSource: String, Equatable, Sendable {
  case iosAppIntent = "ios_app_intent"
  case iosControlCenter = "ios_control_center"
}

struct VoiceCaptureRequest: Equatable, Sendable {
  static let maxRequestIdLength = 128

  let requestId: String
  let source: VoiceCaptureSource
  let issuedAtMs: Int64
  let consumed: Bool

  init?(
    requestId: String,
    source: VoiceCaptureSource,
    issuedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
    consumed: Bool = false
  ) {
    let trimmed = requestId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard Self.isValidRequestId(trimmed), issuedAtMs >= 0 else { return nil }
    self.requestId = trimmed
    self.source = source
    self.issuedAtMs = issuedAtMs
    self.consumed = consumed
  }

  static func isValidRequestId(_ value: String) -> Bool {
    guard !value.isEmpty, value.utf8.count <= maxRequestIdLength else { return false }
    for scalar in value.unicodeScalars {
      let valid =
        (scalar.value >= 0x30 && scalar.value <= 0x39)
        || (scalar.value >= 0x41 && scalar.value <= 0x5A)
        || (scalar.value >= 0x61 && scalar.value <= 0x7A)
        || scalar == "." || scalar == "_" || scalar == ":" || scalar == "-"
      if !valid { return false }
    }
    return true
  }

  func toWire() -> [String: Any] {
    [
      "requestId": requestId,
      "source": source.rawValue,
      "issuedAtMs": issuedAtMs,
      "consumed": consumed,
    ]
  }
}

/// Main-thread deduplicating inbox for iOS voice shortcut launches.
struct VoiceCaptureInbox {
  static let maxHistory = 128

  private var pending: VoiceCaptureRequest?
  private var seenOrder: [String] = []
  private var seenIds: Set<String> = []

  var hasPending: Bool { pending != nil }

  @discardableResult
  mutating func offer(_ request: VoiceCaptureRequest) -> Bool {
    guard !request.consumed, !seenIds.contains(request.requestId) else {
      return false
    }
    remember(request.requestId)
    pending = request
    return true
  }

  mutating func take() -> VoiceCaptureRequest? {
    let current = pending
    pending = nil
    return current
  }

  mutating func acknowledge(_ requestId: String) {
    let trimmed = requestId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard VoiceCaptureRequest.isValidRequestId(trimmed) else { return }
    remember(trimmed)
    if pending?.requestId == trimmed {
      pending = nil
    }
  }

  private mutating func remember(_ id: String) {
    if seenIds.contains(id) {
      seenOrder.removeAll { $0 == id }
    } else {
      seenIds.insert(id)
    }
    seenOrder.append(id)
    while seenOrder.count > Self.maxHistory {
      let evicted = seenOrder.removeFirst()
      seenIds.remove(evicted)
    }
  }
}

@MainActor
enum VoiceCaptureLaunchCenter {
  private static var inbox = VoiceCaptureInbox()
  static var onAvailable: (() -> Void)?

  static var hasPending: Bool { inbox.hasPending }

  @discardableResult
  static func submit(
    source: VoiceCaptureSource,
    requestId: String = "ios_vc_\(UUID().uuidString.lowercased())",
    issuedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
  ) -> Bool {
    guard let request = VoiceCaptureRequest(
      requestId: requestId,
      source: source,
      issuedAtMs: issuedAtMs
    ), inbox.offer(request) else {
      return false
    }
    onAvailable?()
    return true
  }

  static func take() -> VoiceCaptureRequest? {
    inbox.take()
  }

  static func acknowledge(_ requestId: String) {
    inbox.acknowledge(requestId)
  }
}

/// Shared between `Runner` and `ToWorkTodayWidget` so Control Center, Lock Screen
/// controls, and Action Button Controls on iOS 18+ unlock the device, bring
/// `Runner` to the interactive foreground, and enqueue one deduplicated capture.
@available(iOS 18.0, *)
struct ControlCenterVoiceCaptureIntent: AppIntent {
  static var title: LocalizedStringResource = "control.voiceCapture.title"
  static var description = IntentDescription("control.voiceCapture.description")
  static var openAppWhenRun: Bool = true
  static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

  init() {}

  func perform() async throws -> some IntentResult {
    await MainActor.run {
      _ = VoiceCaptureLaunchCenter.submit(source: .iosControlCenter)
    }
    return .result()
  }
}
