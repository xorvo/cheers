// Run swift render.swift in rounds/05. D is a byte-for-byte reference.
import Foundation

let rate = 44100.0
let tau = 2 * Double.pi
let latch = try Data(contentsOf: URL(fileURLWithPath: "../04/D.wav"))
precondition(latch[36..<40] == Data("data".utf8))
try latch.write(to: URL(fileURLWithPath: "D.wav"), options: .atomic)

struct Friction {
  var seed: UInt64
  var fast = 0.0, slow = 0.0
  mutating func sample(_ lo: Double, _ hi: Double) -> Double {
    seed = 6364136223846793005 &* seed &+ 1442695040888963407
    let random = Double(seed >> 32) / 2147483648 - 1
    fast += (1 - exp(-tau*hi/rate)) * (random-fast)
    slow += (1 - exp(-tau*lo/rate)) * (fast-slow)
    return fast-slow
  }
}

func hit(_ time: Double, _ attack: Double, _ decay: Double) -> Double {
  time <= 0 ? 0 : (1-exp(-time/attack))*exp(-time/decay)
}

func render(_ name: String, _ ms: Int, _ energy: Double, sample: (Double) -> Double) throws {
  let n = Int(Double(ms)*rate/1000)
  let signal = (0..<n).map { i -> Double in
    let edge = min(1.0, Double(i)/58, Double(n-1-i)/1090)
    return sample(Double(i)/rate) * pow(sin(.pi*edge/2),2)
  }
  let gain = energy / sqrt(signal.reduce(0) { $0 + $1*$1 })
  var wave = Data(latch.prefix(44))
  for offset in [4, 40] {
    var length = UInt32(2*n + (offset == 4 ? 36 : 0)).littleEndian
    withUnsafeBytes(of: &length) { wave.replaceSubrange(offset..<offset+4, with:$0) }
  }
  for x in signal {
    var pcm = Int16((32767 * 0.19 * tanh(x*gain/0.19)).rounded()).littleEndian
    withUnsafeBytes(of:&pcm) { wave.append(contentsOf:$0) }
  }
  try wave.write(to:URL(fileURLWithPath:name+".wav"),options:.atomic)
}

// A soft pull gathers weight before a single padded catch near the end of travel.
var seal = Friction(seed: 47)
try render("A",365,3.2) { t in
  let s = t-0.193
  let pull = exp(-pow((t-0.139)/0.065,2))
  let air = seal.sample(160,680)
  let seat = sin(tau*(184*s + 0.97*(1-exp(-max(0,s)/0.009))))
  let housing = sin(tau*412*s) + 0.39*sin(tau*805*s)
  return 0.32*air*pull + hit(s,0.002,0.031)*(0.47*seat + 0.24*housing + 0.84*air)
}

// Bunched contacts from shutter blades. The final blade releases just as the slide begins.
let blades = [(0.002,0.8,628.0),(0.012,0.46,1167.0),(0.037,0.22,900.0),
              (0.064,0.31,1231.0),(0.081,1.0,451.0),(0.089,0.33,845.0)]
var bladesNoise = Friction(seed: 224)
try render("B",252,2.72) { t in
  let metal = bladesNoise.sample(750,5200)
  var total = 0.0
  for (onset,gain,hz) in blades where t > onset {
    let s = t-onset
    total += gain*hit(s,0.0008,0.006)*metal
    total += 0.19*gain*hit(s,0.0013,0.018)*sin(tau*hz*s)
  }
  return total + 0.045*hit(t-0.083,0.004,0.044)*sin(tau*340*t)
}

// Fine ribs pass more slowly as the carriage comes to rest. No terminal impact.
var felt = Friction(seed: 991), track = Friction(seed: 81)
try render("C",316,2.98) { t in
  let position = 13.2 * (1-exp(-t/0.092))
  let ridges = pow(0.5+0.5*cos(tau*position), 3)
  let rub = felt.sample(185,820)
  let edge = track.sample(1000,3200)
  let speed = hit(t,0.022,0.099)
  return speed * (rub * (0.34 + ridges) + edge * 0.18 * ridges)
}

// A thumb bends a sprung tongue. Its two metal modes relax and die into a felt damper.
var spring = Friction(seed: 367)
try render("E",418,3.02) { t in
  let s = max(0,t-0.034)
  let flex = spring.sample(300,1950)*hit(t,0.006,0.024)
  let phase = tau*(368*s - 1.3*(1-exp(-s/0.025)))
  let reed = sin(phase) + 0.34*sin(2.017*phase)
  let tine = sin(4.83*phase) + 0.7*sin(4.88*phase)
  return 0.60*flex + 0.24*reed*hit(s,0.003,0.075) + 0.066*tine*hit(s,0.002,0.028)
}
