import SwiftUI

struct ConnectionView: View {
  @ObservedObject var inbox: Inbox
  @EnvironmentObject private var push: PushNotifications
  @Environment(\.dismiss) private var dismiss
  @State private var confirm = false
  @State private var disconnecting = false
  @State private var confirmLocalRemoval = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          NavigationLink {
            NotificationSettings(inbox: inbox)
          } label: {
            LabeledContent {
              Text(
                inbox.queue?.notificationsPending == true
                  ? "Pending" : inbox.notifications.mode.title)
            } label: {
              Label("Notifications", systemImage: "bell.badge")
            }
          }
          if case .failed = push.status {
            Text("Notification settings haven’t synced. Open Notifications to retry.")
              .font(.footnote).foregroundStyle(.orange)
          }
        }
        GestureSettings()
        if let pairing = inbox.pairing {
          Section("Connection") {
            LabeledContent {
              Text(pairing.device.name)
            } label: {
              Label("Device", image: .softPaired)
            }
            LabeledContent("Server", value: pairing.connection.endpoint)
            if let time = inbox.lastSync { LabeledContent("Last sync", value: time.formatted()) }
            LabeledContent("Pending changes", value: String(inbox.pending))
            if let error = inbox.error { Text(error).foregroundStyle(.red) }
            Button("Sync now", image: .softSync) { Task { await inbox.refresh() } }.disabled(
              inbox.syncing)
            NavigationLink {
              PairNewDeviceView(inbox: inbox)
            } label: {
              Label("Pair a new device", systemImage: "qrcode")
            }
          }
        }
        Section {
          Button("Disconnect", role: .destructive) { confirm = true }.disabled(inbox.syncing)
            .confirmationDialog(
              "Remove this inbox and discard \(inbox.pending) pending edits on this iPhone?",
              isPresented: $confirm, titleVisibility: .visible
            ) {
              Button("Disconnect", role: .destructive) {
                disconnecting = true
                Task {
                  await push.disconnect()
                  disconnecting = false
                  if inbox.pairing != nil, inbox.queue?.notificationsPending == true {
                    confirmLocalRemoval = true
                  }
                }
              }
            }
          if disconnecting { ProgressView("Turning off notifications…") }
        } footer: {
          Text(
            "Disconnecting removes this phone’s cache and token. Server history stays intact. Revoke the token on your server if you no longer need it."
          )
        }
      }.disabled(disconnecting)
        .interactiveDismissDisabled(disconnecting)
        .alert(
          "Your server hasn’t confirmed that alerts are off.", isPresented: $confirmLocalRemoval
        ) {
          Button("Keep Trying", role: .cancel) {}
          Button("Forget Locally", role: .destructive) {
            inbox.disconnect()
          }
        } message: {
          Text(
            "If you forget this iPhone now, revoke its device token on the server to stop messages from going to Apple."
          )
        }
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { dismiss() }.disabled(disconnecting) }
    }
  }
}
