// Render alert AIFFs or --gestures WAVs. Pass a directory to audition a new mix.
import Foundation

let rate = 44_100
func frames(_ seconds: Double) -> Int {
  Int((seconds * Double(rate)).rounded(.toNearestOrEven))
}

// Use the same MT19937 stream for every cue, including the single-word key
// initialization and 53-bit draws. Changing the stream changes the recording.
struct Noise {
  private var words = [UInt32](repeating: 0, count: 624)
  private var index = 624

  init(key: UInt32) {
    words[0] = 19_650_218
    for i in 1..<624 {
      let prev = words[i - 1]
      words[i] = (prev ^ (prev >> 30)) &* 1_812_433_253 &+ UInt32(i)
    }
    var i = 1
    for pass in 0..<(624 + 623) {
      let prev = words[i - 1]
      let first = pass < 624
      let factor: UInt32 = first ? 1_664_525 : 1_566_083_941
      words[i] ^= (prev ^ (prev >> 30)) &* factor
      words[i] = first ? words[i] &+ key : words[i] &- UInt32(i)
      i += 1
      if i == 624 {
        words[0] = words[623]
        i = 1
      }
    }
    words[0] = 0x8000_0000
  }

  private mutating func next() -> UInt32 {
    if index == 624 {
      for i in words.indices {
        let word = (words[i] & 0x8000_0000) | (words[(i + 1) % 624] & 0x7fff_ffff)
        words[i] = words[(i + 397) % 624] ^ (word >> 1) ^ (word & 1 == 1 ? 0x9908_b0df : 0)
      }
      index = 0
    }
    var word = words[index]
    index += 1
    word ^= word >> 11
    word ^= (word << 7) & 0x9d2c_5680
    word ^= (word << 15) & 0xefc6_0000
    return word ^ (word >> 18)
  }

  mutating func symmetric(_ radius: Double) -> Double {
    let high = Double(next() >> 5)
    let low = Double(next() >> 6)
    let unit = (high * 67_108_864 + low) / 9_007_199_254_740_992
    return -radius + 2 * radius * unit
  }
}

enum Voice {
  case wood, felt, tine, glass, air

  // Resonance frequency ratio, gain and decay relative to the body.
  var modes: [(Double, Double, Double)] {
    switch self {
    case .wood: return [(1, 1, 1), (1.997, 0.28, 0.55), (3.89, 0.33, 0.23), (6.34, 0.11, 0.18)]
    case .felt: return [(1, 1, 1), (2.002, 0.37, 0.7), (3.01, 0.10, 0.36), (4.01, 0.05, 0.22)]
    case .tine:
      return [
        (1, 1, 1), (1.004, 0.26, 0.72), (2, 0.24, 0.65), (4.02, 0.17, 0.22), (5.96, 0.09, 0.12),
      ]
    case .glass:
      return [
        (1, 1, 1), (1.003, 0.32, 0.87), (2.68, 0.41, 0.44), (4.53, 0.23, 0.22), (6.83, 0.09, 0.14),
      ]
    case .air: return [(1, 1, 1), (0.995, 0.42, 1), (2.01, 0.25, 0.8), (3, 0.09, 0.6)]
    }
  }
}

final class Cue {
  private var samples: [Double]
  private let room: Double
  private var noise = Noise(key: 41)

  init(_ duration: Double, _ room: Double) {
    samples = Array(repeating: 0, count: frames(duration))
    self.room = room
  }

