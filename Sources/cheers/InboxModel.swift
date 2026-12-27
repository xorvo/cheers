import AppKit
import SwiftUI

enum InboxFilter: String, CaseIterable {
  case all = "All"
  case unread = "Unread"
  case attention = "Attention"
  case saved = "Saved"
}

final class InboxModel: ObservableObject {
  @Published var items = [Entry]()
  @Published var prefs = Preferences()
  @Published var filter: InboxFilter = .all { didSet { selected = nil } }
  @Published var search = "" { didSet { selected = nil } }
  @Published var source: String? { didSet { selected = nil } }
  @Published var device: String? { didSet { selected = nil } }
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

  var visible: [Entry] {
    items.filter { item in
      guard device == nil || (item.deviceID ?? "") == device,
        item.matches(search), source == nil || item.source == source
      else { return false }
      switch filter {
      case .all: return true
      case .attention: return item.needsAttention
      case .unread: return !item.read
      case .saved: return item.pinned
      }
    }
  }
  var devices: [SharedDevice] {
    var names = [String: String]()
    for item in items { names[item.deviceID ?? ""] = item.deviceName ?? "Local only" }
    if let connected { names[connected.id] = connected.name }
    return names.map { SharedDevice(id: $0.key, name: $0.value) }.sorted { $0.name < $1.name }
  }
  var syncStatus: String {
    if syncing { return "Syncing…" }
    if let syncFailure { return syncFailure }
    if pending > 0 { return "\(pending) pending" }
    if let lastSync { return "Synced at " + lastSync.formatted(date: .omitted, time: .standard) }
    return "Waiting to sync"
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
    search = ""
    searchVisible = false
    source = nil
    device = nil
    filter = .all
    error = nil
    if mode == "demo" {
      demo = true
      items = Self.samples
      didChange()
    } else {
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
      prefs = try db.preferences()
      let current = try db.sharedDevice()
      if current != connected {
        syncFailure = nil
        lastSync = nil
        connected = current
      }
      pending = try db.pendingCount()
      if let device, !devices.contains(where: { $0.id == device }) { self.device = nil }
      if let source, !sources.contains(source) { self.source = nil }
    } catch { self.error = error.localizedDescription }
    didChange()
  }

  func edit(_ id: String? = nil, _ action: (inout Entry) -> Void) {
    if demo {
      for i in items.indices where id == nil || items[i].id == id { action(&items[i]) }
      didChange()
    } else {
      do {
        try db?.update(id, action)
        reload()
      } catch { self.error = error.localizedDescription }
    }
  }
  func remove(_ id: String? = nil) {
    if demo {
      items.removeAll { id == nil ? !$0.pinned : $0.id == id }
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
        if !settings { searchVisible = true }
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
    let rows = visible
    guard !settings, !rows.isEmpty else { return false }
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
        date: Date().addingTimeInterval(-120), source: "aw", title: "payments · Claude",
        message: "Approve the staging migration?", attention: true, onClick: ["/demo/aw", "focus"]),
      Entry(
        date: Date().addingTimeInterval(-480), source: "aw", title: "design · Codex",
        message: "New icon studies are ready", subtitle: "PDF", pinned: true,
        url: "file:///demo.pdf"),
      Entry(
        date: Date().addingTimeInterval(-920), source: "Run", title: "Release build",
        message: "Packaging macOS binaries", read: true, progress: 73),
      Entry(
        date: Date().addingTimeInterval(-2300), source: "GitHub", title: "Pull request merged",
        message: "Restore workspace panels on launch", read: true, url: "https://example.org"),
      Entry(
        date: Date().addingTimeInterval(-87000), source: "aw", title: "research · Codex",
        message: "Interview notes are ready", read: true, pinned: true),
    ]
  }
}
