// w:fmt off
// comment
fn iabs(x int) int {
	if x < 0 {
		return -x
	}
	return x
}

// comment
// frand returns a float in `[0.0, 1.0)`.
fn frand() f32 {
	return f32(iabs(rand()) % 100000) / 100000.0
}

// fsigned returns a float in `[-1.0, 1.0)`.
fn fsigned() f32 {
	return frand() * 2.0 - 1.0
}

// u8_clamp clamps `x` to the `[0, 255]` range and returns it as a `u8`.
fn u8_clamp(x int) u8 {
	v := x
	if v < 0 {
		v = 0
	}
	if v > 255 {
		v = 255
	}
	return u8(v)
}

// comment
pi :: f32(3.1415927)
twopi :: f32(6.2831853)
halfpi :: f32(1.5707963)

fn main() {
	println(pi)
}
