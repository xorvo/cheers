import QuickLookThumbnailing
import SwiftUI

private let accent = Color(
  nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 193 / 255, green: 252 / 255, blue: 76 / 255, alpha: 1)
      : NSColor(srgbRed: 0.20, green: 0.38, blue: 0.04, alpha: 1)
  })
private let ember = Color.orange
private let appArtwork = Bundle.main.url(forResource: "Cheers", withExtension: "icns").flatMap(
  NSImage.init(contentsOf:))

struct InboxView: View {
  @ObservedObject var model: InboxModel
  @FocusState private var searching: Bool
  @State private var confirmClear = false

  @State private var expanded: String?
  @AppStorage("grouping") private var grouping = "Date"
  private var count: Int { model.items.filter { !$0.read }.count }
  private var sections: [(String, [Entry])] {
    let calendar = Calendar.current
    let rows = model.visible
    var keys = [String]()
    var groups = [String: [Entry]]()
    for row in rows {
      let key =
        grouping == "Source"
        ? row.source
        : grouping == "Project"
          ? row.project
          : grouping == "Device"
            ? row.deviceName ?? "Local only"
            : calendar.isDateInToday(row.date)
              ? "Today"
              : calendar.isDateInYesterday(row.date)
                ? "Yesterday" : row.date.formatted(date: .abbreviated, time: .omitted)
      if groups[key] == nil { keys.append(key) }
      groups[key, default: []].append(row)
    }
    return keys.map { ($0, groups[$0] ?? []) }
  }
  var body: some View {
    VStack(spacing: 0) {
      header
      if let message = model.error {
        HStack {
          Text(message).font(.callout)
          Spacer()
          Button("Dismiss") { model.error = nil }
        }
        .padding(10).background(ember.opacity(0.12))
      }
      if model.settings {
        PreferencesView(model: model)
      } else {
        controls
        Divider()
        if model.visible.isEmpty { empty } else { list }
        Divider()
        footer
      }
    }
    .frame(width: 408, height: 550)
    .background(.regularMaterial)
    .tint(accent)
  }
  private var header: some View {
    HStack(spacing: 9) {
      if model.settings {
        icon("chevron.left", "Back") { model.settings = false }
      } else {
        Image(nsImage: appArtwork ?? NSApp.applicationIconImage).resizable().frame(
          width: 31, height: 31)
      }
      Text(model.settings ? "Settings" : (CheersProfile.preview ? "Cheers Preview" : "Cheers"))
        .font(
          .system(size: 19, weight: .bold, design: .rounded))
      if count > 0 && !model.settings {
        Text("\(count)").font(.system(size: 11, weight: .bold)).foregroundStyle(accent)
          .padding(.horizontal, 7).padding(.vertical, 3).background(
            accent.opacity(0.12), in: Capsule())
      }
      Spacer()
      if model.connected != nil && !model.demo {
        icon(
          model.syncFailure == nil ? "arrow.triangle.2.circlepath" : "exclamationmark.icloud",
          model.syncStatus + " · Sync now"
        ) { model.syncNow() }
        .disabled(model.syncing)
      }
      if model.busy { ProgressView().controlSize(.small) }
      if model.demo { Button("Exit demo") { model.configure("inbox") }.buttonStyle(.borderless) }
      if !model.settings {
        icon("magnifyingglass", "Search (⌘F)") {
          model.searchVisible.toggle()
          if !model.searchVisible { model.search = "" }
        }
        Menu {
          Picker("Group by", selection: $grouping) {
            ForEach(["Date", "Source", "Project", "Device"], id: \.self) { Text($0) }
          }
          Divider()
          if model.connected != nil && !model.demo {
            Menu("Device") {
              Button("All devices") { model.device = nil }
              ForEach(model.devices, id: \.id) { device in
                Button(device.name) { model.device = device.id }
              }
            }
          }
          Button("All sources") { model.source = nil }
          ForEach(model.sources, id: \.self) { name in
            Button(name) { model.source = name }
          }
          Divider()
          Button("Settings…") { model.settings = true }.disabled(model.demo)
          Button("Quit Cheers Inbox") { NSApp.terminate(nil) }
        } label: {
          Image(systemName: "ellipsis.circle").font(.system(size: 16))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(
          "Options and settings")
      } else {
        Button("Done") { model.settings = false }.buttonStyle(.borderless)
      }
    }.padding(.horizontal, 17).frame(height: 60)
  }
  private var controls: some View {
    VStack(spacing: 10) {
      if model.searchVisible {
        TextField("Search messages, projects and senders", text: $model.search)
          .textFieldStyle(.roundedBorder).focused($searching)
          .onAppear { searching = true }.onSubmit {
            searching = false
            model.selected = model.visible.first?.id
          }
      }
      if let device = model.devices.first(where: { $0.id == model.device }) {
        Button {
          model.device = nil
        } label: {
          Label { Text(device.name) } icon: { IconArtwork.image("xmark", size: 15) }.lineLimit(1)
        }.buttonStyle(.plain)
      }
      if let source = model.source {
        Button {
          model.source = nil
        } label: {
          Label { Text(source) } icon: { IconArtwork.image("xmark", size: 15) }
        }.buttonStyle(.plain)
      }
      HStack(spacing: 3) {
        ForEach(InboxFilter.allCases, id: \.self) { option in
          let active = model.filter == option
          Button {
            model.filter = option
          } label: {
            HStack(spacing: 4) {
              if option == .attention && model.items.contains(where: \.needsAttention) {
                Circle().fill(ember).frame(width: 6, height: 6)
              }
              Text(option.rawValue).font(.system(size: 12, weight: active ? .semibold : .medium))
            }.frame(maxWidth: .infinity).frame(height: 26)
              .background(
                active ? Color(nsColor: .controlBackgroundColor) : .clear,
                in: RoundedRectangle(cornerRadius: 7)
              )
              .contentShape(Rectangle())
          }.buttonStyle(.plain).foregroundStyle(active ? .primary : .secondary)
        }
      }.padding(3).background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
    }.padding(.horizontal, 16).padding(.bottom, 13)
  }
  private var list: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 2) {
          ForEach(sections, id: \.0) { section in
            Text(section.0).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
              .padding(.leading, 11).padding(.top, 12).padding(.bottom, 3)
            ForEach(section.1) { item in
              InboxRow(model: model, item: item, expanded: $expanded).id(item.id)
            }
          }
        }.padding(.horizontal, 8).padding(.bottom, 10)
      }.onChange(of: model.selected) { id in if let id { proxy.scrollTo(id) } }
    }
  }
  private var empty: some View {
    VStack(spacing: 10) {
      IconArtwork.image(model.filter == .saved ? "bookmark" : "checkmark", size: 34).foregroundStyle(accent)
      Text(
        !model.search.isEmpty
          ? "No results" : model.filter == .saved ? "No saved items" : "You’re all caught up"
      ).font(.headline)
      Text(
        model.filter == .all && model.search.isEmpty
          ? "New Cheers notifications will appear here." : "Try a different filter or search."
      )
      .font(.callout).foregroundStyle(.secondary)
      if model.items.isEmpty && !model.demo {
        Button("Explore the demo") { model.configure("demo") }.buttonStyle(.borderless)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  private var footer: some View {
    HStack(spacing: 12) {
      Button {
        model.edit { $0.read = true }
      } label: {
        Label { Text("Mark all read") } icon: { IconArtwork.image("envelope.open", size: 16) }
      }
      .disabled(count == 0)
      Spacer()
      if confirmClear {
        Button("Cancel") { confirmClear = false }
        Button(
          model.connected == nil || model.demo ? "Clear unsaved" : "Clear on all devices",
          role: .destructive
        ) {
          model.remove()
          confirmClear = false
        }
      } else {
        icon("trash", "Clear unsaved history") { confirmClear = true }.disabled(model.items.isEmpty)
        icon("gearshape", "Settings (⌘,)") { model.settings = true }.disabled(model.demo)
      }
    }.buttonStyle(.plain).font(.callout).foregroundStyle(.secondary).padding(.horizontal, 18).frame(
      height: 44)
  }
}

private func icon(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
  Button(action: action) {
    IconArtwork.image(symbol, size: 16).frame(width: 22, height: 24).contentShape(
      Rectangle())
  }
  .buttonStyle(.plain).help(name).accessibilityLabel(name)
}

private struct InboxRow: View {
  @ObservedObject var model: InboxModel
  let item: Entry
  @Binding var expanded: String?
  @State private var hover = false
  @State private var thumbnail: NSImage?
  private var highlighted: Bool { hover || model.selected == item.id }
  private var color: Color {
    if item.needsAttention { return ember }
    if item.progress != nil { return .teal }
    return item.source == "aw" ? accent : .blue
  }
  private var symbol: String {
    if item.needsAttention { return "exclamationmark.circle" }
    if item.progress != nil { return "hammer.fill" }
    if item.subtitle?.lowercased() == "pdf" { return "doc.richtext.fill" }
    if item.preview != nil { return "photo.fill" }
    if item.source == "aw" { return "terminal.fill" }
    if item.url != nil { return "arrow.up.right" }
    return "bell.fill"
  }
  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      Button {
        model.open(item)
      } label: {
        HStack(alignment: .top, spacing: 10) {
          ZStack {
            RoundedRectangle(cornerRadius: 11).fill(color.opacity(0.12))
            IconArtwork.image(symbol, size: 20).foregroundStyle(
              color)
          }.frame(width: 36, height: 36)
          VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
              if !item.read {
                Rectangle().fill(item.needsAttention ? ember : accent).frame(width: 6, height: 6)
                  .accessibilityLabel("Unread")
              }
              Text(item.title).font(.system(size: 13, weight: item.read ? .medium : .semibold))
                .lineLimit(1)
              if item.pinned {
                IconArtwork.image("bookmark", size: 14).accessibilityLabel("Saved").foregroundStyle(accent)
              }
              Spacer(minLength: 3)
              TimelineView(.periodic(from: .now, by: 60)) { tick in
                let minutes = max(0, Int(tick.date.timeIntervalSince(item.date) / 60))
                Text(
                  minutes < 1
                    ? "now"
                    : minutes < 60
                      ? "\(minutes)m"
                      : minutes < 1440
                        ? "\(minutes/60)h" : item.date.formatted(date: .omitted, time: .shortened)
                )
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
              }
            }
            if let deviceName = item.deviceName {
              Text(item.source + " · " + deviceName).font(.caption).foregroundStyle(.secondary)
                .lineLimit(1)
            }
            if let subtitle = item.subtitle {
              Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(item.message).font(.system(size: 13)).foregroundStyle(
              item.read ? .secondary : .primary
            )
            .lineLimit(expanded == item.id ? nil : 2).multilineTextAlignment(.leading)
            if let percent = item.progress {
              HStack {
                ProgressView(value: Double(percent), total: 100).tint(color)
                Text("\(percent)%").font(.caption).monospacedDigit()
              }
            }
            if let name = item.actionName {
              HStack(spacing: 4) {
                Text(name)
                IconArtwork.image("arrow.up.right", size: 13)
              }.font(.system(size: 11, weight: .semibold)).foregroundStyle(
                item.needsAttention ? .primary : color
              ).padding(.top, 1)
            }
            if expanded == item.id {
              Text(item.source + " · " + item.date.formatted()).font(.caption).foregroundStyle(
                .secondary)
              if let target = item.onClick?.joined(separator: " ") ?? item.reveal ?? item.url ?? item.sharedLink {
                Text(target).font(.system(size: 10, design: .monospaced)).foregroundStyle(
                  .secondary
                ).lineLimit(6)
              }
            }
          }
          if let thumbnail {
            Image(nsImage: thumbnail).resizable().scaledToFit().frame(width: 48, height: 48)
              .clipShape(RoundedRectangle(cornerRadius: 5))
          }
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }.buttonStyle(.plain).help(item.actionName ?? "Mark read")
      VStack(spacing: 2) {
        Menu {
          actions
        } label: {
          Image(systemName: "ellipsis").frame(width: 18, height: 16)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.secondary).help(
          "Notification options")
        if highlighted {
          icon(item.read ? "envelope" : "envelope.open", item.read ? "Mark unread" : "Mark read") {
            model.edit(item.id) { $0.read.toggle() }
          }
        }
      }.frame(width: 20)
    }.padding(.horizontal, 11).padding(.vertical, 10)
      .background(background, in: RoundedRectangle(cornerRadius: 12))
      .contextMenu { actions }
      .onHover { hover = $0 }
      .task(id: item.preview) {
        guard let path = item.preview else { return }
        let request = QLThumbnailGenerator.Request(
          fileAt: URL(fileURLWithPath: path), size: CGSize(width: 72, height: 72), scale: 2,
          representationTypes: .thumbnail)
        if let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(
          for: request)
        {
          thumbnail = result.nsImage
        }
      }
  }
  private var background: Color {
    if highlighted { return Color.primary.opacity(0.075) }
    if item.needsAttention { return ember.opacity(0.09) }
    return item.read ? .clear : accent.opacity(0.055)
  }
  @ViewBuilder private var actions: some View {
    if let link = SharedWebLink.parse(item.sharedLink), let host = link.host {
      Link("Open \(host)", destination: link)
    }
    Button(expanded == item.id ? "Collapse" : "Show details") {
      expanded = expanded == item.id ? nil : item.id
    }
    Button(item.read ? "Mark unread" : "Mark read") { model.edit(item.id) { $0.read.toggle() } }
    Button(item.pinned ? "Unsave" : "Save") { model.edit(item.id) { $0.pinned.toggle() } }
    Divider()
    Button(item.deviceID == nil ? "Remove" : "Remove on all devices", role: .destructive) {
      model.remove(item.id)
    }
  }
}

