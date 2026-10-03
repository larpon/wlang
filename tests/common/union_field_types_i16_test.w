union Union {
	i i16
	u u16
}

fn test_union_field_types_i16() {
	a :: Union{i: -1}
	assert a.u == u16(65535) // 0xFFFF

	b :: Union{u: 32000}
	assert b.i == i16(32000)
}
