$import mem

struct Box.<$T> {
	v $T
}

struct BoxedInts {
	items [2]Box.<int>
}

fn test_poly_field_in_fixed_array() {
	arena := mem.make_arena(cap: 65536)
	al :: arena.allocator()

	h := BoxedInts{}
	h.items[0] = Box.<int>{
		v: 7
	}
	assert h.items.len == 2
	assert h.items[0].v == 7
	assert h.items[1].v == 0

	assert h.items.str(al).starts_with('[Box_int {')
	assert h.str(al).starts_with('BoxedInts {')

	a := [2]Box.<int>{}
	assert a.str(al).starts_with('[Box_int {')

	arena.free()
	assert arena.base == nil
}
