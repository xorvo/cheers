import AppKit
import QuickLookThumbnailing
import Foundation
import UserNotifications

struct NotificationRequest {
    var title: String
    var message: String
    var subtitle: String?
    var sound: UNNotificationSound?
    var openURL: String?
    var sharedLink: String?
    var execute: String?
    var imagePath: String?
    var identifier: String?
    var thread: String?
    var revealPath: String?
    var previewPath: String?
    var actions: [String] = []
    var reply: Bool = false
    var replyPlaceholder: String?
    /// When waiting for a response, we need dismissal events too — those are
    /// only delivered for categories that opt in via .customDismissAction.
    var reportDismissal: Bool = false
    var source = "Cheers"
    var attention = false
    var noHistory = false
    var localOnly = false
    var keepHistory = false
    var progress: Int?
    var onClick: [String]?
    var historyTitle: String?
    var entry: Entry {
        Entry(source: source, title: historyTitle ?? title, message: message, subtitle: subtitle,
              thread: thread, replacement: identifier, attention: attention, progress: progress,
              url: openURL, sharedLink: sharedLink, reveal: revealPath,
              preview: previewPath ?? imagePath, onClick: onClick)
    }
}

enum NotifierError: Error, CustomStringConvertible {
    case notBundled
    case permissionDenied
    case sendFailed(String)

    var description: String {
        switch self {
        case .notBundled:
            return """
                cheers must run from its app bundle to post notifications \
                (macOS requires a bundle identifier). Use the installed `cheers` \
                command, or run `make build` and use build/cheers.app/Contents/MacOS/cheers.
                """
        case .permissionDenied:
            return """
                notifications are disabled for cheers. \
                Enable them in System Settings → Notifications → Cheers, then retry.
                """
        case .sendFailed(let reason):
            return "failed to send notification: \(reason)"
        }
    }
}

/// Keys used to persist click behavior inside the notification itself.
/// macOS stores userInfo with the delivered notification and hands it back to
/// whichever cheers process handles the click — even long after the sender exits.
enum PayloadKey {
    static let entry = "cheers.entry"
    static let argv = "cheers.argv"
    static let open = "cheers.open"
    static let reveal = "cheers.reveal"
    static let execute = "cheers.execute"
}

