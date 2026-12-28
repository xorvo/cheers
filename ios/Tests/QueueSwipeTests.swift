import XCTest

@testable import Cheers

final class QueueSwipeTests: XCTestCase {
  private func layout(_ side: QueueSwipe.Side? = nil) -> QueueSwipe {
    QueueSwipe(width: 390, action: 86, initial: side)
  }

  func testShortDragRevealsAndLongDragCommitsOnlyOnTheLeadingSide() {
    let row = layout()
    XCTAssertEqual(row.release(20, velocity: 0), .close)
    XCTAssertEqual(row.release(70, velocity: 0), .reveal(.leading))
    XCTAssertEqual(row.release(row.threshold - 1, velocity: 1400), .reveal(.leading))
    XCTAssertEqual(row.release(row.threshold, velocity: 0), .commit)
    XCTAssertEqual(row.release(-300, velocity: -1400), .reveal(.trailing))
    XCTAssertEqual(row.offset(-500), -172)
  }

  func testClosingOptionsCannotDismissEvenWithAnOvershoot() {
    let row = layout(.trailing)
    XCTAssertEqual(row.offset(0), -172)
    XCTAssertEqual(row.release(480, velocity: 1900), .close)
    XCTAssertEqual(row.release(10, velocity: 0), .reveal(.trailing))
  }

  func testARevealedDismissButtonCanBeClosedOrPulledFarther() {
    let row = layout(.leading)
    XCTAssertEqual(row.offset(0), 86)
    XCTAssertEqual(row.release(-160, velocity: -1200), .close)
    XCTAssertEqual(row.release(10, velocity: 0), .reveal(.leading))
    XCTAssertEqual(row.release(100, velocity: 0), .commit)
  }

  func testFlickCanRevealButCannotCommitWithoutTravel() {
    let row = layout()
    XCTAssertEqual(row.release(-30, velocity: -1000), .reveal(.trailing))
    XCTAssertEqual(row.release(30, velocity: 1000), .reveal(.leading))
    XCTAssertEqual(row.release(0, velocity: 1000), .close)
  }

  func testLargeTextLeavesRoomToRevealBeforeCommitting() {
    let row = QueueSwipe(width: 390, action: 132, initial: nil)
    XCTAssertEqual(row.threshold, 198)
    XCTAssertEqual(row.release(150, velocity: 0), .reveal(.leading))
    XCTAssertEqual(row.release(198, velocity: 0), .commit)
    XCTAssertEqual(row.offset(-390), -264)
  }
}
