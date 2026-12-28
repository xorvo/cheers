import XCTest

@testable import cheers

final class SharedStoreTests: XCTestCase {
  private let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  private let mac = SharedDevice(id: UUID().uuidString, name: "Laptop")
  private let phone = SharedDevice(id: UUID().uuidString, name: "Phone")
  private var sample: Entry {
    Entry(
      source: "Build", title: "Progress", message: "Done", replacement: "task",
      attention: true, progress: 100, url: "https://private.example", reveal: "/secret",
      preview: "/secret", onClick: ["/secret/bin"])
  }
  private var remote: SharedItem {
    SharedItem(
      id: UUID().uuidString, deviceID: phone.id, deviceName: phone.name,
      date: Date().timeIntervalSince1970, source: "Build", title: "Running", message: "Halfway",
      attention: true, read: false, pinned: false, replacement: "task", progress: 50)
  }
  private func snapshot(_ items: [SharedItem] = [], _ revision: String = "1") -> SharedSnapshot {
    SharedSnapshot(revision: revision, device: mac, items: items)
  }

  override func tearDown() { try? FileManager.default.removeItem(at: dir) }

  func testDismissalStaysLocalAcrossSyncAndExpiresWithItem() throws {
    let db = try InboxStore(directory: dir)
    var item = remote
    try db.connect(snapshot([item]))
    try db.setDismissed(true, id: item.id)
    XCTAssertTrue(try db.pending().isEmpty)
    XCTAssertTrue(try XCTUnwrap(db.entries().first).needsAttention)
    item.pinned = true
    try db.merge(snapshot([item], "2"))
    XCTAssertEqual(try InboxStore(directory: dir).dismissedIDs(), [item.id])
    XCTAssertTrue(try XCTUnwrap(db.entries().first).pinned)
    try db.setDismissed(false, id: item.id)
    XCTAssertTrue(try db.dismissedIDs().isEmpty)
    XCTAssertTrue(try db.pending().isEmpty)
    try db.setDismissed(true, id: item.id)
    try db.merge(snapshot([], "3"))
    XCTAssertTrue(try db.dismissedIDs().isEmpty)
  }

  func testPrivateRowsAndActions() throws {
    let db = try InboxStore(directory: dir)
    let old = sample
    try db.insert(old, keepHistory: true)
    let other = remote
    try db.connect(snapshot([other]))
    let privateItem = sample
    try db.insert(privateItem, localOnly: true)
    try db.update(old.id) { $0.read = true }
    try db.update(privateItem.id) { $0.pinned = true }
    XCTAssertTrue(try db.pending().isEmpty)

    let new = sample
    try db.insert(new)
    XCTAssertEqual(try db.entries().count, 4)
    let queued = try db.pending()
    XCTAssertEqual(queued.count, 1)
    XCTAssertFalse(
      String(decoding: try JSONEncoder().encode(queued), as: UTF8.self).contains("secret"))
    var echo = try XCTUnwrap(queued.first?.item)
    XCTAssertNil(echo.url)
    XCTAssertEqual(echo.replacement, "task")
    XCTAssertNil(echo.deviceID)
    echo.deviceID = mac.id
    echo.deviceName = mac.name
    echo.read = true
    echo.title = "Misleading replacement"
    try db.acknowledge(queued)
    try db.merge(snapshot([echo, other], "2"))
    let rows = try db.entries()
    let local = try XCTUnwrap(rows.first { $0.id == new.id })
    XCTAssertEqual(local.onClick, new.onClick)
    XCTAssertEqual(local.title, new.title)
    XCTAssertTrue(local.read)
    XCTAssertNil(rows.first { $0.id == other.id }?.actionName)
    XCTAssertEqual(try db.pendingCount(), 0)
    try db.merge(snapshot([], "3"))
    XCTAssertEqual(Set(try db.entries().map(\.id)), Set([old.id, privateItem.id]))
  }

