import AVFoundation
import SwiftUI

extension PushMode {
  var title: String {
    switch self {
    case .off: "Off"
    case .attention: "Attention only"
    case .all: "All"
    }
  }
}

extension PushSound {
  var title: String {
    switch self {
    case .silent: "Silent"
    case .system: "System default"
    default: rawValue
    }
  }

  var file: URL? {
    Bundle.main.url(forResource: rawValue, withExtension: "aiff")
  }
}

struct NotificationSettings: View {
  @ObservedObject var inbox: Inbox
  @EnvironmentObject private var push: PushNotifications
  @Environment(\.openURL) private var openURL
  @State private var addingSource = false
  @State private var newSource = ""
  @State private var player: AVAudioPlayer?

  private var preferences: Binding<PushSettings> {
    Binding(get: { inbox.notifications }, set: { push.update($0) })
  }

  private var sources: [String] {
    Set(inbox.items.map(\.source)).union(inbox.notifications.sourceSounds.keys)
      .filter { !$0.isEmpty }
      .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
  }

  private var devices: [String: String] {
    var names = Dictionary(
      inbox.items.compactMap { row in row.deviceID.map { ($0, row.deviceName ?? $0) } },
      uniquingKeysWith: { first, _ in first })
    for id in inbox.notifications.mutedDevices where names[id] == nil {
      names[id] = "Device \(id.prefix(8))"
    }
    if let id = inbox.pairing?.device.id { names[id] = nil }
    return names
  }

  var body: some View {
    let settings = inbox.notifications
    let names = devices
    Form {
      Section {
        Picker("Notify me", selection: preferences.mode) {
          ForEach(PushMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
        }.pickerStyle(.segmented)
        status
      } header: {
        Text("On this iPhone")
      } footer: {
        Text("Alerts are optional. The inbox still syncs when you open Cheers.")
      }

      if settings.mode != .off {
        Section {
          Toggle("Private previews", isOn: preferences.privatePreview)
        } header: {
          Text("Privacy")
        } footer: {
          if settings.privatePreview {
            Text(
              "Apple receives a generic alert, a notification ID and any selected sound. Tap the alert to read the message from your server."
            )
          } else {
            Text(
              "Your server sends notification content through Apple. It may appear on your Lock Screen."
            )
          }
        }
        Section {
          soundRow("Default sound", selection: preferences.sound)
          ForEach(sources, id: \.self) { source in
            sourceRow(source)
          }
          Button("Add Source", systemImage: "plus") {
            newSource = ""
            addingSource = true
          }.disabled(settings.sourceSounds.count >= 256)
        } header: {
          Text("Sounds")
        } footer: {
          Text(
            "Sources use the default sound unless you choose another. Silent still shows the alert."
          )
        }

        if !names.isEmpty {
          Section {
            ForEach(names.keys.sorted { names[$0]! < names[$1]! }, id: \.self) { id in
              Toggle(
                names[id] ?? id,
                isOn: Binding(
                  get: { !inbox.notifications.mutedDevices.contains(id) },
                  set: { allowed in
                    var updated = inbox.notifications
                    updated.mutedDevices.removeAll { $0 == id }
                    if !allowed { updated.mutedDevices.append(id) }
                    push.update(updated)
                  }
                )
              )
              .disabled(settings.mutedDevices.count >= 256 && !settings.mutedDevices.contains(id))
            }
          } header: {
            Text("Allow alerts from")
          } footer: {
            Text(
              "Devices appear here after sending a message. Turning off alerts keeps their messages in the inbox."
            )
          }
        }
      }
    }
    .navigationTitle("Notifications")
    .navigationBarTitleDisplayMode(.inline)
    .alert("Add Source", isPresented: $addingSource) {
      TextField("Source name", text: $newSource)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
      Button("Cancel", role: .cancel) {}
      Button("Add") {
        let source = newSource.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = inbox.notifications
        if updated.sourceSounds[source] == nil {
          updated.sourceSounds[source] = updated.sound
          push.update(updated)
        }
      }.disabled(
        newSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          || newSource.utf8.count > 128)
    } message: {
      Text("Use the exact source name, including capitalization.")
    }
    .onDisappear { player?.stop() }
  }

  @ViewBuilder private var status: some View {
    switch push.status {
    case .idle:
      EmptyView()
    case .saving:
      Label("Saving settings…", systemImage: "arrow.triangle.2.circlepath")
        .foregroundStyle(.secondary)
    case .registering:
      Text("Waiting for Apple to register this iPhone.").foregroundStyle(.secondary)
      if inbox.queue?.notificationsPending == true {
        Text("Previous settings may still apply until the server confirms your changes.")
          .font(.footnote).foregroundStyle(.secondary)
      }
      Button("Retry") { push.retry() }
    case .denied:
      Text("Allow notifications for Cheers in iPhone Settings.")
      Button("Open Settings") {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
          openURL(url)
        }
      }
    case .failed(let error):
      Text(error).foregroundStyle(.red)
      Text("Previous settings may still apply until the server confirms your changes.")
        .font(.footnote).foregroundStyle(.secondary)
      Button("Retry") { push.retry() }
    }
  }

  private func sourceRow(_ source: String) -> some View {
    let selection = Binding<PushSound?>(
      get: { inbox.notifications.sourceSounds[source] },
      set: { sound in
        var updated = inbox.notifications
        updated.sourceSounds[source] = sound
        push.update(updated)
      })
    return HStack {
      Picker(source, selection: selection) {
        Text("Use default").tag(PushSound?.none)
        ForEach(PushSound.allCases, id: \.self) { sound in Text(sound.title).tag(Optional(sound)) }
      }
      .disabled(inbox.notifications.sourceSounds.count >= 256 && selection.wrappedValue == nil)
      preview(selection.wrappedValue ?? inbox.notifications.sound)
    }
  }

  private func soundRow(_ title: String, selection: Binding<PushSound>) -> some View {
    HStack {
      Picker(title, selection: selection) {
        ForEach(PushSound.allCases, id: \.self) { sound in Text(sound.title).tag(sound) }
      }
      preview(selection.wrappedValue)
    }
  }

  @ViewBuilder private func preview(_ sound: PushSound) -> some View {
    if let url = sound.file {
      Button("Preview \(sound.title)", systemImage: "play.circle") {
        player?.stop()
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
      }
      .labelStyle(.iconOnly).buttonStyle(.borderless)
    }
  }
}
