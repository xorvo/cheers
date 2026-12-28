import SwiftUI

struct DetailView: View {
  @ObservedObject var inbox: Inbox
  let id: String
  let changeVisibility: (String, Bool) -> Void
  @EnvironmentObject private var feedback: GestureFeedback
  @EnvironmentObject private var push: PushNotifications
  @Environment(\.dismiss) private var dismiss
  @State private var confirm = false

  var body: some View {
    Group {
      if let row = inbox.items.first(where: { $0.id == id }) {
        let content = NotificationContent(row)
        ScrollView {
          VStack(alignment: .leading, spacing: 18) {
            Text([row.source, row.deviceName].compactMap { $0 }.joined(separator: " · "))
              .font(.callout.weight(.medium)).foregroundStyle(Metro.accent)
            if row.attention {
              Label("Flagged for attention", image: .softAttention)
                .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 12) {
              if !row.title.isEmpty {
                Text(content.title).font(
                  .custom("HelveticaNeue-Light", size: 39, relativeTo: .largeTitle)
                )
                .tracking(-1.3)
              }
              if let subtitle = content.subtitle { Text(subtitle).foregroundStyle(Metro.secondary) }
              if !row.message.isEmpty { Text(content.message).font(.body).lineSpacing(4) }
            }.textSelection(.enabled)
            if let question = row.question {
              QuestionView(question: question) { text in
                try await inbox.reply(to: row.id, answer: text)
              }.id(row.id).tint(Metro.accent)
            }
            if let progress = row.progress {
              ProgressView(value: Double(progress), total: 100) {
                Text("Progress")
              } currentValueLabel: {
                Text("\(progress)%").monospacedDigit()
              }
            }
            VStack(alignment: .leading, spacing: 4) {
              if let thread = row.thread { Text(thread) }
              Text(Date(timeIntervalSince1970: row.date).formatted())
            }.font(.footnote).foregroundStyle(Metro.secondary)
            ForEach(content.links, id: \.self) { url in WebLinkRow(url: url) }
            actions(row)
            if let error = inbox.error { Text(error).foregroundStyle(Metro.secondary) }
          }
          .padding(Metro.Size.inset).frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: row.id) {
          if !row.read { inbox.edit(SharedChange(kind: "patch", id: row.id, read: true)) }
        }
      } else if inbox.syncing {
        ProgressView("Loading notification…")
      } else {
        ContentUnavailableView {
          Label {
            Text("Notification unavailable")
          } icon: {
            if inbox.error == nil { Image(.softInbox) } else { Image(systemName: "icloud.slash") }
          }
        } description: {
          Text(inbox.error ?? "This notification may have been removed or replaced.")
        } actions: {
          Button("Retry sync") { Task { await inbox.refresh() } }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Metro.canvas.ignoresSafeArea())
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
  }

  private func actions(_ row: SharedItem) -> some View {
    let hidden = inbox.dismissedIDs.contains(id)
    let muted = inbox.notifications.mutedSources.contains(row.source)
    return VStack(alignment: .leading, spacing: 0) {
      action(hidden ? "Restore" : "Dismiss", icon: Image(hidden ? .softRestore : .softDismiss)) {
        changeVisibility(id, !hidden)
        if inbox.dismissedIDs.contains(id) != hidden { dismiss() }
      }
      action(
        row.read ? "Mark as unread" : "Mark as read",
        icon: Image(row.read ? .softUnread : .softRead)
      ) {
        feedback.play(.action)
        inbox.edit(SharedChange(kind: "patch", id: id, read: !row.read))
      }
      action(
        (muted ? "Unmute " : "Mute ") + row.source,
        icon: muted ? Image(systemName: "bell") : Image(.softMute)
      ) {
        push.toggleMute(row.source)
        feedback.play(.action)
      }.disabled(!inbox.notifications.canToggleMute(row.source))
      action(
        row.pinned ? "Unsave" : "Save",
        icon: row.pinned ? Image(systemName: "bookmark.slash") : Image(.softSave)
      ) {
        feedback.play(.action)
        inbox.edit(SharedChange(kind: "patch", id: id, pinned: !row.pinned))
      }
      action("Delete everywhere", icon: Image(systemName: "trash")) { confirm = true }
        .foregroundStyle(.red)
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
  }

  private func action(_ title: String, icon: Image, perform: @escaping () -> Void) -> some View {
    VStack(spacing: 0) {
      Divider()
      Button(action: perform) {
        Label {
          Text(title)
        } icon: {
          icon
        }.multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
          .contentShape(Rectangle())
      }.buttonStyle(MetroPressStyle(inset: Metro.Size.inset))
    }
  }
}
private struct WebLinkRow: View {
  let url: URL
  @Environment(\.openURL) private var openURL
  @State private var failed = false
  @State private var copyID: UUID?

  var body: some View {
    HStack(spacing: 16) {
      Button {
        openURL(url) { accepted in failed = !accepted }
      } label: {
        VStack(alignment: .leading, spacing: 6) {
          Label("Open in Browser", image: .softLink).font(.headline)
          Text(url.absoluteString).font(.footnote).foregroundStyle(Metro.secondary)
            .multilineTextAlignment(.leading)
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      .buttonStyle(MetroPressStyle(inset: 8))
      Button {
        UIPasteboard.general.url = url
        copyID = UUID()
        UIAccessibility.post(notification: .announcement, argument: "Link copied")
      } label: {
        SoftIcon(copyID == nil ? .softCopy : .softDone, size: 22)
          .frame(width: Metro.Size.hitTarget, height: Metro.Size.hitTarget)
      }
      .accessibilityLabel(copyID == nil ? "Copy Link" : "Link copied")
      .buttonStyle(MetroPressStyle(compact: true))
      .task(id: copyID) {
        guard copyID != nil else { return }
        do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
        copyID = nil
      }
    }
    .foregroundStyle(Metro.accent)
    .padding(.vertical, 4)
    .alert("Couldn’t open the link", isPresented: $failed) {
      Button("OK", role: .cancel) {}
    } message: {
      Text("Copy the link and paste it into your browser.")
    }
  }
}