final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    enum Outcome {
        case responded(String?)  // stdout output: "clicked", action label, or reply text
        case dismissed
        case timedOut
    }

    private let center = UNUserNotificationCenter.current()
    private var outcome: Outcome?

    /// Creates a notifier after verifying bundle identity and notification permission.
    static func authorized() throws -> Notifier {
        guard Bundle.main.bundleIdentifier != nil else { throw NotifierError.notBundled }
        let notifier = Notifier()
        notifier.center.delegate = notifier

        let semaphore = DispatchSemaphore(value: 0)
        var granted = false
        notifier.center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            granted = ok
            semaphore.signal()
        }
        semaphore.wait()
        guard granted else { throw NotifierError.permissionDenied }
        return notifier
    }

    func send(_ request: NotificationRequest) throws {
        let content = UNMutableNotificationContent()
        content.title = request.title
        content.body = request.message
        if let subtitle = request.subtitle { content.subtitle = subtitle }
        let item = request.entry
        let store = try? InboxStore()
        let prefs = (try? store?.preferences()) ?? Preferences()
        content.sound = request.sound
        if let name = prefs.sounds[item.source] {
            content.sound = SoundLibrary.resolve(name, warnUnknown: false)
        }
        if prefs.silent(item.source) { content.sound = nil }
        if let thread = request.thread { content.threadIdentifier = thread }

        var userInfo: [String: Any] = [:]
        if let url = request.openURL { userInfo[PayloadKey.open] = url }
        if let command = request.execute { userInfo[PayloadKey.execute] = command }
        if let path = request.revealPath { userInfo[PayloadKey.reveal] = path }
        if prefs.record && !request.noHistory { userInfo[PayloadKey.entry] = item.id }
        if let argv = item.onClick { userInfo[PayloadKey.argv] = argv }
        content.userInfo = userInfo

        // Keep the staged copy alive until Notification Center has accepted it.
        // It may move the copy while adding the request.
        let staged = request.previewPath.flatMap(Self.thumbnail)
        defer { if let staged { try? FileManager.default.removeItem(at: staged) } }
        if let staged, let preview = try? UNNotificationAttachment(identifier: "cheers.preview", url: staged) {
            content.attachments = [preview]
        } else if let attachment = try Self.attachment(for: request.imagePath) {
            content.attachments = [attachment]
        }

        if !request.actions.isEmpty || request.reply || request.reportDismissal {
            content.categoryIdentifier = registerCategory(
                actions: request.actions,
                reply: request.reply,
                replyPlaceholder: request.replyPlaceholder)
        }

        let identifier = request.identifier ?? UUID().uuidString
        let unRequest = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)

        let semaphore = DispatchSemaphore(value: 0)
        var sendError: Error?
        center.add(unRequest) { error in
            sendError = error
            semaphore.signal()
        }
        semaphore.wait()
        if let sendError { throw NotifierError.sendFailed(sendError.localizedDescription) }
        if prefs.record && !request.noHistory {
            do {
                guard let store else { throw InboxError("Cannot open Inbox.") }
                try store.insert(item, keepHistory: request.keepHistory, localOnly: request.localOnly)
            } catch { fputs("Cheers could not save this notification. \(error)\n", stderr) }
        }
    }

    /// Runs the main run loop until a response arrives or the timeout elapses.
    func waitForResponse(timeout: Double?) -> Outcome {
        let deadline = timeout.map { Date(timeIntervalSinceNow: $0) }
        while outcome == nil {
            if let deadline, Date() >= deadline { return .timedOut }
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.1))
        }
        return outcome!
    }

    /// Keeps the run loop alive briefly so fire-and-forget banners are reliably
    /// delivered (and near-instant clicks are still handled) before exit.
    func linger(seconds: TimeInterval) {
        let deadline = Date(timeIntervalSinceNow: seconds)
        while outcome == nil && Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.1))
        }
    }

    private func registerCategory(actions: [String], reply: Bool, replyPlaceholder: String?) -> String {
        var unActions: [UNNotificationAction] = actions.map {
            UNNotificationAction(identifier: $0, title: $0, options: [])
        }
        if reply {
            unActions.append(UNTextInputNotificationAction(
                identifier: "cheers.reply",
                title: "Reply",
                options: [],
                textInputButtonTitle: "Send",
                textInputPlaceholder: replyPlaceholder ?? ""))
        }
        let categoryID = "cheers.category"
        let category = UNNotificationCategory(
            identifier: categoryID,
            actions: unActions,
            intentIdentifiers: [],
            options: [.customDismissAction])
        center.setNotificationCategories([category])
        return categoryID
    }

    // Always attach a private, bounded copy. A slow provider or unsupported
    // file type must not prevent delivery of the notification itself.
    static func thumbnail(_ path: String) -> URL? {
        let url = URL(fileURLWithPath: path)
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        let generator = QLThumbnailGenerator.shared
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 640, height: 400),
                                                   scale: 1, representationTypes: .thumbnail)
        let ready = DispatchSemaphore(value: 0)
        var image: CGImage?
        generator.generateBestRepresentation(for: request) { thumbnail, _ in
            image = thumbnail?.cgImage
            ready.signal()
        }
        guard ready.wait(timeout: .now() + 1.5) == .success else {
            generator.cancel(request)
            return nil
        }
        guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { return nil }
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("cheers-\(UUID().uuidString).png")
        do {
            try data.write(to: staging, options: .withoutOverwriting)
            return staging
        } catch { return nil }
    }

    /// The system moves attachment files into its own store, so attach a copy.
    private static func attachment(for path: String?) throws -> UNNotificationAttachment? {
        guard let path else { return nil }
        let source = URL(fileURLWithPath: path)
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("cheers-\(UUID().uuidString)")
            .appendingPathExtension(source.pathExtension)
        do {
            try FileManager.default.copyItem(at: source, to: staging)
            return try UNNotificationAttachment(identifier: "cheers.image", url: staging)
        } catch {
            throw NotifierError.sendFailed("could not attach image '\(path)': \(error.localizedDescription)")
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        outcome = Self.handle(response: response)
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    /// Shared response handling for both the live (--wait) path and the
    /// relaunched-on-click path. Executes the stored payload and reports what happened.
    static func handle(response: UNNotificationResponse) -> Outcome {
        let userInfo = response.notification.request.content.userInfo

        if response.actionIdentifier != UNNotificationDismissActionIdentifier,
           let id = userInfo[PayloadKey.entry] as? String {
            try? InboxStore().update(id) { $0.read = true }
        }
        switch response.actionIdentifier {
        case UNNotificationDismissActionIdentifier:
            return .dismissed
        case UNNotificationDefaultActionIdentifier:
            runPayload(userInfo)
            return .responded("clicked")
        default:
            if let textResponse = response as? UNTextInputNotificationResponse {
                return .responded(textResponse.userText)
            }
            return .responded(response.actionIdentifier)
        }
    }

    /// Opens the stored URL and/or runs the stored command from a notification click.
    static func runPayload(_ userInfo: [AnyHashable: Any]) {
        if let args = userInfo[PayloadKey.argv] as? [String] {
            do { try Click.run(args) }
            catch {
                if let id = userInfo[PayloadKey.entry] as? String {
                    try? InboxStore().update(id) { $0.read = false; $0.attention = true }
                }
                fputs("Cheers action failed. \(error)\n", stderr)
            }
            return
        }
        if let path = userInfo[PayloadKey.reveal] as? String {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            return
        }
        if let urlString = userInfo[PayloadKey.open] as? String, let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
        if let command = userInfo[PayloadKey.execute] as? String {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", command]
            try? process.run()
            process.waitUntilExit()
        }
    }
}
