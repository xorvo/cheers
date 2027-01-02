import XCTest

@testable import Cheers

private struct AlertServer: InboxTransport {
  func question(_ command: QuestionRequest) async throws -> QuestionResult {
    throw URLError(.unsupportedURL)
  }
  func createInvite(name: String) async throws -> PairingCode {
    throw URLError(.unsupportedURL)
  }
  var onFetch: @MainActor (String?) throws -> SharedSnapshot?
  func fetch(revision: String?) async throws -> SharedSnapshot? { try await onFetch(revision) }
  func send(_ changes: [SharedChange]) async throws { XCTFail("Unexpected write") }
}

final class AlertTests: XCTestCase {
  let item = SharedItem(
    id: UUID().uuidString.lowercased(), date: 1_701_000_000, source: "Agent", title: "Report",
    message: "Ready", attention: false, read: false, pinned: false)
  let device = SharedDevice(id: UUID().uuidString, name: "iPhone")
  let file = QueueFile(
    url: URL.temporaryDirectory.appending(path: UUID().uuidString + "/inbox.json"))
  let credentials = CredentialStore(service: "test-" + UUID().uuidString)

  override func tearDown() {
    try? credentials.remove()
    try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
    super.tearDown()
  }

  func testAttachedLinkAndLegacyURLsKeepTextAndDeduplicateDestinations() throws {
    var row = item
    let lan = "http://192.0.2.24:4321/?key=value"
    let site = "https://example.com/results?run=1&status=done#tests"
    row.url = site
    row.message = "🎉 Report\n\(lan)\nMore details (\(site))."
    let content = NotificationContent(row)
    XCTAssertEqual(content.links.map(\.absoluteString), [site, lan])
    XCTAssertEqual(String(content.message.characters), row.message)
    XCTAssertEqual(content.message.runs.compactMap { $0.link?.absoluteString }, [lan, site])
    XCTAssertEqual(
      NotificationContent.preview(row.message),
      "🎉 Report\n192.0.2.24\nMore details (example.com).")
    row.url = nil
    let legacy = NotificationContent(row)
    XCTAssertEqual(legacy.links.map(\.absoluteString), [lan, site])
  }

  func testNoLaunchTargetsFromUnsafeTextOrFields() {
    for text in [
      "file:///etc/passwd", "cheers://open", "mailto:test@example.com", "example.com",
      "https://user:pass@example.com", "javascript:alert(1)", "https:///path",
    ] {
      var row = item
      row.url = text
      row.message = text
      let content = NotificationContent(row)
      XCTAssertTrue(content.links.isEmpty, text)
      XCTAssertTrue(content.message.runs.allSatisfy { $0.link == nil }, text)
    }
  }

  @MainActor
  func testDismissAndUndoStayLocalAcrossOfflineRestart() async throws {
    let snapshot = SharedSnapshot(revision: "1", device: device, items: [item])
    let server = AlertServer { revision in
      guard revision == nil else { throw URLError(.notConnectedToInternet) }
      return snapshot
    }
    let inbox = Inbox(file: file, credentials: credentials) { _ in server }
    await inbox.connect(SharedConnection(endpoint: "https://example.test", token: "test"))
    await inbox.refresh()
    XCTAssertNotNil(inbox.error)
    XCTAssertTrue(inbox.setDismissed(true, id: item.id))
    XCTAssertFalse(inbox.setDismissed(true, id: item.id))
    XCTAssertEqual(inbox.items, [item])
    XCTAssertEqual(inbox.pending, 0)

    let restarted = Inbox(file: file, credentials: credentials) { _ in server }
    restarted.restore()
    XCTAssertEqual(restarted.dismissedIDs, [item.id])
    restarted.openAlert(item.id)
    XCTAssertEqual(restarted.path, [item.id])
    XCTAssertEqual(restarted.items, [item])
    XCTAssertTrue(restarted.setDismissed(false, id: item.id))
    let cache = try XCTUnwrap(file.load())
    XCTAssertEqual(cache.dismissedIDs, [])
    XCTAssertEqual(cache.snapshot, snapshot)
    XCTAssertTrue(cache.pending.isEmpty)
  }

