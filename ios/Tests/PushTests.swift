import AVFoundation
import XCTest

@testable import Cheers

@MainActor
private final class PushFixture {
  var allowed = true
  var offline = false
  var prompts = 0
  var registrations = 0
  var cancellations = 0
  var cleared = 0
  var writes = [(PushSettings, String?)]()
  var onWrite: (() -> Void)?
  let file = QueueFile(
    url: URL.temporaryDirectory.appending(path: UUID().uuidString + "/test.json"))
  let credentials = CredentialStore(service: "test-" + UUID().uuidString)
  lazy var push = PushNotifications(
    delivery: PushDelivery(
      authorize: { [unowned self] prompt in
        if prompt { self.prompts += 1 }
        return self.allowed
      },
      register: { [unowned self] in self.registrations += 1 },
      unregister: { [unowned self] in self.cancellations += 1 },
      clearAlerts: { [unowned self] in self.cleared += 1 },
      send: { [unowned self] _, settings, token in
        self.writes.append((settings, token))
        self.onWrite?()
        if self.offline { throw URLError(.notConnectedToInternet) }
      }))

  func install() throws -> Inbox {
    let device = SharedDevice(id: UUID().uuidString, name: "iPhone")
    try credentials.save(
      Pairing(
        connection: SharedConnection(endpoint: "https://example.test", token: "test"),
        device: device))
    try file.save(CachedInbox(snapshot: SharedSnapshot(revision: "1", device: device, items: [])))
    return restore()
  }

  func restore() -> Inbox {
    let inbox = Inbox(file: file, credentials: credentials)
    inbox.restore()
    push.attach(inbox)
    return inbox
  }

  func cleanup() {
    try? credentials.remove()
    try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
  }

  func enable(_ initial: PushSettings = PushSettings()) async {
    var settings = initial
    settings.mode = .attention
    push.update(settings)
    await push.waitForUpdates()
    push.registered(Data(repeating: 0xab, count: 32))
    await push.waitForUpdates()
  }
}

final class PushTests: XCTestCase {
  func testSourceMutesAreOptionalOnTheWireAndInLegacyCaches() throws {
    let legacy = Data(
      """
      {"mode":"all","sound":"silent","privatePreview":true,
       "sourceSounds":{"CI":"Clink"},"mutedDevices":[]}
      """.utf8)
    let decoder = JSONDecoder()
    let encoder = JSONEncoder()
    var settings = try decoder.decode(PushSettings.self, from: legacy)
    XCTAssertTrue(settings.mutedSources.isEmpty)
    settings.mutedSources = ["CI", "Build box"]
    let body = try encoder.encode(settings)
    XCTAssertEqual(try decoder.decode(PushSettings.self, from: body), settings)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    XCTAssertEqual(json["mutedSources"] as? [String], settings.mutedSources)
    settings.mutedSources.removeAll()
    let original = try JSONSerialization.jsonObject(with: legacy) as? NSDictionary
    XCTAssertEqual(
      try JSONSerialization.jsonObject(with: encoder.encode(settings)) as? NSDictionary, original)
  }

  func testAllBundledSoundsArePlayableAndUnderThirtySeconds() throws {
    let custom = PushSound.allCases.filter { $0 != .silent && $0 != .system }
    XCTAssertEqual(custom.count, 8)
    for sound in custom {
      let url = try XCTUnwrap(sound.file)
      let player = try AVAudioPlayer(contentsOf: url)
      XCTAssertTrue(player.duration > 0 && player.duration < 30)
    }
  }

  @MainActor
  func testDefaultsRegistrationAndRotation() async throws {
    let f = PushFixture()
    defer { f.cleanup() }
    let inbox = try f.install()
    await f.push.waitForUpdates()
    XCTAssertEqual(inbox.notifications.mode, .off)
    XCTAssertEqual(inbox.notifications.sound, .silent)
    XCTAssertTrue(inbox.notifications.privatePreview)
    XCTAssertEqual(f.prompts, 0)
    XCTAssertEqual(f.registrations, 0)
    XCTAssertTrue(f.writes.isEmpty)
    await f.enable()
    XCTAssertEqual(f.prompts, 1)
    XCTAssertEqual(f.registrations, 1)
    XCTAssertEqual(f.writes.first?.0.mode, .attention)
    XCTAssertEqual(f.writes.first?.1, String(repeating: "ab", count: 32))
    f.push.registered(Data(repeating: 0x03, count: 32))
    await f.push.waitForUpdates()
    XCTAssertEqual(f.writes.last?.1, String(repeating: "03", count: 32))
    XCTAssertEqual(f.prompts, 1)
  }

