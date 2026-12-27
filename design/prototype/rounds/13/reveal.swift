// Keep Touch's key and damped F3. Vary how far the key seems to fall.
// A. Close the gap between the contacts so they read as one short snap.
var snap = Piano(0.147)
snap.key(0,0.93,0.18)
snap.key(0.023,0.58,0.10)
snap.strike(174.614,at:0.003,gain:0.22,hardness:0,lift:0.008)
try snap.save("A",1.90)

// B. A light release, then most of the weight at the bottom of the travel.
var drop = Piano(0.211)
drop.key(0,0.50,0.24)
drop.key(0.081,0.91,0.06)
drop.strike(174.614,at:0.082,gain:0.30,hardness:0,lift:0.011)
try drop.save("B",1.90)

// C. A soft rebound after landing. The intervals and brightness both shrink.
var settle = Piano(0.207)
settle.key(0,0.78,0.22)
settle.key(0.061,0.72,0.11)
settle.key(0.095,0.36,0.03)
settle.strike(174.614,at:0.060,gain:0.20,hardness:0,lift:0.008)
try settle.save("C",1.90)

// D. Keep the 49 ms gap but move the muted string to the second contact.
// A little more low resonance gives the landing a softer, wooden weight.
var wood = Piano(0.226)
wood.key(0,0.72,0.18)
wood.key(0.049,0.35,0.05)
wood.strike(174.614,at:0.049,gain:0.53,hardness:0,lift:0.024)
try wood.save("D",1.90)
