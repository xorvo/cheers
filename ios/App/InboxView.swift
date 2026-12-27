import SwiftUI

struct InboxView: View {
  @ObservedObject var inbox: Inbox
  @EnvironmentObject private var push: PushNotifications
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @StateObject private var feedback = GestureFeedback()
  @State private var filter = InboxFilter.all
  @State private var choosing = false
  @State private var query = ""
  @State private var searching = false
  @FocusState private var focused: Bool
  @State private var settings = false
  @State private var openingID: String?
  @State private var undo: Undo?

  private struct Undo: Identifiable {
    let id = UUID()
    let message: String
    let feedback: GestureFeedback.Event
    let perform: () -> Void
  }

  private var animation: Animation? {
    reduceMotion ? nil : .snappy(duration: Metro.Motion.rows, extraBounce: 0)
  }

  var body: some View {
    let items = inbox.items
    let visible = filter.rows(in: items, dismissed: inbox.dismissedIDs, query: query)
    NavigationStack(path: $inbox.path) {
      VStack(spacing: 0) {
        QueueHeader(filter: filter, count: visible.count, pending: inbox.pending, choosing: choosing) {
          if !choosing { feedback.play(.reveal) }
          withAnimation(animation) {
            choosing.toggle()
            endSearch()
          }
        } clear: {
          select(.all)
        } more: {
          more
        }
        if choosing {
          FilterChooser(
            choices: FilterChoices(
              active: InboxFilter.all.rows(in: items, dismissed: inbox.dismissedIDs)),
            selected: filter, choose: select
          )
          .transition(
            .asymmetric(insertion: .opacity.combined(with: .offset(x: -12)), removal: .identity))
        } else {
          if searching { searchBox }
          notifications(visible).id(filter)
            .transition(.asymmetric(insertion: .opacity, removal: .identity))
        }
      }
      .background(Metro.canvas.ignoresSafeArea())
      .safeAreaInset(edge: .bottom, spacing: 0) { if let undo { undoBar(undo) } }
      .navigationTitle(filter.title)
      .toolbar(.hidden, for: .navigationBar)
      .navigationDestination(for: String.self) { id in
        DetailView(inbox: inbox, id: id, changeVisibility: changeVisibility)
      }
      // Ensure even a very fast tap gets a visible frame before the push.
      // An incoming alert or cancelled task takes precedence over a queued tap.
      .task(id: openingID) {
        guard let id = openingID else { return }
        do { try await Task.sleep(for: .seconds(Metro.Motion.press)) } catch { return }
        guard !Task.isCancelled, openingID == id, inbox.path.isEmpty else { return }
        openingID = nil
        if inbox.items.contains(where: { $0.id == id }) { inbox.path = [id] }
      }
      .onChange(of: inbox.path) { _, path in
        if !path.isEmpty {
          openingID = nil
          settings = false
          choosing = false
          focused = false
          undo = nil
        }
      }
      .sheet(isPresented: $settings) { ConnectionView(inbox: inbox) }
    }
    .environmentObject(feedback)
  }

  private var more: some View {
    Menu {
      Button("Dismissed", systemImage: "arrow.uturn.backward") { select(.dismissed) }
      Menu("Muted sources", systemImage: "bell.slash") {
        if inbox.notifications.mutedSources.isEmpty {
          Text("No muted sources")
        }
        ForEach(inbox.notifications.mutedSources.sorted(), id: \.self) { name in
          Button("Unmute \(name)", systemImage: "bell") { changeMute(name) }
        }
      }
      Button("Search notifications", systemImage: "magnifyingglass") {
        choosing = false
        searching = true
        focused = true
      }
      Menu("More filters", systemImage: "line.3.horizontal.decrease") {
        Button("Unread", systemImage: "envelope") { select(.unread) }
        Button("Attention", systemImage: "exclamationmark.circle") { select(.attention) }
        Button("Saved", systemImage: "bookmark") { select(.saved) }
      }
      Divider()
      Button("Settings", systemImage: "gearshape") { settings = true }
    } label: {
      Image(systemName: "ellipsis").font(.title3.bold())
        .frame(width: Metro.Size.hitTarget, height: Metro.Size.hitTarget)
        .contentShape(Rectangle())
        .overlay(alignment: .topTrailing) {
          if inbox.queue?.notificationsPending == true {
            Circle().fill(.orange).frame(width: 7, height: 7).padding(7)
          }
        }
    }
    .accessibilityLabel("More")
  }

  private var searchBox: some View {
    HStack {
      Image(systemName: "magnifyingglass")
      TextField("Search notifications", text: $query).focused($focused)
        .autocorrectionDisabled().textInputAutocapitalization(.never)
      Button("Cancel", action: endSearch).frame(minHeight: Metro.Size.hitTarget)
    }
    .padding(.horizontal, Metro.Size.inset)
    .onAppear { focused = true }
  }

  private func endSearch() {
    focused = false
    searching = false
    query = ""
  }

