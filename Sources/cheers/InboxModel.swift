import AppKit
import SwiftUI

enum InboxFilter: Hashable {
  case all, unread, attention, saved, dismissed
  case source(String)
  case device(String, name: String)

  var title: String {
    switch self {
    case .all: return "All"
    case .unread: return "Unread"
    case .attention: return "Attention"
    case .saved: return "Saved"
    case .dismissed: return "Dismissed"
    case .source(let name), .device(_, let name): return name
    }
  }

  func includes(_ item: Entry) -> Bool {
    switch self {
    case .all, .dismissed: return true
    case .unread: return !item.read
    case .attention: return item.needsAttention
    case .saved: return item.pinned
    case .device(let id, _): return (item.deviceID ?? "") == id
    case .source(let name): return item.source == name
    }
  }
}

enum InboxGrouping: String, CaseIterable {
  case none = "None"
  case date = "Date"
  case source = "Source"
  case project = "Project"
  case device = "Device"

  func label(for item: Entry) -> String {
    switch self {
    case .none: return ""
    case .source: return item.source
    case .project: return item.project
    case .device: return item.deviceName ?? "Local only"
    case .date:
      if Calendar.current.isDateInToday(item.date) { return "Today" }
      if Calendar.current.isDateInYesterday(item.date) { return "Yesterday" }
      return item.date.formatted(date: .abbreviated, time: .omitted)
    }
  }
}

extension Entry {
  var headline: String {
    if title.isEmpty || title == "Cheers" || title == source || source == "aw" {
      return message.isEmpty ? title : message
    }
    return title
  }
}

final class InboxModel: ObservableObject {
  @Published var items = [Entry]()
  @Published var prefs = Preferences()
  @Published var filter: InboxFilter = .all { didSet { selected = nil } }
  @Published var search = "" { didSet { selected = nil } }
  @Published var detailID: String?
  @Published var choosingFilter = false
  @Published var confirmClear = false
  @Published var confirmRemoval: Entry?
  @Published private(set) var dismissed = Set<String>()
  @Published var grouping =
    InboxGrouping(rawValue: UserDefaults.standard.string(forKey: "grouping") ?? "") ?? .none
  {
    didSet {
      if !demo { UserDefaults.standard.set(grouping.rawValue, forKey: "grouping") }
      selected = nil
    }
  }
  @Published var connected: SharedDevice?
  @Published var pending = 0
  @Published var syncing = false
  @Published var syncFailure: String?
  @Published var lastSync: Date?
  @Published var selected: String?
  @Published var settings = false
  @Published var demo = false
  @Published var busy = false
  @Published var error: String?
  @Published var searchVisible = false
  @Published var shortcut = UserDefaults.standard.string(forKey: "inboxShortcut") ?? "Off"
  private lazy var registrar = InboxShortcut()
  func applyShortcut() {
    if !registrar.apply(shortcut) {
      error = "That shortcut is unavailable. Choose another."
      shortcut = "Off"
    }
    UserDefaults.standard.set(shortcut, forKey: "inboxShortcut")
  }
  var close = {}
  var didChange = {}
  private var db: InboxStore?
  private var previewSound: NSSound?

  var active: [Entry] { items.filter { !dismissed.contains($0.id) } }
  var unreadCount: Int { active.filter { !$0.read }.count }
  var detail: Entry? {
    guard let detailID else { return nil }
    return items.first { $0.id == detailID }
  }

  var visible: [Entry] {
    items.filter {
      dismissed.contains($0.id) == (filter == .dismissed) && filter.includes($0)
        && $0.matches(search)
    }
  }

  // Use the same ordering for arrow keys and the scroll view.
  var sections: [(String, [Entry])] {
    let rows = visible
    guard grouping != .none else { return [("", rows)] }
    var keys = [String]()
    var groups = [String: [Entry]]()
    for row in rows {
      let key = grouping.label(for: row)
      if groups[key] == nil { keys.append(key) }
      groups[key, default: []].append(row)
    }
    return keys.map { ($0, groups[$0] ?? []) }
  }

  var choices: (devices: [(InboxFilter, Int)], sources: [(InboxFilter, Int)]) {
    var devices = [String: (InboxFilter, Int)]()
    var sources = [String: (InboxFilter, Int)]()
    for row in active {
      let id = row.deviceID ?? ""
      devices[id, default: (.device(id, name: row.deviceName ?? "Local only"), 0)].1 += 1
      sources[row.source, default: (.source(row.source), 0)].1 += 1
    }
    func sorted(_ entries: [String: (InboxFilter, Int)]) -> [(InboxFilter, Int)] {
      entries.sorted { a, b in
        let order = a.value.0.title.localizedStandardCompare(b.value.0.title)
        return order == .orderedSame ? a.key < b.key : order == .orderedAscending
      }.map(\.value)
    }
    return (sorted(devices), sorted(sources))
  }

