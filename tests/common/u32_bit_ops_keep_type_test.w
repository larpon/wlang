fn next(seed u32) u32 {
	x := seed
	x = x ^ (x << 13)
	x = x ^ (x >> 17)
	x = x ^ (x << 5)
	return x
}

fn test_u32_bit_ops_keep_type() {
	direct :: u32(3183598442)
	assert direct % u32(10000) == 8442

	x := next(u32(513763092))
	assert x == u32(3184417642)
	assert x % u32(10000) == 7642
	assert u32(x) % u32(10000) == 7642

	s :: i16(-1000)
	assert s >> i16(2) == i16(-250)
	assert s % i16(7) == i16(-6)

	m :: u16(60000)
	assert m ^ u16(255) == u16(60063)
	assert m & u16(255) == u16(96)
	assert m | u16(255) == u16(60159)
	assert m % u16(1000) == u16(0)

	n :: u32(4000000000)
	assert n >> u32(1) == u32(2000000000)
	assert n % u32(7) == u32(3)
}
