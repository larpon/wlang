alias Byte = u8

fn test_narrow_int_ops_keep_width() {
	a := u8(200)
	assert a << u8(1) == u8(144)
	assert a + u8(100) == u8(44)
	assert a * u8(2) == u8(144)
	assert u8(10) - u8(20) == u8(246)
	assert a / u8(3) == u8(66)
	assert a % u8(7) == u8(4)
	assert a & u8(15) == u8(8)
	assert a | u8(15) == u8(207)
	assert a ^ u8(255) == u8(55)
	assert a >> u8(3) == u8(25)
	assert a >>> u8(1) == u8(100)
	assert a + u8(100) - u8(50) == u8(250)

	s := i8(100)
	assert s + i8(100) == i8(-56)
	assert s << i8(1) == i8(-56)
	assert i8(-1) >>> i8(4) == i8(15)

	m := u16(60000)
	assert m + u16(10000) == u16(4464)
	assert m << u16(1) == u16(54464)

	i :: i16(30000)
	assert i + i16(10000) == i16(-25536)

	u := u32(4000000000)
	assert u + u32(400000000) == u32(105032704)
	assert u << u32(1) == u32(3705032704)

	al :Byte: Byte(200)
	assert al + Byte(100) == Byte(44)

	arr := []u8{}
	arr << u8(200)
	assert arr[0] + u8(100) == u8(44)

	if a + u8(100) == u8(44) {
		println('ok')
	}
}

fn test_narrow_int_prefix_ops_keep_width() {
	a := u8(200)
	assert ~a == u8(55)
	assert -a == u8(56)
	assert int(~u8(1)) == 254
	assert int(-u8(1)) == 255
	assert int(~u16(1)) == 65534
	assert int(-u16(1)) == 65535

	s := i8(-128)
	assert int(-s) == -128
	assert int(~s) == 127
	assert int(-i16(-32768)) == -32768

	al :Byte: Byte(1)
	assert int(~al) == 254
}
