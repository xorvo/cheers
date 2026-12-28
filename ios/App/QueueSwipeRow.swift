import SwiftUI

/// Only an actual rightward pull can commit. Momentum can reveal a button but
/// must never change an item or mute a source.
struct QueueSwipe {
  enum Side { case leading, trailing }
  struct Reveal: Equatable {
    let id: String
    let side: Side
  }
  enum Result: Equatable {
    case close
    case reveal(Side)
    case commit
  }

  let width: CGFloat
  let action: CGFloat
  let initial: Side?

  var threshold: CGFloat { max(action * 1.5, width * 0.38) }

  func offset(_ travel: CGFloat) -> CGFloat {
    switch initial {
    case .leading: min(width, max(0, action + travel))
    case .trailing: min(0, max(-2 * action, travel - 2 * action))
    case nil: min(width, max(-2 * action, travel))
    }
  }

  func release(_ travel: CGFloat, velocity: CGFloat) -> Result {
    let x = offset(travel)
    if x >= threshold { return .commit }
    let projected = x + min(0.5 * action, max(-0.5 * action, velocity * 0.08))
    if x > 0, projected > 0.45 * action { return .reveal(.leading) }
    if x < 0, projected < -0.7 * action { return .reveal(.trailing) }
    return .close
  }
}

struct QueueSwipeRow<Content: View>: View {
  let id: String
  @Binding var revealed: QueueSwipe.Reveal?
  let opening: Bool
  let restoring: Bool
  let read: Bool
  let muted: Bool
  let canMute: Bool
  let open: () -> Void
  let changeVisibility: () -> Bool
  let changeRead: () -> Void
  let changeMute: () -> Void
  @ViewBuilder let content: () -> Content

  @EnvironmentObject private var feedback: GestureFeedback
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ScaledMetric(relativeTo: .subheadline) private var actionSize = Metro.Size.swipeAction
  @State private var width: CGFloat = 0
  @State private var horizontal: Bool?
  @State private var travel: CGFloat = 0
  @State private var departing = false
  @GestureState private var tracking = false

  private var side: QueueSwipe.Side? { revealed?.id == id ? revealed?.side : nil }
  private var layout: QueueSwipe {
    QueueSwipe(
      width: width, action: max(Metro.Size.hitTarget, min(width * 0.35, actionSize)), initial: side)
  }
  private var offset: CGFloat { departing ? width : layout.offset(travel) }
  private var armed: Bool { offset >= layout.threshold }
  private var visibilityTitle: String { restoring ? "Restore" : "Dismiss" }
  private var readTitle: String { read ? "Unread" : "Read" }
  private var muteTitle: String { muted ? "Unmute" : "Mute" }
  private var snap: Animation? {
    reduceMotion ? nil : .snappy(duration: Metro.Motion.selection, extraBounce: 0)
  }

  private var foreground: some View {
    Button {
      guard horizontal == nil else { return }
      if revealed != nil { close() } else { open() }
    } label: {
      content()
    }
    .buttonStyle(MetroPressStyle(opening: opening, dragging: tracking))
    .background(Metro.canvas)
    .accessibilityActions {
      Button(visibilityTitle) { perform { _ = changeVisibility() } }
      Button(read ? "Mark as unread" : "Mark as read") { perform(changeRead) }
      if canMute { Button(muteTitle) { perform(changeMute) } }
    }
    .offset(x: offset)
  }

  var body: some View {
    foreground
      .overlay {
        panels
          .allowsHitTesting(side != nil)
          .accessibilityHidden(side == nil)
      }
      .clipped()
      .contentShape(Rectangle())
      .onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: {
        width = $0
      }
      .simultaneousGesture(pan)
      .onChange(of: tracking) { _, active in
        // Keep taps suppressed through the release event, including the button's
        // touch-up. Cancellations also pass through here without running onEnded.
        if !active && horizontal != nil { reset() }
      }
      // Undo can reinsert the same cached List row.
      .onAppear { departing = false }
      .onDisappear { if side != nil { revealed = nil } }
  }

  private var pan: some Gesture {
    DragGesture(minimumDistance: 16, coordinateSpace: .global)
      .updating($tracking) { _, tracking, _ in tracking = true }
      .onChanged { value in
        let delta = value.translation
        if horizontal == nil {
          horizontal = abs(delta.width) > abs(delta.height) * 1.2
          if horizontal == false || side == nil { close() }
        }
        guard horizontal == true else { return }
        if !armed && layout.offset(delta.width) >= layout.threshold {
          feedback.swipeThreshold()
        }
        travel = delta.width
      }
      .onEnded { value in
        guard horizontal == true else { return }
        let result = layout.release(value.translation.width, velocity: value.velocity.width)
        withAnimation(snap) {
          travel = 0
          if case .reveal(let side) = result {
            revealed = .init(id: id, side: side)
          } else {
            revealed = nil
          }
        }
        if result == .commit { commitSwipe() }
      }
  }

  private func commitSwipe() {
    // Keep moving outward as the list closes the gap. A failed save settles back in place.
    if changeVisibility() { withAnimation(snap) { departing = true } }
  }

  private func reset() {
    horizontal = nil
    withAnimation(snap) { travel = 0 }
  }

  private func close() {
    withAnimation(snap) { revealed = nil }
  }

  private func perform(_ action: () -> Void) {
    guard horizontal == nil else { return }
    close()
    action()
  }

  @ViewBuilder private var panels: some View {
    if offset > 0 {
      panel(
        visibilityTitle, color: Metro.dismiss, width: max(layout.action, offset),
        action: commitSwipe
      ) {
        SoftIcon(restoring ? .softRestore : .softDismiss, size: 24)
      }
      .overlay(alignment: .trailing) {
        if armed { Rectangle().fill(Metro.accent).frame(width: Metro.Size.pressEdge) }
      }
      .offset(x: min(0, offset - layout.action))
      .frame(maxWidth: .infinity, alignment: .leading)
    } else if offset < 0 {
      HStack(spacing: 0) {
        panel(readTitle, color: Metro.track, width: layout.action, action: changeRead) {
          SoftIcon(read ? .softUnread : .softRead, size: 24)
        }
        panel(muteTitle, color: Metro.mute, width: layout.action, action: changeMute) {
          if muted {
            Image(systemName: "bell").font(.title2)
          } else {
            SoftIcon(.softMute, size: 24)
          }
        }.disabled(!canMute)
      }
      .offset(x: 2 * layout.action + offset)
      .frame(maxWidth: .infinity, alignment: .trailing)
    }
  }

  private func panel<Icon: View>(
    _ title: String, color: Color, width: CGFloat, action: @escaping () -> Void,
    @ViewBuilder icon: () -> Icon
  ) -> some View {
    Button {
      perform(action)
    } label: {
      VStack(spacing: 5) {
        icon().accessibilityHidden(true)
        Text(title).font(
          .custom("HelveticaNeue-Medium", size: Metro.Size.caption, relativeTo: .subheadline)
        )
        .lineLimit(1).minimumScaleFactor(0.7)
      }
      .padding(.horizontal, 4)
      .frame(width: width).frame(maxHeight: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(MetroPressStyle(dragging: tracking, compact: true))
    .foregroundStyle(Metro.text)
    .background(color)
    .accessibilityLabel(title)
  }
}