  func testOnlyExplicitWebLinksTravel() throws {
    let url = "http://192.168.1.4:8080/?run=52&view=final"
    let db = try InboxStore(directory: dir)
    var linked = remote
    linked.url = url
    var untrusted = remote
    untrusted.url = "file:///etc/hosts"
    try db.connect(snapshot([linked, untrusted]))
    let entries = try db.entries()
    // Received links require a separate user gesture, never a row-click action.
    XCTAssertTrue(entries.allSatisfy { $0.actionName == nil })
    XCTAssertEqual(entries.compactMap(\.sharedLink), [url])
    let send = try Send.parse(["--link", url, "Ready"])
    let request = NotificationRequest(title: "Review", message: "Ready", sharedLink: send.link)
    try db.insert(request.entry)
    XCTAssertEqual(try db.pending().first?.item?.url, url)
    for invalid in ["file:///tmp", "https://user@example.org", "http://", "https://a/b c",
                    "http://example.org:65536", "https://a\\b", "mailto:user@example.org"] {
      XCTAssertThrowsError(try Send.parse(["--link", invalid, "Ready"]), invalid)
    }
    XCTAssertThrowsError(try Send.parse(["--link", url, "--open", url, "Ready"]))
  }

  func testLinkAuthorityIsSafeToQueue() {
    for host in ["10.0.0.999", "foo.123", "example.org:999999999999999999999999",
                 "%00.example.org", "foo.0x12", "example.org:+80", "0.0.0.012"] {
      XCTAssertNil(SharedWebLink.parse("http://\(host)/"), host)
    }
    for host in ["[::1]", "[2001:db8::1]:4321", "192.0.2.42", "example.org:443", "localhost"] {
      XCTAssertNotNil(SharedWebLink.parse("https://\(host)/?q=abc%20def"), host)
    }
  }

  func testConcurrentEditAndRetry() throws {
    let db = try InboxStore(directory: dir)
    let cli = try InboxStore(directory: dir)
    let other = remote
    try db.connect(snapshot([other]))
    XCTAssertEqual(try cli.revision(), "1")
    try cli.update(other.id) { $0.read = true }
    let batch = try db.pending()
    XCTAssertEqual(batch.count, 1)
    XCTAssertEqual(batch.first?.read, true)
    XCTAssertNil(batch.first?.pinned)
    XCTAssertEqual(try InboxStore(directory: dir).pending(), batch)
    try cli.update(other.id) { $0.pinned = true }
    try db.acknowledge(batch)
    try db.merge(snapshot([other], "2"))
    XCTAssertNil(try cli.revision())
    XCTAssertTrue(try db.entries()[0].read)
    XCTAssertTrue(try db.entries()[0].pinned)
    let edits = try db.pending()
    XCTAssertEqual(edits.count, 1)
    XCTAssertNil(edits.first?.read)
    XCTAssertEqual(edits.first?.pinned, true)
    try db.acknowledge(edits)
    try cli.remove(id: other.id)
    try db.merge(snapshot([other], "3"))
    XCTAssertTrue(try db.entries().isEmpty)
    XCTAssertEqual(try db.pending().first?.kind, "delete")
    try db.acknowledge(db.pending())
    try db.merge(snapshot([], "4"))
    XCTAssertEqual(try cli.revision(), "4")
  }

  func testDisconnectAndReconnect() throws {
    let db = try InboxStore(directory: dir)
    let other = remote
    try db.connect(snapshot([other]))
    let own = sample
    try db.insert(own, keepHistory: true)
    var echo = try XCTUnwrap(db.pending().first?.item)
    XCTAssertNil(echo.replacement)
    echo.deviceID = mac.id
    echo.deviceName = mac.name
    XCTAssertThrowsError(try db.disconnect())
    XCTAssertThrowsError(try db.connect(snapshot()))
    try db.acknowledge(db.pending())
    try db.disconnect()
    XCTAssertNil(try db.sharedDevice())
    XCTAssertEqual(try db.entries(), [own])
    try db.connect(snapshot([echo, other]))
    try db.update(own.id) { $0.read = true }
    XCTAssertEqual(try db.pendingCount(), 1)
    try db.disconnect(force: true)
    XCTAssertEqual(try db.pendingCount(), 0)
    XCTAssertEqual(try db.entries().first?.onClick, own.onClick)
  }