  func select(_ choice: InboxFilter) {
    choosingFilter = false
    confirmClear = false
    confirmRemoval = nil
    filter = choice
    search = ""
    searchVisible = false
    detailID = nil
  }

  func inspect(_ item: Entry) {
    guard items.contains(where: { $0.id == item.id }) else { return }
    detailID = item.id
    if !item.read { edit(item.id) { $0.read = true } }
  }

  func back() -> Bool {
    if settings {
      settings = false
    } else if confirmClear {
      confirmClear = false
    } else if choosingFilter {
      choosingFilter = false
    } else if detailID != nil {
      detailID = nil
    } else if searchVisible {
      searchVisible = false
      search = ""
    } else {
      return false
    }
    return true
  }

  private enum Undo {
    case visibility(String, Bool)
    case read(Set<String>)
  }
  private var undo: Undo?
  private var expiration: DispatchWorkItem?
  @Published private(set) var undoLabel: String?

  private func remember(_ change: Undo?, label: String? = nil) {
    expiration?.cancel()
    undo = change
    undoLabel = label
    guard change != nil else { return }
    let task = DispatchWorkItem { [weak self] in self?.remember(nil) }
    expiration = task
    DispatchQueue.main.asyncAfter(deadline: .now() + CheersDesign.Motion.undo, execute: task)
  }

  func undoLastChange() {
    let change = undo
    remember(nil)
    switch change {
    case .visibility(let id, let hidden):
      if items.contains(where: { $0.id == id }) { setDismissed(hidden, id: id, offerUndo: false) }
    case .read(let ids):
      edit { if ids.contains($0.id) { $0.read = false } }
    case nil: break
    }
  }

  func markAllRead() {
    let ids = Set(active.filter { !$0.read }.map(\.id))
    guard !ids.isEmpty else { return }
    if edit(nil, { if ids.contains($0.id) { $0.read = true } }) {
      remember(.read(ids), label: "Marked all read")
    }
  }

  func setDismissed(_ hidden: Bool, id: String, offerUndo: Bool = true) {
    guard dismissed.contains(id) != hidden else { return }
    do {
      if !demo { try db?.setDismissed(hidden, id: id) }
      if hidden { dismissed.insert(id) } else { dismissed.remove(id) }
      detailID = nil
      if selected == id { selected = nil }
      if offerUndo {
        remember(.visibility(id, !hidden), label: hidden ? "Dismissed on this Mac" : "Restored")
      }
      didChange()
    } catch { self.error = error.localizedDescription }
  }
  var syncStatus: String {
    if syncing { return "Syncing…" }
    if let syncFailure { return syncFailure }
    if pending > 0 { return "\(pending) pending" }
    if let lastSync { return "Synced at " + lastSync.formatted(date: .omitted, time: .standard) }
    return "Waiting to sync"
  }

  @MainActor
  func reply(to id: String, answer: String) async throws -> QuestionResult {
    guard !demo, connected != nil else { throw InboxError("Connect to your shared Inbox first.") }
    let api = try await Task.detached { try CloudSync.questionClient() }.value
    let result = try await api.question(QuestionRequest(kind: "reply", id: id, answer: answer))
    syncNow()
    return result
  }

  func syncNow() {
    guard connected != nil, !demo, !syncing else { return }
    performCloud(reloadAfter: false) { try CloudSync.run() }
  }

  func performCloud(reloadAfter: Bool = true, _ work: @escaping () throws -> Void) {
    guard !syncing, !demo else { return }
    syncing = true
    DispatchQueue.global(qos: .utility).async {
      let result = Result { try work() }
      DispatchQueue.main.async {
        self.syncing = false
        switch result {
        case .success:
          self.syncFailure = nil
          // Merges already post a store change. Unchanged polls need no reload.
          if reloadAfter {
            self.reload()
          } else if let db = self.db {
            self.pending = (try? db.pendingCount()) ?? self.pending
          }
          self.lastSync = Date()
        case .failure(let failure):
          self.syncFailure = failure.localizedDescription
        }
      }
    }
  }

  var sources: [String] {
    Set(items.map(\.source)).union(prefs.sounds.keys).union(prefs.muted).union([
      "Cheers", "aw", "Run",
    ]).sorted()
  }
  func configure(_ mode: String) {
    settings = mode == "settings"
    select(.all)
    remember(nil)
    error = nil
    if mode == "demo" {
      demo = true
      grouping = .none
      dismissed = []
      items = Self.samples
      didChange()
    } else {
      if demo {
        grouping =
          InboxGrouping(rawValue: UserDefaults.standard.string(forKey: "grouping") ?? "") ?? .none
      }
      demo = false
      reload()
    }
  }
  func reload() {
    guard !demo else { return }
    do {
      if db == nil { db = try InboxStore() }
      guard let db else { return }
      items = try db.entries()
      dismissed = try db.dismissedIDs()
      if detailID != nil && detail == nil { detailID = nil }
      prefs = try db.preferences()
      let current = try db.sharedDevice()
      if current != connected {
        syncFailure = nil
        lastSync = nil
        connected = current
      }
      pending = try db.pendingCount()
    } catch { self.error = error.localizedDescription }
    didChange()
  }

