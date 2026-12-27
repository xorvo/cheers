// A. Anchor one octave below the approved F4 and let the damper fall earlier.
var octave = Piano(0.328)
octave.strike(174.614,at:0,gain:1,hardness:0.15,lift:0.112)
octave.key(0.152,0.29,0.14)
try octave.save("A",3.08)

// B. A feather-light F4 hands off to C4 as the remaining rows close the gap.
var fall = Piano(0.360)
fall.strike(349.228,at:0,gain:0.56,hardness:0.05,lift:0.038)
fall.strike(261.626,at:0.078,gain:0.82,hardness:0.07,lift:0.079)
try fall.save("B",2.86)

// C. The key comes back up. Emphasize the mechanism and a trace of the F4 string.
var damper = Piano(0.228)
damper.key(0,0.78,0.14)
damper.key(0.039,0.48,0.11)
damper.strike(349.228,at:0.002,gain:0.18,hardness:0,lift:0.015)
damper.strike(174.614,at:0.015,gain:0.24,hardness:0,lift:0.013)
try damper.save("C",2.05)

// D. A felt brush accompanies the swipe. The damper catches a muted string at rest.
var brush = Piano(0.347)
var fast = 0.0, slow = 0.0
for i in brush.signal.indices {
  let t = Double(i)/rate
  let speed = exp(-t/0.073)
  fast += (0.088+0.24*speed)*(brush.random()-fast)
  slow += 0.054*(fast-slow)
  let envelope = pow(1-exp(-t/0.019),2)*speed
  brush.signal[i] = (fast-slow)*0.61*envelope
}
brush.strike(261.626,at:0.109,gain:0.14,hardness:0.04,lift:0.028)
try brush.save("D",2.44)

// E. A quiet F major voicing blooms together, then settles under one damper.
var chord = Piano(0.422)
chord.strike(174.614,at:0,gain:0.66,hardness:0.07,lift:0.175)
chord.strike(261.626,at:0.006,gain:0.45,hardness:0.10,lift:0.169)
chord.strike(440.000,at:0.012,gain:0.28,hardness:0.03,lift:0.163)
try chord.save("E",2.93)
