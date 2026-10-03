fn test_float_literal_underscore() {
	assert 1_000.5 == 1000.5
	assert 1_000.2_5 == 1000.25
	assert 1e1_0 == 1e10
	f :f32: 1_000.5
	assert f == f32(1000.5)
	println('ok')
}