private struct PreferencesView: View {
  @ObservedObject var model: InboxModel
  @State private var source = "aw"

  var body: some View {
    Form {
      Picker("Open Inbox", selection: $model.shortcut) {
        ForEach(["Off", "⌃⌥I", "⇧⌘I"], id: \.self) { Text($0) }
      }.onChange(of: model.shortcut) { _ in model.applyShortcut() }
      SharedSettings(model: model)
      Section("Sound") {
        Picker("Source", selection: $source) {
          ForEach(model.sources, id: \.self) { Text($0) }
        }
        HStack {
          Picker(
            "Sound",
            selection: Binding(
              get: { model.prefs.sounds[source] ?? "Sender" },
              set: { value in
                model.prefs.sounds[source] = value == "Sender" ? nil : value
                model.save()
              })
          ) {
            ForEach(
              [
                "Sender", "Clink", "Bloom", "Pebble", "Pop", "Knock", "Drift", "Success", "Failure",
              ], id: \.self
            ) { Text($0) }
          }
          if let name = model.prefs.sounds[source] {
            icon("play.circle", "Preview sound") { model.play(name) }
          }
        }
        Toggle(
          "Mute this source",
          isOn: Binding(
            get: { model.prefs.muted.contains(source) },
            set: { muted in
              if muted {
                model.prefs.muted.insert(source)
              } else {
                model.prefs.muted.remove(source)
              }
              model.save()
            }))
        Toggle("Quiet hours", isOn: $model.prefs.quiet)
        if model.prefs.quiet {
          HStack {
            Picker("From", selection: $model.prefs.start) {
              ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)) }
            }
            Picker("To", selection: $model.prefs.end) {
              ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)) }
            }
          }
        }
      }
      Section("Local history") {
        Toggle("Save notifications on this Mac", isOn: $model.prefs.record)
        Picker("Keep unsaved items", selection: $model.prefs.retention) {
          ForEach([1, 7, 30, 90], id: \.self) { Text($0 == 1 ? "1 day" : "\($0) days") }
        }
        Text("Saved items stay until removed. Changes to retention apply immediately.").font(
          .caption
        ).foregroundStyle(.secondary)
      }
      Button("Quit Cheers Inbox") { NSApp.terminate(nil) }
    }.formStyle(.grouped)
      .onChange(of: model.prefs.quiet) { _ in model.save() }
      .onChange(of: model.prefs.start) { _ in model.save() }
      .onChange(of: model.prefs.end) { _ in model.save() }
      .onChange(of: model.prefs.record) { _ in model.save() }
      .onChange(of: model.prefs.retention) { _ in model.save() }
  }
}

