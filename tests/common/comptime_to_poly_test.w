$import mem

struct Pt {
	x int
	y int
}

// poly_in_out *should* return `true` if `T` (`p`) equals `v`.
pub fn poly_in_out(v $T, p &void) bool {
	a :: $to.<T>(p)
	b := $to.<$T>(p)
	return a == v && b == v
}

pub fn to(p &void) $T {
	return $to.<$T>(p)
}

fn test_comptime_to_poly() {
	arena := mem.make_arena(cap: 1024)
	defer {
		arena.free()
	}
	alloc := arena.allocator()

	np := mem.clone(42, alloc)
	sp := mem.clone('hey', alloc)
	pp := mem.clone(Pt{x: 1, y: 2}, alloc)

	assert poly_in_out(42, np)
	assert poly_in_out('hey', sp)

	assert to.<int>(np) == 42
	assert to.<string>(sp) == 'hey'
	assert to.<Pt>(pp).y == 2

	println('${to.<int>(np)} ${to.<string>(sp)}')
}
