// Run with swift render.swift inside rounds/02. No playback or dependencies.
import Foundation

let rate = 44100
let veil = try Data(contentsOf: URL(fileURLWithPath: "../01/C.wav"))
try veil.write(to: URL(fileURLWithPath: "C.wav"), options: .atomic)
let reference = stride(from: 44, to: veil.count, by: 2).map { i in
  Double(Int16(bitPattern: UInt16(veil[i]) | UInt16(veil[i+1]) << 8)) / 32768
}

struct Air {
  var seed: UInt64
  mutating func next() -> Double {
    seed = 6364136223846793005 &* seed &+ 1442695040888963407
    return Double(seed >> 32) / 2147483648 - 1
  }
}

// Bandpass with a moving centre. Air rushing by the listener gets darker as it slows.
struct Band {
  var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
  mutating func filter(_ x: Double, _ hz: Double, _ q: Double) -> Double {
    let w = 2 * Double.pi * hz / Double(rate)
    let a = sin(w) / (2*q)
    let y = (a*(x-x2) + 2*cos(w)*y1 - (1-a)*y2) / (1+a)
    x2=x1; x1=x; y2=y1; y1=y
    return y
  }
}

// Each strand has a small independent delay, a peak in ms and a soft exit.
struct Strand {
  let start, peak, tail, from, to, q, gain: Double
  init(_ start: Double, _ peak: Double, _ tail: Double, _ from: Double, _ to: Double, _ q: Double, _ gain: Double) {
    self.start=start; self.peak=peak; self.tail=tail
    self.from=from; self.to=to; self.q=q; self.gain=gain
  }
}
func render(_ id: String, _ duration: Double, _ level: Double, _ layers: [Strand], bed: Double = 0) throws {
  var air = Air(seed: UInt64(id.utf8.first!))
  let count = Int(duration * Double(rate) / 1000)
  var mix = [Double](repeating: 0, count: count)
  for l in layers {
    var band = Band()
    var samples = mix.map { _ in 0.0 }
    for i in samples.indices {
      let t = Double(i)*1000/Double(rate) - l.start
      if t <= 0 { continue }
      let hz = l.to + (l.from-l.to) * exp(-t/(l.peak+l.tail*0.52))
      let env = t < l.peak ? pow(sin(t/l.peak * .pi/2), 2) : exp(-(t-l.peak)/l.tail)
      samples[i] = band.filter(air.next(),hz,l.q)*env
    }
    let gain = l.gain / sqrt(samples.reduce(0){$0+$1*$1})
    for i in mix.indices { mix[i] += samples[i]*gain }
  }
  let scale = level / sqrt(mix.reduce(0){$0+$1*$1})
  for i in mix.indices {
    let fade = min(1.0, Double(count-1-i)/720)
    let body = i < reference.count ? reference[i]*bed : 0
    mix[i] = 0.8 * tanh((scale*mix[i]+body)/0.8)*fade*fade
  }
  var data = Data(veil.prefix(44))
  for pos in [4,40] {
    var size = UInt32(2*count + (pos == 4 ? 36 : 0)).littleEndian
    withUnsafeBytes(of:&size) { data.replaceSubrange(pos..<pos+4,with:$0) }
  }
  for x in mix {
    var value = Int16((32767*x).rounded()).littleEndian
    withUnsafeBytes(of:&value) { data.append(contentsOf:$0) }
  }
  try data.write(to: URL(fileURLWithPath:id+".wav"),options:.atomic)
}

try render("A",112,4.35,[
  Strand(0,12,16,2400,670,1.1,0.55),
  Strand(4,14,19,940,260,1.6,1),
  Strand(1,6,8,5900,2500,1.5,0.14)])
try render("B",178,4.85,[
  Strand(0,22,32,920,210,1.8,1),
  Strand(3,17,21,3200,520,2.6,0.73),
  Strand(11,10,13,6100,1900,1.8,0.16),
  Strand(14,18,25,1440,340,3.7,0.45)])
try render("D",190,3.35,[
  Strand(0,19,30,1400,330,1.2,1),
  Strand(2,17,26,3900,870,1.4,0.43)],bed:0.56)
try render("E",262,5.55,[
  Strand(0,36,47,740,155,2.2,1),
  Strand(0,25,42,1750,320,1.9,0.52),
  Strand(13,27,32,3000,400,1.2,0.18)])
