import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

enum PairingQR {
  /// Generates a 1px-per-module grayscale CGImage with no quiet zone (add quiet zone in UI/terminal).
  static func matrix(for payload: String) -> (size: Int, modules: [Bool])? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(payload.utf8)
    filter.correctionLevel = "M"
    guard let output = filter.outputImage else { return nil }
    let width = Int(output.extent.width.rounded())
    let height = Int(output.extent.height.rounded())
    guard width > 0, width == height else { return nil }
    var pixels = [UInt8](repeating: 255, count: width * height)
    let context = CIContext(options: [.useSoftwareRenderer: false])
    context.render(
      output,
      toBitmap: &pixels,
      rowBytes: width,
      bounds: output.extent,
      format: .L8,
      colorSpace: CGColorSpaceCreateDeviceGray())
    // CoreImage renders dark modules as 0 and light modules as 255.
    return (width, pixels.map { $0 < 128 })
  }

  /// Generates a crisp high-resolution CGImage with a 4-module white quiet zone.
  static func cgImage(for payload: String, scale: Int = 10) -> CGImage? {
    guard let (size, modules) = matrix(for: payload) else { return nil }
    let quiet = 4
    let total = (size + quiet * 2) * scale
    var pixels = [UInt8](repeating: 255, count: total * total)
    for y in 0..<size {
      for x in 0..<size where modules[y * size + x] {
        let baseY = (y + quiet) * scale
        let baseX = (x + quiet) * scale
        for dy in 0..<scale {
          let row = (baseY + dy) * total + baseX
          for dx in 0..<scale { pixels[row + dx] = 0 }
        }
      }
    }
    let data = Data(pixels) as CFData
    guard let provider = CGDataProvider(data: data) else { return nil }
    return CGImage(
      width: total, height: total, bitsPerComponent: 8, bitsPerPixel: 8,
      bytesPerRow: total, space: CGColorSpaceCreateDeviceGray(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  /// Renders the QR matrix as half-block ANSI terminal art matching cheers-server pair --qr.
  static func terminalArt(for payload: String) -> String? {
    guard let (size, modules) = matrix(for: payload) else { return nil }
    func dark(_ x: Int, _ y: Int) -> Bool {
      guard x >= 0, x < size, y >= 0, y < size else { return false }
      return modules[y * size + x]
    }
    var lines: [String] = []
    let quiet = 4
    for y in stride(from: -quiet, to: size + quiet, by: 2) {
      var row = "\u{1B}[0;30;107m"
      for x in -quiet..<(size + quiet) {
        switch (dark(x, y), dark(x, y + 1)) {
        case (true, true): row.append("█")
        case (true, false): row.append("▀")
        case (false, true): row.append("▄")
        case (false, false): row.append(" ")
        }
      }
      row.append("\u{1B}[0m")
      lines.append(row)
    }
    return lines.joined(separator: "\n")
  }
}

struct PairingQRImage: View {
  let payload: String
  var size: CGFloat = 220

  var body: some View {
    if let cg = PairingQR.cgImage(for: payload) {
      Image(decorative: cg, scale: 1)
        .interpolation(.none)
        .resizable()
        .scaledToFit()
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityLabel("Pairing QR code")
    }
  }
}

struct PairingCountdownText: View {
  let expires: Double

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { tick in
      let remaining = Int((expires - tick.date.timeIntervalSince1970).rounded(.down))
      if remaining <= 0 {
        Text("Code expired. Generate a new code to pair.")
          .foregroundStyle(.orange)
      } else {
        Text(
          String(format: "Expires in %d:%02d · Single-use code", remaining / 60, remaining % 60)
        )
        .monospacedDigit()
        .foregroundStyle(.secondary)
      }
    }
  }
}
