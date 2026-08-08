$import mem

struct Pt {
	x int
	y int
}

fn main() {
	al := mem.default_allocator()

	src := []u8{len: 4, @allocator: al}
	src[0] = u8(10)
	src[3] = u8(40)
	out := src.clone(al)
	assert out.len == 4
	assert out[0] == u8(10)
	assert out[3] == u8(40)

	out[0] = u8(99)
	assert src[0] == u8(10)
	assert out == [u8(99), 0, 0, 40]

	ints := [1, 2, 3]
	ci := ints.clone()
	assert ci.len == 3
	sum := 0
	for v in ci {
		sum = sum + v
	}
	assert sum == 6
	assert ci == ints

	pts := [Pt{x: 1, y: 2}, Pt{x: 3, y: 4}]
	cp := pts.clone(al)
	assert cp.len == 2
	assert cp[1].x == 3
	assert cp == pts

	empty := []int{@allocator: al}
	ce := empty.clone(al)
	assert ce.len == 0

	cc := ci.clone(al)
	assert cc.len == 3
	assert cc == ci
	cc.free()

	ce.free()
	cp.free()
	ci.free()
	out.free()
	pts.free()
	ints.free()
	src.free()
	empty.free()
	println('ok')
}
