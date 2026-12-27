// The chooser travels just 12 points in 210 ms. Leave room for a selection.
var hinge = Piano(0.256)
hinge.strike(261.626,at:0,gain:1,hardness:0.08,lift:0.060)
hinge.key(0.102,0.26,0.09)
try hinge.save("A",2.55)

// Let two strings open out from one hammer, with the higher voice slightly late.
var spread = Piano(0.335)
spread.strike(220.000,at:0,gain:0.71,hardness:0.05,lift:0.114)
spread.strike(349.228,at:0.024,gain:0.53,hardness:0.02,lift:0.090)
try spread.save("B",2.63)

// A short descending answer to the rising octave of Undo.
var ripple = Piano(0.302)
ripple.strike(349.228,at:0,gain:0.51,hardness:0.08,lift:0.028)
ripple.strike(261.626,at:0.065,gain:0.78,hardness:0.12,lift:0.045)
try ripple.save("C",2.56)

// Play the fifth above Felt, then gently catch the key.
var halo = Piano(0.311)
halo.strike(523.251,at:0,gain:1,hardness:0.01,lift:0.088)
halo.key(0.114,0.18,0.08)
try halo.save("D",2.34)

// Muted contact and key release with just a trace of the low F.
var touch = Piano(0.183)
touch.key(0,0.96,0.18)
touch.key(0.049,0.48,0.10)
touch.strike(174.614,at:0.003,gain:0.22,hardness:0,lift:0.008)
try touch.save("E",1.90)
