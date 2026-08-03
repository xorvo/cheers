import AppKit
import Foundation
import UserNotifications

/// Handles the case where macOS relaunches cheers.app because the user clicked
/// a notification after the sending process had already exited. The stored
/// userInfo payload (--open URL, --execute command) is executed here.
///
/// Detection happens in main.swift: no CLI arguments + launched by launchd.
enum ClickHandler {
    static func runAndExit() -> Never {
        let delegate = LaunchDelegate()
        let app = NSApplication.shared
        app.delegate = delegate
        // Safety net: if no notification response arrives (e.g. spurious launch),
        // exit quietly instead of lingering as a ghost process.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            exit(0)
        }
        app.run()
        exit(0)
    }
}

private final class LaunchDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Must be set before the app finishes launching so the launching
        // notification response is delivered to this delegate.
        UNUserNotificationCenter.current().delegate = self
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            Notifier.runPayload(response.notification.request.content.userInfo)
        }
        completionHandler()
        DispatchQueue.main.async { exit(0) }
    }
}
