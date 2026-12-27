// Build an offline listening page. Optionally compare an older Sounds directory.
import AVFAudio
import Foundation

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let designs = [
  ("Pebble", "A tiny wooden tap for everyday updates.", "#187364"),
  ("Bloom", "Soft electric keys for a finished task.", "#8d5873"),
  ("Clink", "Two glasses meeting in a toast.", "#316aa0"),
  ("Pop", "A quick, round water drop.", "#ac562e"),
  ("Success", "A rising pair of notes for a clean build.", "#46752a"),
  ("Failure", "A muted step down when a job needs care.", "#a34445"),
  ("Knock", "Two dry taps when someone needs you.", "#936317"),
  ("Drift", "An airy chord that fades into the room.", "#6754a3"),
]

struct Clip: Encodable {
  let src: String
  let bars: [Int]
  let ms: Int
}

struct Design: Encodable {
  let name: String
  let description: String
  let color: String
  let clip: Clip
  var old: Clip?
}

func wav(_ samples: [Int16], rate: Int) -> Data {
  var data = Data()
  func write<T: FixedWidthInteger>(_ value: T) {
    withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
  }
  let bytes = UInt32(samples.count * 2)
  data.append(contentsOf: "RIFF".utf8)
  write(bytes + 36)
  data.append(contentsOf: "WAVEfmt ".utf8)
  write(UInt32(16))
  write(UInt16(1))  // PCM
  write(UInt16(1))  // mono
  write(UInt32(rate))
  write(UInt32(rate * 2))
  write(UInt16(2))
  write(UInt16(16))
  data.append(contentsOf: "data".utf8)
  write(bytes)
  samples.map(\.littleEndian).withUnsafeBytes { data.append(contentsOf: $0) }
  return data
}

func recording(_ file: URL, reference: Double? = nil) throws -> (Clip, Double) {
  let source = try AVAudioFile(forReading: file, commonFormat: .pcmFormatInt16, interleaved: false)
  let format = source.processingFormat
  let rate = Int(format.sampleRate)
  guard format.channelCount == 1, rate >= 100, source.length > 0,
    let size = AVAudioFrameCount(exactly: source.length),
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: size)
  else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: file]) }
  try source.read(into: buffer)
  let n = Int(buffer.frameLength)
  guard let channel = buffer.int16ChannelData?[0], n > 0
  else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: file]) }
  var samples = Array(UnsafeBufferPointer(start: channel, count: n))

  // Attenuate a louder comparison clip to match the new cue's loudest 100 ms.
  let window = rate / 10
  var power = 0.0
  for i in stride(from: 0, to: n, by: window / 10) {
    let sum = samples[i...].prefix(window).reduce(0.0) { $0 + Double($1) * Double($1) }
    power = max(power, sum / Double(window))
  }
  if let reference, power > reference {
    let scale = sqrt(reference / power)
    samples = samples.map { Int16((Double($0) * scale).rounded(.toNearestOrEven)) }
  }
  let levels = samples.map { abs(Int($0)) }
  let peak = Double(max(1, levels.max() ?? 0))
  let bars = (0..<80).map { i -> Int in
    let span = (i * n / 80)..<((i + 1) * n / 80)
    let value = Double(levels[span].max() ?? 0) / peak
    return Int((36 * pow(value, 0.56)).rounded(.toNearestOrEven))
  }
  let src = "data:audio/wav;base64," + wav(samples, rate: rate).base64EncodedString()
  let ms = Int((Double(n * 1000) / Double(rate)).rounded(.toNearestOrEven))
  return (Clip(src: src, bars: bars, ms: ms), power)
}

func usage(_ status: Int32) -> Never {
  let message =
    "Usage: swift scripts/sound_gallery.swift OUTPUT.html [--compare OLD_SOUNDS_DIRECTORY]\n"
  fputs(message, status == 0 ? stdout : stderr)
  exit(status)
}

func main() throws {
  var output: URL?
  var compare: URL?
  var args = CommandLine.arguments.dropFirst().makeIterator()
  while let arg = args.next() {
    switch arg {
    case "-h", "--help": usage(0)
    case "--compare":
      guard compare == nil, let path = args.next() else { usage(2) }
      compare = URL(fileURLWithPath: path)
    default:
      guard output == nil, !arg.hasPrefix("-") else { usage(2) }
      output = URL(fileURLWithPath: arg)
    }
  }
  guard let output else { usage(2) }

  let directory = here.deletingLastPathComponent().appendingPathComponent("Sounds")
  var cues = [Design]()
  for (name, description, color) in designs {
    let file = name + ".aiff"
    let (clip, power) = try recording(directory.appendingPathComponent(file))
    var cue = Design(name: name, description: description, color: color, clip: clip)
    if let previous = compare?.appendingPathComponent(file),
      FileManager.default.fileExists(atPath: previous.path)
    {
      cue.old = try recording(previous, reference: power).0
    }
    cues.append(cue)
  }
  let template = try String(
    contentsOf: here.appendingPathComponent("sound_gallery.html"), encoding: .utf8)
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
  let data = String(decoding: try encoder.encode(cues), as: UTF8.self)
  let page = template.replacingOccurrences(of: "__CUES__", with: data)
  try FileManager.default.createDirectory(
    at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
  try page.write(to: output, atomically: true, encoding: .utf8)
}

do { try main() } catch {
  fputs("Could not build sound gallery. \(error)\n", stderr)
  exit(1)
}
