import Foundation

/// Optional defaults from ~/.config/cheers/config (simple KEY=VALUE lines,
/// '#' comments). Supported keys: title, sound. CLI flags always win.
enum Config {
    static func load() -> [String: String] {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/cheers/config")
        guard let contents = try? String(contentsOf: path, encoding: .utf8) else { return [:] }

        var values: [String: String] = [:]
        for line in contents.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"),
                  let equals = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            let value = trimmed[trimmed.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty, !value.isEmpty { values[key] = value }
        }
        return values
    }
}
