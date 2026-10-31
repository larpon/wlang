fn percentage(d int, l int) f32 {
	return (1.00 - f32(d) / f32(l)) * 100.00
}

fn test_f32_literal_arithmetic_stays_f32() {
	assert '${percentage(6, 286)}' == '97.90209'
}