  @MainActor
  func testPrivacyChangeWinsOverInFlightWriteAndSettingsSurviveRelaunch() async throws {
    let f = PushFixture()
    defer { f.cleanup() }
    let inbox = try f.install()
    await f.enable()
    var settings = inbox.notifications
    settings.privatePreview = false
    settings.sourceSounds = ["CI": .clink, "aw": .silent]
    settings.mutedDevices = [UUID().uuidString]
    settings.mutedSources = ["CI"]
    f.onWrite = { [unowned f] in
      f.onWrite = nil
      settings.privatePreview = true
      f.push.update(settings)
    }
    f.push.update(settings)
    await f.push.waitForUpdates()
    XCTAssertEqual(f.writes.count, 3)
    XCTAssertEqual(f.writes.last?.0, settings)
    XCTAssertEqual(f.cleared, 1)
    let restarted = f.restore()
    await f.push.waitForUpdates()
    XCTAssertEqual(restarted.notifications, settings)
    XCTAssertEqual(f.prompts, 1)
    XCTAssertEqual(f.registrations, 2)
  }

  @MainActor
  func testPermissionRevocationWithdrawsRegistration() async throws {
    let f = PushFixture()
    defer { f.cleanup() }
    let inbox = try f.install()
    await f.enable()
    f.allowed = false
    f.push.attach(inbox)
    await f.push.waitForUpdates()
    XCTAssertEqual(f.push.status, .denied)
    XCTAssertEqual(f.writes.last?.0.mode, .off)
    XCTAssertNil(f.writes.last?.1)
    XCTAssertEqual(f.cancellations, 1)
    XCTAssertEqual(f.prompts, 1)
  }

  @MainActor
  func testOfflineOptOutIsRetriedBeforeDisconnect() async throws {
    let f = PushFixture()
    defer { f.cleanup() }
    let inbox = try f.install()
    await f.enable()
    f.offline = true
    await f.push.disconnect()
    XCTAssertNotNil(inbox.pairing)
    XCTAssertEqual(try f.file.load()?.notificationsPending, true)
    XCTAssertNil(f.writes.last?.1)
    XCTAssertEqual(f.writes.last?.0.mode, .off)
    f.offline = false
    let restarted = f.restore()
    await f.push.waitForUpdates()
    XCTAssertEqual(restarted.queue?.notificationsPending, false)
    let count = f.writes.count
    f.push.registered(Data(repeating: 0x04, count: 32))
    await f.push.waitForUpdates()
    XCTAssertEqual(f.writes.count, count)
    await f.push.disconnect()
    XCTAssertNil(restarted.pairing)
    XCTAssertNil(try f.credentials.load())
    XCTAssertNil(try f.file.load())
  }
}

extension PushTests {
  @MainActor
  func testSourceMuteWhileOffStaysLocalUntilOptInAndPreservesSound() async throws {
    let f = PushFixture()
    defer { f.cleanup() }
    let inbox = try f.install()
    var preferences = inbox.notifications
    preferences.sourceSounds["CI"] = .clink
    f.push.update(preferences)
    f.push.toggleMute("CI")
    await f.push.waitForUpdates()
    XCTAssertTrue(f.writes.isEmpty)
    XCTAssertEqual(f.prompts, 0)
    XCTAssertEqual(f.cancellations, 0)
    XCTAssertEqual(try f.file.load()?.notifications?.mutedSources, ["CI"])
    XCTAssertEqual(inbox.queue?.notificationsPending, false)
    await f.enable(inbox.notifications)
    XCTAssertEqual(f.writes.last?.0.mutedSources, ["CI"])
    f.push.toggleMute("CI")
    await f.push.waitForUpdates()
    XCTAssertEqual(f.writes.last?.0.mutedSources, [])
    XCTAssertEqual(f.writes.last?.0.sourceSounds["CI"], .clink)
  }
}
