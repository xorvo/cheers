import AppKit
import SwiftUI
import XCTest

@testable import cheers

final class InboxTests: XCTestCase {
  var dir: URL!
  override func setUp() {
    dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  }
  override func tearDown() { try? FileManager.default.removeItem(at: dir) }

  func testLifecycle() throws {
    let db = try InboxStore(directory: dir)
    let one = Entry(
      source: "foo", title: "Build", message: "Hello", replacement: "build", attention: true)
    try db.insert(one)
    XCTAssertTrue(try db.entries()[0].needsAttention)
    try db.update(one.id) { $0.read = true }
    XCTAssertFalse(try db.entries()[0].needsAttention)
    let two = Entry(
      source: "foo", title: "Build", message: "Updated", replacement: "build", progress: 70)
    try db.setDismissed(true, id: one.id)
    try db.insert(two)
    XCTAssertTrue(try db.dismissedIDs().isEmpty)
    XCTAssertEqual(try db.entries(), [two])
    XCTAssertThrowsError(try db.update(one.id) { $0.read = true })
    try db.insert(one, keepHistory: true)
    try db.update(two.id) { $0.pinned = true }
    XCTAssertEqual(try db.entries().count, 2)
    try db.remove()
    XCTAssertEqual(try db.entries().map(\.id), [two.id])
    try db.remove(id: two.id)
    XCTAssertTrue(try db.entries().isEmpty)
  }
  func testPrivacyAndRetention() throws {
    let db = try InboxStore(directory: dir)
    let old = Entry(
      date: Date().addingTimeInterval(-86400 * 40), source: "test", title: "old", message: "A")
    try db.insert(old)
    XCTAssertTrue(try db.entries().isEmpty)
    var p = Preferences()
    p.record = false
    try db.setPreferences(p)
    XCTAssertThrowsError(try db.insert(old))
    p.quiet = true
    XCTAssertTrue(p.silent("Test", hour: 22))
    XCTAssertTrue(p.silent("Test", hour: 0))
    XCTAssertFalse(p.silent("Test", hour: 8))
    p.muted.insert("Test")
    XCTAssertTrue(p.silent("Test", hour: 14))
  }
  func testDirectCallback() throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let script = dir.appendingPathComponent("log args")
    let output = dir.appendingPathComponent("result")
    try "#!/bin/sh\nprintf '%s' \"$1\" > \"$2\"".write(
      to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    let data = "$(echo hello);& ' \""
    let argv = [script.path, data, output.path]
    let parsed = try Click.parse(String(decoding: JSONEncoder().encode(argv), as: UTF8.self))
    let item = Entry(source: "aw", title: "Action", message: "Ready", onClick: parsed)
    let db = try InboxStore(directory: dir)
    try db.insert(item)
    XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    try Click.open(db.entries()[0])
    XCTAssertEqual(try String(contentsOf: output), data)
    try FileManager.default.removeItem(at: output)
    Notifier.runPayload([PayloadKey.argv: parsed])
    XCTAssertEqual(try String(contentsOf: output), data)
    XCTAssertThrowsError(try Click.parse("[\"relative\"]"))
    XCTAssertThrowsError(try Click.parse("[]"))
    XCTAssertThrowsError(try Click.run(["/usr/bin/false"]))
  }

  @MainActor func testCueStatusTemplates() throws {
    for (unread, attention, name) in [
      (false, false, "idle"), (true, false, "unread"),
      (true, true, "attention"), (false, true, "attention"),
    ] {
      let image = MenuController.glyph(unread: unread, attention: attention)
      XCTAssertTrue(image === IconArtwork.template("status-" + name))
      XCTAssertTrue(image.isTemplate)
      XCTAssertEqual(image.size, NSSize(width: attention ? 26 : 19, height: 19))
    }
    XCTAssertTrue(try XCTUnwrap(IconArtwork.template("soft/search")).isTemplate)
  }

  func testQueueFiltersAndCounts() throws {
    let model = InboxModel()
    model.configure("demo")
    model.items[1].deviceName = "MacBook Pro"
    model.select(.device("studio", name: "MacBook Pro"))
    XCTAssertEqual(model.visible.map(\.deviceID), ["studio"])
    XCTAssertEqual(model.choices.devices.filter { $0.0.title == "MacBook Pro" }.count, 2)
    model.select(.source("Codex"))
    XCTAssertEqual(model.visible.count, 2)
    model.search = "mockup"
    XCTAssertEqual(model.visible.count, 1)
    XCTAssertEqual(model.choices.sources.first { $0.0 == .source("Codex") }?.1, 2)
    model.select(.all)
    XCTAssertEqual(model.visible.count, 5)
    XCTAssertEqual(model.unreadCount, 3)
    XCTAssertEqual(Entry(source: "CI", title: "Cheers", message: "Passed").headline, "Passed")
  }