  private func select(_ next: InboxFilter) {
    if next != filter { feedback.play(.filter) }
    withAnimation(reduceMotion ? nil : .easeOut(duration: Metro.Motion.selection)) {
      endSearch()
      filter = next
      choosing = false
      undo = nil
    }
  }

  private func notifications(_ rows: [SharedItem]) -> some View {
    List {
      if let error = inbox.error {
        VStack(alignment: .leading, spacing: 8) {
          Label(error, systemImage: "icloud.slash").font(.footnote)
          Button("Retry sync") { Task { await inbox.refresh() } }.disabled(inbox.syncing)
        }.padding(.horizontal, Metro.Size.inset).queueRow()
      }
      if case .failed = push.status {
        Button("Alert settings haven’t synced. Open Settings") { settings = true }
          .font(.footnote).padding(.horizontal, Metro.Size.inset).queueRow()
      }
      if rows.isEmpty {
        VStack(alignment: .leading, spacing: 12) {
          Text(searching ? "No matches" : filter == .dismissed ? "Nothing dismissed" : "All clear")
            .font(.title.weight(.light))
          if filter != .all || !query.isEmpty {
            Button("Show all notifications") { select(.all) }
          } else {
            Text("New notifications will appear here.").foregroundStyle(Metro.secondary)
          }
        }.padding(Metro.Size.inset).queueRow()
      }
      ForEach(rows) { row in
        notification(row)
      }
    }
    .listStyle(.plain).scrollContentBackground(.hidden).scrollDismissesKeyboard(.interactively)
    .refreshable { await inbox.refresh() }
  }

  private func notification(_ row: SharedItem) -> some View {
    let muted = inbox.notifications.mutedSources.contains(row.source)
    let restoring = filter == .dismissed
    return Button {
      guard openingID == nil, inbox.path.isEmpty else { return }
      openingID = row.id
      feedback.play(.open)
    } label: {
      NotificationRow(item: row, filter: filter, muted: muted)
    }
    .buttonStyle(MetroPressStyle(opening: openingID == row.id || inbox.path.first == row.id))
    .queueRow()
    .swipeActions(edge: .leading) {
      Button(
        restoring ? "Restore" : "Dismiss",
        systemImage: restoring ? "arrow.uturn.backward" : "checkmark"
      ) {
        changeVisibility(row.id, !restoring)
      }.tint(Metro.dismiss)
    }
    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
      Button(muted ? "Unmute" : "Mute", systemImage: muted ? "bell" : "bell.slash") {
        changeMute(row.source)
      }.tint(Metro.mute).disabled(!inbox.notifications.canToggleMute(row.source))
      Button(row.read ? "Unread" : "Read", systemImage: row.read ? "envelope" : "envelope.open") {
        inbox.edit(SharedChange(kind: "patch", id: row.id, read: !row.read))
        feedback.play(.action)
        showUndo(row.read ? "Marked as unread" : "Marked as read") {
          inbox.edit(SharedChange(kind: "patch", id: row.id, read: row.read))
        }
      }.tint(Metro.track)
    }
  }

  private func changeVisibility(_ id: String, _ dismissing: Bool) {
    withAnimation(animation) {
      guard inbox.setDismissed(dismissing, id: id) else { return }
      feedback.play(dismissing ? .dismiss : .restore)
      showUndo(dismissing ? "Dismissed" : "Restored", feedback: dismissing ? .restore : .dismiss) {
        inbox.setDismissed(!dismissing, id: id)
      }
    }
  }

  private func changeMute(_ source: String) {
    let wasMuted = inbox.notifications.mutedSources.contains(source)
    push.toggleMute(source)
    guard inbox.notifications.mutedSources.contains(source) != wasMuted else { return }
    feedback.play(.action)
    showUndo(wasMuted ? "\(source) unmuted" : "\(source) muted") {
      if inbox.notifications.mutedSources.contains(source) != wasMuted { push.toggleMute(source) }
    }
  }

  private func showUndo(
    _ message: String, feedback: GestureFeedback.Event = .action, perform: @escaping () -> Void
  ) {
    withAnimation(animation) { undo = Undo(message: message, feedback: feedback, perform: perform) }
  }

  private func undoBar(_ action: Undo) -> some View {
    HStack {
      Text(action.message).lineLimit(2)
      Spacer()
      Button("Undo") {
        withAnimation(animation) {
          action.perform()
          undo = nil
        }
        feedback.play(action.feedback)
      }.fontWeight(.semibold).frame(minHeight: Metro.Size.hitTarget)
        .buttonStyle(MetroPressStyle(inset: 8, compact: true)).foregroundStyle(Metro.accent)
    }
    .padding(.horizontal, 18).padding(.vertical, 5).background(Metro.panel)
    .padding(12)
    .transition(.opacity.combined(with: .offset(y: 10)))
    .task(id: action.id) {
      do { try await Task.sleep(for: .seconds(Metro.Motion.undo)) } catch { return }
      withAnimation(animation) { undo = nil }
    }
  }
}

extension View {
  fileprivate func queueRow() -> some View {
    listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Metro.canvas)
  }
}