  func testRotatedDeviceCredentialsKeepLocalActions() throws {
    let db = try InboxStore(directory: dir)
    try db.connect(snapshot())
    let own = sample
    try db.insert(own)
    var echo = try XCTUnwrap(db.pending().first?.item)
    echo.deviceID = mac.id
    echo.deviceName = mac.name
    echo.read = true
    try db.acknowledge(db.pending())
    try db.disconnect()
    try db.connect(SharedSnapshot(revision: "2", device: phone, items: [echo]))
    XCTAssertTrue(try db.entries()[0].read)
    try db.disconnect()
    XCTAssertEqual(try db.entries().first?.onClick, own.onClick)
  }

  func testRetentionAndClear() throws {
    let db = try InboxStore(directory: dir)
    var stale = remote
    stale.date -= 40 * 86400
    var saved = remote
    saved.pinned = true
    let recent = remote
    try db.connect(snapshot([recent, stale, saved]))
    XCTAssertEqual(try db.entries().count, 2)
    XCTAssertTrue(try db.pending().isEmpty)
    try db.insert(sample, localOnly: true)
    try db.remove()
    XCTAssertEqual(try db.entries().map(\.id), [saved.id])
    XCTAssertEqual(try db.pending().compactMap(\.id), [recent.id])
    XCTAssertEqual(try db.pending().first?.ifUnsaved, true)
  }

  func testBatchLimitsAndOversize() throws {
    let db = try InboxStore(directory: dir)
    try db.connect(snapshot())
    var oversized = sample
    oversized.message = String(repeating: "Z", count: 65536)
    try db.insert(oversized, keepHistory: true)
    XCTAssertEqual(try db.pendingCount(), 0)
    XCTAssertNil(try db.entries()[0].deviceID)
    for _ in 0..<32 {
      var large = sample
      large.message = String(repeating: "A", count: 60000)
      try db.insert(large)
    }
    let batch = try db.pending()
    XCTAssertLessThan(batch.count, 32)
    XCTAssertLessThan(try JSONEncoder().encode(batch).count, 1_800_000)
    try db.acknowledge(batch)
    XCTAssertEqual(try db.pendingCount(), 32 - batch.count)
  }

  func testPinAndUnpinBetweenSyncs() throws {
    let db = try InboxStore(directory: dir)
    try db.connect(snapshot())
    try db.insert(sample)
    var echo = try XCTUnwrap(db.pending().first?.item)
    echo.deviceID = mac.id
    echo.deviceName = mac.name
    echo.replacement = nil
    try db.acknowledge(db.pending())
    try db.merge(snapshot([echo], "2"))
    try db.insert(sample)
    XCTAssertEqual(try db.entries().count, 2)
    try db.insert(sample)
    XCTAssertEqual(try db.entries().count, 2)
  }

  func testInvalidSnapshotRollsBack() throws {
    let db = try InboxStore(directory: dir)
    let other = remote
    XCTAssertThrowsError(try db.connect(snapshot([other, other])))
    XCTAssertNil(try db.sharedDevice())
    XCTAssertTrue(try db.entries().isEmpty)
    try db.connect(snapshot([other]))
    var wrong = other
    wrong.deviceID = mac.id
    XCTAssertThrowsError(try db.merge(snapshot([wrong], "2")))
    XCTAssertEqual(try db.revision(), "1")
    XCTAssertEqual(try db.entries().first?.deviceID, phone.id)
  }
}

extension SharedStoreTests {
  func testQuestionChangesIndependentlyOfReadState() throws {
    let db = try InboxStore(directory: dir)
    var item = remote
    let expires = Date.now.timeIntervalSince1970 + 300
    item.question = SharedQuestion(choices: ["Yes", "No"], expires: expires, answered: false, cancelled: false)
    try db.connect(snapshot([item]))
    XCTAssertEqual(try db.entries().first?.question?.historyLabel, "Yes / No")
    item.read = true
    try db.merge(snapshot([item], "2"))
    XCTAssertEqual(try db.entries().first?.question?.answered, false)
    item.question = SharedQuestion(choices: ["Yes", "No"], expires: expires, answered: true, cancelled: false)
    try db.merge(snapshot([item], "3"))
    XCTAssertEqual(try db.entries().first?.question?.historyLabel, "Answered")
    XCTAssertTrue(try db.pending().isEmpty)
  }
}
