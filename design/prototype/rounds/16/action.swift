// A. A very short, warm version of the low F in Octave.
var pulse = Piano(0.140)
pulse.strike(174.614,at:0,gain:0.64,hardness:0.04,lift:0.009)
try pulse.save("A",1.55)

// B. The soft hammer of Soft C, a third below it with earlier damping.
var pearl = Piano(0.166)
pearl.strike(220,at:0,gain:0.70,hardness:0,lift:0.022)
try pearl.save("B",1.58)

// C. Touch the octave above Soft C and immediately catch the string.
var tip = Piano(0.119)
tip.strike(523.251,at:0,gain:0.36,hardness:0.02,lift:0.002)
tip.key(0,0.42,0.08)
try tip.save("C",1.34)

// D. A single dry key contact, no string or rebound.
var key = Piano(0.096)
key.key(0,1,0.09)
try key.save("D",1.10)

// E. A muted C4 reinforced by a soft F4, sharing one short release.
var twin = Piano(0.153)
twin.strike(261.626,at:0,gain:0.62,hardness:0,lift:0.016)
twin.strike(349.228,at:0.005,gain:0.41,hardness:0,lift:0.011)
try twin.save("E",1.57)
