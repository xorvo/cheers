// A. Catch the key at the bottom of Drop without the preceding fall.
var latch = Piano(0.133)
latch.key(0,0.91,0.06)
latch.strike(174.614,at:0.001,gain:0.30,hardness:0,lift:0.011)
try latch.save("A",1.69)

// B. A short, clean key contact with a string a fifth above F3.
var pin = Piano(0.163)
pin.strike(261.626,at:0,gain:0.78,hardness:0.23,lift:0.017)
pin.key(0.055,0.18,0.12)
try pin.save("B",1.92)

// C. A soft, muted F4. Let the soundboard carry most of the tail.
var velvet = Piano(0.194)
velvet.strike(349.228,at:0,gain:0.70,hardness:0,lift:0.039)
try velvet.save("C",1.92)

// D. Two mechanical contacts barely a key-width apart, with no string.
var notch = Piano(0.118)
notch.key(0,0.68,0.12)
notch.key(0.026,0.95,0.26)
try notch.save("D",1.35)

// E. A bright upper partial over a quiet C4, struck together.
var glass = Piano(0.176)
glass.strike(261.626,at:0,gain:0.41,hardness:0.01,lift:0.016)
glass.strike(698.456,at:0.003,gain:0.59,hardness:0.05,lift:0.022)
try glass.save("E",1.77)
