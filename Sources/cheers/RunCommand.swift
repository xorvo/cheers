import ArgumentParser
import Foundation

struct Run: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "run",
        abstract: "Run a command and notify when it finishes.",
        discussion: """
            Streams the command's output as normal, then posts a success or failure
            notification with the elapsed time. cheers exits with the command's own
            exit code, so it's safe to drop into existing scripts and CI steps.

            EXAMPLES:
              cheers run -- make build
              cheers run -t "Test suite" -- swift test
              cheers run -o "https://ci.example.com/job/42" -- ./deploy.sh
            """
    )

    @Option(name: [.customShort("t"), .long, .customLong("title", withSingleDash: true)],
            help: "Notification title. (default: the command itself)")
    var title: String?

    @Option(name: [.customShort("o"), .long, .customLong("open", withSingleDash: true)],
            help: "URL to open when the notification is clicked.")
    var open: String?

    @Option(name: .long, help: "Sound for success. (default: Success, bundled)")
    var soundSuccess: String = "Success"

    @Option(name: .long, help: "Sound for failure. (default: Failure, bundled)")
    var soundFailure: String = "Failure"

    @Flag(help: "Keep the result on this Mac.") var localOnly = false
    @Flag(help: "Skip both local and shared history.") var noHistory = false

    @Argument(parsing: .captureForPassthrough,
              help: "The command to run (prefix with -- to be safe with flags).")
    var command: [String]

    func validate() throws {
        if command.isEmpty {
            throw ValidationError("no command given. Usage: cheers run -- <command> [args...]")
        }
        if let open, URL(string: open)?.scheme == nil {
            throw ValidationError(
                "'\(open)' is not a valid URL for --open. Include a scheme, e.g. https://example.com.")
        }
    }

    func run() throws {
        // Verify notification permission up front so a long build doesn't
        // finish only to discover we can't notify.
        let notifier = try Notifier.authorized()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = command

        let start = Date()
        do {
            try process.run()
        } catch {
            throw ValidationError("could not run '\(command[0])': \(error.localizedDescription)")
        }
        process.waitUntilExit()
        let status = process.terminationStatus
        let elapsed = Self.format(duration: Date().timeIntervalSince(start))

        let succeeded = status == 0
        let request = NotificationRequest(
            title: title ?? command.joined(separator: " "),
            message: succeeded ? "✅ Succeeded in \(elapsed)" : "❌ Failed (exit \(status)) in \(elapsed)",
            sound: SoundLibrary.resolve(succeeded ? soundSuccess : soundFailure, warnUnknown: false),
            openURL: open, source: "Run", attention: !succeeded,
            noHistory: noHistory, localOnly: localOnly,
            historyTitle: title ?? (command[0] as NSString).lastPathComponent
        )
        try notifier.send(request)
        notifier.linger(seconds: 0.5)

        Foundation.exit(status)
    }

    static func format(duration: TimeInterval) -> String {
        let total = Int(duration.rounded())
        switch total {
        case ..<60: return "\(total)s"
        case ..<3600: return "\(total / 60)m \(total % 60)s"
        default: return "\(total / 3600)h \((total % 3600) / 60)m"
        }
    }
}
