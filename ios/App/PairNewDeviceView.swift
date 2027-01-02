import SwiftUI

struct PairNewDeviceView: View {
  @ObservedObject var inbox: Inbox
  @State private var deviceName = ""
  @State private var code: PairingCode?
  @State private var loading = false
  @State private var error: String?

  private func generate() {
    let trimmed = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard PairingCode.validDeviceName(trimmed), !loading else { return }
    loading = true
    error = nil
    Task {
      defer { loading = false }
      do {
        code = try await inbox.createInvite(name: trimmed)
      } catch {
        self.error = error.localizedDescription
      }
    }
  }

  var body: some View {
    Form {
      Section {
        TextField("Device name (e.g. Z Fold 8)", text: $deviceName)
          .autocorrectionDisabled()
          .onSubmit { generate() }
        Button {
          generate()
        } label: {
          HStack {
            Spacer()
            if loading {
              ProgressView()
            } else {
              Text(code == nil ? "Show QR Code" : "Generate New Code")
                .fontWeight(.semibold)
                .foregroundStyle(Metro.onAccent)
            }
            Spacer()
          }
          .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .disabled(loading || !PairingCode.validDeviceName(deviceName))
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
      } header: {
        Text("New device")
      } footer: {
        Text("Creates a single-use invitation valid for five minutes. The new device gets its own revocable token.")
      }

      if let error {
        Section {
          Text(error).foregroundStyle(.red)
        }
      }

      if let code {
        Section {
          VStack(spacing: 14) {
            PairingQRImage(payload: code.qrPayload, size: 240)
            Text("Scan in Cheers on \(code.name)")
              .font(.headline)
            Text(verbatim: code.endpoint)
              .font(.footnote.monospaced())
              .foregroundStyle(Metro.secondary)
            PairingCountdownText(expires: code.expires)
              .font(.footnote)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 10)
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(Metro.canvas)
    .navigationTitle("Pair New Device")
    .navigationBarTitleDisplayMode(.inline)
  }
}