  // Strike a MIDI pitch. Times in seconds, bend is the initial fractional pitch offset.
  func note(
    _ start: Double, _ pitch: Double, _ voice: Voice, _ level: Double, _ decay: Double,
    _ attack: Double = 0.004, _ bend: Double = 0.008, _ touch: Double = 0.05
  ) {
    let hz = 440 * pow(2.0, (pitch - 69) / 12)
    let offset = frames(start)
    let count = samples.count - offset
    for (ratio, gain, life) in voice.modes {
      let tau = decay * life
      let phase = noise.symmetric(0.6)
      for i in 0..<min(count, frames(11 * tau)) {
        let t = Double(i) / Double(rate)
        let clock = t + bend * 0.021 * (1 - exp(-t / 0.021))
        let rise = 1 - exp(-t / attack)
        let envelope = rise * rise * exp(-t / tau)
        var angle = 2 * Double.pi * hz * ratio * clock + phase
        if voice == .tine && ratio == 1 {
          angle += 0.69 * exp(-t / 0.029) * sin(3.02 * angle)
        }
        samples[offset + i] += level * gain * envelope * sin(angle)
      }
    }
    // Band-limited mallet contact.
    var fast = 0.0
    var slow = 0.0
    for i in 0..<min(count, frames(0.09)) {
      let t = Double(i) / Double(rate)
      fast += 0.4 * (noise.symmetric(1) - fast)
      slow += 0.09 * (fast - slow)
      let envelope = (1 - exp(-t / 0.001)) * exp(-t / 0.008)
      samples[offset + i] += level * touch * envelope * (fast - slow)
    }
  }

  func brush(_ start: Double, _ level: Double, _ decay: Double) {
    var fast = 0.0
    var slow = 0.0
    let offset = frames(start)
    for i in 0..<(samples.count - offset) {
      let t = Double(i) / Double(rate)
      fast += 0.24 * (noise.symmetric(1) - fast)
      slow += 0.14 * (fast - slow)
      let rise = 1 - exp(-t / 0.058)
      let envelope = rise * rise * exp(-t / decay)
      samples[offset + i] += level * envelope * (fast - slow)
    }
  }

  func render(_ rms: Double) -> [Int16] {
    // Diffuse reflections. Each tap reads the dry signal only.
    var wet = samples
    for tap in 0..<22 {
      let delay = frames(0.013 + 0.005 * Double(tap) + noise.symmetric(0.002))
      let gain = room * (tap.isMultiple(of: 2) ? 1.0 : -1.0) * exp(-Double(tap) / 8)
      guard delay < wet.count else { continue }
      for i in delay..<wet.count {
        wet[i] += gain * samples[i - delay]
      }
    }
    let fade = frames(0.055)
    for i in 0..<fade {
      wet[wet.count - 1 - i] *= 0.5 - 0.5 * cos(.pi * Double(i) / Double(fade))
    }
    // Match the loudest 100 ms while limiting individual peaks.
    let size = rate / 10
    var power = 0.0
    for start in stride(from: 0, to: wet.count, by: size / 10) {
      let sum = wet[start...].prefix(size).reduce(0) { $0 + $1 * $1 }
      power = max(power, sum / Double(size))
    }
    let scale = min(rms / sqrt(power), 0.51 / wet.map(abs).max()!)
    return wet.map { Int16(($0 * scale * 32767).rounded(.toNearestOrEven)) }
  }
}

func pebble() -> [Int16] {
  let cue = Cue(0.41, 0.055)
  cue.note(0, 64, .wood, 1, 0.043, 0.0015, 0.085, 0.55)
  cue.note(0.008, 71, .wood, 0.38, 0.025, 0.0016, -0.035, 0.31)
  cue.note(0.026, 76, .felt, 0.32, 0.056, 0.005, -0.025)
  return cue.render(0.085)
}

func bloom() -> [Int16] {
  let cue = Cue(1.18, 0.13)
  cue.note(0, 50, .felt, 0.74, 0.23, 0.011)
  cue.note(0.012, 57, .air, 0.78, 0.23, 0.038)
  cue.note(0.04, 66, .tine, 0.72, 0.17)
  cue.note(0.138, 76, .tine, 0.52, 0.136, 0.007, -0.016)
  cue.note(0.174, 81, .air, 0.36, 0.185, 0.049)
  cue.brush(0.06, 0.16, 0.139)
  return cue.render(0.126)
}

