import QuickLookThumbnailing
import SwiftUI

private func adaptive(_ light: Int, _ dark: Int) -> Color {
  Color(
    nsColor: NSColor(name: nil) { appearance in
      let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
      return NSColor(
        srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: 1)
    })
}

private typealias Palette = CheersDesign.Color
private let accent = adaptive(0x366408, Palette.accent)
private let canvas = adaptive(0xFDFEFB, Palette.canvas)
private let ink = adaptive(0x171914, Palette.text)
private let muted = adaptive(0x676A61, Palette.secondary)
private let readInk = adaptive(0x484B43, Palette.read)
private let pressed = adaptive(0xE5F4CD, Palette.pressed)
private let ember = adaptive(0xAB5007, 0xFFB26C)
private let track = adaptive(0xDEDFD8, Palette.track)
private let inset: CGFloat = 21

struct InboxView: View {
  @ObservedObject var model: InboxModel
  @FocusState private var searching: Bool

  var body: some View {
    VStack(spacing: 0) {
      if let message = model.error {
        HStack {
          Text(message).font(.callout).lineLimit(4).help(message)
          Spacer()
          icon("xmark", "Dismiss error") { model.error = nil }
        }.padding(10).background(ember.opacity(0.12))
      }
      if model.settings {
        backHeader("Settings")
        PreferencesView(model: model)
      } else {
        // Keep the list mounted so Back returns to the same scroll position.
        let covered = model.choosingFilter || model.detail != nil
        ZStack {
          queue.opacity(covered ? 0 : 1).allowsHitTesting(!covered).accessibilityHidden(covered)
          if model.choosingFilter {
            VStack(spacing: 0) {
              backHeader("Filter inbox")
              filters
            }
          } else if let item = model.detail {
            VStack(spacing: 0) {
              backHeader("Notification")
              NotificationDetail(model: model, item: item).id(item.id)
            }
          }
        }.onChange(of: covered) { if $0 { searching = false } }
      }
    }
    .frame(width: 400, height: model.settings ? 550 : 486)
    .background(canvas)
    .tint(accent)
    .alert(
      "Remove this notification?",
      isPresented: Binding(
        get: { model.confirmRemoval != nil }, set: { if !$0 { model.confirmRemoval = nil } }),
      presenting: model.confirmRemoval
    ) { item in
      Button(item.deviceID == nil ? "Remove" : "Remove on all devices", role: .destructive) {
        model.remove(item.id)
      }
      Button("Cancel", role: .cancel) {}
    } message: { item in
      Text(
        item.deviceID == nil
          ? "This removes the item from history."
          : "This removes the item from every paired device.")
    }
  }

  private var queue: some View {
    let sections = model.sections
    let count = sections.reduce(0) { $0 + $1.1.count }
    return VStack(spacing: 0) {
      header(count)
      if model.searchVisible { search }
      if count == 0 { empty } else { list(sections) }
      Divider()
      footer
    }
  }

  private func backHeader(_ title: String) -> some View {
    HStack {
      icon("chevron.left", "Back") { _ = model.back() }
      Text(title).font(.system(size: 16, weight: .semibold))
      Spacer()
      if model.busy { ProgressView().controlSize(.small) }
    }.padding(.horizontal, 15).frame(height: 58)
  }

