// hex
assert 0xff == 255
assert 0xFF == 255
assert 0x10 == 16
assert 0xff_ff == 65535
assert 0xFFFF_FF == 16777215
assert 0xff_00 == 65280

// binary
assert 0b1010 == 10
assert 0B1010 == 10
assert 0b1111_0000 == 240
assert 0b1111_0000_1010 == 3850

// octal
assert 0o10 == 8
assert 0O17 == 15
assert 0o1_7 == 15

// decimal with underscores
assert 1_000_000 == 1000000
