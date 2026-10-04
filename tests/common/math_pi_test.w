$import math

fn test_two_pi() {
	assert math.two_pi == f64(math.pi) * 2.0
}

fn test_half_pi() {
	assert math.half_pi == f64(math.pi) / 2.0
}
