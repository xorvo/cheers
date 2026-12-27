import AVFoundation
import CoreHaptics
import XCTest

@testable import Cheers

final class GestureSoundTests: XCTestCase {
  @MainActor
  func testVolumeRespectsExplicitOptOutAndRestoresThePreviousLevel() throws {
    let suite = "GestureSounds-" + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    XCTAssertEqual(GestureFeedback.soundLevel(in: defaults), 0.80)
    defaults.set(false, forKey: GestureFeedback.soundsKey)
    defaults.set(0.35, forKey: GestureFeedback.volumeKey)
    XCTAssertEqual(GestureFeedback.soundLevel(in: defaults), 0)
    defaults.set(true, forKey: GestureFeedback.soundsKey)
    XCTAssertEqual(GestureFeedback.soundLevel(in: defaults), 0.35)
    defaults.set(2, forKey: GestureFeedback.volumeKey)
    XCTAssertEqual(GestureFeedback.soundLevel(in: defaults), 1)
  }

  @MainActor
  func testHapticsAndSoundsCanBeDisabledSeparately() throws {
    let suite = "GestureFeedback-" + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    XCTAssertTrue(GestureFeedback.hapticsEnabled(in: defaults))
    defaults.set(false, forKey: GestureFeedback.hapticsKey)
    XCTAssertFalse(GestureFeedback.hapticsEnabled(in: defaults))
    XCTAssertEqual(GestureFeedback.soundLevel(in: defaults), 0.8)
    defaults.set(false, forKey: GestureFeedback.soundsKey)
    defaults.set(true, forKey: GestureFeedback.hapticsKey)
    XCTAssertTrue(GestureFeedback.hapticsEnabled(in: defaults))
    XCTAssertEqual(GestureFeedback.soundLevel(in: defaults), 0)
  }

  func testHapticsFollowTheRecordedKeyContacts() throws {
    typealias Event = GestureFeedback.Event
    for event in Event.allCases {
      let taps = event.taps
      let times: [Double] =
        switch event {
        case .restore: [0, 0.082]
        case .reveal: [0, 0.081]
        default: [0]
        }
      XCTAssertEqual(taps.map(\.time), times)
      for tap in taps {
        XCTAssertTrue((0.1...0.6).contains(tap.intensity))
        XCTAssertTrue((0...1).contains(tap.sharpness))
        XCTAssertEqual(tap.transient.relativeTime, tap.time)
        XCTAssertEqual(tap.transient.type, .hapticTransient)
      }
    }
    XCTAssertLessThan(Event.restore.taps[0].sharpness, Event.restore.taps[1].sharpness)
    XCTAssertGreaterThan(Event.reveal.taps[0].sharpness, Event.reveal.taps[1].sharpness)
    XCTAssertGreaterThan(Event.dismiss.taps[0].intensity, Event.open.taps[0].intensity)
    XCTAssertLessThan(Event.action.taps[0].intensity, Event.filter.taps[0].intensity)
  }

  func testApprovedRecordingsAreBundledAndAudible() throws {
    let recordings: [GestureFeedback.Event: (String, Int)] = [
      .open: ("Felt", 17420), .dismiss: ("Octave", 14465), .restore: ("Lift", 18125),
      .reveal: ("Drop", 9305), .filter: ("SoftC", 8555), .action: ("Pulse", 6174),
    ]
    let events = GestureFeedback.Event.allCases
    XCTAssertEqual(Set(events.compactMap(\.file)).count, events.count)
    for event in events {
      let url = try XCTUnwrap(event.file)
      let (name, frames) = try XCTUnwrap(recordings[event])
      XCTAssertEqual(url.lastPathComponent, name + ".wav")
      let audio = try AVAudioFile(forReading: url)
      XCTAssertEqual(audio.processingFormat.sampleRate, 44100)
      XCTAssertEqual(audio.processingFormat.channelCount, 1)
      XCTAssertEqual(Int(audio.length), frames)
      let buffer = try XCTUnwrap(
        AVAudioPCMBuffer(
          pcmFormat: audio.processingFormat,
          frameCapacity: AVAudioFrameCount(audio.length)))
      try audio.read(into: buffer)
      let channel = try XCTUnwrap(buffer.floatChannelData?[0])
      let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
      let peak = try XCTUnwrap(samples.map(abs).max())
      let rms = sqrt(samples.reduce(Float(0)) { $0 + $1 * $1 } / Float(samples.count))
      XCTAssertTrue((0.065...0.105).contains(peak), event.rawValue)
      XCTAssertTrue((0.018...0.027).contains(rms), event.rawValue)
      XCTAssertEqual(samples.last, 0)
    }
  }
}
