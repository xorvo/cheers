import ArgumentParser
import Foundation

struct Cheers: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "cheers",
        abstract: "Send notifications and manage the Cheers inbox",
        discussion: """
            Send native macOS notifications from the command line: clickable banners,
            action buttons, reply fields, progress updates, and command wrappers.

            EXAMPLES:
              cheers "Build finished"
              cheers -t "Deploy" -m "v2.1 is live" --sound Clink -o https://example.com
              cheers "Deploy?" --actions "Ship it,Abort" --wait
              cheers run -- make build
              cheers sounds

            EXIT CODES (with --wait):
              0  notification was clicked, an action was chosen, or a reply was sent
              2  notification was dismissed
              3  timed out waiting for a response
            """,
        version: cheersVersion(),
        subcommands: [Send.self, Ask.self, Reply.self, Cancel.self, Run.self, Sounds.self, Inbox.self, Cloud.self, History.self, Read.self, Save.self, Clear.self, Settings.self],
        defaultSubcommand: Send.self
    )
}

/// Version comes from the app bundle's Info.plist so `--version` always
/// matches the released bundle; bare `swift build` binaries report "dev".
func cheersVersion() -> String {
    if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
        return v
    }
    return "dev"
}
