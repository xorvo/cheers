import SwiftUI

enum InboxFilter: String, CaseIterable {
  case all = "All"
  case unread = "Unread"
  case attention = "Attention"
  case saved = "Saved"

  func includes(_ item: SharedItem) -> Bool {
    switch self {
    case .all: return true
    case .unread: return !item.read
    case .attention: return item.attention && !item.read
    case .saved: return item.pinned
    }
  }
}

struct InboxView: View {
  @ObservedObject var inbox: Inbox
  @State private var filter = InboxFilter.all
  @State private var device: String?
  @State private var query = ""
  @State private var settings = false
  @State private var deleting: SharedItem?

  private func matches(_ row: SharedItem) -> Bool {
    guard (device == nil || row.deviceID == device), filter.includes(row) else { return false }
    if query.isEmpty { return true }
    let fields: [String?] = [
      row.title, row.subtitle, row.message, row.source, row.thread, row.deviceName, row.url,
    ]
    return fields.contains { $0?.localizedCaseInsensitiveContains(query) == true }
  }

  private func controls(devices: [String: String], unreadCount: Int) -> some View {
    Section {
      Picker("Filter", selection: $filter) {
        ForEach(InboxFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      HStack {
        Menu {
          Picker("Device", selection: $device) {
            Text("All devices").tag(String?.none)
            ForEach(devices.keys.sorted { devices[$0]! < devices[$1]! }, id: \.self) { id in
              Text(devices[id] ?? id).tag(Optional(id))
            }
          }
        } label: {
          Label(device.flatMap { devices[$0] } ?? "All devices", systemImage: "chevron.down")
            .lineLimit(1)
        }
        Spacer()
        if inbox.pending > 0 {
          Text("\(inbox.pending) pending").foregroundStyle(.secondary)
        } else {
          Text("\(unreadCount) unread").foregroundStyle(.secondary)
        }
      }.font(.subheadline)
      if let error = inbox.error {
        Label(error, systemImage: "icloud.slash").font(.footnote).foregroundStyle(.secondary)
        Button("Retry sync") { Task { await inbox.refresh() } }.disabled(inbox.syncing)
      }
    }.listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets())
  }

  private func notificationRow(_ row: SharedItem) -> some View {
    NavigationLink(value: row.id) {
      NotificationRow(item: row)
    }
    .swipeActions(edge: .leading) {
      Button(
        row.read ? "Unread" : "Read", systemImage: row.read ? "envelope" : "envelope.open"
      ) {
        inbox.edit(SharedChange(kind: "patch", id: row.id, read: !row.read))
      }.tint(.indigo)
    }
    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
      Button("Delete", systemImage: "trash") { deleting = row }.tint(.red)
      Button(
        row.pinned ? "Unsave" : "Save",
        systemImage: row.pinned ? "bookmark.slash" : "bookmark"
      ) {
        inbox.edit(SharedChange(kind: "patch", id: row.id, pinned: !row.pinned))
      }.tint(.orange)
    }
  }

  var body: some View {
    let rows = inbox.items
    let devices = Dictionary(
      rows.compactMap { row in
        row.deviceID.map { ($0, row.deviceName ?? $0) }
      }, uniquingKeysWith: { first, _ in first })
    let visible = rows.filter(matches)
    let unreadCount = visible.filter { !$0.read }.count
    NavigationStack(path: $inbox.path) {
      List {
        controls(devices: devices, unreadCount: unreadCount)
        if visible.isEmpty {
          ContentUnavailableView(
            rows.isEmpty ? "You’re all caught up" : "No matches",
            systemImage: rows.isEmpty ? "checkmark.circle" : "magnifyingglass",
            description: Text(
              rows.isEmpty ? "New messages will appear here." : "Try another filter or search.")
          ).listRowBackground(Color.clear)
        }
        ForEach(visible) { row in
          notificationRow(row)
        }
      }
      .navigationTitle("Inbox")
      .navigationDestination(for: String.self) { id in DetailView(inbox: inbox, id: id) }
      .onChange(of: inbox.path) { _, path in
        if !path.isEmpty {
          settings = false
          deleting = nil
        }
      }
      .onChange(of: devices) { _, names in
        if let device, names[device] == nil { self.device = nil }
      }
      .refreshable { await inbox.refresh() }
      .searchable(text: $query, prompt: "Search notifications")
      .toolbar {
        Button("Settings", systemImage: inbox.error == nil ? "gearshape" : "icloud.slash") {
          settings = true
        }
        .badge(inbox.queue?.notificationsPending == true ? 1 : 0)
      }
      .sheet(isPresented: $settings) { ConnectionView(inbox: inbox) }
      .confirmationDialog(
        "Delete this notification on all devices?",
        isPresented: Binding(
          get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting
      ) { row in
        Button("Delete everywhere", role: .destructive) {
          inbox.edit(SharedChange(kind: "delete", id: row.id))
        }
      }
    }
  }
}

private struct NotificationRow: View {
  let item: SharedItem

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        if item.attention && !item.read {
          Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
            .accessibilityLabel("Needs attention")
        } else if !item.read {
          Circle().fill(.indigo).frame(width: 8, height: 8).accessibilityLabel("Unread")
        }
        Text(NotificationContent.preview(item.title))
          .fontWeight(item.read ? .medium : .semibold).lineLimit(2)
        Spacer()
        if item.pinned {
          Image(systemName: "bookmark.fill").foregroundStyle(.indigo).accessibilityLabel("Saved")
        }
      }
      if let subtitle = item.subtitle {
        Text(NotificationContent.preview(subtitle)).font(.caption).foregroundStyle(.secondary)
      }
      Text(NotificationContent.preview(item.message)).lineLimit(3).font(.subheadline)
        .foregroundStyle(item.read ? .secondary : .primary)
      if let host = SharedWebLink.parse(item.url)?.host {
        Label(host, systemImage: "link").lineLimit(1).font(.caption).foregroundStyle(.tint)
      }
      if let progress = item.progress {
        HStack {
          ProgressView(value: Double(progress), total: 100)
          Text("\(progress)%").monospacedDigit().font(.caption)
        }
      }
      HStack {
        Text([item.source, item.deviceName].compactMap { $0 }.joined(separator: " · "))
          .lineLimit(1)
        Spacer()
        let date = Date(timeIntervalSince1970: item.date)
        Text(date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
          .lineLimit(1)
      }.font(.caption).foregroundStyle(.secondary)
    }.padding(.vertical, 5)
  }
}

