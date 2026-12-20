import Foundation
import SQLite3

struct InboxError: LocalizedError, CustomStringConvertible {
  let description: String
  init(_ message: String) { description = message }
  var errorDescription: String? { description }
}

struct Entry: Codable, Identifiable, Equatable {
  var id = UUID().uuidString
  var date = Date()
  var source: String
  var title: String
  var message: String
  var subtitle: String?
  var thread: String?
  var replacement: String?
  var attention = false
  var read = false
  var pinned = false
  var progress: Int?
  var url: String?
  var reveal: String?
  var preview: String?
  var onClick: [String]?
  var project: String {
    if source == "aw", let separator = title.range(of: " · ") {
      return String(title[..<separator.lowerBound])
    }
    return thread ?? source
  }
  var needsAttention: Bool { attention && !read }
  var actionName: String? {
    if reveal != nil { return "Show in Finder" }
    if let onClick {
      if onClick.dropFirst().first == "focus", onClick.first?.hasSuffix("/aw") == true {
        return "Go to session"
      }
      return "Run " + ((onClick.first ?? "") as NSString).lastPathComponent
    }
    if let url { return url.hasPrefix("file:") ? "Open file" : "Open link" }
    return nil
  }
  func matches(_ text: String) -> Bool {
    text.isEmpty
      || [title, message, subtitle, source, thread].compactMap { $0 }
        .contains { $0.localizedCaseInsensitiveContains(text) }
  }
}

struct Preferences: Codable {
  var retention = 30
  var record = true
  var quiet = false
  var start = 22
  var end = 8
  var muted = Set<String>()
  var sounds = [String: String]()
  func silent(_ source: String, hour: Int = Calendar.current.component(.hour, from: Date())) -> Bool
  {
    if muted.contains(source) { return true }
    return quiet && (start < end ? (start..<end).contains(hour) : (hour >= start || hour < end))
  }
}

final class InboxStore {
  static let changed = Notification.Name("com.xorvo.cheers.historyChanged")
  static var directory: URL {
    if let dir = ProcessInfo.processInfo.environment["CHEERS_DATA_DIR"], dir.hasPrefix("/") {
      return URL(fileURLWithPath: dir, isDirectory: true)
    }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Application Support/Cheers")
  }

  private let db: OpaquePointer
  private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  init(directory: URL = InboxStore.directory) throws {
    let fm = FileManager.default
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    // macOS aliases /var and /tmp. Resolve parent symlinks before using NOFOLLOW.
    guard let parent = realpath(directory.path, nil) else {
      throw InboxError("Inbox directory is unavailable.")
    }
    defer { free(parent) }
    let file = String(cString: parent) + "/inbox.sqlite3"
    var handle: OpaquePointer?
    guard
      sqlite3_open_v2(
        file, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW, nil)
        == SQLITE_OK,
      let handle
    else {
      let reason = String(cString: sqlite3_errmsg(handle))
      sqlite3_close(handle)
      throw InboxError("Could not open the Cheers inbox. \(reason)")
    }
    db = handle
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
    sqlite3_busy_timeout(db, 3000)
    try query("PRAGMA secure_delete=ON")
    try query(
      "CREATE TABLE IF NOT EXISTS inbox (id TEXT PRIMARY KEY, slot TEXT UNIQUE, created REAL, saved INTEGER, data TEXT)"
    )
    try query("CREATE TABLE IF NOT EXISTS settings (id INTEGER PRIMARY KEY, data TEXT)")
  }
  deinit { sqlite3_close(db) }

