// A. Velvet's soft hammer and longer release at Pin's lower pitch.
var soft = Piano(0.194)
soft.strike(261.626,at:0,gain:0.70,hardness:0,lift:0.039)
try soft.save("A",1.92)

// D. Pin's shorter strike and key return at Velvet's higher pitch.
var crisp = Piano(0.163)
crisp.strike(349.228,at:0,gain:0.78,hardness:0.23,lift:0.017)
crisp.key(0.055,0.18,0.12)
try crisp.save("D",1.92)