  @discardableResult
  func edit(_ id: String? = nil, _ action: (inout Entry) -> Void) -> Bool {
    if demo {
      for i in items.indices where id == nil || items[i].id == id { action(&items[i]) }
      didChange()
    } else {
      do {
        try db?.update(id, action)
        reload()
      } catch {
        self.error = error.localizedDescription
        return false
      }
    }
    return true
  }
  func remove(_ id: String? = nil) {
    if demo {
      items.removeAll { id == nil ? !$0.pinned : $0.id == id }
      dismissed.formIntersection(items.map(\.id))
      if detail == nil { detailID = nil }
      didChange()
    } else {
      do {
        try db?.remove(id: id)
        reload()
      } catch { self.error = error.localizedDescription }
    }
  }
  func save() {
    guard !demo else { return }
    do {
      try db?.setPreferences(prefs)
      reload()
    } catch { self.error = error.localizedDescription }
  }
  func play(_ name: String) {
    previewSound?.stop()
    guard let file = SoundLibrary.findFile(named: name) else { return }
    previewSound = NSSound(contentsOf: file, byReference: true)
    previewSound?.play()
  }
  func open(_ item: Entry) {
    guard !busy, items.contains(where: { $0.id == item.id }) else { return }
    if demo || item.actionName == nil {
      edit(item.id) { $0.read = true }
      return
    }
    busy = true
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try Click.open(item) }
      DispatchQueue.main.async {
        self.busy = false
        switch result {
        case .success:
          self.edit(item.id) { $0.read = true }
          self.close()
        case .failure(let error): self.error = error.localizedDescription
        }
      }
    }
  }
  func handle(_ event: NSEvent) -> Bool {
    if event.modifierFlags.contains(.command) {
      switch event.charactersIgnoringModifiers {
      case "f":
        if !settings {
          choosingFilter = false
          detailID = nil
          searchVisible = true
        }
        return true
      case ",":
        if !demo { settings.toggle() }
        return true
      case "q":
        NSApp.terminate(nil)
        return true
      default: return false
      }
    }
    guard !settings, !choosingFilter, !confirmClear, detailID == nil,
      [125, 126, 36].contains(event.keyCode)
    else { return false }
    let rows = sections.flatMap(\.1)
    guard !rows.isEmpty else { return false }
    let index = rows.firstIndex { $0.id == selected }
    switch event.keyCode {
    case 125: selected = rows[min((index ?? -1) + 1, rows.count - 1)].id
    case 126: selected = rows[max((index ?? rows.count) - 1, 0)].id
    case 36:
      guard let index else { return false }
      open(rows[index])
    default: return false
    }
    return true
  }

  static var samples: [Entry] {
    [
      Entry(
        date: Date().addingTimeInterval(-120), source: "Claude",
        title: "Approve the staging migration?",
        message:
          "The dry run passed. Review the migration in the payments workspace before it runs on staging.",
        thread: "Payments", attention: true, onClick: ["/demo/aw", "focus"],
        deviceID: "laptop", deviceName: "MacBook Pro"),
      Entry(
        date: Date().addingTimeInterval(-480), source: "Codex", title: "Inbox mockups are ready",
        message: "Review the icon layout and notification spacing in both appearances.",
        subtitle: "PDF",
        thread: "Cheers", pinned: true, url: "file:///demo.pdf",
        deviceID: "studio", deviceName: "Mac Studio"),
      Entry(
        date: Date().addingTimeInterval(-920), source: "Build", title: "Packaging Linux binaries",
        message: "The ARM64 build passed. Packaging the x86-64 client and server now.",
        thread: "Cheers", progress: 73, deviceID: "linux", deviceName: "Omarchy"),
      Entry(
        date: Date().addingTimeInterval(-2300), source: "GitHub", title: "Pull request merged",
        message: "Restore workspace panels on launch", thread: "Workspace",
        read: true, url: "https://example.org", deviceID: "laptop", deviceName: "MacBook Pro"),
      Entry(
        date: Date().addingTimeInterval(-3600), source: "Codex", title: "All 42 checks passed",
        message:
          "The staging migration passed all checks, including rollback and data integrity tests.",
        thread: "Payments", read: true, deviceID: "laptop", deviceName: "MacBook Pro"),
    ]
  }
}
