
// Signed mins
assert i8(-128) == i8(-128)
assert i16(-32768) == i16(-32768)
assert i32(-2147483648) == i32(-2147483648)
assert int(-2147483648) == int(-2147483648)
assert i64(-9223372036854775807) == i64(-9223372036854775807)

// Signed maxes
assert i8(127) == i8(127)
assert i16(32767) == i16(32767)
assert i32(2147483647) == i32(2147483647)
assert int(2147483647) == int(2147483647)
assert i64(9223372036854775807) == i64(9223372036854775807)

// Unsigned zero (min) and max
assert u8(0) == u8(0)
assert u16(0) == u16(0)
assert u32(0) == u32(0)
assert u64(0) == u64(0)

assert u8(255) == u8(255)
assert u16(65535) == u16(65535)
assert u32(4294967295) == u32(4294967295)
assert u64(18446744073709551615) == u64(18446744073709551615)

// `char` is currently an unsigned 8-bit primitive in W.
assert char(0) == char(0)
assert char(255) == char(255)

// TODO: is this correct??
assert i64(-9223372036854775807 - 1) == i64(-9223372036854775807) - 1

// TODO: decide if we want to wrap around at the unsigned/signed boundaries - var values aren't literals...
assert u64(18446744073709551615) + 1 == u64(0)
assert i64(9223372036854775807) + 1 == i64(-9223372036854775807) - 1
