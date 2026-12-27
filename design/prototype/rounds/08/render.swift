// Run swift render.swift in rounds/08. Keep F4, press timing and length fixed.
import Foundation

let reference = try Data(contentsOf: URL(fileURLWithPath:"../07/C.wav"))
try reference.write(to:URL(fileURLWithPath:"C.wav"),options:.atomic)
let rate = 44100.0, hz = 349.228, tau = 2*Double.pi
let count = (reference.count - 44)/2
precondition(reference[36..<40] == Data("data".utf8) && count == 17420)

func hit(_ t: Double, _ attack: Double, _ decay: Double) -> Double {
  t <= 0 ? 0 : (1-exp(-t/attack))*exp(-t/decay)
}

struct Voice {
  var seed: UInt64 = 7307
  var samples = [Double](repeating:0, count:count)
  mutating func random() -> Double {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return Double(seed >> 32)/2147483648.0 - 1
  }

  // A filtered hammer impact excites the case before the strings respond.
  mutating func action(_ offset: Double, _ weight: Double, _ hardness: Double) {
    var fast = 0.0, slow = 0.0
    for i in samples.indices {
      let t = Double(i)/rate-offset
      if t <= 0 || t > 0.095 { continue }
      fast += hardness*(random()-fast)
      slow += 0.055*(fast-slow)
      let body = 0.50*sin(tau*168*t) + 0.24*sin(tau*271*t)
      samples[i] += weight*((fast-slow)*hit(t,0.0007,0.007) + body*hit(t,0.002,0.016))
    }
  }

  // Upright pairs have stronger beating and early damping. The grand uses a
  // longer triple unison with a brighter hammer and dispersed reflections.
  mutating func strings(upright: Bool) {
    let tuning = upright ? [-0.0031,0.0028] : [-0.00085,0,0.0011]
    let stretch = upright ? 0.00057 : 0.00021
    let spectrum = upright
      ? [1,0.78,0.30,0.46,0.13,0.08,0.01,0.036,0.065,0.022]
      : [1,0.53,0.58,0.39,0.38,0.26,0.21,0.11,0.02,0.049,0.12,0.074,0.045,0.018]
    action(0, upright ? 1.18 : 0.47, upright ? 0.20 : 0.40)
    for detune in tuning {
      for (index, gain) in spectrum.enumerated() {
        let n = Double(index+1)
        let f = hz*(1+detune)*n*sqrt((1+stretch*n*n)/(1+stretch))
        let phase = 0.48*random() + 0.32*n
        let decay = (upright ? 0.167 : 0.335)/(1+0.031*n*n)
        for i in samples.indices {
          let t = Double(i)/rate - 0.005
          if t <= 0 { continue }
          let damper = exp(-max(0,t-(upright ? 0.111 : 0.239))/(upright ? 0.023 : 0.049))
          let envelope = hit(t, (upright ? 0.003 : 0.0017)/sqrt(n), decay)*damper
          samples[i] += gain*envelope*sin(tau*f*t + phase)/Double(tuning.count)
        }
      }
    }
    if upright { action(0.174, 0.49, 0.14) }
    let dry = samples
    let echoes = upright ? [(0.0034,0.18),(0.0067,-0.12)] :
      [(0.012,0.15),(0.021,-0.13),(0.033,0.102),(0.047,0.068),(0.061,-0.06)]
    for (delay,amount) in echoes {
      let shift = Int(delay*rate)
      for i in shift..<count { samples[i] += dry[i-shift]*amount }
    }
  }

  func save(_ id: String, energy: Double) throws {
    var wave = Data(reference.prefix(44))
    let tapered = samples.enumerated().map { i,x in
      x * pow(sin(.pi/2 * min(1,Double(count-1-i)/(rate*0.059))),2)
    }
    let gain = energy/sqrt(tapered.reduce(0){ $0+$1*$1 })
    for x in tapered {
      precondition(abs(x*gain)<0.45)
      var pcm = Int16((32767*gain*x).rounded()).littleEndian
      withUnsafeBytes(of:&pcm) { wave.append(contentsOf:$0) }
    }
    try wave.write(to:URL(fileURLWithPath:id+".wav"),options:.atomic)
  }
}

var upright = Voice(), grand = Voice(), tine = Voice(), digital = Voice()
upright.strings(upright:true)
grand.strings(upright:false)
tine.action(0,0.32,0.12)
for i in 0..<count {
  let t = Double(i)/rate
  let phase = tau*hz*t
  // Electric piano with a rubber hammer, a short metal overtone and a
  // gently saturating asymmetric pickup. Keep the fundamental prominent.
  let bar = hit(t,0.008,0.245)*sin(phase + 0.16*sin(phase)*exp(-t/0.051))
  let edge = 0.22*hit(t,0.002,0.031)*sin(phase*6.19)
  let drive = 1.23*bar + edge
  let pickup = tanh(drive) - 0.055*hit(t,0.008,0.245)*cos(2*phase)
  tine.samples[i] += pickup * exp(-max(0,t-0.22)/0.056)

  // Digital piano with a glassy FM attack, followed by a wide chorused body.
  let index = 1.31*exp(-t/0.056)
  let carrier = sin(phase + index*sin(phase*3.002))
  let chime = 0.36*hit(t,0.003,0.082)*sin(phase*5.011)
  let chorus = sin(phase*0.995) + sin(phase*1.005)
  digital.samples[i] = hit(t,0.002,0.163)*(0.81*carrier + 0.17*chorus) + chime
}
try upright.save("A",energy:3.15)
try grand.save("B",energy:2.98)
try tine.save("D",energy:3.38)
try digital.save("E",energy:2.89)
