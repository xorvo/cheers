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
  func question(_ command: QuestionRequest) async throws -> QuestionResult {
    guard let id = command.id, command.kind == "reply", command.answer == "Yes" else {
      throw URLError(.badServerResponse)
    }
    if failOnce {
      failOnce = false
      throw URLError(.notConnectedToInternet)
    }
    return QuestionResult(id: id, state: .answered, accepted: true, answer: nil)
  }
  func createInvite(name: String) async throws -> PairingCode {
    PairingCode(
      name: name, endpoint: "https://example.test", pin: "",
      invite: String(repeating: "a", count: 43), expires: Date.now.timeIntervalSince1970 + 300)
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

extension InboxTests {
  func testActiveFilterCountsReadRowsAndUsesDeviceIDs() {
    var other = row
    other.id = "other"
    other.deviceID = "same-name-different-id"
    other.read = true
    var hidden = row
    hidden.id = "hidden"
    hidden.source = "ci"
    let items = [row, other, hidden]
    let dismissed: Set = [hidden.id]
    let active = InboxFilter.all.rows(in: items, dismissed: dismissed)
    let choices = FilterChoices(active: active)
    XCTAssertEqual(choices.all.count, 2)
    XCTAssertEqual(choices.devices.map(\.count), [1, 1])
    XCTAssertEqual(choices.sources.map(\.count), [2])
    XCTAssertEqual(choices.sources.first?.id, .source("CI"))
    XCTAssertEqual(InboxFilter.device(id: other.deviceID!, name: "Build box")
      .rows(in: items, dismissed: dismissed), [other])
    XCTAssertEqual(InboxFilter.dismissed.rows(in: items, dismissed: dismissed), [hidden])
    XCTAssertEqual(InboxFilter.source("CI").rows(in: items, dismissed: []), [row, other])
    XCTAssertEqual(InboxFilter.all.rows(in: items, dismissed: dismissed, query: "failed"), active)
    XCTAssertEqual(InboxFilter.unread.rows(in: items, dismissed: dismissed), [row])
  }

  func testSingleFilterCanBeEmptyAfterLastDismissal() {
    let selected = InboxFilter.source(row.source)
    XCTAssertTrue(selected.rows(in: [row], dismissed: [row.id]).isEmpty)
    XCTAssertEqual(selected.rows(in: [row], dismissed: []), [row])
  }
}

extension InboxTests {
  func testQueueHeadlineShowsTheMessageForDefaultCLITitles() {
    var item = row
    XCTAssertEqual(NotificationContent.headline(item), "Tests")
    for title in ["", "Cheers", "CI"] {
      item.title = title
      XCTAssertEqual(NotificationContent.headline(item), "Failed")
    }
  }
}

extension InboxTests {
  @MainActor
  func testReplyRequiresConfirmationAndNeverEntersOutbox() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let file = QueueFile(url: directory.appending(path: "test.json"))
    let credentials = CredentialStore(service: "test-" + UUID().uuidString)
    defer {
      try? file.remove()
      try? credentials.remove()
    }
    var item = row
    item.question = SharedQuestion(choices: ["Yes", "No"], expires: Date.now.timeIntervalSince1970 + 300,
      answered: false, cancelled: false)
    let server = TestServer(SharedSnapshot(revision: "1", device: device, items: [item]))
    let app = Inbox(file: file, credentials: credentials) { _ in server }
    await app.connect(SharedConnection(endpoint: "https://example.test", token: "test"))
    do {
      _ = try await app.reply(to: row.id, answer: "Yes")
      XCTFail("Offline reply should fail")
    } catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
    XCTAssertEqual(app.pending, 0)
    XCTAssertEqual(app.items.first?.question?.answered, false)
    let result = try await app.reply(to: row.id, answer: "Yes")
    XCTAssertEqual(result.accepted, true)
    XCTAssertEqual(app.pending, 0)
  }
}
