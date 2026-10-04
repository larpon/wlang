$import math

fn test_sqrtf() {
	assert math.sqrtf(f32(16)) == f32(4)
}

fn test_sinf() {
	assert math.sinf(f32(0)) == f32(0)
	assert math.sinf(f32(1.5707964)) > f32(0.9999)
}

fn test_atan2f() {
	assert math.atan2f(f32(0), f32(1)) == f32(0)
	assert math.atan2f(f32(1), f32(0)) > f32(1.5707)
	assert math.atan2f(f32(-1), f32(0)) < f32(-1.5707)
}
