union Union {
	a u8
	b int
	c i16
}

fn test_union_field_types_u8() {
	u :: Union{a: 7}
	assert u.a == 7
	assert u.b == 7
	assert u.c == 7
	u.c = 255
	assert u.a == 255
	assert u.b == 255
}
