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
    for invalid in ["https://today", "towork-widget://unknown", "towork-widget://today?task=1", "towork-widget://today#section", "towork-widget://today/other"] {
      XCTAssertFalse(inbox.offer(try XCTUnwrap(URL(string: invalid))))
    }
    XCTAssertFalse(inbox.take())
  }

}
