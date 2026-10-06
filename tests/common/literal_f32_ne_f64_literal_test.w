fn cmp_param(want f32) bool {
	return f32(0.9) == want
}

fn ret() f32 {
	return 0.9
}

struct DefaultF32Field {
	v f32 = 0.9
}

struct Init {
	v f32
}

fn test_literal_f32_ne_f64_literal() {
	ref :: f32(0.9)

	x :f32: 0.9
	assert ref == x

	y := f32(0.0)
	y = 0.9
	assert ref == y

	ini :: Init{
		v: 0.9
	}
	assert ref == ini.v

	h :: DefaultF32Field{}
	assert ref == h.v

	assert cmp_param(0.9)
	assert ref == ret()

	arr := []f32{len: 1, init: 0.9}
	assert ref == arr[0]
	arr.free()

	d :f64: 0.9
	assert d != f64(ref)
}
