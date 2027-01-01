import AppIntents
import Flutter
import UIKit
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {

  func testWidgetTodayInboxDrainsOnceAndAcceptsAnotherTap() {
    var inbox = WidgetOpenTodayInbox()
    XCTAssertFalse(inbox.take())
    XCTAssertTrue(inbox.offer(WidgetOpenTodayURL.location))
    XCTAssertTrue(inbox.offer(WidgetOpenTodayURL.location))
    XCTAssertTrue(inbox.take())
    XCTAssertFalse(inbox.take())
    XCTAssertTrue(inbox.offer(WidgetOpenTodayURL.location))
    XCTAssertTrue(inbox.take())
  }

  func testWidgetTodayInboxRejectsOtherURLs() throws {
    var inbox = WidgetOpenTodayInbox()
    for invalid in ["https://today", "towork-widget://unknown", "towork-widget://today?task=1", "towork-widget://today#section", "towork-widget://today/other", "towork-widget://voice-capture?id=req_1&source=ios_app_intent"] {
      XCTAssertFalse(inbox.offer(try XCTUnwrap(URL(string: invalid))))
    }
    XCTAssertFalse(inbox.take())
  }

  @MainActor
  func testVoiceCaptureSystemIntentsEnqueueOneForegroundRequestEach() async throws {
    guard #available(iOS 16.0, *) else { throw XCTSkip("Requires App Intents") }
    // Intercept the availability signal so the test host cannot start recording.
    let previous = VoiceCaptureLaunchCenter.onAvailable
    var signals = 0
    VoiceCaptureLaunchCenter.onAvailable = { signals += 1 }
    defer {
      _ = VoiceCaptureLaunchCenter.take()
      VoiceCaptureLaunchCenter.onAvailable = previous
    }
    XCTAssertFalse(VoiceCaptureLaunchCenter.hasPending)
    XCTAssertTrue(VoiceCaptureAppIntent.openAppWhenRun)
    if #available(iOS 17.0, *) {
      XCTAssertEqual(ToWorkAppShortcuts.appShortcuts.count, 1)
    }
    _ = try await VoiceCaptureAppIntent().perform()
    let shortcut = try XCTUnwrap(VoiceCaptureLaunchCenter.take())
    XCTAssertEqual(shortcut.source, .iosAppIntent)
    XCTAssertNil(VoiceCaptureLaunchCenter.take())
    XCTAssertFalse(VoiceCaptureLaunchCenter.submit(
      source: .iosAppIntent, requestId: shortcut.requestId
    ))
    XCTAssertEqual(signals, 1)

    if #available(iOS 18.0, *) {
      XCTAssertTrue(ControlCenterVoiceCaptureIntent.openAppWhenRun)
      _ = try await ControlCenterVoiceCaptureIntent().perform()
      let control = try XCTUnwrap(VoiceCaptureLaunchCenter.take())
      XCTAssertEqual(control.source, .iosControlCenter)
      XCTAssertNotEqual(control.requestId, shortcut.requestId)
      XCTAssertNil(VoiceCaptureLaunchCenter.take())
      XCTAssertEqual(signals, 2)
    }
  }

  func testVoiceCaptureInboxDeduplicatesAndDrainsOnce() throws {
    var inbox = VoiceCaptureInbox()
    XCTAssertNil(inbox.take())

    let first = try XCTUnwrap(
      VoiceCaptureRequest(requestId: "ios_vc_1", source: .iosAppIntent, issuedAtMs: 1700000000000)
    )
    XCTAssertTrue(inbox.offer(first))
    // Duplicate delivery of the exact same request ID is ignored.
    XCTAssertFalse(inbox.offer(first))

    let drained = try XCTUnwrap(inbox.take())
    XCTAssertEqual(drained, first)
    XCTAssertNil(inbox.take())
    // Even after draining, re-offering the consumed request ID stays blocked.
    XCTAssertFalse(inbox.offer(first))

    let second = try XCTUnwrap(
      VoiceCaptureRequest(requestId: "ios_vc_2", source: .iosControlCenter, issuedAtMs: 1700000005000)
    )
    XCTAssertTrue(inbox.offer(second))
    XCTAssertEqual(inbox.take(), second)
  }

  func testVoiceCaptureInboxRejectsConsumedAndMalformedRequests() throws {
    var inbox = VoiceCaptureInbox()
    let consumed = try XCTUnwrap(
      VoiceCaptureRequest(requestId: "ios_vc_done", source: .iosAppIntent, consumed: true)
    )
    XCTAssertFalse(inbox.offer(consumed))
    XCTAssertNil(VoiceCaptureSource(rawValue: "unknown"))
    XCTAssertNil(VoiceCaptureRequest(requestId: "bad id", source: .iosAppIntent))
    XCTAssertNil(VoiceCaptureRequest(requestId: "req_1", source: .iosAppIntent, issuedAtMs: -1))
    XCTAssertNil(VoiceCaptureRequest(requestId: "   ", source: .iosAppIntent))
    XCTAssertNil(VoiceCaptureRequest(requestId: String(repeating: "a", count: 129), source: .iosAppIntent))
    XCTAssertNil(inbox.take())
  }

  func testVoiceCaptureInboxAcknowledgeClearsMatchingPendingRequest() throws {
    var inbox = VoiceCaptureInbox()
    let req = try XCTUnwrap(
      VoiceCaptureRequest(requestId: "ios_vc_ack", source: .iosControlCenter, issuedAtMs: 100)
    )
    XCTAssertTrue(inbox.offer(req))
    inbox.acknowledge("ios_vc_ack")
    XCTAssertFalse(inbox.hasPending)
    XCTAssertNil(inbox.take())
    XCTAssertFalse(inbox.offer(req))
  }

}
