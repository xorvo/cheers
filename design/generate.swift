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
var kotlin = [
  "// " + notice,
  "package com.xorvo.cheers.design",
  "",
  "object CheersDesign {",
]

func group<Value>(
  _ name: String, _ swiftType: String, _ kotlinType: String, _ values: [String: Value],
  format: (Value) -> (swift: String, css: String, kotlin: String)
) {
  guard !values.isEmpty else { fail("Missing tokens in \(name)") }
  swift.append("  enum \(name) {")
  kotlin.append("  object \(name) {")
  for (key, value) in values.sorted(by: { $0.key < $1.key }) {
    guard key.range(of: "^[a-z][A-Za-z0-9]*$", options: .regularExpression) != nil else {
      fail("Invalid token name \(key)")
    }
    let formatted = format(value)
    swift.append("    static let \(key): \(swiftType) = \(formatted.swift)")
    css.append("  --\(name.lowercased())-\(key): \(formatted.css);")
    kotlin.append("    const val \(key): \(kotlinType) = \(formatted.kotlin)")
  }
  swift.append("  }")
  kotlin.append("  }")
}

func number(_ value: Double) -> String {
  guard value > 0 && value.isFinite else { fail("Expected a positive number") }
  let text = String(value)
  return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
}

group("Color", "Int", "Long", tokens.color) { hex in
  guard hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else {
    fail("Invalid sRGB color \(hex)")
  }
  let bare = hex.dropFirst()
  return ("0x" + bare, hex, "0xFF" + bare + "L")
}
group("Size", "CGFloat", "Float", tokens.size) {
  let n = number($0)
  return (n, n + "px", n + "f")
}
group("Motion", "Double", "Double", tokens.motion) {
  let n = number($0)
  return (n, n + "s", n)
}

for (path, lines) in [
  ("../Shared/CheersDesign.swift", swift),
  ("tokens.css", css),
  ("../android/app/src/main/java/com/xorvo/cheers/design/CheersDesign.kt", kotlin),
] {
  let output = directory.appendingPathComponent(path).standardizedFileURL
  let content = (lines + ["}", ""]).joined(separator: "\n")
  if (try? String(contentsOf: output, encoding: .utf8)) == content { continue }
  if arguments == ["--check"] {
    fail("Stale \(path). Run swift design/generate.swift")
  }
  try FileManager.default.createDirectory(
    at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
  try content.write(to: output, atomically: true, encoding: .utf8)
}
