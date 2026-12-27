import XCTest

@testable import Cheers

final class InboxTests: XCTestCase {
  let row = SharedItem(
    id: UUID().uuidString, deviceID: UUID().uuidString, deviceName: "Build box",
    date: 1_701_000_000, source: "CI", title: "Tests", message: "Failed",
    attention: true, read: false, pinned: false)
  let device = SharedDevice(id: UUID().uuidString, name: "Phone")

  func testOfflineEditsSurviveRestart() throws {
    let directory = URL.temporaryDirectory.appending(
      path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = QueueFile(url: directory.appending(path: "test.json"))
    let incoming = SharedSnapshot(revision: "1", device: device, items: [row])
    var queue = CachedInbox(snapshot: incoming)
    XCTAssertTrue(InboxFilter.attention.includes(row))
    queue.pending.append(SharedChange(kind: "patch", id: row.id, read: true))
    queue.pending.append(SharedChange(kind: "patch", id: row.id, pinned: true))
    try file.save(queue)
    let restored = try XCTUnwrap(file.load())
    XCTAssertEqual(restored.pending, queue.pending)
    let edited = try XCTUnwrap(restored.visible.first)
    XCTAssertFalse(InboxFilter.attention.includes(edited))
    XCTAssertFalse(InboxFilter.unread.includes(edited))
    XCTAssertTrue(InboxFilter.saved.includes(edited))
    try file.remove()
    XCTAssertNil(try file.load())
  }

  func testOfflineDeleteAndReplacement() {
    var replacement = row
    replacement.id = UUID().uuidString
    let snapshot = SharedSnapshot(revision: "2", device: device, items: [replacement, row])
    var queue = CachedInbox(snapshot: snapshot)
    queue.pending.append(SharedChange(kind: "delete", id: row.id))
    XCTAssertEqual(queue.visible, [replacement])
    queue.snapshot.items = [replacement]
    queue.pending.append(SharedChange(kind: "patch", id: row.id, read: true))
    XCTAssertEqual(queue.visible, [replacement])
  }
}

private actor TestServer: InboxTransport {
  var snapshot: SharedSnapshot
  var sent: [SharedChange] = []
  var failOnce = true
  init(_ snapshot: SharedSnapshot) { self.snapshot = snapshot }
  func fetch(revision: String?) async throws -> SharedSnapshot? {
    revision == snapshot.revision ? nil : snapshot
  }
  func send(_ changes: [SharedChange]) async throws {
    sent += changes
    snapshot.items[0].read = true
    snapshot.revision = "2"
    if failOnce {
      failOnce = false
      throw URLError(.networkConnectionLost)
    }
  }
}

extension InboxTests {
  @MainActor
  func testRetryAfterLostAcknowledgment() async throws {
    let directory = URL.temporaryDirectory.appending(
      path: UUID().uuidString, directoryHint: .isDirectory)
    let file = QueueFile(url: directory.appending(path: "test.json"))
    let credentials = CredentialStore(service: "test-" + UUID().uuidString)
    defer {
      try? FileManager.default.removeItem(at: directory)
      try? credentials.remove()
    }
    let server = TestServer(SharedSnapshot(revision: "1", device: device, items: [row]))
    let app = Inbox(file: file, credentials: credentials) { _ in server }
    await app.connect(SharedConnection(endpoint: "https://example.test", token: "test"))
    XCTAssertNil(app.error)
    let op = SharedChange(kind: "patch", id: row.id, read: true)
    app.edit(op)
    await app.refresh()
    XCTAssertNotNil(app.error)
    XCTAssertEqual(app.pending, 1)
    XCTAssertEqual(app.items.first?.read, true)

    let reopened = Inbox(file: file, credentials: credentials) { _ in server }
    reopened.restore()
    XCTAssertEqual(reopened.pending, 1)
    await reopened.refresh()
    XCTAssertNil(reopened.error)
    XCTAssertEqual(reopened.pending, 0)
    let attempts = await server.sent
    XCTAssertEqual(attempts, [op, op])
    reopened.disconnect()
    XCTAssertNil(try file.load())
    XCTAssertNil(try credentials.load())
  }
}
