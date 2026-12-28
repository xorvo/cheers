import AVFoundation
import CoreHaptics
import UIKit

// Feedback belongs to intentional actions. Sync, screen appearance and push
// routing never trigger it. Keep interaction sounds independent of APNs rules.
@MainActor
final class GestureFeedback: ObservableObject {
  struct Tap: Equatable {
    let time: TimeInterval
    let intensity: Float
    let sharpness: Float

    var transient: CHHapticEvent {
      CHHapticEvent(
        eventType: .hapticTransient,
        parameters: [
          CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
          CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: time)
    }
  }

  enum Event: String, CaseIterable {
    case open = "Felt"
    case dismiss = "Octave"
    case restore = "Lift"
    case reveal = "Drop"
    case filter = "SoftC"
    case action = "Pulse"

    var file: URL? { Bundle.main.url(forResource: rawValue, withExtension: "wav") }

    var title: String {
      switch self {
      case .open: "Open"
      case .dismiss: "Dismiss"
      case .restore: "Restore"
      case .reveal: "Reveal filters"
      case .filter: "Change filter"
      case .action: "Read, save, mute"
      }
    }

    // Match the key contacts in the approved recordings, not the length of
    // the piano decay. Lift brightens on the second strike. Drop lands lower.
    var taps: [Tap] {
      switch self {
      case .open: [Tap(time: 0, intensity: 0.39, sharpness: 0.35)]
      case .dismiss: [Tap(time: 0, intensity: 0.51, sharpness: 0.19)]
      case .restore:
        [
          Tap(time: 0, intensity: 0.24, sharpness: 0.18),
          Tap(time: 0.082, intensity: 0.39, sharpness: 0.45),
        ]
      case .reveal:
        [
          Tap(time: 0, intensity: 0.19, sharpness: 0.48),
          Tap(time: 0.081, intensity: 0.32, sharpness: 0.17),
        ]
      case .filter: [Tap(time: 0, intensity: 0.30, sharpness: 0.31)]
      case .action: [Tap(time: 0, intensity: 0.22, sharpness: 0.20)]
      }
    }
  }

  static let hapticsKey = "gestureHaptics"
  static let soundsKey = "gestureSounds"
  static let volumeKey = "gestureVolume"
  static let defaultVolume = 0.80

  private var engine: CHHapticEngine?
  private var resources: [Event: CHHapticAudioResourceID] = [:]
  private var player: CHHapticPatternPlayer?
  private let soft = UIImpactFeedbackGenerator(style: .soft)
  private var audioPlayers: [Event: AVAudioPlayer] = [:]

  static func soundLevel(in defaults: UserDefaults) -> Float {
    guard defaults.object(forKey: soundsKey) as? Bool ?? true else { return 0 }
    let level = defaults.object(forKey: volumeKey) as? Double ?? defaultVolume
    return Float(min(1, max(0, level)))
  }

  static func hapticsEnabled(in defaults: UserDefaults) -> Bool {
    defaults.object(forKey: hapticsKey) as? Bool ?? true
  }

  func play(_ event: Event) {
    play(event, level: Self.soundLevel(in: .standard), haptics: Self.hapticsEnabled(in: .standard))
  }

  func swipeThreshold() {
    guard Self.hapticsEnabled(in: .standard) else { return }
    UISelectionFeedbackGenerator().selectionChanged()
  }

  func previewHaptic() { play(.open, level: 0, haptics: true) }

  func playSound(_ event: Event) {
    play(event, level: Self.soundLevel(in: .standard), haptics: false)
  }

  private func play(_ event: Event, level: Float, haptics: Bool) {
    guard level > 0 || haptics else { return }
    if CHHapticEngine.capabilitiesForHardware().supportsHaptics {
      do {
        let engine = try feedbackEngine()
        var events = haptics ? event.taps.map(\.transient) : []
        // One clock keeps the WAV and both taps together, even on a cold start.
        if level > 0, let file = event.file {
          let resource: CHHapticAudioResourceID
          if let cached = resources[event] {
            resource = cached
          } else {
            resource = try engine.registerAudioResource(file, options: [:])
            resources[event] = resource
          }
          events.append(
            CHHapticEvent(
              audioResourceID: resource,
              parameters: [
                CHHapticEventParameter(parameterID: .audioVolume, value: level)
              ], relativeTime: 0))
        }
        let pattern = try CHHapticPattern(events: events, parameters: [])
        let next = try engine.makePlayer(with: pattern)
        try next.start(atTime: CHHapticTimeImmediate)
        player = next
        return
      } catch {
        resetEngine()
      }
    }
    // Keep feedback usable on unsupported hardware and during engine recovery.
    if haptics, let tap = event.taps.last {
      soft.impactOccurred(intensity: CGFloat(tap.intensity))
    }
    guard level > 0, let file = event.file else { return }
    if audioPlayers[event] == nil {
      do {
        try AVAudioSession.sharedInstance().setCategory(.ambient)
        audioPlayers[event] = try AVAudioPlayer(contentsOf: file)
      } catch { return }
    }
    guard let audio = audioPlayers[event] else { return }
    audio.volume = level
    audio.currentTime = 0
    audio.play()
  }

  private func feedbackEngine() throws -> CHHapticEngine {
    if let engine { return engine }
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.ambient)
    let next = try CHHapticEngine(audioSession: session)
    next.isAutoShutdownEnabled = true
    next.resetHandler = { [weak self, weak next] in
      Task { @MainActor in
        if self?.engine === next { self?.resetEngine() }
      }
    }
    next.stoppedHandler = { [weak self, weak next] _ in
      Task { @MainActor in
        if self?.engine === next { self?.resetEngine() }
      }
    }
    try next.start()
    engine = next
    return next
  }

  private func resetEngine() {
    player = nil
    resources.removeAll()
    engine = nil
  }
}
