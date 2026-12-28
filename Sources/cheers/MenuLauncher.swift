import AppKit
import Combine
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

extension NSPopover {
  func showBelowMenuItem(_ button: NSView) -> AnyCancellable? {
    guard let anchor = button.window, let content = contentViewController else { return nil }
    // A hosting view can still have a zero frame when AppKit chooses the screen position.
    contentSize = content.view.fittingSize
    show(relativeTo: button.bounds, of: button, preferredEdge: .minY)

    // AppKit follows a moving icon by translating the window. Re-anchor after the move
    // so it also checks the screen edges and keeps the arrow pointing at the icon.
    let center = NotificationCenter.default
    return center.publisher(for: NSWindow.didMoveNotification, object: anchor)
      .merge(with: center.publisher(for: NSWindow.didResizeNotification, object: anchor))
      .receive(on: DispatchQueue.main)
      .sink { [weak self, weak button] _ in
        guard let self, self.isShown, let button else { return }
        self.positioningRect = button.bounds
      }
  }
}

final class MenuController: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let popover = NSPopover()
  private let model = InboxModel()
  private var monitor: Any?
  private var anchorObservation: AnyCancellable?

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
      anchorObservation = popover.showBelowMenuItem(button)
      guard popover.isShown else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        guard let self, self.popover.isShown, self.model.confirmRemoval == nil else { return event }
        if event.keyCode == 53 {
          if self.model.back() { return nil }
          self.popover.performClose(nil)
          return nil
        }
        if self.popover.contentViewController?.view.window?.firstResponder is NSTextView {
          return event
        }
        return self.model.handle(event) ? nil : event
      }
    }
    guard let window = popover.contentViewController?.view.window else { return }
    window.makeKey()
    // Start on the window so the filter shows its focus ring only after keyboard navigation.
    if !model.settings { window.makeFirstResponder(nil) }
  }
  func popoverDidClose(_ notification: Notification) {
    anchorObservation = nil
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
    let count = model.unreadCount
    let attention = model.active.filter(\.needsAttention).count
    let label =
      (CheersProfile.preview ? "Cheers Preview" : "Cheers")
      + ", \(count) unread, \(attention) need attention"
    status.button?.toolTip = label
    status.button?.setAccessibilityLabel(label)
    status.button?.image = Self.glyph(unread: count > 0, attention: attention > 0)
  }

  static func glyph(unread: Bool, attention: Bool) -> NSImage {
    let state = attention ? "attention" : unread ? "unread" : "idle"
    return IconArtwork.template("status-" + state)
      ?? NSImage(
        systemSymbolName: attention ? "exclamationmark.circle" : unread ? "envelope.badge" : "tray",
        accessibilityDescription: "Cheers")!
  }
}
