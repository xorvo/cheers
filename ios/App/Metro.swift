import AVFoundation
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
  static let text = color(CheersDesign.Color.text)
  static let read = color(CheersDesign.Color.read)
  static let secondary = color(CheersDesign.Color.secondary)
  static let accent = color(CheersDesign.Color.accent)
  static let onAccent = color(CheersDesign.Color.onAccent)
  static let dismiss = color(CheersDesign.Color.dismiss)
  static let track = color(CheersDesign.Color.track)
  static let mute = color(CheersDesign.Color.mute)
}

// Feedback belongs to intentional actions. Sync, screen appearance and push
// routing never trigger it. Keep interaction sounds independent of APNs rules.
@MainActor
final class GestureFeedback: ObservableObject {
  enum Event {
    case filter, open, dismiss, restore, action
    var sound: PushSound {
      switch self {
      case .filter, .restore: .pebble
      case .open: .pop
      case .dismiss: .clink
      case .action: .knock
      }
    }
  }

  static let hapticsKey = "gestureHaptics"
  static let soundsKey = "gestureSounds"
  private let selection = UISelectionFeedbackGenerator()
  private let soft = UIImpactFeedbackGenerator(style: .soft)
  private let light = UIImpactFeedbackGenerator(style: .light)
  private var players: [PushSound: AVAudioPlayer] = [:]

  func play(_ event: Event) {
    let defaults = UserDefaults.standard
    if defaults.object(forKey: Self.hapticsKey) as? Bool ?? true {
      switch event {
      case .filter, .action: selection.selectionChanged()
      case .open: soft.impactOccurred(intensity: 0.35)
      case .dismiss: light.impactOccurred(intensity: 0.6)
      case .restore: soft.impactOccurred(intensity: 0.45)
      }
    }
    guard defaults.bool(forKey: Self.soundsKey), let file = event.sound.file else { return }
    if players[event.sound] == nil {
      // Respect the Ring/Silent switch and mix with other audio.
      try? AVAudioSession.sharedInstance().setCategory(.ambient)
      players[event.sound] = try? AVAudioPlayer(contentsOf: file)
    }
    guard let player = players[event.sound] else { return }
    player.volume = event == .open ? 0.10 : 0.23
    player.currentTime = 0
    player.play()
  }
}

struct GestureSettings: View {
  @AppStorage(GestureFeedback.hapticsKey) private var haptics = true
  @AppStorage(GestureFeedback.soundsKey) private var sounds = false
  @EnvironmentObject private var feedback: GestureFeedback

  var body: some View {
    Section {
      Toggle("Haptics", isOn: $haptics)
        .onChange(of: haptics) { _, enabled in if enabled { feedback.play(.filter) } }
      Toggle("Gesture sounds", isOn: $sounds)
        .onChange(of: sounds) { _, enabled in if enabled { feedback.play(.dismiss) } }
    } header: {
      Text("Interactions")
    } footer: {
      Text("Feedback while using Cheers on this iPhone. Notification sounds are set separately.")
    }
  }
}
