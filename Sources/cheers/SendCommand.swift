import ArgumentParser
import Foundation

struct Send: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "send",
        abstract: "Send a notification (default subcommand).",
        discussion: """
            The message is required — pass it as a positional argument or with -m/--message.

            CLICK BEHAVIOR:
              --open and --execute are stored inside the notification itself, so they
              work even after cheers exits: clicking the banner relaunches cheers in
              the background to open the URL / run the command.

            WAITING FOR A RESPONSE (--wait):
              cheers stays alive and reports what happened on stdout:
                clicked        the notification body was clicked
                <action name>  that action button was chosen
                <reply text>   the user's reply (with --reply)
              Exit codes: 0 = responded, 2 = dismissed, 3 = timed out.
              --actions, --reply, and --timeout all imply --wait.

            UPDATABLE NOTIFICATIONS (--id):
              Sending again with the same --id replaces the previous notification
              in place — handy for progress updates.
            """
    )

    @Argument(help: "The notification message (alternative to -m/--message).")
    var messageArgument: String?

    @Option(name: [.customShort("m"), .long, .customLong("message", withSingleDash: true)],
            help: "Notification message.")
    var message: String?

    @Option(name: [.customShort("t"), .long, .customLong("title", withSingleDash: true)],
            help: "Notification title. (default: Cheers)")
    var title: String?

    @Option(name: [.customShort("s"), .long, .customLong("subtitle", withSingleDash: true)],
            help: "Notification subtitle.")
    var subtitle: String?

    @Option(name: [.long, .customLong("sound", withSingleDash: true)],
            help: "Sound name (see `cheers sounds`), 'default', or 'none'. Unknown names fall back to the default sound with a warning.")
    var sound: String?

    @Option(name: [.customShort("o"), .long, .customLong("open", withSingleDash: true)],
            help: "URL to open on this Mac only. Use --link to share a web link.")
    var open: String?

    @Option(help: "Attach an HTTP(S) link to the shared notification and open it on a local click.")
    var link: String?

    @Option(name: [.customShort("e"), .long, .customLong("execute", withSingleDash: true)],
            help: "Shell command to run when the notification is clicked.")
    var execute: String?

    @Option(name: [.customShort("i"), .long, .customLong("image", withSingleDash: true)],
            help: "Path to an image to attach to the notification.")
    var image: String?

    @Option(name: .long, help: "Group related banners in Notification Center without replacing them.")
    var thread: String?

    @Option(name: .long, help: "Select this file or folder in Finder on click. Never launches the file.")
    var reveal: String?

    @Option(name: .long, help: "Attach a small Quick Look thumbnail when available. Falls back to text.")
    var preview: String?

    @Flag(name: .long, help: "Print the resolved banner as JSON without sending or requesting permission.")
    var dryRun = false

    @Option(name: .long,
            help: "Stable identifier — resending with the same id replaces the notification.")
    var id: String?

    @Option(name: .long,
            help: "Comma-separated action button labels (e.g. \"Approve,Reject\"). Implies --wait.")
    var actions: String?

    @Flag(name: .long, help: "Add a reply text field. The reply is printed to stdout. Implies --wait.")
    var reply: Bool = false

    @Option(name: .long, help: "Placeholder text for the --reply field.")
    var replyPlaceholder: String?

    @Flag(name: .long, help: "Stay alive and report the user's response (see exit codes above).")
    var wait: Bool = false

    @Option(name: .long, help: "Give up waiting after this many seconds (exit 3). Implies --wait.")
    var timeout: Double?

    @Option(help: "Application or project name for grouping and preferences.") var source: String?
    @Flag(help: "Flag this item as needing attention until read.") var attention = false
    @Flag(help: "Save without sending a system banner.") var inboxOnly = false
    @Flag(help: "Skip both local and shared history.") var noHistory = false
    @Flag(help: "Keep this notification on this Mac, even when connected.") var localOnly = false
    @Flag(help: "Keep separate inbox entries when replacing a banner.") var keepHistory = false
    @Option(help: "Progress percentage from 0 through 100.") var progress: Int?
    @Option(help: "Program and arguments as a JSON array. Runs on banner click or explicit Inbox action.") var onClick: String?

    func validate() throws {
        if let link {
            guard let destination = SharedWebLink.parse(link), destination.absoluteString.utf8.count <= 2048 else {
                throw ValidationError("--link requires an HTTP(S) URL without credentials, up to 2048 bytes.")
            }
            if open != nil || onClick != nil || execute != nil || reveal != nil {
                throw ValidationError("Choose one click destination when using --link.")
            }
        }
        if let onClick {
            _ = try Click.parse(onClick)
            if execute != nil || reveal != nil || open != nil { throw ValidationError("Choose one click destination.") }
        }
        if let progress, !(0...100).contains(progress) { throw ValidationError("Progress must be 0–100.") }
        if inboxOnly && (noHistory || wait || actions != nil || reply || timeout != nil || execute != nil) {
            throw ValidationError("--inbox-only requires history and cannot wait for responses or use --execute.")
        }
        if resolvedMessage == nil {
            throw ValidationError(
                "a message is required. Pass it as a positional argument (cheers \"hello\") or with -m/--message.")
        }
        if let open, URL(string: open)?.scheme == nil {
            throw ValidationError(
                "'\(open)' is not a valid URL for --open. Include a scheme, e.g. https://example.com.")
        }
        if let image, !FileManager.default.fileExists(atPath: (image as NSString).expandingTildeInPath) {
            throw ValidationError("--image file not found: \(image)")
        }
        if reveal != nil && (open != nil || execute != nil) {
            throw ValidationError("--reveal cannot be combined with --open or --execute.")
        }
        if let reveal, !FileManager.default.fileExists(atPath: absolute(reveal)) {
            throw ValidationError("--reveal needs an existing file or directory.")
        }
        if preview != nil && image != nil {
            throw ValidationError("Choose --preview or --image.")
        }
        if let timeout, timeout <= 0 {
            throw ValidationError("--timeout must be a positive number of seconds.")
        }
    }

    private func absolute(_ path: String) -> String {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path
    }

    private var resolvedMessage: String? { message ?? messageArgument }

    func run() throws {
        let config = Config.load()
        let actionLabels = (actions ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        let shouldWait = wait || !actionLabels.isEmpty || reply || timeout != nil

        let request = NotificationRequest(
            title: title ?? config["title"] ?? "Cheers",
            message: resolvedMessage!,
            subtitle: subtitle,
            sound: SoundLibrary.resolve(sound ?? config["sound"], warnUnknown: true),
            openURL: open ?? link,
            sharedLink: link,
            execute: execute,
            imagePath: image.map { ($0 as NSString).expandingTildeInPath },
            identifier: id,
            thread: thread,
            revealPath: reveal.map(absolute),
            previewPath: preview.map(absolute),
            actions: actionLabels,
            reply: reply,
            replyPlaceholder: replyPlaceholder,
            reportDismissal: shouldWait,
            source: source ?? (thread?.hasPrefix("aw-") == true ? "aw" : "Cheers"),
            attention: attention, noHistory: noHistory, localOnly: localOnly, keepHistory: keepHistory,
            progress: progress, onClick: try onClick.map(Click.parse)
        )

        if dryRun {
            let fields: [String: String?] = [
                "title": request.title, "message": request.message, "subtitle": request.subtitle,
                "id": id, "thread": thread, "open": open, "link": link, "reveal": request.revealPath,
                "preview": request.previewPath, "image": request.imagePath,
                "execute": execute, "sound": sound ?? config["sound"]
            ]
            var payload: [String: Any] = fields.compactMapValues { $0 }
            payload["actions"] = actionLabels
            payload["reply"] = reply
            payload["wait"] = shouldWait
            payload["onClick"] = request.onClick
            payload["source"] = request.source
            payload["progress"] = progress
            payload["attention"] = attention
            payload["inboxOnly"] = inboxOnly
            payload["localOnly"] = localOnly
            payload["noHistory"] = noHistory
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes])
            print(String(decoding: data, as: UTF8.self))
            return
        }

        if inboxOnly {
            try InboxStore().insert(request.entry, keepHistory: keepHistory, localOnly: localOnly)
            return
        }
        let notifier: Notifier
        do {
            notifier = try Notifier.authorized()
            try notifier.send(request)
        } catch {
            // Keep the request reachable from the menu even with banners disabled.
            if !noHistory { try? InboxStore().insert(request.entry, keepHistory: keepHistory, localOnly: localOnly) }
            throw error
        }

        if shouldWait {
            let outcome = notifier.waitForResponse(timeout: timeout)
            switch outcome {
            case .responded(let output):
                if let output { print(output) }
                Foundation.exit(0)
            case .dismissed:
                FileHandle.standardError.write(Data("dismissed\n".utf8))
                Foundation.exit(2)
            case .timedOut:
                FileHandle.standardError.write(Data("timeout: no response within \(Int(timeout ?? 0))s\n".utf8))
                Foundation.exit(3)
            }
        } else {
            // Brief grace period so the banner is reliably handed off before exit.
            notifier.linger(seconds: 0.5)
        }
    }
}
