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

// Generate Android Vector Drawables directly from the approved SVGs.
let androidRes = URL(fileURLWithPath: "android/app/src/main/res", isDirectory: true)
let androidDrawable = androidRes.appendingPathComponent("drawable", isDirectory: true)
try FileManager.default.createDirectory(at: androidDrawable, withIntermediateDirectories: true)

func svgPaths(_ url: URL) throws -> [String] {
  let xml = try String(contentsOf: url, encoding: .utf8)
  let regex = try NSRegularExpression(pattern: #"\bd="([^"]+)""#)
  let ns = xml as NSString
  return regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)).map {
    ns.substring(with: $0.range(at: 1))
  }
}

func writeVector(_ filename: String, _ content: String) throws {
  try content.write(
    to: androidDrawable.appendingPathComponent(filename), atomically: true, encoding: .utf8)
}

let softDir = approved.appendingPathComponent("soft", isDirectory: true)
let softFiles = try FileManager.default.contentsOfDirectory(
  at: softDir, includingPropertiesForKeys: nil
).filter { $0.pathExtension == "svg" }.sorted { $0.lastPathComponent < $1.lastPathComponent }

for file in softFiles {
  let name = file.deletingPathExtension().lastPathComponent
  let paths = try svgPaths(file)
  let pathLines = paths.map { d in
    """
      <path
          android:fillColor="#00000000"
          android:pathData="\(d)"
          android:strokeColor="#FFFFFFFF"
          android:strokeLineCap="round"
          android:strokeLineJoin="round"
          android:strokeWidth="1.8" />
    """
  }.joined(separator: "\n")
  try writeVector(
    "ic_soft_\(name).xml",
    """
    <!-- Generated from design/icons/approved/soft/\(name).svg by scripts/icons.swift. -->
    <vector xmlns:android="http://schemas.android.com/apk/res/android"
        android:width="24dp"
        android:height="24dp"
        android:viewportWidth="24"
        android:viewportHeight="24">
    \(pathLines)
    </vector>
    """)
}

let cuePath = try svgPaths(approved.appendingPathComponent("cue.svg")).first!
try writeVector(
  "ic_welcome_mark.xml",
  """
  <!-- Generated from design/icons/approved/cue-dark.svg by scripts/icons.swift. -->
  <vector xmlns:android="http://schemas.android.com/apk/res/android"
      android:width="100dp"
      android:height="100dp"
      android:viewportWidth="100"
      android:viewportHeight="100">
    <path
        android:fillColor="#FF080908"
        android:pathData="M0,0h100v100h-100z" />
    <path
        android:fillColor="#FFC1FC4C"
        android:fillType="evenOdd"
        android:pathData="\(cuePath)" />
  </vector>
  """)

try writeVector(
  "ic_launcher_background.xml",
  """
  <!-- Generated from design/icons/approved/cue-dark.svg by scripts/icons.swift. -->
  <vector xmlns:android="http://schemas.android.com/apk/res/android"
      android:width="108dp"
      android:height="108dp"
      android:viewportWidth="108"
      android:viewportHeight="108">
    <path
        android:fillColor="#FF080908"
        android:pathData="M0,0h108v108h-108z" />
  </vector>
  """)

func launcherLayer(_ color: String) -> String {
  """
  <!-- Generated from design/icons/approved/cue.svg by scripts/icons.swift. -->
  <vector xmlns:android="http://schemas.android.com/apk/res/android"
      android:width="108dp"
      android:height="108dp"
      android:viewportWidth="108"
      android:viewportHeight="108">
    <group
        android:scaleX="0.72"
        android:scaleY="0.72"
        android:translateX="18"
        android:translateY="18">
      <path
          android:fillColor="\(color)"
          android:fillType="evenOdd"
          android:pathData="\(cuePath)" />
    </group>
  </vector>
  """
}

try writeVector("ic_launcher_foreground.xml", launcherLayer("#FFC1FC4C"))
try writeVector("ic_launcher_monochrome.xml", launcherLayer("#FFFFFFFF"))

let statusIdlePath = try svgPaths(approved.appendingPathComponent("status-idle.svg")).first!
let statusUnreadPath = try svgPaths(approved.appendingPathComponent("status-unread.svg")).first!
let statusAttentionPaths = try svgPaths(approved.appendingPathComponent("status-attention.svg"))

for (name, pathData) in [("idle", statusIdlePath), ("unread", statusUnreadPath)] {
  try writeVector(
    "ic_status_\(name).xml",
    """
    <!-- Generated from design/icons/approved/status-\(name).svg by scripts/icons.swift. -->
    <vector xmlns:android="http://schemas.android.com/apk/res/android"
        android:width="24dp"
        android:height="24dp"
        android:viewportWidth="24"
        android:viewportHeight="24">
      <group
          android:translateX="4"
          android:translateY="4">
        <path
            android:fillColor="#FFFFFFFF"
            android:fillType="evenOdd"
            android:pathData="\(pathData)" />
      </group>
    </vector>
    """)
}

try writeVector(
  "ic_status_attention.xml",
  """
  <!-- Generated from design/icons/approved/status-attention.svg by scripts/icons.swift. -->
  <vector xmlns:android="http://schemas.android.com/apk/res/android"
      android:width="24dp"
      android:height="24dp"
      android:viewportWidth="26"
      android:viewportHeight="26">
    <group android:translateY="3.5">
      <group
          android:translateX="1"
          android:translateY="1.5">
        <path
            android:fillColor="#FFFFFFFF"
            android:fillType="evenOdd"
            android:pathData="\(statusAttentionPaths[0])" />
      </group>
      <path
          android:fillColor="#FFFFFFFF"
          android:pathData="\(statusAttentionPaths[1])" />
    </group>
  </vector>
  """)
