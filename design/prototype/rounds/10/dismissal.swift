// Weight each layer by energy before the original soundboard and tail fade.
extension Piano {
  mutating func add(_ layer: Piano, offset: Double = 0, weight: Double) {
    let shift = frames(offset)
    let norm = sqrt(layer.signal.reduce(0) { $0 + $1*$1 })
    for i in 0..<min(signal.count-shift,layer.signal.count) {
      signal[i+shift] += layer.signal[i]*weight/norm
    }
  }
}

let lowF = 174.614

// B. The key answers the finger immediately. A light brush trails the note.
var key = Piano(0.315)
key.strike(lowF,at:0,gain:1,hardness:0.12,lift:0.068)
var trail = Piano(0.360)
trail.add(key,weight:1)
trail.add(brush,offset:0.046,weight:0.48)
try trail.save("B",2.82)

// C. Brush first, then the felt hammer lands as the row clears the screen.
var settle = Piano(0.403)
settle.add(brush,weight:0.84)
settle.add(key,offset:0.139,weight:0.94)
try settle.save("C",2.77)

// E. Suppress the key attack. Let the low string bloom inside the swipe.
var resonance = Piano(0.396)
resonance.strike(lowF,at:0,gain:1,hardness:0.02,lift:0.157)
for i in resonance.signal.indices {
  let t = Double(i)/rate
  resonance.signal[i] *= pow(1-exp(-t/0.049),2)
}
var float = Piano(0.396)
float.add(brush,weight:0.60)
float.add(resonance,weight:1)
try float.save("E",2.73)
