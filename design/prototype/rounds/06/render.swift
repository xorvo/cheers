// Run swift render.swift in rounds/06. No external samples or audio playback.
import Foundation

let rate = 44100.0
let tau = Double.pi * 2
func frames(_ seconds: Double) -> Int { Int((seconds*rate).rounded()) }

func reference(_ id: String) throws -> Data {
  let data = try Data(contentsOf: URL(fileURLWithPath: "../05/"+id+".wav"))
  try data.write(to:URL(fileURLWithPath:id+".wav"),options:.atomic)
  return data
}
let header = try reference("A").prefix(44)
_ = try reference("D")
precondition(header[36..<40] == Data("data".utf8))

struct Piano {
  var signal: [Double]
  var seed: UInt64 = 459512
  init(_ duration: Double) {
    signal = Array(repeating:0, count:frames(duration))
  }
  mutating func random() -> Double {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return Double(seed >> 32)/2147483648.0 - 1
  }

  // Brief mechanical noise with low, damped resonances from the key bed.
  mutating func key(_ start: Double, _ strength: Double, _ brightness: Double) {
    var soft = 0.0, body = 0.0
    let offset = frames(start)
    for i in offset..<min(signal.count,offset+frames(0.085)) {
      let t = Double(i-offset)/rate
      soft += (0.11 + brightness*0.19)*(random()-soft)
      body += 0.035*(soft-body)
      let knock = sin(tau*171*t) + 0.4*sin(tau*392*t)
      let grain = (soft-body)*exp(-t/0.007)
      let wood = 0.083*knock*exp(-t/0.022)
      signal[i] += strength*(1-exp(-t/0.0014))*(grain+wood)
    }
  }

  // Coupled unisons with stiff-string stretch, a hammer strike that suppresses
  // selected partials, and a two-stage decay shortened by the damper.
  mutating func strike(_ hz: Double, at: Double, gain: Double, hardness: Double, lift: Double) {
    key(at, gain*1.3, hardness)
    let offset = frames(at+0.006)
    let stretch = 0.00015 + 0.0000000011*hz*hz
    for (tuning,weight) in [(0.9991,0.27),(1.0,0.48),(1.0012,0.25)] {
      for harmonic in 1...18 {
        let n = Double(harmonic)
        let f = hz*tuning*n*sqrt((1+stretch*n*n)/(1+stretch))
        if f > 10500 { break }
        let hammer = sin(.pi*n/8.3)/n
        let amplitude = gain * weight * hammer * exp(-(n-1)/(1.25+hardness*3.7))
        let phase = 0.38*random() + n*0.17
        let attack = 0.001 + 0.004*(1-hardness)/sqrt(n)
        let decay = 0.43/(1+0.028*n*n)
        for i in offset..<signal.count {
          let t = Double(i-offset)/rate
          let damp = exp(-max(0,t-lift)/(0.041+0.012/n))
          let env = (1-exp(-t/attack))*damp
          let ring = 0.62*exp(-3.6*t/decay) + 0.38*exp(-t/decay)
          signal[i] += amplitude * env * ring * sin(tau*f*t + phase)
        }
      }
    }
  }

  func save(_ id: String, _ level: Double) throws {
    var samples = signal
    // Short soundboard reflections. Keep the cue mono for small speakers.
    for (delay,amount) in [(0.0062,0.12),(0.0137,-0.08),(0.023,0.055)] {
      let shift = frames(delay)
      for i in shift..<signal.count { samples[i] += amount*signal[i-shift] }
    }
    let scale = level / sqrt(samples.reduce(0){$0+$1*$1})
    var wav = Data(header)
    for offset in [4,40] {
      var length = UInt32(samples.count*2+(offset==4 ? 36 : 0)).littleEndian
      withUnsafeBytes(of:&length){ wav.replaceSubrange(offset..<offset+4,with:$0) }
    }
    for (i,x) in samples.enumerated() {
      let tail = min(1.0,Double(samples.count-1-i)/Double(frames(0.049)))
      let y = x*scale*pow(sin(.pi*tail/2),2)
      precondition(abs(y)<0.5)
      var pcm = Int16((y*32767).rounded()).littleEndian
      withUnsafeBytes(of:&pcm){wav.append(contentsOf:$0)}
    }
    try wav.write(to:URL(fileURLWithPath:id+".wav"),options:.atomic)
  }
}

// Close, soft middle-register key with a quiet return at the end of the slide.
var felt = Piano(0.395)
felt.strike(293.665,at:0,gain:1,hardness:0.08,lift:0.186)
felt.key(0.252,0.24,0.12)
try felt.save("B",3.25)

// A clear upper-register acoustic key, damped shortly after contact.
var grand = Piano(0.322)
grand.strike(659.255,at:0,gain:1,hardness:0.88,lift:0.108)
try grand.save("C",2.78)

// An open voicing struck together, sustained through the drawer's travel.
var pedal = Piano(0.555)
pedal.strike(220,at:0,gain:0.79,hardness:0.19,lift:0.336)
pedal.strike(329.628,at:0.002,gain:0.52,hardness:0.36,lift:0.336)
pedal.strike(493.883,at:0.004,gain:0.41,hardness:0.31,lift:0.336)
try pedal.save("E",3.54)
