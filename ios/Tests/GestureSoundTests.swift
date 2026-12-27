import AVFoundation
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

  func testCuesAreDistinctShortAndAudible() throws {
    let events = GestureFeedback.Event.allCases
    XCTAssertEqual(Set(events.compactMap(\.file)).count, events.count)
    for event in events {
      let url = try XCTUnwrap(event.file)
      let player = try AVAudioPlayer(contentsOf: url)
      XCTAssertTrue((0.075...0.25).contains(player.duration), event.rawValue)
      let audio = try AVAudioFile(forReading: url)
      let buffer = try XCTUnwrap(
        AVAudioPCMBuffer(
          pcmFormat: audio.processingFormat,
          frameCapacity: AVAudioFrameCount(audio.length)))
      try audio.read(into: buffer)
      let channel = try XCTUnwrap(buffer.floatChannelData?[0])
      let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
      let peak = try XCTUnwrap(samples.map(abs).max())
      let rms = sqrt(samples.reduce(Float(0)) { $0 + $1 * $1 } / Float(samples.count))
      XCTAssertTrue((0.30...0.60).contains(peak), event.rawValue)
      XCTAssertTrue((0.075...0.125).contains(rms), event.rawValue)
      XCTAssertEqual(samples.last, 0)
    }
  }
}
