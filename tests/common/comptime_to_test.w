$import mem

struct Pt {
	x int
	y int
}

fn sum(p &void) int {
	pt :: $to.<Pt>(p)
	return pt.x + pt.y
}

fn test_comptime_to() {
	arena := mem.make_arena(cap: 1024)
	defer {
		arena.free()
	}
	alloc := arena.allocator()

	sp := mem.clone('hello', alloc)
	np := mem.clone(42, alloc)
	fp := mem.clone(3.14, alloc)
	pp := mem.clone(Pt{x: 1, y: 2}, alloc)

	s :: $to.<string>(sp)
	assert s == 'hello'
	assert s.len == 5
	assert $to.<int>(np) == 42
	assert $to.<f64>(fp) == 3.14
	assert sum(pp) == 3

	pt := $to.<Pt>(pp)
	pt.x = 100
	assert $to.<Pt>(pp).x == 1

	$to.<int>(np)

	n := 7
	ptr := &n
	pptr := &ptr
	assert *$to.<&int>(pptr) == 7

	println('${s} ${$to.<int>(np)} ${sum(pp)}')
}
