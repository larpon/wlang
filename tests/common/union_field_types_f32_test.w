union Union {
	f f32
	u u32
}

fn test_union_field_types_f32() {
	a :: Union{f: 1.0}
	assert a.u == u32(1065353216) // 0x3F800000

	b :: Union{f: 2.0}
	assert b.u == u32(1073741824) // 0x40000000

	c :: Union{u: 1065353216}
	assert c.f == f32(1.0)
}
