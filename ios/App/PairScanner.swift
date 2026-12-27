import AVFoundation
import SwiftUI
import VisionKit

struct PairScanner: View {
  @ObservedObject var inbox: Inbox
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var phase
  @State private var cameraReady = false
  @State private var unavailable = false
  @State private var invite: PairingInvite?
  @State private var redeemed: SharedConnection?
  @State private var error: String?
  @State private var connecting = false

  var body: some View {
    NavigationStack {
      Group {
        if let invite {
          confirmation(invite)
        } else if unavailable {
          ContentUnavailableView {
            Label("Camera unavailable", systemImage: "camera.fill")
          } description: {
            Text(
              "Allow camera access in Settings or go back and enter the pairing details manually.")
          } actions: {
            if AVCaptureDevice.authorizationStatus(for: .video) == .denied,
              let settings = URL(string: UIApplication.openSettingsURLString)
            {
              Button("Open Settings") { openURL(settings) }
            }
          }
        } else if cameraReady && phase == .active {
          QRReader { text in
            do {
              invite = try PairingInvite(scanned: text)
              error = nil
            } catch {
              self.error = error.localizedDescription
            }
          } onFailure: {
            unavailable = true
          }
          .safeAreaInset(edge: .bottom) {
            Text(error ?? "Point the camera at the QR code on your Cheers server.")
              .font(.callout).multilineTextAlignment(.center)
              .padding().frame(maxWidth: .infinity).background(.regularMaterial)
          }
        } else {
          ProgressView("Starting camera…")
        }
      }
      .navigationTitle(invite == nil ? "Scan QR Code" : "Pair iPhone")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }.disabled(connecting)
        }
      }
      .task(id: phase) {
        guard phase == .active, invite == nil else { return }
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard !Task.isCancelled else { return }
        cameraReady =
          granted && DataScannerViewController.isSupported
          && DataScannerViewController.isAvailable
        unavailable = !cameraReady
      }
    }
    .interactiveDismissDisabled(connecting)
  }

  private func confirmation(_ code: PairingInvite) -> some View {
    Form {
      Section {
        Label("Cheers server", systemImage: "server.rack").font(.headline)
        Text(verbatim: code.endpoint).font(.body.monospaced())
        if !code.pin.isEmpty {
          DisclosureGroup("Certificate fingerprint") {
            Text(verbatim: code.pin).font(.footnote.monospaced())
          }
        }
      } footer: {
        Text("Only connect if you generated this code on a server you trust.")
      }
      if let error { Text(error).foregroundStyle(.red) }
      Button {
        connecting = true
        Task {
          defer { connecting = false }
          error = nil
          do {
            // Keep the token in memory for a retry if the first inbox fetch fails.
            if redeemed == nil { redeemed = try await code.redeem() }
            guard let redeemed else { return }
            await inbox.connect(redeemed)
            error = inbox.error
          } catch {
            self.error = error.localizedDescription
          }
        }
      } label: {
        HStack {
          Spacer()
          if connecting {
            ProgressView()
          } else {
            Text(error == nil ? "Connect" : "Try Again").bold()
          }
          Spacer()
        }
      }.disabled(connecting)
      Button("Scan Another Code") {
        invite = nil
        redeemed = nil
        error = nil
        inbox.error = nil
      }.disabled(connecting)
    }
  }
}

private struct QRReader: UIViewControllerRepresentable {
  let onScan: (String) -> Void
  let onFailure: () -> Void

  func makeCoordinator() -> Coordinator { Coordinator(reader: self) }

  func makeUIViewController(context: Context) -> DataScannerViewController {
    let scanner = DataScannerViewController(
      recognizedDataTypes: [.barcode(symbologies: [.qr])],
      isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
    scanner.delegate = context.coordinator
    do {
      try scanner.startScanning()
    } catch {
      Task { @MainActor in onFailure() }
    }
    return scanner
  }

  func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

  static func dismantleUIViewController(
    _ scanner: DataScannerViewController, coordinator: Coordinator
  ) {
    scanner.delegate = nil
    scanner.stopScanning()
  }

  final class Coordinator: DataScannerViewControllerDelegate {
    let reader: QRReader
    init(reader: QRReader) { self.reader = reader }

    func dataScanner(
      _ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
      allItems: [RecognizedItem]
    ) {
      for case .barcode(let code) in addedItems {
        if let text = code.payloadStringValue {
          reader.onScan(text)
          return
        }
      }
    }

    func dataScanner(
      _ dataScanner: DataScannerViewController,
      becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable
    ) {
      reader.onFailure()
    }
  }
}
