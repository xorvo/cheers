import AppKit
import SwiftUI

enum MenuLauncher {
  static let identifier = CheersProfile.identifier + ".inbox"
  static let show = Notification.Name(CheersProfile.identifier + ".showInbox")

  static func launch(_ mode: String) throws {
    if NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty {
      let app = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Cheers Inbox.app")
      guard FileManager.default.fileExists(atPath: app.path) else {
        throw InboxError("Build the app bundle with make build to use the menu bar.")
      }
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
      process.arguments = ["-g", app.path, "--args", mode]
      try process.run()
      process.waitUntilExit()
      guard process.terminationStatus == 0 else {
        throw InboxError("Could not launch the Cheers menu bar.")
      }
    } else if mode != "background" {
      DistributedNotificationCenter.default().postNotificationName(
        show, object: mode, userInfo: nil, deliverImmediately: true)
    }
  }

  static func run() -> Never {
    let app = NSApplication.shared
    let controller = MenuController()
    app.setActivationPolicy(.accessory)
    app.delegate = controller
    withExtendedLifetime(controller) { app.run() }
    exit(0)
  }
}

final class MenuController: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let popover = NSPopover()
  private let model = InboxModel()
  private var monitor: Any?

  func applicationDidFinishLaunching(_ notification: Notification) {
    let button = status.button
    button?.target = self
    button?.action = #selector(toggle)
    button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    model.didChange = { [weak self] in self?.refreshIcon() }
    model.close = { [weak self] in self?.popover.performClose(nil) }
    popover.behavior = .transient
    popover.delegate = self
    popover.contentViewController = NSHostingController(rootView: InboxView(model: model))
    let center = DistributedNotificationCenter.default()
    center.addObserver(
      self, selector: #selector(changed), name: InboxStore.changed, object: nil,
      suspensionBehavior: .deliverImmediately)
    center.addObserver(
      self, selector: #selector(show), name: MenuLauncher.show, object: nil,
      suspensionBehavior: .deliverImmediately)
    NotificationCenter.default.addObserver(
      self, selector: #selector(toggle), name: InboxShortcut.pressed, object: nil)
    model.reload()
    model.applyShortcut()
    model.syncNow()
    let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.model.syncNow() }
    timer.tolerance = 2
    RunLoop.main.add(timer, forMode: .common)
    let mode = CommandLine.arguments.dropFirst().first ?? "inbox"
    // The system menu bar lays out new status items after application launch.
    // Wait for that animation before anchoring the first transient popover.
    if mode != "background" {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        if !self.popover.isShown { self.present(mode) }
      }
    }
  }

  @objc private func changed(_ note: Notification) {
    DispatchQueue.main.async {
      self.model.reload()
      if self.model.pending > 0 { self.model.syncNow() }
    }
  }
  @objc private func show(_ note: Notification) {
    let mode = note.object as? String ?? "inbox"
    DispatchQueue.main.async { self.present(mode) }
  }
  private func present(_ mode: String) {
    guard let button = status.button else { return }
    model.configure(mode)
    NSApp.activate(ignoringOtherApps: true)
    if !popover.isShown {
      popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
      monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        guard let self, self.popover.isShown else { return event }
        if event.keyCode == 53 {
          self.popover.performClose(nil)
          return nil
        }
        if self.popover.contentViewController?.view.window?.firstResponder is NSTextView {
          return event
        }
        return self.model.handle(event) ? nil : event
      }
    }
    popover.contentViewController?.view.window?.makeKey()
  }
  func popoverDidClose(_ notification: Notification) {
    if let monitor {
      NSEvent.removeMonitor(monitor)
      self.monitor = nil
    }
    model.configure("inbox")
  }
  @objc private func toggle() {
    if NSApp.currentEvent?.type == .rightMouseUp {
      let menu = NSMenu()
      for (text, action) in [
        ("Open Inbox", #selector(showInbox)), ("Settings…", #selector(settings)),
        ("Quit Cheers Inbox", #selector(quit)),
      ] {
        let item = menu.addItem(withTitle: text, action: action, keyEquivalent: "")
        item.target = self
      }
      status.menu = menu
      status.button?.performClick(nil)
      status.menu = nil
    } else if popover.isShown {
      popover.performClose(nil)
    } else {
      present("inbox")
    }
  }
  @objc private func showInbox() { present("inbox") }
  @objc private func settings() { present("settings") }
  @objc private func quit() { NSApp.terminate(nil) }

  private func refreshIcon() {
    let count = model.items.filter { !$0.read }.count
    let attention = model.items.filter(\.needsAttention).count
    let label =
      (CheersProfile.preview ? "Cheers Preview" : "Cheers")
      + ", \(count) unread, \(attention) need attention"
    status.button?.toolTip = label
    status.button?.setAccessibilityLabel(label)
    status.button?.image = Self.glyph(unread: count > 0, attention: attention > 0)
  }

  // A pair of tilted flutes. Keep the status mark legible when macOS tints the whole icon.
  static func glyph(unread: Bool, attention: Bool) -> NSImage {
    let image = NSImage(size: NSSize(width: unread ? 26 : 20, height: 19), flipped: false) { _ in
      NSColor.black.set()
      for sign: CGFloat in [-1, 1] {
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: 10 + sign * 4.0, yBy: 9)
        transform.rotate(byDegrees: sign * 18)
        transform.concat()
        let path = NSBezierPath()
        path.move(to: NSPoint(x: -2.35, y: 6))
        path.line(to: NSPoint(x: 2.35, y: 6))
        path.line(to: NSPoint(x: 2.15, y: 0))
        path.curve(
          to: NSPoint(x: -2.15, y: 0), controlPoint1: NSPoint(x: 2, y: -3.6),
          controlPoint2: NSPoint(x: -2, y: -3.6))
        path.close()
        path.move(to: NSPoint(x: 0, y: -2.7))
        path.line(to: NSPoint(x: 0, y: -7))
        path.move(to: NSPoint(x: -2, y: -7))
        path.line(to: NSPoint(x: 2, y: -7))
        path.lineWidth = 1.45
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
      }
      if attention {
        NSBezierPath(
          roundedRect: NSRect(x: 20, y: 8, width: 2.7, height: 9), xRadius: 1.35, yRadius: 1.35
        ).fill()
        NSBezierPath(ovalIn: NSRect(x: 19.85, y: 3, width: 3, height: 3)).fill()
      } else if unread {
        NSBezierPath(ovalIn: NSRect(x: 19, y: 11, width: 5, height: 5)).fill()
      }
      return true
    }
    image.isTemplate = true
    return image
  }
}
