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
  var sharedLink: String?
  var reveal: String?
  var preview: String?
  var onClick: [String]?
  var deviceID: String?
  var deviceName: String?
  var question: SharedQuestion?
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
      || [title, message, subtitle, source, thread, deviceName].compactMap { $0 }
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

// A preview can run beside the installed app with separate history and menu actions.
enum CheersProfile {
  static let preview = Bundle.main.bundleIdentifier?.hasPrefix("com.xorvo.cheers.preview") == true
  static let identifier = preview ? "com.xorvo.cheers.preview" : "com.xorvo.cheers"
}

final class InboxStore {
  static let changed = Notification.Name(CheersProfile.identifier + ".historyChanged")
  static var directory: URL {
    if let dir = ProcessInfo.processInfo.environment["CHEERS_DATA_DIR"], dir.hasPrefix("/") {
      return URL(fileURLWithPath: dir, isDirectory: true)
    }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      CheersProfile.preview
        ? "Library/Application Support/Cheers Preview" : "Library/Application Support/Cheers")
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
    try query("PRAGMA foreign_keys=ON")
    try query(
      "CREATE TABLE IF NOT EXISTS inbox (id TEXT PRIMARY KEY, slot TEXT UNIQUE, created REAL, saved INTEGER, data TEXT)"
    )
    try query("CREATE TABLE IF NOT EXISTS settings (id INTEGER PRIMARY KEY, data TEXT)")
    // Dismissal belongs to this Mac. Replacement, expiry and deletion retire the marker.
    try query(
      "CREATE TABLE IF NOT EXISTS dismissed (id TEXT PRIMARY KEY REFERENCES inbox(id) ON DELETE CASCADE)"
    )
    try query(
      "CREATE TABLE IF NOT EXISTS shared (id INTEGER PRIMARY KEY, device TEXT, revision TEXT)")
    try query(
      "CREATE TABLE IF NOT EXISTS outbox (seq INTEGER PRIMARY KEY, op TEXT UNIQUE, data TEXT)")
    try query(
      """
      CREATE TABLE IF NOT EXISTS detached (
        id TEXT PRIMARY KEY REFERENCES inbox(id) ON DELETE CASCADE, device TEXT NOT NULL)
      """)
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

  private func write(notify: Bool = true, _ body: () throws -> Void) throws {
    try query("BEGIN IMMEDIATE")
    do {
      try body()
      try query("COMMIT")
    } catch {
      _ = try? query("ROLLBACK")
      throw error
    }
    if notify { DistributedNotificationCenter.default().post(name: Self.changed, object: nil) }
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
      if try preferences().retention != prefs.retention {
        // Expanding this device's retention can make older shared items visible.
        try query("UPDATE shared SET revision=NULL WHERE id=1")
      }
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
    // Importing a full server inbox must not displace private history.
    try query(
      """
      DELETE FROM inbox WHERE id IN (
        SELECT id FROM inbox WHERE saved=0 AND json_extract(data,'$.deviceID') IS NULL
        ORDER BY created DESC LIMIT -1 OFFSET 2000)
      """)
  }

  func entries() throws -> [Entry] {
    let days = try preferences().retention
    let cutoff = days > 0 ? Date().timeIntervalSince1970 - Double(days) * 86400 : 0
    return try query(
      "SELECT data FROM inbox WHERE saved=1 OR created>=? ORDER BY created DESC", [String(cutoff)]
    )
    .map { try JSONDecoder().decode(Entry.self, from: $0) }
  }

  func dismissedIDs() throws -> Set<String> {
    Set(try query("SELECT id FROM dismissed").map { String(decoding: $0, as: UTF8.self) })
  }

  func setDismissed(_ dismissed: Bool, id: String) throws {
    try write {
      if dismissed {
        try query("INSERT OR IGNORE INTO dismissed VALUES (?)", [id])
      } else {
        try query("DELETE FROM dismissed WHERE id=?", [id])
      }
    }
  }

