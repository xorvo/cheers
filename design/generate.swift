// Run with swift design/generate.swift [--check] from the repository root.
import Foundation

struct Tokens: Decodable {
  let version: String
  let color: [String: String]
  let size: [String: Double]
  let motion: [String: Double]
}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.isEmpty || arguments == ["--check"] else {
  fail("Usage: swift design/generate.swift [--check]")
}
let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let data = try Data(contentsOf: directory.appendingPathComponent("tokens.json"))
let tokens = try JSONDecoder().decode(Tokens.self, from: data)
guard tokens.version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil
else { fail("Use major.minor.patch for the token version") }

let notice = "Generated from design/tokens.json v\(tokens.version) by design/generate.swift."
var swift = ["// " + notice, "import Foundation", "", "enum CheersDesign {"]
var css = ["/* " + notice + " */", ":root {"]

func group<Value>(
  _ name: String, _ type: String, _ values: [String: Value],
  format: (Value) -> (swift: String, css: String)
) {
  guard !values.isEmpty else { fail("Missing tokens in \(name)") }
  swift.append("  enum \(name) {")
  for (key, value) in values.sorted(by: { $0.key < $1.key }) {
    guard key.range(of: "^[a-z][A-Za-z0-9]*$", options: .regularExpression) != nil else {
      fail("Invalid token name \(key)")
    }
    let formatted = format(value)
    swift.append("    static let \(key): \(type) = \(formatted.swift)")
    css.append("  --\(name.lowercased())-\(key): \(formatted.css);")
  }
  swift.append("  }")
}

func number(_ value: Double) -> String {
  guard value > 0 && value.isFinite else { fail("Expected a positive number") }
  let text = String(value)
  return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
}

group("Color", "Int", tokens.color) { hex in
  guard hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else {
    fail("Invalid sRGB color \(hex)")
  }
  return ("0x" + hex.dropFirst(), hex)
}
group("Size", "CGFloat", tokens.size) { (number($0), number($0) + "px") }
group("Motion", "Double", tokens.motion) { (number($0), number($0) + "s") }

for (path, lines) in [("../Shared/CheersDesign.swift", swift), ("tokens.css", css)] {
  let output = directory.appendingPathComponent(path).standardizedFileURL
  let content = (lines + ["}", ""]).joined(separator: "\n")
  if (try? String(contentsOf: output, encoding: .utf8)) == content { continue }
  if arguments == ["--check"] {
    fail("Stale \(path). Run swift design/generate.swift")
  }
  try content.write(to: output, atomically: true, encoding: .utf8)
}
