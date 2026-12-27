import UIKit
import XCTest

final class IconTests: XCTestCase {
  func testCueAndSoftAssets() throws {
    XCTAssertNotNil(UIImage(named: "WelcomeMark"))
    for name in [
      "Attention", "Close", "Copy", "Dismiss", "Done", "Filter", "Inbox", "Link",
      "Mute", "Paired", "Read", "Restore", "Save", "Search", "Sync", "Unread",
    ] {
      let icon = try XCTUnwrap(UIImage(named: "Soft" + name), name)
      XCTAssertEqual(icon.size, CGSize(width: 24, height: 24), name)
      XCTAssertEqual(icon.renderingMode, .alwaysTemplate, name)
    }
  }
}
