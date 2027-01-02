import UIKit
import XCTest

@testable import Cheers

final class PairingTests: XCTestCase {
  private func payload(
    endpoint: String = "https://192.168.1.20:8743", pin: String = "",
    invite: String = String(repeating: "a", count: 41) + "_-"
  ) throws -> String {
    let data = try JSONEncoder().encode(["endpoint": endpoint, "pin": pin, "invite": invite])
    return String(decoding: data, as: UTF8.self)
  }

  func testScannedInviteKeepsTheServerAndFingerprint() throws {
    let pin = String(repeating: "a9", count: 32)
    let code = try PairingInvite(scanned: payload(pin: pin))
    XCTAssertEqual(code.endpoint, "https://192.168.1.20:8743")
    XCTAssertEqual(code.pin, pin)
    let trusted = try PairingInvite(scanned: payload(endpoint: "https://cheers.example.com"))
    XCTAssertEqual(trusted.pin, "")
  }

  func testGeneratedPairingCodeRoundTripsThroughScannerAndQRImage() throws {
    let pin = String(repeating: "b4", count: 32)
    let generated = PairingCode(
      name: "Z Fold 8", endpoint: "https://192.168.1.20:8743", pin: pin,
      invite: String(repeating: "c", count: 41) + "-_", expires: 1_800_000_000)
    let scanned = try PairingInvite(scanned: generated.qrPayload)
    XCTAssertEqual(scanned.endpoint, generated.endpoint)
    XCTAssertEqual(scanned.pin, generated.pin)
    let image = try XCTUnwrap(PairingQR.cgImage(for: generated.qrPayload))
    XCTAssertGreaterThan(image.width, 100)
    XCTAssertEqual(image.width, image.height)
  }

  func testRejectsUnrelatedCodesAndUnsafePairingDetails() throws {
    for text in [
      "https://example.com", "{}", try payload(endpoint: "http://localhost"),
      try payload(endpoint: "https://user@server"), try payload(endpoint: "https://host?secret"),
      try payload(endpoint: "https://host\n"), try payload(pin: "wrong"),
      try payload(invite: "short"), try payload(invite: String(repeating: "+", count: 43)),
      #"{"endpoint":"https://server","pin":"","token":"permanent"}"#,
    ] {
      XCTAssertThrowsError(try PairingInvite(scanned: text))
    }
  }

  func testBundledAppIconIsNotBlank() throws {
    let icons = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any])
    let primary = try XCTUnwrap(icons["CFBundlePrimaryIcon"] as? [String: Any])
    let name = try XCTUnwrap((primary["CFBundleIconFiles"] as? [String])?.first)
    let url = try XCTUnwrap(Bundle.main.url(forResource: name + "@2x", withExtension: "png"))
    let icon = try XCTUnwrap(UIImage(contentsOfFile: url.path)?.cgImage)
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.draw(icon, in: CGRect(x: 0, y: 0, width: 16, height: 16))
    let pixels = UnsafeRawBufferPointer(start: try XCTUnwrap(context.data), count: 16 * 16)
    XCTAssertGreaterThan(Set(pixels).count, 1, "App icon has a single flat color")
  }
}