  private func header(_ count: Int) -> some View {
    HStack(spacing: 5) {
      Button {
        model.choosingFilter = true
      } label: {
        VStack(alignment: .leading, spacing: 0) {
          Text(CheersProfile.preview ? "CHEERS PREVIEW" : "CHEERS")
            .font(.system(size: 10, weight: .semibold)).tracking(2).foregroundStyle(muted)
            .frame(height: 15)
          HStack(spacing: 7) {
            Text(model.filter.title).font(.system(size: 37, weight: .light)).tracking(-1.5)
              .foregroundStyle(ink).lineLimit(1).truncationMode(.tail)
            Text("\(count)").font(.system(size: 16, weight: .medium)).foregroundStyle(accent)
              .baselineOffset(16).fixedSize()
            Image(systemName: "chevron.down").font(.system(size: 12, weight: .medium))
              .foregroundStyle(muted)
          }.frame(height: 44)
        }.contentShape(Rectangle())
      }
      .buttonStyle(.plain).help("Filter by device or source")
      .accessibilityLabel("Filter inbox, \(model.filter.title), \(count) items")
      Spacer(minLength: 0)
      if model.busy { ProgressView().controlSize(.small) }
      if model.connected != nil && !model.demo {
        icon(
          model.syncFailure == nil ? "arrow.triangle.2.circlepath" : "exclamationmark.icloud",
          model.syncStatus + " · Sync now"
        ) { model.syncNow() }
        .foregroundStyle(model.syncFailure != nil ? ember : model.pending > 0 ? accent : muted)
        .disabled(model.syncing)
      }
      icon("magnifyingglass", "Search (⌘F)", size: 19) {
        model.searchVisible.toggle()
        if !model.searchVisible { model.search = "" }
      }
      Menu {
        Button("Filter by device or source…") { model.choosingFilter = true }
        Picker("Group by", selection: $model.grouping) {
          ForEach(InboxGrouping.allCases, id: \.self) { Text($0.rawValue) }
        }
        Divider()
        ForEach([InboxFilter.all, .unread, .attention, .saved, .dismissed], id: \.self) { option in
          Button {
            model.select(option)
          } label: {
            if model.filter == option {
              Label(option.title, systemImage: "checkmark")
            } else {
              Text(option.title)
            }
          }
        }
        Divider()
        Button("Clear unsaved history…") { model.confirmClear = true }
          .disabled(!model.items.contains { !$0.pinned })
        if model.demo {
          Button("Exit demo") { model.configure("inbox") }
        } else {
          Button("Settings…") { model.settings = true }
        }
        Button("Quit Cheers Inbox") { NSApp.terminate(nil) }
      } label: {
        Image(systemName: "ellipsis").font(.system(size: 17)).frame(width: 26, height: 28)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(readInk)
        .help("Inbox options").accessibilityLabel("Inbox options")
    }.padding(.leading, inset).padding(.trailing, 16).padding(.top, 18).padding(.bottom, 6)
  }

  private var search: some View {
    HStack(spacing: 6) {
      IconArtwork.image("magnifyingglass", size: 16).foregroundStyle(muted)
      TextField("Search inbox", text: $model.search)
        .textFieldStyle(.plain).focused($searching)
        .onAppear { searching = true }
        .onSubmit {
          searching = false
          model.selected = model.visible.first?.id
        }
      icon("xmark", "Close search", size: 14) { _ = model.back() }
    }.padding(.leading, 10).padding(.trailing, 3).padding(.vertical, 3)
      .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
      .padding(.horizontal, inset).padding(.vertical, 6)
  }

  private var filters: some View {
    let choices = model.choices
    return ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        choice(.all, model.active.count)
        choiceGroup("Devices", choices.devices)
        choiceGroup("Sources", choices.sources)
      }
    }
  }

  @ViewBuilder private func choiceGroup(_ title: String, _ entries: [(InboxFilter, Int)])
    -> some View
  {
    if !entries.isEmpty {
      Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(muted)
        .padding(.horizontal, inset).padding(.top, 14).padding(.bottom, 5)
      ForEach(entries, id: \.0) { option, count in choice(option, count) }
    }
  }

  private func choice(_ option: InboxFilter, _ count: Int) -> some View {
    Button {
      model.select(option)
    } label: {
      HStack {
        Text(option.title).font(.system(size: 15)).lineLimit(1)
        Spacer()
        Text("\(count)").foregroundStyle(muted).monospacedDigit()
        IconArtwork.image("checkmark", size: 16).foregroundStyle(accent)
          .opacity(model.filter == option ? 1 : 0)
      }.padding(.horizontal, inset).frame(height: 38).contentShape(Rectangle())
    }.buttonStyle(QueueButtonStyle())
      .accessibilityAddTraits(model.filter == option ? .isSelected : [])
  }

  private func list(_ sections: [(String, [Entry])]) -> some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          ForEach(sections, id: \.0) { section in
            if !section.0.isEmpty {
              Text(section.0).font(.system(size: 12, weight: .semibold)).foregroundStyle(muted)
                .padding(.horizontal, inset).padding(.top, 12)
            }
            ForEach(section.1) { item in
              InboxRow(model: model, item: item).id(item.id)
            }
          }
        }.padding(.bottom, 7)
      }.onChange(of: model.selected) { id in if let id { proxy.scrollTo(id) } }
    }
  }

  private var empty: some View {
    VStack(spacing: 10) {
      IconArtwork.image(model.filter == .saved ? "bookmark" : "tray", size: 30).foregroundStyle(
        accent)
      Text(
        !model.search.isEmpty
          ? "No matches"
          : model.filter == .saved
            ? "No saved items"
            : model.filter == .dismissed ? "No dismissed items" : "You’re all caught up"
      )
      .font(.headline)
      if model.filter != .all || !model.search.isEmpty {
        Button("Show all") { model.select(.all) }.buttonStyle(.borderless)
      } else if !model.dismissed.isEmpty {
        Button("View dismissed") { model.select(.dismissed) }.buttonStyle(.borderless)
      } else {
        Text("New Cheers notifications will appear here.").foregroundStyle(muted)
        if !model.demo {
          Button("Explore the demo") { model.configure("demo") }.buttonStyle(.borderless)
        }
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var footer: some View {
    HStack(spacing: 16) {
      if model.confirmClear {
        Button("Cancel") { model.confirmClear = false }
        Spacer()
        Button(
          model.connected == nil || model.demo ? "Clear unsaved" : "Clear unsaved on all devices",
          role: .destructive
        ) {
          model.remove()
          model.confirmClear = false
        }.foregroundStyle(.red)
      } else if let label = model.undoLabel {
        Text(label)
        Spacer()
        Button("Undo") { model.undoLastChange() }.foregroundStyle(accent)
      } else {
        let count = model.unreadCount
        footerFilter(.unread, "\(count) unread", "envelope")
        footerFilter(.saved, "Saved", "bookmark")
        Spacer()
        Button("Mark all read") { model.markAllRead() }.disabled(count == 0)
      }
    }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(readInk)
      .padding(.horizontal, inset).frame(height: 49)
  }

  private func footerFilter(_ option: InboxFilter, _ title: String, _ symbol: String) -> some View {
    Button {
      model.select(model.filter == option ? .all : option)
    } label: {
      HStack(spacing: 5) {
        IconArtwork.image(symbol, size: 16)
        Text(title)
      }.frame(height: 30).contentShape(Rectangle())
    }.foregroundStyle(model.filter == option ? accent : readInk)
  }
}

private func icon(
  _ symbol: String, _ name: String, size: CGFloat = 16, action: @escaping () -> Void
) -> some View {
  Button(action: action) {
    IconArtwork.image(symbol, size: size).frame(width: 28, height: 28).contentShape(Rectangle())
  }.buttonStyle(.plain).help(name).accessibilityLabel(name)
}

private struct QueueButtonStyle: ButtonStyle {
  var selected = false
  @State private var hovered = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(
        configuration.isPressed || selected ? pressed : hovered ? ink.opacity(0.05) : Color.clear
      )
      .overlay(alignment: .leading) {
        if configuration.isPressed || selected {
          Rectangle().fill(accent).frame(width: CheersDesign.Size.pressEdge)
        }
      }
      .onHover { hovered = $0 }
  }
}

private struct InboxRow: View {
  @ObservedObject var model: InboxModel
  let item: Entry
  @State private var hover = false
  private var highlighted: Bool { hover || model.selected == item.id }

  private var origin: String {
    if case .source = model.filter { return item.deviceName ?? "Local only" }
    if item.source == "aw", item.title.contains(" · ") { return item.title }
    return item.source.isEmpty ? "Cheers" : item.source
  }

  var body: some View {
    Button {
      model.inspect(item)
    } label: {
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          metadata.layoutPriority(-1)
          if item.needsAttention {
            IconArtwork.image("exclamationmark.circle", size: 15).foregroundStyle(ember)
              .accessibilityLabel("Needs attention")
          }
          if item.pinned {
            IconArtwork.image("bookmark", size: 14).foregroundStyle(accent).accessibilityLabel(
              "Saved")
          }
          if !model.demo && model.prefs.muted.contains(item.source) {
            IconArtwork.image("bell.slash", size: 15).accessibilityLabel("Source muted")
          }
          Spacer(minLength: 0)
          TimelineView(.periodic(from: .now, by: 60)) { tick in
            Text(age(at: tick.date)).monospacedDigit()
          }.opacity(highlighted ? 0 : 1).frame(minWidth: highlighted ? 90 : 0, alignment: .trailing)
        }.lineLimit(1).font(.system(size: 12)).foregroundStyle(muted).frame(height: 17)
          .overlay(alignment: .leading) {
            if !item.read {
              Rectangle().fill(accent).frame(
                width: CheersDesign.Size.marker, height: CheersDesign.Size.marker
              )
              .offset(x: -11).accessibilityLabel("Unread")
            }
          }
        HStack(spacing: 5) {
          Text(item.headline).font(.system(size: 17)).tracking(-0.35).lineLimit(2)
            .multilineTextAlignment(.leading).foregroundStyle(item.read ? readInk : ink)
          if item.actionName != nil || item.sharedLink != nil {
            IconArtwork.image("arrow.up.right", size: 14).foregroundStyle(muted)
              .accessibilityLabel(item.actionName ?? "Link available")
          }
          Spacer(minLength: 0)
          if let progress = item.progress {
            Text("\(progress)%").monospacedDigit().foregroundStyle(readInk)
          }
        }.frame(minHeight: 21)
        if let question = item.question { QuestionStatus(question: question) }
        if let progress = item.progress {
          Rectangle().fill(track)
            .overlay(alignment: .leading) {
              GeometryReader { proxy in
                Rectangle().fill(accent).frame(width: proxy.size.width * CGFloat(progress) / 100)
              }
            }.frame(height: CheersDesign.Size.progress).padding(.top, 6).accessibilityHidden(true)
        }
      }.padding(.horizontal, inset).padding(.vertical, 12).contentShape(Rectangle())
    }.buttonStyle(QueueButtonStyle(selected: model.selected == item.id))
      .accessibilityHint("Show details and mark read")
      .overlay(alignment: .topTrailing) {
        if highlighted {
          RowCommands(model: model, item: item)
            .background(canvas, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(ink.opacity(0.12)))
            .padding(.trailing, 16).padding(.top, 6)
        }
      }
      .contextMenu {
        Button("Show details") { model.inspect(item) }
        if let action = item.actionName { Button(action) { model.open(item) } }
        if let link = SharedWebLink.parse(item.sharedLink), let host = link.host {
          Link("Open \(host)", destination: link)
        }
        Divider()
        Button(item.read ? "Mark unread" : "Mark read") { model.edit(item.id) { $0.read.toggle() } }
        Button(item.pinned ? "Unsave" : "Save") { model.edit(item.id) { $0.pinned.toggle() } }
        Button(model.dismissed.contains(item.id) ? "Restore" : "Dismiss on this Mac") {
          model.setDismissed(!model.dismissed.contains(item.id), id: item.id)
        }
        Divider()
        Button(item.deviceID == nil ? "Remove…" : "Remove on all devices…", role: .destructive) {
          model.confirmRemoval = item
        }
      }
      .onHover { hover = $0 }
  }

  private var metadata: Text {
    let sender = Text(origin).font(.system(size: 13, weight: .semibold))
      .foregroundColor(item.read ? muted : accent)
    guard let device = item.deviceName, model.filter.includesDeviceLabel else { return sender }
    return sender + Text("  ·  \(device)")
  }

  private func age(at now: Date) -> String {
    let minutes = max(0, Int(now.timeIntervalSince(item.date) / 60))
    if minutes < 1 { return "now" }
    if minutes < 60 { return "\(minutes)m" }
    if minutes < 1440 { return "\(minutes / 60)h" }
    return "\(minutes / 1440)d"
  }
}

