$import mem

alloc_calls := 0

fn counting_alloc(size usize) &void {
	alloc_calls = alloc_calls + 1
	return mem.malloc(size)
}

fn main() {
	d := mem.make_arena(1024)
	assert d.label == 'w-arena'
	assert d.user_data == nil
	d.free()

	token := 123
	a := mem.make_arena(4096, alloc_fn: counting_alloc, label: 'scratch', user_data: &token)
	assert alloc_calls == 1
	assert a.label == 'scratch'
	assert usize(a.user_data) == usize(&token)

	al :: a.allocator()
	raw :: al.alloc(8)
	assert raw != nil
	assert a.offset == 16
	assert alloc_calls == 1

	a.free()
}