  @discardableResult private func query(_ sql: String, _ args: [String?] = []) throws -> [Data] {
    var stmt: OpaquePointer?
    func failure() -> InboxError { InboxError(String(cString: sqlite3_errmsg(db))) }
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw failure() }
    defer { sqlite3_finalize(stmt) }
    for (offset, value) in args.enumerated() {
      let index = Int32(offset + 1)
      let result =
        value.map { sqlite3_bind_text(stmt, index, $0, -1, transient) }
        ?? sqlite3_bind_null(stmt, index)
      guard result == SQLITE_OK else { throw failure() }
    }
    var rows = [Data]()
    while true {
      switch sqlite3_step(stmt) {
      case SQLITE_DONE: return rows
      case SQLITE_ROW:
        if let p = sqlite3_column_text(stmt, 0) {
          rows.append(Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, 0))))
        }
      default: throw failure()
      }
    }
  }

  private func write(_ body: () throws -> Void) throws {
    try query("BEGIN IMMEDIATE")
    do {
      try body()
      try query("COMMIT")
    } catch {
      _ = try? query("ROLLBACK")
      throw error
    }
    DistributedNotificationCenter.default().post(name: Self.changed, object: nil)
  }

  private func encode<T: Encodable>(_ value: T) throws -> String {
    String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
  }

  func preferences() throws -> Preferences {
    guard let data = try query("SELECT data FROM settings WHERE id=1").first else {
      return Preferences()
    }
    return try JSONDecoder().decode(Preferences.self, from: data)
  }
  func setPreferences(_ prefs: Preferences) throws {
    try write {
      try query("INSERT OR REPLACE INTO settings VALUES(1,?)", [try encode(prefs)])
      try prune(prefs)
    }
  }
  private func prune(_ prefs: Preferences) throws {
    if prefs.retention > 0 {
      try query(
        "DELETE FROM inbox WHERE saved=0 AND created < ?",
        [String(Date().timeIntervalSince1970 - Double(prefs.retention) * 86400)])
    }
    try query(
      "DELETE FROM inbox WHERE id IN (SELECT id FROM inbox WHERE saved=0 ORDER BY created DESC LIMIT -1 OFFSET 2000)"
    )
  }

  func entries() throws -> [Entry] {
    let days = try preferences().retention
    let cutoff = days > 0 ? Date().timeIntervalSince1970 - Double(days) * 86400 : 0
    return try query(
      "SELECT data FROM inbox WHERE saved=1 OR created>=? ORDER BY created DESC", [String(cutoff)]
    )
    .map { try JSONDecoder().decode(Entry.self, from: $0) }
  }

  func insert(_ item: Entry, keepHistory: Bool = false) throws {
    try write {
      let prefs = try preferences()
      guard prefs.record else { throw InboxError("History is disabled in Cheers settings.") }
      let slot = keepHistory ? nil : try item.replacement.map { try encode([item.source, $0]) }
      try query(
        "INSERT OR REPLACE INTO inbox VALUES(?,?,?,?,?)",
        [item.id, slot, String(item.date.timeIntervalSince1970), "0", try encode(item)])
      try prune(prefs)
    }
  }

  func update(_ id: String? = nil, _ change: (inout Entry) -> Void) throws {
    try write {
      let rows = try query("SELECT data FROM inbox WHERE (? IS NULL OR id=?)", [id, id])
      if id != nil && rows.isEmpty {
        throw InboxError("This notification has expired or was replaced.")
      }
      for row in rows {
        var item = try JSONDecoder().decode(Entry.self, from: row)
        let before = item
        change(&item)
        if item == before { continue }
        // Keep a saved snapshot even when a later progress update reuses its banner ID.
        try query(
          "UPDATE inbox SET data=?, saved=?, slot=CASE WHEN ?='1' THEN NULL ELSE slot END WHERE id=?",
          [try encode(item), item.pinned ? "1" : "0", item.pinned ? "1" : "0", item.id])
      }
    }
  }

  func remove(id: String? = nil, days: Int = 0) throws {
    try write {
      if let id {
        try query("DELETE FROM inbox WHERE id=?", [id])
      } else {
        try query(
          "DELETE FROM inbox WHERE saved=0 AND created<=?",
          [String(Date().timeIntervalSince1970 - Double(days) * 86400)])
      }
    }
  }
}