extension InboxFilter {
  fileprivate var includesDeviceLabel: Bool {
    switch self {
    case .device, .source: return false
    default: return true
    }
  }
}

private struct RowCommands: View {
  @ObservedObject var model: InboxModel
  let item: Entry

  var body: some View {
    let hidden = model.dismissed.contains(item.id)
    HStack(spacing: 2) {
      icon(item.read ? "envelope" : "envelope.open", item.read ? "Mark unread" : "Mark read") {
        if model.edit(item.id, { $0.read.toggle() }) { model.detailID = nil }
      }
      icon("bookmark", item.pinned ? "Unsave" : "Save") {
        model.edit(item.id) { $0.pinned.toggle() }
      }.foregroundStyle(item.pinned ? accent : readInk)
      icon(
        hidden ? "arrow.uturn.backward" : "arrow.right", hidden ? "Restore" : "Dismiss on this Mac"
      ) {
        model.setDismissed(!hidden, id: item.id)
      }
    }.foregroundStyle(readInk)
  }
}

private struct NotificationDetail: View {
  @ObservedObject var model: InboxModel
  let item: Entry
  @State private var thumbnail: NSImage?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          Text([item.source, item.deviceName].compactMap { $0 }.joined(separator: " · "))
            .fontWeight(.medium).foregroundStyle(accent)
          Spacer()
          if item.attention {
            IconArtwork.image("exclamationmark.circle", size: 16).foregroundStyle(ember)
          }
          if item.pinned { IconArtwork.image("bookmark", size: 16).foregroundStyle(accent) }
        }
        Text(item.headline).font(.system(size: 24, weight: .medium)).tracking(-0.6)
        if let subtitle = item.subtitle { Text(subtitle).foregroundStyle(muted) }
        if !item.message.isEmpty && item.message != item.headline {
          Text(item.message).font(.system(size: 15)).lineSpacing(3)
        }
        if let question = item.question {
          QuestionView(question: question) { text in
            try await model.reply(to: item.id, answer: text)
          }.tint(accent).textSelection(.disabled)
        }
        if let thumbnail {
          Image(nsImage: thumbnail).resizable().scaledToFit().frame(maxHeight: 124)
        }
        if let progress = item.progress {
          ProgressView(value: Double(progress), total: 100) { Text("\(progress)%") }
        }
        Text(
          [item.title == item.headline ? nil : item.title, item.thread, item.date.formatted()]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        )
        .font(.callout).foregroundStyle(muted)
        if let target = item.onClick?.joined(separator: " ") ?? item.reveal ?? item.url
          ?? item.sharedLink
        {
          Text(target).font(.system(size: 12, design: .monospaced)).foregroundStyle(muted)
        }
      }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        .padding(inset)
    }
    .task(id: item.preview) {
      guard let path = item.preview else { return }
      let request = QLThumbnailGenerator.Request(
        fileAt: URL(fileURLWithPath: path), size: CGSize(width: 320, height: 124), scale: 2,
        representationTypes: .thumbnail)
      thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        .nsImage
    }
    Divider()
    HStack {
      if let name = item.actionName {
        Button {
          model.open(item)
        } label: {
          HStack {
            Text(name).lineLimit(1)
            IconArtwork.image("arrow.up.right", size: 14)
          }.padding(.horizontal, 12).frame(height: 30)
            .background(adaptive(Palette.accent, Palette.accent), in: Capsule())
            .foregroundStyle(adaptive(Palette.onAccent, Palette.onAccent))
        }.buttonStyle(.plain).disabled(model.busy || model.demo)
      } else if let link = SharedWebLink.parse(item.sharedLink), let host = link.host {
        Link("Open \(host)", destination: link).lineLimit(1)
      }
      Spacer()
      RowCommands(model: model, item: item)
    }.padding(.horizontal, inset).frame(height: 56)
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
  @State private var showPairNew = false
  @State private var newDeviceName = ""
  @State private var inviteCode: PairingCode?
  @State private var inviteLoading = false
  @State private var inviteError: String?
  private var connection: SharedConnection? {
    try? JSONDecoder().decode(SharedConnection.self, from: Data(pairing.utf8))
  }

  private func generateInvite() {
    let name = newDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard PairingCode.validDeviceName(name), !inviteLoading else { return }
    inviteLoading = true
    inviteError = nil
    Task {
      defer { inviteLoading = false }
      do {
        inviteCode = try await CloudSync.createInvite(name: name)
      } catch {
        inviteError = error.localizedDescription
      }
    }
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
                inviteCode = nil
                showPairNew = false
                model.performCloud { try CloudSync.disconnect() }
              }
            }
        }.disabled(model.syncing)
        DisclosureGroup("Pair a new device", isExpanded: $showPairNew) {
          VStack(alignment: .leading, spacing: 8) {
            TextField("Device name (e.g. Z Fold 8)", text: $newDeviceName)
              .onSubmit { generateInvite() }
            HStack {
              Button(inviteCode == nil ? "Show QR Code" : "New Code") {
                generateInvite()
              }
              .disabled(inviteLoading || !PairingCode.validDeviceName(newDeviceName))
              if inviteLoading { ProgressView().controlSize(.small) }
            }
            if let inviteError {
              Text(inviteError).font(.caption).foregroundStyle(.orange)
            }
            if let code = inviteCode {
              VStack(spacing: 6) {
                PairingQRImage(payload: code.qrPayload, size: 184)
                Text("Scan in Cheers on \(code.name)").font(.caption.weight(.medium))
                PairingCountdownText(expires: code.expires).font(.caption2)
              }
              .frame(maxWidth: .infinity)
              .padding(.top, 4)
            }
          }
          .padding(.vertical, 4)
        }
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
