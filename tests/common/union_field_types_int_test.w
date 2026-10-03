union Union {
	i int
	u u32
}

fn test_union_field_types_int() {
	a :: Union{i: -1}
	assert a.u == u32(4294967295) // 0xFFFFFFFF

	b :: Union{u: 42}
	assert b.i == 42
}
