import SwiftUI

@main
struct CheersApp: App {
  @UIApplicationDelegateAdaptor(PushNotifications.self) private var push
  @Environment(\.scenePhase) private var phase
  @StateObject private var inbox = Inbox()

  var body: some Scene {
    WindowGroup {
      Group {
        if inbox.pairing == nil { PairView(inbox: inbox) } else { InboxView(inbox: inbox) }
      }
      .preferredColorScheme(.dark)
      .tint(Metro.accent)
      .environmentObject(push)
      .onChange(of: inbox.pairing?.device.id) { _, _ in push.attach(inbox) }
      .task(id: phase) {
        guard phase == .active else { return }
        inbox.restore()
        push.attach(inbox)
        while !Task.isCancelled {
          await inbox.refresh()
          push.retryIfNeeded()
          do { try await Task.sleep(for: .seconds(inbox.error == nil ? 10 : 25)) } catch { break }
        }
      }
    }
  }
}

struct PairView: View {
  @ObservedObject var inbox: Inbox
  @State private var server = ""
  @State private var token = ""
  @State private var pin = ""
  @State private var scanning = false
  @State private var manual = false
  @State private var reset = false

  private func paste(_ text: String) {
    do {
      let config = try JSONDecoder().decode(SharedConnection.self, from: Data(text.utf8))
      server = config.endpoint
      token = config.token
      pin = config.pin
      inbox.error = nil
    } catch {
      inbox.error = "Paste the full pairing JSON with endpoint, token and pin."
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          VStack(spacing: 10) {
            Image("WelcomeMark").resizable().frame(width: 90, height: 90)
              .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
              .accessibilityHidden(true)
            Text("Cheers").font(.custom("HelveticaNeue-Light", size: Metro.Size.heading, relativeTo: .largeTitle))
              .tracking(-2)
            Text("Connect to your server to see notifications from all your devices.")
              .multilineTextAlignment(.center).foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity)
        }.listRowBackground(Color.clear)
        if inbox.restoreFailed {
          Button("Retry") { inbox.restore() }
          Button("Forget this inbox", role: .destructive) { reset = true }
            .confirmationDialog(
              "Erase saved credentials, cached messages and pending edits?", isPresented: $reset,
              titleVisibility: .visible
            ) {
              Button("Forget inbox", role: .destructive) { inbox.disconnect() }
            }
        } else {
          Section {
            Button {
              inbox.error = nil
              scanning = true
            } label: {
              Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(Metro.onAccent)
                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
          } footer: {
            Text("Scan the code displayed by your Cheers server. Each code expires after five minutes.")
              .multilineTextAlignment(.center).padding(.horizontal).padding(.top, 8)
          }
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.clear)
          .disabled(inbox.syncing)

          Section {
            DisclosureGroup("Enter Details Manually", isExpanded: $manual) {
              PasteButton(payloadType: String.self) { strings in
                if let json = strings.first { paste(json) }
              }.buttonBorderShape(.capsule)
              TextField("https://server:8743", text: $server)
                .keyboardType(.URL).accessibilityLabel("Server address")
              SecureField("Device token", text: $token).textContentType(.password)
              TextField("Certificate SHA-256 (optional)", text: $pin)
              Button {
                let connection = SharedConnection(
                  endpoint: server.trimmed, token: token.trimmed, pin: pin.trimmed)
                Task { await inbox.connect(connection) }
              } label: {
                if inbox.syncing { ProgressView() } else { Text("Connect to server").bold() }
              }.disabled(server.trimmed.isEmpty || token.trimmed.isEmpty)
            }
          } footer: {
            if manual {
              Text("Paste pairing JSON or enter the details. Verify the address and fingerprint before connecting.")
            }
          }
          .textInputAutocapitalization(.never).autocorrectionDisabled()
          .disabled(inbox.syncing)
        }
        if let error = inbox.error { Text(error).foregroundStyle(.red) }
      }.scrollContentBackground(.hidden).background(Metro.canvas)
      .scrollDismissesKeyboard(.interactively)
      .sheet(isPresented: $scanning) { PairScanner(inbox: inbox) }
    }
  }
}

extension String {
  fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