func clink() -> [Int16] {
  let cue = Cue(0.82, 0.11)
  cue.note(0, 76, .glass, 0.82, 0.097, 0.0018, 0.006, 0.18)
  cue.note(0.096, 83, .glass, 0.65, 0.124, 0.002, -0.006, 0.13)
  cue.note(0.102, 95, .glass, 0.17, 0.077, 0.003)
  cue.note(0.098, 64, .felt, 0.53, 0.105, 0.005)
  return cue.render(0.097)
}

func pop() -> [Int16] {
  let cue = Cue(0.29, 0.035)
  cue.note(0, 57, .felt, 1, 0.032, 0.0018, 1.75, 0.1)
  cue.note(0.009, 74, .tine, 0.32, 0.024, 0.002, -0.48)
  return cue.render(0.09)
}

func success() -> [Int16] {
  let cue = Cue(0.87, 0.097)
  cue.note(0, 62, .felt, 0.72, 0.15, 0.006)
  cue.note(0.005, 69, .tine, 0.83, 0.086, 0.003)
  cue.note(0.111, 78, .tine, 0.73, 0.125, 0.005, -0.014)
  cue.note(0.125, 74, .air, 0.64, 0.142, 0.025)
  return cue.render(0.123)
}

func failure() -> [Int16] {
  let cue = Cue(0.79, 0.064)
  cue.note(0, 69, .wood, 0.62, 0.066, 0.002, 0.014, 0.18)
  cue.note(0, 57, .felt, 0.73, 0.095)
  cue.note(0.154, 65, .felt, 0.76, 0.11, 0.006, 0.035)
  cue.note(0.156, 53, .tine, 0.57, 0.104, 0.008)
  return cue.render(0.123)
}

func knock() -> [Int16] {
  let cue = Cue(0.46, 0.048)
  for (start, pitch, level) in [(0.0, 61.0, 0.69), (0.104, 63, 1)] {
    cue.note(start, pitch, .wood, level, 0.036, 0.001, 0.035, 0.95)
    cue.note(start, pitch + 12, .wood, level * 0.31, 0.022, 0.001)
  }
  return cue.render(0.105)
}

func drift() -> [Int16] {
  let cue = Cue(1.36, 0.15)
  cue.note(0, 59, .air, 0.95, 0.29, 0.045, -0.08, 0)
  cue.note(0.016, 66, .air, 0.73, 0.263, 0.067, -0.04, 0)
  cue.note(0.063, 73, .air, 0.51, 0.24, 0.088, -0.03, 0)
  cue.note(0.193, 78, .glass, 0.20, 0.192, 0.024, -0.025, 0)
  cue.brush(0, 0.24, 0.22)
  return cue.render(0.093)
}

// Related, short UI sounds. A felt body carries on small speakers, with a
// brighter contact layered above it. Keep the glass tail for committed actions.
func unfold() -> [Int16] {
  let cue = Cue(0.138, 0.026)
  cue.note(0, 68, .felt, 1, 0.022, 0.002, -0.19, 0.22)
  cue.note(0.021, 75, .air, 0.53, 0.027, 0.005, -0.12, 0)
  cue.brush(0, 0.55, 0.025)
  return cue.render(0.105)
}

func tick() -> [Int16] {
  let cue = Cue(0.098, 0.018)
  cue.note(0, 78, .wood, 0.82, 0.012, 0.0008, 0.12, 0.54)
  cue.note(0.002, 73, .felt, 1, 0.019, 0.0016, 0.035, 0.02)
  return cue.render(0.104)
}

func lift() -> [Int16] {
  let cue = Cue(0.186, 0.045)
  cue.note(0, 66, .felt, 0.94, 0.037, 0.002, 0.39, 0.15)
  cue.note(0.010, 73, .tine, 0.36, 0.040, 0.003, -0.18, 0.06)
  cue.note(0.026, 78, .air, 0.17, 0.028, 0.006, -0.04, 0)
  return cue.render(0.126)
}

