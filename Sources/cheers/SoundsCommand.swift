import ArgumentParser
import Foundation

struct Sounds: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "sounds",
        abstract: "List all available notification sounds.",
        discussion: """
            Use any listed name with --sound. Special values:
              default   the system default notification sound
              none      silent notification

            Add your own: drop .aiff/.caf/.wav files into ~/Library/Sounds.
            """
    )

    func run() throws {
        let catalog = SoundLibrary.catalog()
        guard !catalog.isEmpty else {
            print("No sounds found.")
            return
        }
        for (index, group) in catalog.enumerated() {
            if index > 0 { print() }
            print("\(group.source):")
            for name in group.names {
                print("  \(name)")
            }
        }
        print("\nSpecial: default, none")
    }
}