  func insert(_ original: Entry, keepHistory: Bool = false, localOnly: Bool = false) throws {
    try write {
      let prefs = try preferences()
      guard prefs.record else { throw InboxError("History is disabled in Cheers settings.") }
      var item = original
      let device = localOnly ? nil : try sharedDevice()
      item.deviceID = device?.id
      item.deviceName = device?.name
      if device != nil {
        // Only --link opts in. Existing --open destinations and commands stay local.
        let wire = SharedItem(
          id: item.id, date: item.date.timeIntervalSince1970, source: item.source,
          title: item.title, message: item.message, attention: item.attention, read: item.read,
          pinned: item.pinned, subtitle: item.subtitle, thread: item.thread,
          replacement: keepHistory ? nil : item.replacement, progress: item.progress,
          url: SharedWebLink.parse(item.sharedLink)?.absoluteString)
        // A single unpublishable item must not block all future syncs.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        if try encoder.encode(wire).count <= 64 * 1024 {
          try enqueue(SharedChange(kind: "put", item: wire))
        } else {
          item.deviceID = nil
          item.deviceName = nil
          fputs(
            "Cheers saved this notification locally. Shared items are limited to 64 KiB.\n", stderr)
        }
      }
      // Separate local-only and shared replacement slots even on the same Mac.
      let slot =
        keepHistory || item.pinned
        ? nil
        : try item.replacement.map {
          try encode([item.deviceID, item.source, $0].compactMap { $0 })
        }
      try query(
        "INSERT OR REPLACE INTO inbox VALUES(?,?,?,?,?)",
        [
          item.id, slot, String(item.date.timeIntervalSince1970), item.pinned ? "1" : "0",
          try encode(item),
        ])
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
        if item.deviceID != nil && (item.read != before.read || item.pinned != before.pinned) {
          try enqueue(
            SharedChange(
              kind: "patch", id: item.id,
              read: item.read == before.read ? nil : item.read,
              pinned: item.pinned == before.pinned ? nil : item.pinned))
        }
        try storeEdit(item)
      }
    }
  }

  private func storeEdit(_ item: Entry) throws {
    // Saved snapshots detach permanently, even after an unpin.
    try query(
      "UPDATE inbox SET data=?, saved=?, slot=CASE WHEN ?='1' THEN NULL ELSE slot END WHERE id=?",
      [
        try encode(item), item.pinned ? "1" : "0",
        item.pinned || item.replacement == nil ? "1" : "0", item.id,
      ])
  }

  func remove(id: String? = nil, days: Int = 0) throws {
    try write {
      let condition = id == nil ? "saved=0 AND created<=?" : "id=?"
      let value = id ?? String(Date().timeIntervalSince1970 - Double(days) * 86400)
      for row in try query(
        "SELECT id FROM inbox WHERE \(condition) AND json_extract(data,'$.deviceID') IS NOT NULL",
        [value]
      ) {
        try enqueue(
          SharedChange(
            kind: "delete", id: String(decoding: row, as: UTF8.self),
            ifUnsaved: id == nil ? true : nil))
      }
      try query("DELETE FROM inbox WHERE \(condition)", [value])
    }
  }

  // MARK: - Shared inbox

  func sharedDevice() throws -> SharedDevice? {
    guard let row = try query("SELECT device FROM shared WHERE id=1").first else { return nil }
    return try JSONDecoder().decode(SharedDevice.self, from: row)
  }

  func revision() throws -> String? {
    try query("SELECT revision FROM shared WHERE id=1").first.map {
      String(decoding: $0, as: UTF8.self)
    }
  }

  private func enqueue(_ change: SharedChange) throws {
    try query("INSERT INTO outbox (op,data) VALUES (?,?)", [change.opID, try encode(change)])
    try query("UPDATE shared SET revision=NULL WHERE id=1 AND revision IS NOT NULL")
  }

  func pendingCount() throws -> Int {
    guard let row = try query("SELECT COUNT(*) FROM outbox").first,
      let count = Int(String(decoding: row, as: UTF8.self))
    else { throw InboxError("Could not read the shared Inbox outbox.") }
    return count
  }

  func pending() throws -> [SharedChange] {
    var batch = [SharedChange]()
    var bytes = 0
    for data in try query("SELECT data FROM outbox ORDER BY seq LIMIT 100") {
      bytes += data.count + 1
      if bytes > 1_750_000 { break }
      batch.append(try JSONDecoder().decode(SharedChange.self, from: data))
    }
    return batch
  }

  func acknowledge(_ changes: [SharedChange]) throws {
    try write(notify: false) {
      for change in changes {
        try query("DELETE FROM outbox WHERE op=?", [change.opID])
      }
    }
  }

  func connect(_ snapshot: SharedSnapshot) throws {
    try write {
      guard try sharedDevice() == nil else {
        throw InboxError("Already connected. Disconnect first.")
      }
      try query("INSERT INTO shared (id,device) VALUES (1,?)", [try encode(snapshot.device)])
      // A replacement token changes our device ID. Reattach matching originals
      // from the previous pairing without exposing any local-only items.
      if try !query("SELECT id FROM detached LIMIT 1").isEmpty {
        for item in snapshot.items {
          guard let origin = item.deviceID, let label = item.deviceName,
            try !query("SELECT id FROM detached WHERE device=? AND id=?", [origin, item.id]).isEmpty
          else { continue }
          try query(
            """
            UPDATE inbox SET data=json_set(data,'$.deviceID',?,'$.deviceName',?) WHERE id=?
            """, [origin, label, item.id])
        }
      }
      try apply(snapshot)
    }
  }

  func disconnect(force: Bool = false) throws {
    try write {
      guard let device = try sharedDevice() else { return }
      guard try force || pendingCount() == 0 else {
        throw InboxError("There are unsent changes. Sync first or disconnect with --force.")
      }
      try query("DELETE FROM outbox")
      try query("DELETE FROM shared")
      try query(
        "DELETE FROM inbox WHERE json_extract(data,'$.deviceID') != ? AND id NOT IN (SELECT id FROM detached)",
        [device.id])
      // Keep this Mac's originals private while disconnected. A later
      // connection can reclaim them only for the same device and item IDs.
      try query(
        """
        INSERT OR IGNORE INTO detached SELECT id, ? FROM inbox WHERE json_extract(data,'$.deviceID')=?
        """, [device.id, device.id])
      try query(
        """
        UPDATE inbox SET slot=NULL, data=json_remove(data,'$.deviceID','$.deviceName','$.question')
        WHERE id IN (SELECT id FROM detached)
        """)
    }
  }

  func merge(_ snapshot: SharedSnapshot) throws {
    try write {
      guard try sharedDevice()?.id == snapshot.device.id else {
        throw InboxError("Shared Inbox device changed. Reconnect to continue.")
      }
      // Local sends/edits may have arrived during the fetch. Flush them and
      // request a fresh snapshot next time rather than overwriting those rows.
      guard try pendingCount() == 0 else { return }
      try apply(snapshot)
    }
  }

  private func apply(_ snapshot: SharedSnapshot) throws {
    let decoder = JSONDecoder()
    var previous = [String: Entry]()
    for row in try query("SELECT data FROM inbox WHERE json_extract(data,'$.deviceID') IS NOT NULL")
    {
      let entry = try decoder.decode(Entry.self, from: row)
      previous[entry.id] = entry
    }

    var seen = Set<String>()
    for wire in snapshot.items {
      guard let deviceID = wire.deviceID, wire.deviceName != nil,
        UUID(uuidString: wire.id) != nil, seen.insert(wire.id).inserted
      else { throw InboxError("Invalid shared Inbox snapshot.") }

      if var local = previous.removeValue(forKey: wire.id) {
        // A put is immutable. Remote state cannot rewrite a local action or
        // the content describing it, even when the server supplies its ID.
        guard local.deviceID == deviceID else {
          throw InboxError("Shared Inbox item origin changed.")
        }
        if local.read == wire.read && local.pinned == wire.pinned
          && local.deviceName == wire.deviceName && local.question == wire.question
          && (wire.replacement != nil || local.replacement == nil)
        {
          continue
        }
        local.question = wire.question
        local.read = wire.read
        local.pinned = wire.pinned
        local.deviceName = wire.deviceName
        // A pin and unpin may both happen between fetches on a second device.
        if wire.replacement == nil { local.replacement = nil }
        try storeEdit(local)
      } else {
        let item = Entry(
          id: wire.id, date: Date(timeIntervalSince1970: wire.date), source: wire.source,
          title: wire.title, message: wire.message, subtitle: wire.subtitle, thread: wire.thread,
          replacement: wire.replacement, attention: wire.attention, read: wire.read,
          pinned: wire.pinned, progress: wire.progress,
          sharedLink: SharedWebLink.parse(wire.url)?.absoluteString, deviceID: deviceID,
          deviceName: wire.deviceName, question: wire.question)
        // Imported rows do not need local replacement slots. The server
        // resolves replacements and sends a full snapshot. Keep private rows
        // intact even in the event of an ID collision.
        try query(
          "INSERT OR IGNORE INTO inbox VALUES(?,NULL,?,?,?)",
          [wire.id, String(wire.date), wire.pinned ? "1" : "0", try encode(item)])
      }
    }
    for id in previous.keys {
      try query("DELETE FROM inbox WHERE id=?", [id])
    }
    try query(
      "UPDATE shared SET revision=?,device=? WHERE id=1",
      [snapshot.revision, try encode(snapshot.device)])
    try prune(preferences())
  }
}
