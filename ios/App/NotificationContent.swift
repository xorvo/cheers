import Foundation

/// Keep the sender’s text intact. Only literal web addresses become interactive,
/// so a bare domain, phone number or arbitrary Markdown label cannot launch an app.
struct NotificationContent {
  let title: AttributedString
  let subtitle: AttributedString?
  let message: AttributedString
  let links: [URL]

  private static let detector = try? NSDataDetector(
    types: NSTextCheckingResult.CheckingType.link.rawValue)

  // The sending CLI defaults the title to "Cheers". A queue of identical
  // titles would conceal the actual messages.
  static func headline(_ row: SharedItem) -> String {
    let useMessage = row.title.isEmpty || row.title == "Cheers" || row.title == row.source
    return preview(useMessage && !row.message.isEmpty ? row.message : row.title)
  }

  static func preview(_ text: String) -> String {
    guard text.localizedCaseInsensitiveContains("http") else { return text }
    var preview = text
    let range = NSRange(text.startIndex..., in: text)
    for match in (detector?.matches(in: text, range: range) ?? []).reversed() {
      guard let literal = Range(match.range, in: preview),
        let host = SharedWebLink.parse(String(preview[literal]))?.host
      else { continue }
      preview.replaceSubrange(literal, with: host)
    }
    return preview
  }

  init(_ item: SharedItem) {
    var destinations: [URL] = []
    var seen: Set<URL> = []
    func add(_ url: URL) {
      if seen.insert(url).inserted { destinations.append(url) }
    }
    if let url = SharedWebLink.parse(item.url) { add(url) }

    func attributed(_ text: String) -> AttributedString {
      var result = AttributedString(text)
      let range = NSRange(text.startIndex..., in: text)
      for match in Self.detector?.matches(in: text, range: range) ?? [] {
        guard let literal = Range(match.range, in: text),
          let url = SharedWebLink.parse(String(text[literal])),
          let target = Range(match.range, in: result)
        else { continue }
        result[target].link = url
        add(url)
      }
      return result
    }
    title = attributed(item.title)
    subtitle = item.subtitle.map(attributed)
    message = attributed(item.message)
    links = destinations
  }
}
