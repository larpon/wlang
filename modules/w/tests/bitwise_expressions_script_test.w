// AND
assert 5 & 3 == 1
assert 255 & 15 == 15
// OR
assert 5 | 3 == 7
// XOR
assert 5 ^ 3 == 6
// NOT
assert ~0 == -1
assert ~5 == -6
// SHL
assert 1 << 4 == 16
assert 1 << 10 == 1024
// SHR
assert 16 >> 2 == 4
assert -1 >> 1 == -1
// USHR
assert -1 >>> 28 == 15
// MOD
assert 10 % 3 == 1
assert -10 % 7 == -3
assert 15 % 5 == 0
