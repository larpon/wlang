fn test_f32_op_f32_rounds_to_f32() {
	d := 5
	l := 6
	q := f32(d) / f32(l)
	x := f32(1.0) - q
	assert x == 0.1666666865348816
	assert 1.00 - f32(d) / f32(l) == f32(0.1666666865348816)
	assert f32(0.1) + f32(0.2) == f32(0.3)
	assert f32(3) * f32(0.1) == f32(0.3)
}

fn test_mixed_float_op_takes_left_operand_type() {
	x := f32(1.0) / f64(3.0)
	assert $typeof(x).name == 'f32'
	assert x == f32(0.3333333432674408)
	y := f64(1.0) / f32(3.0)
	assert $typeof(y).name == 'f64'
	assert y == f64(1.0) / f64(3.0)
}
