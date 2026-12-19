import ArgumentParser
import Foundation

struct Sounds: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "sounds",
        abstract: "List or preview notification sounds.",
        discussion: """
            Use any listed name with --sound. Special values:
              default   the system default notification sound
              none      silent notification

            Preview without sending a notification: cheers sounds --play Pebble Bloom
            Add your own: drop .aiff/.caf/.wav files into ~/Library/Sounds.
            """
    )

    @Option(name: .long, parsing: .upToNextOption, help: "Play one or more sounds in order.")
    var play: [String] = []

    func run() throws {
        if !play.isEmpty {
            // Validate the entire sequence before making any noise.
            let files = try play.map { name -> URL in
                guard let file = SoundLibrary.findFile(named: name) else {
                    throw ValidationError("No audio file named '\(name)'. Run 'cheers sounds' to list files.")
                }
                return file
            }
            for file in files {
                print("▶ \(file.deletingPathExtension().lastPathComponent)")
                let player = Process()
                player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
                player.arguments = [file.path]
                try player.run()
                player.waitUntilExit()
                guard player.terminationStatus == 0 else { throw ExitCode.failure }
            }
            return
        }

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
