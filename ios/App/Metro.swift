import SwiftUI

// The portable palette contains sRGB values. Layout tokens are in points here.
enum Metro {
  typealias Size = CheersDesign.Size
  typealias Motion = CheersDesign.Motion

  private static func color(_ value: Int) -> Color {
    Color(
      .sRGB, red: Double(value >> 16) / 255,
      green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
  }

  static let canvas = color(CheersDesign.Color.canvas)
  static let panel = color(CheersDesign.Color.panel)
  static let pressed = color(CheersDesign.Color.pressed)
  static let text = color(CheersDesign.Color.text)
  static let read = color(CheersDesign.Color.read)
  static let secondary = color(CheersDesign.Color.secondary)
  static let accent = color(CheersDesign.Color.accent)
  static let onAccent = color(CheersDesign.Color.onAccent)
  static let dismiss = color(CheersDesign.Color.dismiss)
  static let track = color(CheersDesign.Color.track)
  static let mute = color(CheersDesign.Color.mute)
}

struct GestureSettings: View {
  @AppStorage(GestureFeedback.hapticsKey) private var haptics = true
  @AppStorage(GestureFeedback.soundsKey) private var sounds = true
  @AppStorage(GestureFeedback.volumeKey) private var volume = GestureFeedback.defaultVolume
  @EnvironmentObject private var feedback: GestureFeedback

  var body: some View {
    Section {
      Toggle("Haptics", isOn: $haptics)
        .onChange(of: haptics) { _, enabled in if enabled { feedback.previewHaptic() } }
      Toggle("Gesture sounds", isOn: $sounds)
        .onChange(of: sounds) { _, enabled in if enabled { feedback.playSound(.open) } }
      if sounds {
        VStack(alignment: .leading, spacing: 4) {
          LabeledContent("Gesture volume", value: volume.formatted(.percent))
          HStack(spacing: 12) {
            Image(systemName: "speaker.wave.1").foregroundStyle(.secondary)
              .accessibilityHidden(true)
            Slider(value: $volume, in: 0.05...1, step: 0.05) { editing in
              if !editing { feedback.playSound(.dismiss) }
            }
            .accessibilityLabel("Gesture volume")
            .accessibilityValue(volume.formatted(.percent))
            Button("Preview gesture sound", systemImage: "play.circle") {
              feedback.playSound(.dismiss)
            }
            .font(.title2).labelStyle(.iconOnly).buttonStyle(.borderless)
            .frame(minWidth: Metro.Size.hitTarget, minHeight: Metro.Size.hitTarget)
          }
        }.padding(.vertical, 4)
      }
      if haptics || sounds {
        DisclosureGroup("Preview gestures") {
          ForEach(GestureFeedback.Event.allCases, id: \.self) { event in
            Button {
              feedback.play(event)
            } label: {
              LabeledContent(event.title, value: event == .filter ? "Soft C" : event.rawValue)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
          }
        }
      }
    } header: {
      Text("Interactions")
    } footer: {
      Text(
        "Gesture sounds follow Silent Mode and your iPhone’s media volume. Notification sounds are set separately."
      )
    }
  }
}

// Clear the press highlight as soon as a row drag takes over.
// An active navigation row stays visible beneath the incoming detail page.
struct MetroPressStyle: ButtonStyle {
  var opening = false
  var dragging = false
  var inset: CGFloat = 0
  var compact = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    let active = (configuration.isPressed && !dragging) || opening
    configuration.label
      .contentShape(Rectangle())
      .opacity(enabled ? 1 : 0.45)
      .background {
        Rectangle().fill(Metro.pressed)
          .overlay(alignment: .leading) {
            if !compact {
              Rectangle().fill(Metro.accent).frame(width: Metro.Size.pressEdge)
            }
          }
          .padding(.horizontal, -inset)
          .opacity(active ? 1 : 0)
          .animation(
            active || dragging || reduceMotion ? nil : .easeOut(duration: Metro.Motion.release), value: active
          )
          .allowsHitTesting(false)
      }
  }
}
