import AppKit
import ArgumentParser
import Foundation

enum Click {
  static func parse(_ input: String) throws -> [String] {
    guard let args = try? JSONDecoder().decode([String].self, from: Data(input.utf8)),
      let program = args.first, program.hasPrefix("/"), input.utf8.count < 16384,
      !args.contains(where: { $0.contains("\0") })
    else {
      throw ValidationError(
        "--on-click expects a JSON array with an absolute executable path followed by its arguments."
      )
    }
    return args
  }

  static func run(_ args: [String]) throws {
    guard let path = args.first, path.hasPrefix("/") else { throw InboxError("Invalid action.") }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: path)
    task.arguments = Array(args.dropFirst())
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    var env = ProcessInfo.processInfo.environment
    for key in ["REX_CLIENT", "REX_BLOCK", "REX_SESSION", "TMUX", "TMUX_PANE"] {
      env.removeValue(forKey: key)
    }
    task.environment = env
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else {
      throw InboxError("The action failed. Check that its target is still available.")
    }
  }

  static func open(_ item: Entry) throws {
    if let args = item.onClick {
      try run(args)
    } else if let path = item.reveal {
      guard FileManager.default.fileExists(atPath: path) else {
        throw InboxError("File no longer available.")
      }
      NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    } else if let link = item.url {
      guard let url = URL(string: link), NSWorkspace.shared.open(url) else {
        throw InboxError("Cannot open this link.")
      }
    }
  }
}

struct History: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "List recent notifications.")
  @Flag var unread = false
  @Flag var attention = false
  @Flag var saved = false
  @Flag var json = false
  @Option var source: String?
  @Option(help: "Match a device name or ID.") var device: String?
  @Option var search: String?
  func run() throws {
    let items = try InboxStore().entries().filter {
      (!unread || !$0.read) && (!attention || $0.needsAttention) && (!saved || $0.pinned)
        && (source == nil || $0.source == source)
        && (device == nil || $0.deviceName == device || $0.deviceID == device)
        && $0.matches(search ?? "")
    }
    if json {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
      print(String(decoding: try encoder.encode(items), as: UTF8.self))
    } else {
      for item in items {
        let text = [
          item.needsAttention ? "!" : item.read ? " " : "•", item.id,
          item.source + (item.deviceName.map { " · " + $0 } ?? ""), item.title,
          item.message + (item.question.map { "  [\($0.historyLabel)]" } ?? ""),
        ].joined(separator: "  ")
        print(text.components(separatedBy: .controlCharacters).joined(separator: " "))
      }
    }
  }
}

struct Read: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Mark one notification or --all as read.")
  @Argument var id: String?
  @Flag var all = false
  @Flag var unread = false
  func run() throws {
    guard (id != nil) != all else { throw ValidationError("Choose an ID or --all.") }
    try InboxStore().update(id) { $0.read = !unread }
  }
}

struct Save: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Save a notification until explicitly removed.")
  @Argument var id: String
  @Flag var unsave = false
  func run() throws {
    try InboxStore().update(id) { $0.pinned = !unsave }
  }
}

struct Clear: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract:
      "Remove an item or clear unsaved history on all devices. Pass an ID, --all or --older-than 7d."
  )
  @Argument(help: "Remove a single item, even if saved.") var id: String?
  @Flag var all = false
  @Option var olderThan: String?
  func run() throws {
    if let id {
      guard !all, olderThan == nil else {
        throw ValidationError("Choose an ID, --all or --older-than.")
      }
      try InboxStore().remove(id: id)
      return
    }
    if all && olderThan == nil {
      try InboxStore().remove()
      return
    }
    guard !all, let value = olderThan, value.hasSuffix("d"), let days = Int(value.dropLast()),
      days > 0
    else {
      throw ValidationError("Use --all or --older-than 7d. Saved notifications are preserved.")
    }
    try InboxStore().remove(days: days)
  }
}

struct Inbox: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Open the optional Cheers menu bar inbox.")
  @Flag(help: "Start in the menu bar without opening the popover.") var background = false
  @Flag(help: "Show sample notifications in a separate inbox.") var demo = false
  func run() throws { try MenuLauncher.launch(demo ? "demo" : background ? "background" : "inbox") }
}

struct Settings: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Open Cheers notification settings.")
  func run() throws { try MenuLauncher.launch("settings") }
}
