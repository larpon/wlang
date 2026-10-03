struct Pt {
	x int
	y int
}

fn test_array_init_fill() {
	for n in [1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 33, 1000] {
		a := []u8{len: n, init: 200}
		assert a.len == n
		for i := 0; i < n; i++ {
			assert a[i] == u8(200)
		}
		a.free()
	}

	ints := []int{len: 17, init: -12345}
	for i := 0; i < ints.len; i++ {
		assert ints[i] == -12345
	}
	ints.free()

	floats := []f32{len: 5, init: 1.5}
	for i := 0; i < floats.len; i++ {
		assert floats[i] == f32(1.5)
	}
	floats.free()

	pts := []Pt{len: 9}
	for i := 0; i < pts.len; i++ {
		assert pts[i].x == 0
		assert pts[i].y == 0
	}
	pts[3] = Pt{
		x: 7
		y: 8
	}
	assert pts[3].x == 7
	assert pts[2].x == 0
	assert pts[4].x == 0
	pts.free()

	empty := []u8{len: 0, init: 9}
	assert empty.len == 0

	part := []u8{cap: 64, len: 3, init: 5}
	assert part.len == 3
	assert part[0] == u8(5)
	assert part[2] == u8(5)
	part << u8(6)
	assert part.len == 4
	assert part[3] == u8(6)
	part.free()

	println('array init fill ok')
}
