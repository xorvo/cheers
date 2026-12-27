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
    try db.insert(two)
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

  @MainActor func testMenu() throws {
    _ = NSApplication.shared
    let model = InboxModel()
    model.configure("demo")
    model.filter = .attention
    XCTAssertEqual(model.visible.count, 1)
    model.open(model.visible[0])
    XCTAssertTrue(model.visible.isEmpty)
    model.filter = .saved
    XCTAssertEqual(model.visible.count, 2)
    model.search = "ICON"
    XCTAssertEqual(model.visible.count, 1)
    if let directory = ProcessInfo.processInfo.environment["CHEERS_RENDER_DIR"] {
      let path = URL(fileURLWithPath: directory)
      NSApp.applicationIconImage = NSImage(
        contentsOf: path.appendingPathComponent("../Cheers.icns"))
      for (name, appearance) in [
        ("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua),
        ("settings", NSAppearance.Name.aqua),
      ] {
        model.configure("demo")
        model.settings = name == "settings"
        let host = NSHostingView(rootView: InboxView(model: model))
        let window = NSWindow(
          contentRect: NSRect(x: 0, y: 0, width: 408, height: 550), styleMask: .borderless,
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
