// &= operator
x := 255
x &= 15
assert x == 15

// |= operator
y := 15
y |= 240
assert y == 255

// ^= operator
z := 255
z ^= 15
assert z == 240

// <<= operator
a := 1
a <<= 3
assert a == 8

// >>= operator
b := 16
b >>= 2
assert b == 4

// >>>= operator
c := -1
c >>>= 28
assert c == 15

// chained bitwise assignments
d := 255
d &= 240
d |= 3
d ^= 1
assert d == 242
