import SwiftUI

protocol InboxTransport {
  func fetch(revision: String?) async throws -> SharedSnapshot?
  func send(_ changes: [SharedChange]) async throws
  func question(_ command: QuestionRequest) async throws -> QuestionResult
  func createInvite(name: String) async throws -> PairingCode
}
extension SharedAPI: InboxTransport {}

@MainActor
final class Inbox: ObservableObject {
  @Published private(set) var pairing: Pairing?
  @Published private(set) var queue: CachedInbox?
  @Published private(set) var syncing = false
  @Published private(set) var lastSync: Date?
  @Published var error: String?
  @Published private(set) var restoreFailed = false
  @Published var path: [String] = []

  private let credentials: CredentialStore
  private let makeClient: (SharedConnection) throws -> InboxTransport
  private let file: QueueFile
  private var api: InboxTransport?
  private var refreshAfterSync = false
  var items: [SharedItem] { queue?.visible ?? [] }
  var dismissedIDs: Set<String> { queue?.dismissedIDs ?? [] }
  var pending: Int { queue?.pending.count ?? 0 }
  var notifications: PushSettings { queue?.notifications ?? PushSettings() }

  func storeNotifications(_ settings: PushSettings, pending: Bool) throws {
    guard var cache = queue else { throw CocoaError(.fileNoSuchFile) }
    cache.notifications = settings
    cache.notificationsPending = pending
    try persist(cache)
  }

  init(
    file: QueueFile = QueueFile(), credentials: CredentialStore = CredentialStore(),
    makeClient: @escaping (SharedConnection) throws -> InboxTransport = SharedAPI.init
  ) {
    self.file = file
    self.credentials = credentials
    self.makeClient = makeClient
  }

  func restore() {
    guard pairing == nil else { return }
    do {
      guard let saved = try credentials.load() else { return }
      guard let cache = try file.load() else {
        try credentials.remove()
        return
      }
      guard saved.device.id == cache.snapshot.device.id else {
        throw CocoaError(.fileReadCorruptFile)
      }
      api = try makeClient(saved.connection)
      queue = cache
      pairing = saved
      restoreFailed = false
      error = nil
    } catch {
      restoreFailed = true
      self.error = "Couldn’t restore this inbox. \(error.localizedDescription)"
    }
  }

  func connect(_ connection: SharedConnection) async {
    guard !syncing, pairing == nil, !restoreFailed else { return }
    syncing = true
    error = nil
    defer { syncing = false }
    do {
      let client = try makeClient(connection)
      guard let snapshot = try await client.fetch(revision: nil) else {
        throw URLError(.badServerResponse)
      }
      let pairing = Pairing(connection: connection, device: snapshot.device)
      let cache = CachedInbox(snapshot: snapshot)
      try file.save(cache)
      do { try credentials.save(pairing) } catch {
        try? file.remove()
        throw error
      }
      queue = cache
      self.pairing = pairing
      api = client
      lastSync = .now
    } catch {
      self.error = error.localizedDescription
    }
  }

  func disconnect() {
    guard !syncing else { return }
    do {
      try file.remove()
      try credentials.remove()
      api = nil
      path = []
      pairing = nil
      queue = nil
      lastSync = nil
      restoreFailed = false
      error = nil
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func persist(_ cache: CachedInbox) throws {
    try file.save(cache)
    queue = cache
  }

  @discardableResult
  func setDismissed(_ dismissed: Bool, id: String) -> Bool {
    guard var cache = queue, dismissedIDs.contains(id) != dismissed,
      cache.visible.contains(where: { $0.id == id })
    else { return false }
    var ids = dismissedIDs
    if dismissed { ids.insert(id) } else { ids.remove(id) }
    cache.dismissedIDs = ids
    do {
      try persist(cache)
      return true
    } catch {
      self.error = "Couldn’t save your change. \(error.localizedDescription)"
      return false
    }
  }

  func edit(_ change: SharedChange) {
    guard var cache = queue else { return }
    cache.pending.append(change)
    do {
      try persist(cache)
      Task { await refresh() }
    } catch {
      self.error = "Couldn’t save your change. \(error.localizedDescription)"
    }
  }

  func reply(to id: String, answer: String) async throws -> QuestionResult {
    guard let api, let device = pairing?.device, items.contains(where: { $0.id == id && $0.question != nil })
    else { throw SharedAPIError("Question unavailable.") }
    let result = try await api.question(QuestionRequest(kind: "reply", id: id, answer: answer))
    if pairing?.device == device {
      if syncing { refreshAfterSync = true } else { Task { await refresh() } }
    }
    return result
  }

  func createInvite(name: String) async throws -> PairingCode {
    guard let api else { throw SharedAPIError("Connect to a server first.") }
    return try await api.createInvite(name: name)
  }

  func openAlert(_ id: String?) {
    guard pairing != nil else { return }
    if let id { path = [id] }
    // A request that started before this push may return an older snapshot.
    if syncing { refreshAfterSync = true } else { Task { await refresh() } }
  }

  // Send a stable prefix. Only retire acknowledged operations once the
  // matching server snapshot has been saved locally.
  func refresh() async {
    guard !syncing, let api, let start = queue else { return }
    syncing = true
    defer {
      syncing = false
      if refreshAfterSync {
        refreshAfterSync = false
        Task { await refresh() }
      }
    }
    do {
      let batch = Array(start.pending.prefix(100))
      if !batch.isEmpty { try await api.send(batch) }
      let incoming = try await api.fetch(revision: batch.isEmpty ? start.snapshot.revision : nil)
      if let incoming {
        guard var current = queue, incoming.device.id == start.snapshot.device.id
        else { throw URLError(.badServerResponse) }
        current.snapshot = incoming
        current.dismissedIDs?.formIntersection(incoming.items.lazy.map(\.id))
        current.pending.removeFirst(batch.count)
        try persist(current)
      } else if !batch.isEmpty {
        throw URLError(.badServerResponse)
      }
      error = nil
      lastSync = .now
      if pending > 0 { Task { await refresh() } }
    } catch {
      if !Task.isCancelled { self.error = error.localizedDescription }
    }
  }
}