private struct DetailView: View {
  @ObservedObject var inbox: Inbox
  let id: String
  @Environment(\.dismiss) private var dismiss
  @State private var confirm = false
  var body: some View {
    Group {
      if let row = inbox.items.first(where: { $0.id == id }) {
        let content = NotificationContent(row)
        List {
          Section {
            VStack(alignment: .leading, spacing: 10) {
              if row.attention {
                Label("Flagged for attention", systemImage: "exclamationmark.circle.fill")
                  .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
              }
              Text(content.title).font(.title2.bold())
              if let subtitle = content.subtitle { Text(subtitle).foregroundStyle(.secondary) }
              if !row.message.isEmpty { Text(content.message).padding(.top, 4) }
            }.textSelection(.enabled).padding(.vertical, 6)
            if let progress = row.progress {
              ProgressView(value: Double(progress), total: 100) {
                Text("Progress")
              } currentValueLabel: {
                Text("\(progress)%").monospacedDigit()
              }
            }
          }
          if !content.links.isEmpty {
            Section {
              ForEach(content.links, id: \.self) { url in WebLinkRow(url: url) }
            }
          }
          Section {
            LabeledContent("Source", value: row.source)
            if let device = row.deviceName { LabeledContent("Device", value: device) }
            if let thread = row.thread { LabeledContent("Thread", value: thread) }
            LabeledContent("Received", value: Date(timeIntervalSince1970: row.date).formatted())
          }
          Section {
            Button(row.read ? "Mark unread" : "Mark read") {
              inbox.edit(SharedChange(kind: "patch", id: id, read: !row.read))
            }
            Button(row.pinned ? "Unsave" : "Save") {
              inbox.edit(SharedChange(kind: "patch", id: id, pinned: !row.pinned))
            }
            Button("Delete", role: .destructive) { confirm = true }
              .confirmationDialog(
                "Delete this notification on all devices?", isPresented: $confirm,
                titleVisibility: .visible
              ) {
                Button("Delete everywhere", role: .destructive) {
                  inbox.edit(SharedChange(kind: "delete", id: id))
                  dismiss()
                }
              }
          }
          if let error = inbox.error { Text(error).foregroundStyle(.secondary) }
        }.task(id: row.id) {
          if !row.read { inbox.edit(SharedChange(kind: "patch", id: row.id, read: true)) }
        }
      } else if inbox.syncing {
        ProgressView("Loading notification…")
      } else {
        ContentUnavailableView {
          Label("Notification unavailable", systemImage: inbox.error == nil ? "tray" : "icloud.slash")
        } description: {
          Text(inbox.error ?? "This notification may have been removed or replaced.")
        } actions: {
          Button("Retry sync") { Task { await inbox.refresh() } }
        }
      }
    }.navigationTitle("Notification").navigationBarTitleDisplayMode(.inline)
  }
}

private struct WebLinkRow: View {
  let url: URL
  @Environment(\.openURL) private var openURL
  @State private var failed = false

  var body: some View {
    HStack(spacing: 16) {
      Button {
        openURL(url) { accepted in failed = !accepted }
      } label: {
        VStack(alignment: .leading, spacing: 6) {
          Label("Open in Browser", systemImage: "arrow.up.right.square").font(.headline)
          Text(url.absoluteString).font(.footnote).foregroundStyle(Color.primary)
            .multilineTextAlignment(.leading)
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      Button("Copy Link", systemImage: "doc.on.doc") {
        UIPasteboard.general.url = url
      }.labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
    }
    .buttonStyle(.borderless)
    .padding(.vertical, 4)
    .alert("Couldn’t open the link", isPresented: $failed) {
      Button("OK", role: .cancel) {}
    } message: {
      Text("Copy the link and paste it into your browser.")
    }
  }
}

private struct ConnectionView: View {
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
        if let pairing = inbox.pairing {
          Section("Connection") {
            LabeledContent("Device", value: pairing.device.name)
            LabeledContent("Server", value: pairing.connection.endpoint)
            if let time = inbox.lastSync { LabeledContent("Last sync", value: time.formatted()) }
            LabeledContent("Pending changes", value: String(inbox.pending))
            if let error = inbox.error { Text(error).foregroundStyle(.red) }
            Button("Sync now") { Task { await inbox.refresh() } }.disabled(inbox.syncing)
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
