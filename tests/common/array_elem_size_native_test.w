struct Pair {
	a i32
	b i32
}

fn test_array_elem_size_native() {
	ints := [1, 2, 3]
	assert ints.elem_size == $sizeof(int)

	bytes := []u8{len: 3, init: 1}
	assert bytes.elem_size == 1

	pairs := [Pair{a: 1, b: 2}, Pair{a: 3, b: 4}]
	assert pairs.elem_size == $sizeof(Pair)

	second := &Pair(usize(pairs.data) + usize(pairs.elem_size))
	assert second.a == pairs[1].a
	assert second.b == pairs[1].b
}
