$import mem

struct Cfg {
	name string
	port int
}

fn test_str_method_uses_given_allocator() {
	arena := mem.make_arena(cap: 4096)
	defer {
		arena.free()
	}
	al := arena.allocator()

	c := Cfg{name: 'x', port: 1}
	before :: arena.offset
	s :: c.str(al)
	assert arena.offset > before
	assert s == "Cfg {\n  name: 'x'\n  port: 1\n}"

	nums := [1, 2]
	defer {
		nums.free()
	}
	before_array :: arena.offset
	a :: nums.str(al)
	assert arena.offset > before_array
	assert a == '[1, 2]'

	m := #[string]int{}
	defer {
		m.free()
	}
	m['a'] = 1
	before_map :: arena.offset
	ms :: m.str(al)
	assert arena.offset > before_map
	assert ms == "#{'a': 1}"
	println('ok')
}