private struct SharedSettings: View {
  @ObservedObject var model: InboxModel
  @State private var pairing = ""
  @State private var confirm = false
  private var connection: SharedConnection? {
    try? JSONDecoder().decode(SharedConnection.self, from: Data(pairing.utf8))
  }

  var body: some View {
    Section("Shared Inbox") {
      if let device = model.connected {
        LabeledContent("This Mac", value: device.name)
        Text(model.syncStatus).font(.caption).foregroundStyle(.secondary)
        Text("Remote items arrive silently. Read, saved and deleted items sync across devices.")
          .font(.caption)
        HStack {
          Button("Sync now") { model.syncNow() }
          Button("Disconnect…", role: .destructive) { confirm = true }
            .confirmationDialog(
              "Remove remote items from this Mac? Your server keeps its history.",
              isPresented: $confirm
            ) {
              Button("Disconnect", role: .destructive) {
                model.performCloud { try CloudSync.disconnect() }
              }
            }
        }.disabled(model.syncing)
      } else {
        Text(
          "Pair with your own server to share new notifications. Existing history stays on this Mac."
        )
        .font(.caption).foregroundStyle(.secondary)
        SecureField("Pairing JSON", text: $pairing)
        if let connection {
          Text(connection.endpoint).font(.caption)
          Button("Connect and share new history") {
            pairing = ""
            model.performCloud { _ = try CloudSync.connect(connection) }
          }.disabled(model.syncing)
        } else if !pairing.isEmpty {
          Text("Paste the JSON from the server’s pair command.").font(.caption)
        }
        if let failure = model.syncFailure { Text(failure).font(.caption).foregroundStyle(.orange) }
      }
    }
  }
}
