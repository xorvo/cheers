import Foundation
import Security

struct Pairing: Codable {
  let connection: SharedConnection
  let device: SharedDevice
}

// Keep credentials on this phone only. A reinstall has no queue file, so it
// also starts a new pairing even if iOS retained the old Keychain item.
struct CredentialStore {
  private let query: [CFString: Any]

  init(service: String = "com.xorvo.cheers.inbox.ios") {
    query = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: "pairing",
    ]
  }

  private func check(_ status: OSStatus) throws {
    if status != errSecSuccess { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
  }

  func load() throws -> Pairing? {
    var request = query
    request[kSecReturnData] = true
    var data: CFTypeRef?
    let status = SecItemCopyMatching(request as CFDictionary, &data)
    if status == errSecItemNotFound { return nil }
    try check(status)
    guard let data = data as? Data else { throw CocoaError(.fileReadCorruptFile) }
    return try JSONDecoder().decode(Pairing.self, from: data)
  }

  func save(_ pairing: Pairing) throws {
    var item = query
    item[kSecValueData] = try JSONEncoder().encode(pairing)
    item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    try check(SecItemAdd(item as CFDictionary, nil))
  }

  func remove() throws {
    let status = SecItemDelete(query as CFDictionary)
    if status != errSecItemNotFound { try check(status) }
  }
}

struct CachedInbox: Codable {
  var snapshot: SharedSnapshot
  var pending: [SharedChange] = []
  // Optional so existing paired devices can read their cache after an upgrade.
  var notifications: PushSettings?
  var notificationsPending: Bool?
  // Local presentation only. Keep the original items available for undo and alert taps.
  var dismissedIDs: Set<String>?

  // Reapply edits made while a fetch was in flight, including unacknowledged
  // operations after a restart. Keep their original opIDs for safe retries.
  var visible: [SharedItem] {
    guard !pending.isEmpty else { return snapshot.items }
    let changes = Dictionary(grouping: pending, by: \.id)
    return snapshot.items.compactMap { original in
      var row = original
      for edit in changes[row.id] ?? [] {
        if edit.kind == "delete" { return nil }
        if let read = edit.read { row.read = read }
        if let pinned = edit.pinned { row.pinned = pinned }
      }
      return row
    }
  }
}

struct QueueFile {
  var url = URL.applicationSupportDirectory.appending(path: "SharedQueue/inbox.json")

  func save(_ queue: CachedInbox) throws {
    var folder = url.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try folder.setResourceValues(values)
    try JSONEncoder().encode(queue).write(to: url, options: [.atomic, .completeFileProtection])
  }

  func load() throws -> CachedInbox? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    return try JSONDecoder().decode(CachedInbox.self, from: Data(contentsOf: url))
  }

  func remove() throws {
    if FileManager.default.fileExists(atPath: url.path) {
      try FileManager.default.removeItem(at: url)
    }
  }
}
