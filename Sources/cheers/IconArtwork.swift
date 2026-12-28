import SwiftUI

// The signed app and nested menu helper both carry the approved vector masters.
// Unbundled SwiftPM builds use the checkout for previews and tests.
enum IconArtwork {
  private static let root =
    Bundle.main.url(forResource: "Icons", withExtension: nil)
    ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("design/icons/approved")

  private static let cache = NSCache<NSString, NSImage>()

  static func template(_ path: String) -> NSImage? {
    if let image = cache.object(forKey: path as NSString) { return image }
    let url = root.appendingPathComponent(path).appendingPathExtension("svg")
    guard let image = NSImage(contentsOf: url) else { return nil }
    image.isTemplate = true
    cache.setObject(image, forKey: path as NSString)
    return image
  }

  static func image(_ symbol: String, size: CGFloat) -> some View {
    let names = [
      "magnifyingglass": "search", "bookmark": "save", "envelope": "unread",
      "envelope.open": "read", "exclamationmark.circle": "attention", "arrow.up.right": "link",
      "checkmark": "done", "xmark": "close", "arrow.triangle.2.circlepath": "sync",
      "arrow.right": "dismiss", "arrow.uturn.backward": "restore", "bell.slash": "mute",
      "tray": "inbox",
    ]
    let image =
      names[symbol].flatMap { template("soft/" + $0) }.map(Image.init(nsImage:))
      ?? Image(systemName: symbol)
    return image.resizable().scaledToFit().frame(width: size, height: size)
  }
}