  @MainActor
  func testDismissDuringRefreshSurvivesUntilReplacement() async throws {
    var next = SharedSnapshot(revision: "1", device: device, items: [item])
    weak var current: Inbox?
    let server = AlertServer { [item] revision in
      if revision == "1" {
        XCTAssertEqual(current?.setDismissed(true, id: item.id), true)
      }
      return next
    }
    let inbox = Inbox(file: file, credentials: credentials) { _ in server }
    current = inbox
    await inbox.connect(SharedConnection(endpoint: "https://example.test", token: "test"))
    next.revision = "2"
    next.items[0].read = true
    await inbox.refresh()
    XCTAssertEqual(inbox.dismissedIDs, [item.id])
    XCTAssertEqual(inbox.items, next.items)
    next.revision = "3"
    next.items[0].id = UUID().uuidString
    await inbox.refresh()
    XCTAssertTrue(inbox.dismissedIDs.isEmpty)
    XCTAssertEqual(try file.load()?.dismissedIDs, [])
    XCTAssertFalse(inbox.setDismissed(true, id: item.id))
    XCTAssertEqual(inbox.items, next.items)
  }

  @MainActor
  func testFailedDismissalDoesNotHideNotification() async throws {
    let snapshot = SharedSnapshot(revision: "1", device: device, items: [item])
    let server = AlertServer { _ in snapshot }
    let inbox = Inbox(file: file, credentials: credentials) { _ in server }
    await inbox.connect(SharedConnection(endpoint: "https://example.test", token: "test"))
    // A directory in place of the queue file forces an atomic write failure.
    try file.remove()
    try FileManager.default.createDirectory(at: file.url, withIntermediateDirectories: false)
    XCTAssertFalse(inbox.setDismissed(true, id: item.id))
    XCTAssertNotNil(inbox.error)
    XCTAssertTrue(inbox.dismissedIDs.isEmpty)
    XCTAssertEqual(inbox.items, [item])
    XCTAssertEqual(inbox.pending, 0)
  }

  @MainActor
  func testTapBeforeLaunchUsesExactCachedIDOfflineAndDisconnectClearsRoute() async throws {
    let push = PushNotifications()
    push.openAlert(["itemID": item.id, "url": "https://untrusted.example"])
    let snapshot = SharedSnapshot(revision: "1", device: device, items: [item])
    try file.save(CachedInbox(snapshot: snapshot))
    try credentials.save(
      Pairing(
        connection: SharedConnection(endpoint: "https://example.test", token: "test"),
        device: device))
    let server = AlertServer { _ in throw URLError(.notConnectedToInternet) }
    let inbox = Inbox(file: file, credentials: credentials) { _ in server }
    inbox.restore()
    push.attach(inbox)
    XCTAssertEqual(inbox.path, [item.id])
    XCTAssertNil(inbox.items.first?.url)
    XCTAssertFalse(InboxFilter.saved.includes(item))
    await inbox.refresh()
    XCTAssertNotNil(inbox.error)
    XCTAssertEqual(inbox.path, [item.id])
    inbox.path = []
    push.attach(inbox)
    XCTAssertEqual(inbox.path, [])
    push.openAlert(["itemID": "https://example.com"])
    XCTAssertEqual(inbox.path, [])
    push.openAlert(["itemID": item.id])
    XCTAssertEqual(inbox.path, [item.id])
    inbox.disconnect()
    XCTAssertEqual(inbox.path, [])
  }

  @MainActor
  func testTapDuringOlderFetchRefetchesAndReplacesOpenDetail() async throws {
    let push = PushNotifications()
    let empty = SharedSnapshot(revision: "1", device: device, items: [])
    let update = SharedSnapshot(revision: "2", device: device, items: [item])
    var requests = 0
    let server = AlertServer { [item] revision in
      requests += 1
      if requests == 1 { return empty }
      if requests == 2 {
        push.openAlert(["itemID": item.id])
        return nil
      }
      XCTAssertEqual(revision, "1")
      return update
    }
    let inbox = Inbox(file: file, credentials: credentials) { _ in server }
    await inbox.connect(SharedConnection(endpoint: "https://example.test", token: "test"))
    push.attach(inbox)
    inbox.path = [UUID().uuidString]
    await inbox.refresh()
    XCTAssertEqual(inbox.path, [item.id])
    for _ in 0..<100 where inbox.items.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertEqual(requests, 3)
    XCTAssertEqual(inbox.items, [item])
    XCTAssertEqual(inbox.path, [item.id])
  }
}
