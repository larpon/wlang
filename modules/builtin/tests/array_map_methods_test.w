$import mem

struct Pt {
	x int
	y int
}

fn test_array_ensure_cap() {
	a := []int{}
	a << 1
	a << 2
	before :: a.cap
	assert before >= 2

	a.ensure_cap(64)
	grown :: a.cap
	assert grown >= 64
	assert a.len == 2
	assert a[0] == 1
	assert a[1] == 2

	a.ensure_cap(4)
	assert a.cap == grown
	assert a.len == 2

	i := a.len
	for i < grown {
		a << i
		i = i + 1
	}
	assert a.len == grown
	assert a.cap == grown
	assert a[2] == 2
	assert a[grown - 1] == grown - 1
}

fn test_array_clone() {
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
}

fn test_map_clone() {
	a := #{'x': 1, 'y': 2}
	a.delete('y')
	b := a.clone()
	b['z'] = 3
	a['x'] = 10
	assert a.len == 1
	assert b.len == 2
	assert a['x'] == 10
	assert b['x'] == 1
	assert 'y' !in b
	assert b['z'] == 3
	c := #[int]string{}
	for i in 0..100 {
		c[i] = 'v${i}'
	}
	d :: c.clone()
	c.clear()
	assert d.len == 100
	assert d[42] == 'v42'
}

fn test_array_try_ensure_cap() {
	a := []u8{}
	a << u8(7)
	assert a.try_ensure_cap(100)
	assert a.cap >= 100
	assert a.len == 1
	assert a[0] == u8(7)
	grown :: a.cap
	assert a.try_ensure_cap(4)
	assert a.cap == grown
}
