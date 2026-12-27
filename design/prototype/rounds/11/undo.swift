// A. Pick up the low F of dismissal, then land on the F of opening.
var lift = Piano(0.411)
lift.strike(174.614,at:0,gain:0.53,hardness:0.06,lift:0.054)
lift.strike(349.228,at:0.082,gain:0.93,hardness:0.12,lift:0.120)
try lift.save("A",3.00)

// B. One short fifth above dismissal, damped as the row comes to rest.
var single = Piano(0.286)
single.strike(261.626,at:0,gain:1,hardness:0.15,lift:0.074)
single.key(0.106,0.32,0.11)
try single.save("B",2.87)

// C. Let three strings overlap, finishing the roll halfway through the slide.
var bloom = Piano(0.471)
bloom.strike(174.614,at:0,gain:0.63,hardness:0.03,lift:0.222)
bloom.strike(261.626,at:0.047,gain:0.81,hardness:0.08,lift:0.175)
bloom.strike(349.228,at:0.097,gain:0.51,hardness:0.06,lift:0.125)
try bloom.save("C",3.08)

// D. A rising sweep of felt, opening the filter as pressure lifts.
var brush = Piano(0.406)
var fast = 0.0, slow = 0.0
for i in 0..<frames(0.165) {
  let x = Double(i)/Double(frames(0.165))
  fast += (0.08+0.31*x)*(brush.random()-fast)
  slow += 0.063*(fast-slow)
  brush.signal[i] = 0.39*(fast-slow)*pow(sin(.pi*x),2)
}
brush.strike(349.228,at:0.123,gain:0.44,hardness:0.01,lift:0.057)
try brush.save("D",2.68)

// E. One soft upper F with a delayed sympathetic octave, no second hammer.
var echo = Piano(0.449)
echo.strike(349.228,at:0,gain:1,hardness:0.04,lift:0.059)
var ring = Piano(0.449)
ring.strike(698.456,at:0.075,gain:0.35,hardness:0,lift:0.16)
for i in echo.signal.indices {
  let t = max(0,Double(i)/rate-0.081)
  echo.signal[i] += ring.signal[i]*pow(1-exp(-t/0.040),2)
}
try echo.save("E",2.84)
