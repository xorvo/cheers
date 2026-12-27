// Run from the repository root on macOS. Keep the approved SVGs as the source.
import AppKit

let approved = URL(fileURLWithPath: "design/icons/approved", isDirectory: true)
let assets = "ios/App/Assets.xcassets"
let canvas = NSColor(srgbRed: 8 / 255, green: 9 / 255, blue: 8 / 255, alpha: 1)

func artwork(_ name: String) throws -> NSImage {
  let url = approved.appendingPathComponent(name + ".svg")
  guard let image = NSImage(contentsOf: url) else { throw CocoaError(.fileReadCorruptFile) }
  return image
}

let tile = try artwork("cue-dark")
let small = try NSImage(
  data: String(
    contentsOf: approved.appendingPathComponent("cue-small.svg"),
    encoding: .utf8
  ).replacingOccurrences(of: "currentColor", with: "#C1FC4C").data(using: .utf8)!)!

// iOS supplies its own mask. Desktop artwork includes a transparent margin.
func render(_ size: Int, desktop: Bool, to path: String) throws {
  let space = CGColorSpace(name: CGColorSpace.sRGB)!
  let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: space,
    bitmapInfo: (desktop ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
  let n = CGFloat(size)
  let bounds = CGRect(x: 0, y: 0, width: n, height: n)
  if desktop {
    let inset = (n * 0.1).rounded()
    let rect = bounds.insetBy(dx: inset, dy: inset)
    let r = rect.width * 0.23
    NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).addClip()
    if size <= 32 {
      canvas.setFill()
      bounds.fill()
      let pad = (n * 0.19).rounded()
      small.draw(in: bounds.insetBy(dx: pad, dy: pad))
    } else {
      tile.draw(in: rect)
    }
  } else {
    tile.draw(in: bounds)
  }
  NSGraphicsContext.restoreGraphicsState()
  let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
  try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

try render(1024, desktop: false, to: "\(assets)/AppIcon.appiconset/Cue.png")
try render(270, desktop: false, to: "\(assets)/WelcomeMark.imageset/Cue.png")
for n in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let suffix = scale == 1 ? "" : "@2x"
    try render(n * scale, desktop: true, to: "Cheers.iconset/icon_\(n)x\(n)\(suffix).png")
  }
}
try render(96, desktop: true, to: "linux/cue.png")
