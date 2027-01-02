import ArgumentParser
import Darwin
import Foundation

/// One sync at a time per profile, including overlapping menu and CLI processes.
/// The network never holds a database transaction or blocks a local send.
private final class CloudSession {
  private struct Pairing: Codable {
    let connection: SharedConnection
    let deviceID: String
  }
  let store: InboxStore
  private let lock: Int32
  private let credentials = InboxStore.directory.appendingPathComponent("connection.json")

  init() throws {
    store = try InboxStore()
    let path = InboxStore.directory.appendingPathComponent("sync.lock").path
    lock = open(path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard lock >= 0 else { throw InboxError("Cannot open the sync lock.") }
    guard flock(lock, LOCK_EX) == 0 else {
      close(lock)
      throw InboxError("Cannot lock the shared Inbox.")
    }
  }
  deinit { close(lock) }

  func connect(_ connection: SharedConnection) async throws -> SharedDevice {
    guard try store.sharedDevice() == nil else {
      throw InboxError("Already connected. Run cheers cloud disconnect before pairing again.")
    }
    guard let snapshot = try await SharedAPI(connection).fetch() else {
      throw InboxError("Missing initial snapshot.")
    }

    // CLI and ad-hoc signed menu helper use the same private, per-profile file.
    let tmp = credentials.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmp) }
    guard
      try FileManager.default.createFile(
        atPath: tmp.path,
        contents: JSONEncoder().encode(
          Pairing(connection: connection, deviceID: snapshot.device.id)),
        attributes: [.posixPermissions: 0o600]),
      rename(tmp.path, credentials.path) == 0
    else { throw InboxError("Cannot save the device credentials.") }
    do { try store.connect(snapshot) } catch {
      try? FileManager.default.removeItem(at: credentials)
      throw error
    }
    return snapshot.device
  }

  func disconnect(force: Bool) throws {
    try store.disconnect(force: force)
    if unlink(credentials.path) != 0 && errno != ENOENT {
      throw InboxError("Disconnected, but couldn't remove \(credentials.path).")
    }
  }

  func client() throws -> SharedAPI {
    guard let device = try store.sharedDevice() else {
      throw InboxError("No server configured. Run cheers cloud connect first.")
    }
    let pairing = try JSONDecoder().decode(Pairing.self, from: Data(contentsOf: credentials))
    guard pairing.deviceID == device.id else {
      throw InboxError("Stored credentials belong to a different Inbox. Reconnect this device.")
    }
    return try SharedAPI(pairing.connection)
  }

  func sync() async throws {
    let api = try client()
    // Keep each pass bounded even if a busy sender is writing continuously.
    var remaining = try store.pendingCount()
    while remaining > 0 {
      let batch = try store.pending()
      guard !batch.isEmpty else { throw InboxError("Cannot read queued changes.") }
      try await api.send(batch)
      try store.acknowledge(batch)
      remaining -= batch.count
    }
    if let snapshot = try await api.fetch(revision: store.revision()) {
      try store.merge(snapshot)
    }
  }
}

enum CloudSync {
  // Bridge the synchronous ArgumentParser entry point and the menu's utility queue.
  static func wait<T>(_ work: @escaping () async throws -> T) throws -> T {
    let done = DispatchSemaphore(value: 0)
    var result: Result<T, Error>!
    Task.detached {
      do { result = .success(try await work()) } catch { result = .failure(error) }
      done.signal()
    }
    done.wait()
    return try result.get()
  }

  static func connect(_ connection: SharedConnection) throws -> SharedDevice {
    try wait { try await CloudSession().connect(connection) }
  }

  static func disconnect(force: Bool = false) throws {
    try CloudSession().disconnect(force: force)
  }

  // Release the sync lock before waiting for input from another client.
  static func questionClient() throws -> SharedAPI {
    try CloudSession().client()
  }

  static func createInvite(name: String) async throws -> PairingCode {
    try await CloudSession().client().createInvite(name: name)
  }

  static func run() throws {
    try wait { try await CloudSession().sync() }
  }
}

struct Cloud: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Manage a private shared Inbox. Other devices arrive silently.",
    subcommands: [Connect.self, Pair.self, Status.self, Sync.self, Disconnect.self])

  struct Pair: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Show a single-use QR code to pair another device.")
    @Argument(help: "Name for the new device (1–100 characters).") var name: String
    @Flag(help: "Print the raw QR invitation JSON instead of terminal QR art.") var json = false

    func run() throws {
      let code = try CloudSync.wait { try await CloudSync.createInvite(name: name) }
      if json {
        print(code.qrPayload)
      } else {
        guard let art = PairingQR.terminalArt(for: code.qrPayload) else {
          throw InboxError("Could not render QR code.")
        }
        print(art)
        FileHandle.standardError.write(
          Data("Scan this code in Cheers on \(code.name). Single-use, expires in 5 minutes.\n".utf8))
      }
    }
  }

  struct Connect: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Pair with a server, sharing new history from now on.",
      discussion: """
        Pipe the pairing JSON into cheers cloud connect, or supply a server URL and
        pipe the device token on stdin. Never pass a token as a CLI argument.
        Existing history stays private. Use --local-only or --no-history for private sends.
        """)
    @Argument(help: "Server URL. Omit to read pairing JSON.") var endpoint: String?
    @Option(help: "SHA-256 certificate fingerprint for a private server.") var pin: String?

    func run() throws {
      guard isatty(STDIN_FILENO) == 0, let input = readLine() else {
        throw ValidationError("Pipe a device token or one line of pairing JSON to stdin.")
      }
      let connection: SharedConnection
      if let endpoint {
        connection = SharedConnection(endpoint: endpoint, token: input, pin: pin ?? "")
      } else {
        guard pin == nil,
          let parsed = try? JSONDecoder().decode(SharedConnection.self, from: Data(input.utf8))
        else { throw ValidationError("Expected pairing JSON containing endpoint, token and pin.") }
        connection = parsed
      }
      let device = try CloudSync.connect(connection)
      print(
        "Connected as \(device.name). New history will sync. Run cheers inbox --background for automatic sync."
      )
    }
  }

  struct Status: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Show the device identity and pending changes.")
    func run() throws {
      let store = try InboxStore()
      guard let device = try store.sharedDevice() else {
        print("Local only")
        return
      }
      print("\(device.name) (\(device.id)) · \(try store.pendingCount()) pending")
    }
  }

  struct Sync: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Send queued changes and refresh the Inbox now.")
    func run() throws {
      try CloudSync.run()
      try Status().run()
    }
  }

  struct Disconnect: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Forget credentials and remote items on this Mac.")
    @Flag(help: "Discard unsent changes.") var force = false
    func run() throws {
      try CloudSync.disconnect(force: force)
      print("Disconnected. Server history and other devices are unchanged.")
    }
  }
}