  func testDismissalReadAndUndo() throws {
    let model = InboxModel()
    model.configure("demo")
    let item = try XCTUnwrap(model.visible.first)
    model.setDismissed(true, id: item.id)
    XCTAssertEqual(model.unreadCount, 2)
    XCTAssertFalse(model.active.contains(where: \.needsAttention))
    model.select(.dismissed)
    XCTAssertEqual(model.visible, [item])
    model.undoLastChange()
    XCTAssertTrue(model.visible.isEmpty)
    XCTAssertEqual(model.unreadCount, 3)
    model.setDismissed(true, id: item.id)
    model.markAllRead()
    XCTAssertEqual(model.visible, [item])
    XCTAssertEqual(model.unreadCount, 0)
    let new = Entry(source: "CI", title: "Build", message: "Ready", read: true)
    model.items.append(new)
    model.undoLastChange()
    XCTAssertEqual(model.unreadCount, 2)
    XCTAssertEqual(model.items.last, new)
    model.configure("demo")
    XCTAssertNil(model.undoLabel)
    XCTAssertTrue(model.dismissed.isEmpty)
  }

  @MainActor func testQueueNavigation() throws {
    _ = NSApplication.shared
    let model = InboxModel()
    model.configure("demo")
    model.grouping = .project
    let down = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
        context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
        keyCode: 125))
    XCTAssertTrue(model.handle(down))
    XCTAssertTrue(model.handle(down))
    XCTAssertEqual(model.selected, model.items.last?.id)
    model.select(.attention)
    let row = try XCTUnwrap(model.visible.first)
    model.inspect(row)
    XCTAssertTrue(model.visible.isEmpty)
    XCTAssertEqual(model.detail?.read, true)
    XCTAssertFalse(model.handle(down))
    XCTAssertTrue(model.back())
    XCTAssertNil(model.detail)
    XCTAssertFalse(model.back())
  }

  @MainActor func testMenuPopoverAtScreenEdges() throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let area = screen.visibleFrame
    // A hidden stand-in lets us move the anchor without rearranging the user's menu bar.
    let anchor = NSWindow(
      contentRect: NSRect(x: area.maxX - 32, y: area.maxY - 24, width: 32, height: 24),
      styleMask: .borderless, backing: .buffered, defer: false)
    let button = NSView(frame: NSRect(origin: .zero, size: anchor.frame.size))
    anchor.contentView = button
    anchor.alphaValue = 0
    anchor.orderFront(nil)
    defer { anchor.orderOut(nil) }
    let model = InboxModel()
    model.configure("demo")
    let host = NSHostingController(rootView: InboxView(model: model))
    let popover = NSPopover()
    popover.animates = false
    popover.contentViewController = host
    let observation = popover.showBelowMenuItem(button)
    host.view.window?.alphaValue = 0
    defer {
      observation?.cancel()
      popover.close()
    }

    func checkPlacement() throws {
      // Let AppKit deliver window movement notifications and finish hosted view layout.
      RunLoop.main.run(until: Date().addingTimeInterval(0.1))
      let window = try XCTUnwrap(host.view.window)
      let content = window.convertToScreen(host.view.convert(host.view.bounds, to: nil))
      XCTAssertEqual(content.size, host.view.fittingSize)
      XCTAssertTrue(area.contains(content), "Inbox \(content) outside \(area)")
    }

    try checkPlacement()
    anchor.setFrameOrigin(NSPoint(x: area.minX, y: anchor.frame.minY))
    try checkPlacement()
    anchor.setFrameOrigin(NSPoint(x: area.maxX - anchor.frame.width, y: anchor.frame.minY))
    try checkPlacement()
    model.settings = true
    try checkPlacement()
  }

  @MainActor func testMenu() throws {
    _ = NSApplication.shared
    let model = InboxModel()
    model.configure("demo")
    model.filter = .attention
    XCTAssertEqual(model.visible.count, 1)
    model.open(model.visible[0])
    XCTAssertTrue(model.visible.isEmpty)
    model.filter = .saved
    XCTAssertEqual(model.visible.count, 1)
    model.search = "ICON"
    XCTAssertEqual(model.visible.count, 1)
    if let directory = ProcessInfo.processInfo.environment["CHEERS_RENDER_DIR"] {
      let path = URL(fileURLWithPath: directory)
      for (name, appearance) in [
        ("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua),
        ("settings", NSAppearance.Name.aqua),
        ("detail", NSAppearance.Name.darkAqua), ("choices", NSAppearance.Name.aqua),
        ("selection", NSAppearance.Name.darkAqua), ("empty", NSAppearance.Name.aqua),
        ("search", NSAppearance.Name.darkAqua),
      ] {
        model.configure("demo")
        model.settings = name == "settings"
        if name == "detail" { model.inspect(model.items[0]) }
        if name == "choices" { model.choosingFilter = true }
        if name == "selection" { model.selected = model.items[1].id }
        if name == "empty" { model.select(.dismissed) }
        if name == "search" {
          model.items[0].source = String(repeating: "Production ", count: 8)
          model.items[0].title = String(repeating: "Long message ", count: 12)
          model.searchVisible = true
          model.search = "production"
        }
        let host = NSHostingView(rootView: InboxView(model: model))
        let window = NSWindow(
          contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: .borderless,
          backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.18))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(
          to: path.appendingPathComponent(name + ".png"))
      }
    }
  }
}
