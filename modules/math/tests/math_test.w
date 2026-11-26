$import math

fn test_clamp() {
	assert math.clamp(5, 0, 10) == 5
	assert math.clamp(-3, 0, 10) == 0
	assert math.clamp(12, 0, 10) == 10
	assert math.clamp(f32(1.5), f32(0.0), f32(1.0)) == f32(1.0)
	assert math.clamp(-0.25, 0.0, 1.0) == 0.0
	assert math.clamp(u8(7), u8(8), u8(9)) == u8(8)
}
