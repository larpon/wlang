$import mem

struct Pair {
	a int
	s string
}

fn test_cmp_eq_does_not_allocate() {
	arena := mem.make_arena(cap: 4096)
	defer {
		arena.free()
	}
	p1 :: Pair{a: 1, s: 'x'}
	p2 :: Pair{a: 1, s: 'x'}
	arr1 :: [1, 2, 3]
	arr2 :: [1, 2, 3]
	m1 := #[string]int{}
	m1['k'] = 1
	m2 := #[string]int{}
	m2['k'] = 1
	push_context {
		context.@allocator = arena.allocator()
		before :: arena.offset
		assert p1 == p2
		assert arr1 == arr2
		assert m1 == m2
		after :: arena.offset
		// assert that `cmp.eq` does not allocate any heap memory
		assert before == after
	}
	println('ok')
}
