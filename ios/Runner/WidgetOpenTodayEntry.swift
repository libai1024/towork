import Foundation

/// The widget supplies one fixed route, not a general URL-to-route adapter.
enum WidgetOpenTodayURL {
  static let location = URL(string: "towork-widget://today")!

  static func matches(_ url: URL) -> Bool {
    url.absoluteString == location.absoluteString
  }
}

/// Main-thread inbox. Identical requests coalesce until Flutter takes them.
struct WidgetOpenTodayInbox {
  private var pending = false

  @discardableResult
  mutating func offer(_ url: URL) -> Bool {
    guard WidgetOpenTodayURL.matches(url) else { return false }
    pending = true
    return true
  }

  mutating func take() -> Bool {
    let wasPending = pending
    pending = false
    return wasPending
  }
}