func sweep(restoring: Bool) -> [Int16] {
  let cue = Cue(0.240, 0.058)
  let first: Double = restoring ? 68 : 75
  let last: Double = restoring ? 75 : 68
  cue.note(0, first, .felt, 0.9, 0.033, 0.0016, 0.035, 0.24)
  cue.note(0.003, first + 12, .glass, 0.13, 0.022, 0.002, 0.01, 0.01)
  cue.note(0.049, last, .felt, 0.85, 0.043, 0.003, restoring ? -0.19 : 0.19, 0.01)
  cue.note(0.052, last + 12, .air, 0.24, 0.034, 0.006, 0, 0)
  cue.brush(0, 0.7, 0.041)
  return cue.render(0.141)
}

func touch() -> [Int16] {
  let cue = Cue(0.112, 0.018)
  cue.note(0, 63, .wood, 0.94, 0.019, 0.0012, 0.29, 0.39)
  cue.note(0.004, 75, .felt, 0.31, 0.023, 0.0015, 0.02)
  return cue.render(0.106)
}

func aiff(_ samples: [Int16]) -> Data {
  var data = Data()
  func write<T: FixedWidthInteger>(_ value: T) {
    withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) }
  }
  let bytes = UInt32(samples.count * 2)
  data.append(contentsOf: "FORM".utf8)
  write(bytes + 46)
  data.append(contentsOf: "AIFFCOMM".utf8)
  write(UInt32(18))
  write(UInt16(1))
  write(UInt32(samples.count))
  write(UInt16(16))
  // 44.1 kHz, represented as an 80-bit extended float.
  write(UInt16(16_383 + 15))
  write(UInt64(rate) << 48)
  data.append(contentsOf: "SSND".utf8)
  write(bytes + 8)
  write(UInt32(0))
  write(UInt32(0))
  samples.map(\.bigEndian).withUnsafeBytes { data.append(contentsOf: $0) }
  return data
}

// Use PCM WAV for gesture cues so the same recordings play in the browser
// design guide and in native clients, independent of the alert catalog.
func wav(_ samples: [Int16]) -> Data {
  var data = Data()
  func write<T: FixedWidthInteger>(_ value: T) {
    withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
  }
  let bytes = UInt32(samples.count * 2)
  data.append(contentsOf: "RIFF".utf8)
  write(bytes + 36)
  data.append(contentsOf: "WAVEfmt ".utf8)
  write(UInt32(16))
  write(UInt16(1))
  write(UInt16(1))
  write(UInt32(rate))
  write(UInt32(rate * 2))
  write(UInt16(2))
  write(UInt16(16))
  data.append(contentsOf: "data".utf8)
  write(bytes)
  samples.map(\.littleEndian).withUnsafeBytes { data.append(contentsOf: $0) }
  return data
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
var arguments = CommandLine.arguments.dropFirst()
let gestures = arguments.first == "--gestures"
if gestures { arguments = arguments.dropFirst() }
let directory = arguments.first.map { URL(fileURLWithPath: $0) }
  ?? root.appendingPathComponent(gestures ? "design/sounds" : "Sounds")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let designs: [(String, () -> [Int16])] = gestures ? [
  ("Unfold", unfold), ("Tick", tick), ("Lift", lift), ("Touch", touch),
  ("Sweep", { sweep(restoring: false) }), ("Return", { sweep(restoring: true) }),
] : [
  ("Pebble", pebble), ("Bloom", bloom), ("Clink", clink), ("Pop", pop),
  ("Success", success), ("Failure", failure), ("Knock", knock), ("Drift", drift),
]
for (name, render) in designs {
  let target = directory.appendingPathComponent(name + (gestures ? ".wav" : ".aiff"))
  try (gestures ? wav : aiff)(render()).write(to: target, options: .atomic)
  print(target.lastPathComponent)
}
