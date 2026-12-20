// Run with "swift scripts/icons.swift" from the checkout. Draw each size directly.
import AppKit

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
  NSColor(
    srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
    blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
let white = NSColor.white
func image(_ n: Int, height: Int? = nil, _ content: () -> Void) -> NSImage {
  let size = NSSize(width: n, height: height ?? n)
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: height ?? n, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
    bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  content()
  NSGraphicsContext.restoreGraphicsState()
  let img = NSImage(size: size)
  img.addRepresentation(rep)
  return img
}
func save(_ img: NSImage, _ file: String) throws {
  let rep = img.representations[0] as! NSBitmapImageRep
  try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
}
func gradient(_ path: NSBezierPath, _ colors: [NSColor], _ angle: CGFloat = 90) {
  NSGradient(colors: colors)!.draw(in: path, angle: angle)
}
func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
  c.setFill()
  NSBezierPath(ovalIn: NSRect(x: x - w / 2, y: y - h / 2, width: w, height: h)).fill()
}
func line(_ pts: [NSPoint], _ w: CGFloat, _ c: NSColor) {
  let p = NSBezierPath()
  p.move(to: pts[0])
  for pt in pts.dropFirst() { p.line(to: pt) }
  c.setStroke()
  p.lineWidth = w
  p.lineCapStyle = .round
  p.lineJoinStyle = .round
  p.stroke()
}
func spark(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
  let p = NSBezierPath()
  p.move(to: NSPoint(x: x, y: y + r))
  for (dx, dy) in [(1, 0), (0, -1), (-1, 0), (0, 1)] {
    let a = CGFloat(dx) * r
    let b = CGFloat(dy) * r
    p.curve(
      to: NSPoint(x: x + a, y: y + b), controlPoint1: NSPoint(x: x - b * 0.23, y: y + a * 0.23),
      controlPoint2: NSPoint(x: x + a * 0.23, y: y + b * 0.23))
  }
  gradient(p, [color(0xffb52e), color(0xffef95), white])
}
func glass(_ side: CGFloat, _ shape: Int, _ small: Bool) {
  NSGraphicsContext.saveGraphicsState()
  let t = NSAffineTransform()
  t.translateX(by: 512 + side * 148, yBy: 474)
  t.rotate(byDegrees: side * 17)
  if side == 0 { t.scale(by: 1.17) }
  t.concat()
  let w: CGFloat = shape == 2 ? 230 : shape == 1 ? 139 : 92
  let h: CGFloat = shape == 2 ? 95 : -68
  let rim: CGFloat = shape == 2 ? 235 : 252
  let p = NSBezierPath()
  p.move(to: NSPoint(x: -w, y: rim))
  p.curve(
    to: NSPoint(x: 0, y: h), controlPoint1: NSPoint(x: -w * 0.94, y: h + 44),
    controlPoint2: NSPoint(x: -w * 0.89, y: h + 13))
  p.curve(
    to: NSPoint(x: w, y: rim), controlPoint1: NSPoint(x: w * 0.89, y: h + 13),
    controlPoint2: NSPoint(x: w * 0.94, y: h + 44))
  p.curve(
    to: NSPoint(x: -w, y: rim), controlPoint1: NSPoint(x: w * 0.66, y: rim + 15),
    controlPoint2: NSPoint(x: -w * 0.66, y: rim + 15))
  let shadow = NSShadow()
  shadow.shadowColor = color(0x100930, 0.43)
  shadow.shadowOffset = NSSize(width: 0, height: -12)
  shadow.shadowBlurRadius = 14
  shadow.set()
  let stemWidth: CGFloat = small ? 35 : 22
  let stem = NSBezierPath(
    roundedRect: NSRect(x: -stemWidth / 2, y: -214, width: stemWidth, height: h + 227), xRadius: 6,
    yRadius: 6)
  gradient(stem, [color(0xb5bdff), white, color(0xb2dcfe)], 0)
  let foot = NSBezierPath(
    ovalIn: NSRect(x: -w * 0.71, y: -232, width: w * 1.42, height: small ? 32 : 23))
  gradient(foot, [color(0xaeaffd), white])
  gradient(
    p, [white, color(0xc4e2ff, 0.85), color(0x739afe, 0.77), color(0xbadfff, 0.93), white], 0)
  NSShadow().set()
  NSGraphicsContext.saveGraphicsState()
  p.addClip()
  let top: CGFloat = shape == 2 ? 196 : 172
  let fill = NSBezierPath()
  fill.move(to: NSPoint(x: -w, y: top + side * 22))
  fill.curve(
    to: NSPoint(x: w, y: top - side * 22), controlPoint1: NSPoint(x: -w * 0.55, y: top - 28),
    controlPoint2: NSPoint(x: w * 0.6, y: top + 24))
  fill.line(to: NSPoint(x: w, y: h + 14))
  fill.line(to: NSPoint(x: -w, y: h + 14))
  fill.close()
  gradient(fill, [color(0xff7733), color(0xffb12c), color(0xffed86)], 74)
  line(
    [NSPoint(x: -w * 0.79, y: rim - 25), NSPoint(x: -w * 0.70, y: h + 92)], 12,
    white.withAlphaComponent(0.59))
  if !small {
    for (x, y, r) in [(18, 66, 12), (-29, 117, 8), (42, 135, 6), (-7, 4, 6), (-14, 166, 4)] {
      oval(
        CGFloat(x), CGFloat(y), CGFloat(r) * 1.8, CGFloat(r) * 1.8, white.withAlphaComponent(0.87))
    }
  }
  NSGraphicsContext.restoreGraphicsState()
  p.lineWidth = small ? 19 : 12
  white.setStroke()
  p.stroke()
  oval(0, rim - 4, w * 1.92, 22, white.withAlphaComponent(0.85))
  NSGraphicsContext.restoreGraphicsState()
}
func art(_ n: Int, _ variant: Int) -> NSImage {
  image(n) {
    let t = NSAffineTransform()
    t.scale(by: CGFloat(n) / 1024)
    t.concat()
    let tile = NSBezierPath(
      roundedRect: NSRect(x: 98, y: 98, width: 828, height: 828), xRadius: 190, yRadius: 190)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow()
    sh.shadowOffset = NSSize(width: 0, height: -13)
    sh.shadowBlurRadius = 19
    sh.shadowColor = color(0x182041, 0.34)
    sh.set()
    color(0x29225b).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    let palettes = [
      [0x201453, 0x4b43cc, 0x818eff], [0x0b2d49, 0x057f99, 0x51d9c5],
      [0x48143d, 0xb6405d, 0xff8c68],
    ]
    gradient(tile, palettes[variant].map { color($0) }, 72)
    color(0xffffff, 0.24).setStroke()
    tile.lineWidth = 6
    tile.stroke()
    if variant == 0 {
      glass(-1, 0, n <= 32)
      glass(1, 0, n <= 32)
      spark(512, 791, 83)
      if n > 32 {
        spark(418, 817, 28)
        spark(615, 804, 34)
      }
    } else {
      glass(0, variant, n <= 32)
      spark(570, 781, 60)
      spark(434, 815, 32)
    }
  }
}
let dir = "Cheers.iconset"
for n in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let suffix = scale == 1 ? "" : "@2x"
    try save(art(n * scale, 0), "\(dir)/icon_\(n)x\(n)\(suffix).png")
  }
}
let board = image(1080, height: 410) {
  color(0xf0eff6).setFill()
  NSRect(x: 0, y: 0, width: 1080, height: 410).fill()
  for (i, name) in ["Clink", "Fizz", "Toast"].enumerated() {
    let x = CGFloat(i) * 348 + 192
    art(512, i).draw(in: NSRect(x: x - 150, y: 90, width: 300, height: 300))
    let text = NSAttributedString(
      string: name,
      attributes: [
        .font: NSFont.systemFont(ofSize: 25, weight: .semibold), .foregroundColor: color(0x201c37),
      ])
    text.draw(at: NSPoint(x: x - text.size().width / 2, y: 44))
  }
}
try save(board, "docs/icon-studies.png")
