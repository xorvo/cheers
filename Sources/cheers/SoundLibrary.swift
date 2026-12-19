import Foundation
import UserNotifications

/// Discovers and resolves notification sounds. Notification sounds can live in
/// the cheers app bundle (our bundled set), ~/Library/Sounds, /Library/Sounds,
/// or /System/Library/Sounds — UNNotificationSound(named:) searches the same way.
enum SoundLibrary {
    static let extensions = ["aiff", "aif", "caf", "wav"]

    struct Source {
        let label: String
        let url: URL?
    }

    static var sources: [Source] {
        [
            Source(label: "Bundled with cheers", url: Bundle.main.resourceURL),
            Source(label: "User (~/Library/Sounds)",
                   url: FileManager.default.homeDirectoryForCurrentUser
                       .appendingPathComponent("Library/Sounds")),
            Source(label: "Local (/Library/Sounds)", url: URL(fileURLWithPath: "/Library/Sounds")),
            Source(label: "System", url: URL(fileURLWithPath: "/System/Library/Sounds")),
        ]
    }

    /// All available sounds, grouped by source, sorted by name.
    static func catalog() -> [(source: String, names: [String])] {
        sources.compactMap { source in
            guard let names = soundFiles(in: source.url), !names.isEmpty else { return nil }
            return (source.label, names.map { ($0 as NSString).deletingPathExtension }.sorted())
        }
    }

    /// Resolves a sound name to a UNNotificationSound.
    /// - "none" or nil → no sound; "default" → system default.
    /// - Unknown names fall back to the default sound, with a warning on stderr
    ///   when `warnUnknown` is set (so scripted defaults stay quiet).
    static func resolve(_ name: String?, warnUnknown: Bool) -> UNNotificationSound? {
        guard let name, name.lowercased() != "none" else { return nil }
        if name.lowercased() == "default" { return .default }

        if let url = findFile(named: name) {
            return UNNotificationSound(named: UNNotificationSoundName(rawValue: url.lastPathComponent))
        }

        if warnUnknown {
            let available = catalog().flatMap(\.names).joined(separator: ", ")
            FileHandle.standardError.write(Data("""
                warning: unknown sound '\(name)' — using the default sound instead.
                Available sounds: \(available)
                (Run `cheers sounds` for the full list, or use 'default' / 'none'.)\n
                """.utf8))
        }
        return .default
    }

    /// Case-insensitive lookup across all sound directories.
    /// Use the same file for preview and notification lookup.
    static func findFile(named name: String) -> URL? {
        let target = (name as NSString).deletingPathExtension.lowercased()
        for source in sources {
            guard let files = soundFiles(in: source.url) else { continue }
            if let match = files.first(where: {
                ($0 as NSString).deletingPathExtension.lowercased() == target
            }) {
                return source.url?.appendingPathComponent(match)
            }
        }
        return nil
    }

    private static func soundFiles(in directory: URL?) -> [String]? {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        else { return nil }
        return files.filter { extensions.contains(($0 as NSString).pathExtension.lowercased()) }
    }
}
