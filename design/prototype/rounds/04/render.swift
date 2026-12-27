// Five independent contact and motion studies. Run swift render.swift in this folder.
import Foundation

let rate = 44100.0
let tau = 2 * Double.pi

struct Noise {
  var seed: UInt64
  var low = 0.0, high = 0.0
  mutating func band(_ bottom: Double, _ top: Double) -> Double {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    let n = Double(seed >> 32) / 2147483648 - 1
    high += (1 - exp(-tau * top / rate)) * (n - high)
    low += (1 - exp(-tau * bottom / rate)) * (high - low)
    return high - low
  }
}

func strike(_ t: Double, _ attack: Double, _ decay: Double) -> Double {
  t <= 0 ? 0 : (1 - exp(-t/attack)) * exp(-t/decay)
}

func swell(_ t: Double, _ center: Double, _ width: Double) -> Double {
  exp(-pow((t-center)/width, 2))
}

func render(_ name: String, _ duration: Double, _ level: Double, _ body: (Double) -> Double) throws {
  let count = Int(rate * duration)
  var samples = (0..<count).map { i -> Double in
    let t = Double(i)/rate
    let edge = min(1, t/0.002, Double(count-1-i)/(0.026*rate))
    return body(t) * pow(sin(edge * tau / 4), 2)
  }
  let energy = samples.reduce(0) { $0 + $1*$1 }
  let scale = level/sqrt(energy)
  for i in samples.indices { samples[i] = 0.22*tanh(samples[i]*scale/0.22) }
  var wav = Data()
  func put<T: FixedWidthInteger>(_ n: T) {
    withUnsafeBytes(of:n.littleEndian) { wav.append(contentsOf:$0) }
  }
  wav.append(contentsOf:"RIFF".utf8)
  put(UInt32(count*2 + 36))
  wav.append(contentsOf:"WAVEfmt ".utf8)
  put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate*2))
  put(UInt16(2)); put(UInt16(16))
  wav.append(contentsOf:"data".utf8)
  put(UInt32(count*2))
  for x in samples { put(Int16((32767*x).rounded())) }
  try wav.write(to:URL(fileURLWithPath:name+".wav"),options:.atomic)
}

// The sheet bends under a fingertip, then the edge skims over a second sheet.
var paper = Noise(seed: 751), grain = Noise(seed: 31)
try render("A", 0.323, 3.0) { t in
  let fold = swell(t,0.030,0.014) + 0.58*swell(t,0.197,0.028)
  let rub = swell(t,0.103,0.062) * (1 + 0.26*sin(tau*(42*t+230*t*t)))
  let fibre = grain.band(1350,4800) * rub * 0.22
  return paper.band(240,1010) * (fold + 0.73*rub) + fibre
}

// One damped glass strike with slightly split modes and no sweeping pitch.
try render("B", 0.430, 2.9) { t in
  let rim = sin(tau*1170*t) + 0.61*sin(tau*1175*t)
  let edge = sin(tau*3090*t) + 0.32*sin(tau*5113*t)
  return strike(t,0.009,0.099)*rim + 0.16*strike(t,0.004,0.035)*edge
}

// Two unequal air pockets close, each with a curved pitch rise.
func bubble(_ t: Double, _ hz: Double, _ depth: Double) -> Double {
  if t < 0 { return 0 }
  let phase = hz*t + depth*(t - 0.041*(1-exp(-t/0.041)))
  return strike(t,0.010,0.034)*sin(tau*phase)
}
try render("C", 0.336, 3.45) { t in
  bubble(t,330,370) + 0.34*bubble(t-0.108,640,540)
}

// A sprung catch releases on touch. A lower, padded stop lands late in the slide.
var catchNoise = Noise(seed: 69)
try render("D", 0.368, 3.0) { t in
  let click = strike(t,0.001,0.009) + 0.65*strike(t-0.016,0.001,0.006)
  let stop = strike(t-0.225,0.003,0.025)
  let caseTone = sin(tau*261*t) + 0.48*sin(tau*448*t)
  let impact = catchNoise.band(650,4300)*(1.65*click + 0.37*stop)
  return impact + 0.40*click*sin(tau*828*t) + 0.40*stop*caseTone
}

// Soft electronic expansion. The upper partial slowly emerges as the drawer settles.
try render("E", 0.425, 3.65) { t in
  let envelope = pow(sin(.pi*t/0.425),2) * exp(-4*t)
  let phase = tau*207*t + 0.62*sin(tau*3*t)
  let tone = sin(phase) + 0.57*sin(phase*2.01) + 0.43*swell(t,0.246,0.085)*sin(phase*3.005)
  return envelope * tone
}
