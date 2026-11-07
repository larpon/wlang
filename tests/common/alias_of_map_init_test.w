$import mem

alias Prices = #[string]f64

fn test_alias_of_map_init() {
	m := Prices{}
	assert m.len == 0
	m['a'] = 1.5
	assert m.len == 1
	assert m['a'] == 1.5
	m.free()
}

fn test_alias_of_map_init_with_entries() {
	m := Prices{
		'a': 1.5
		'b': 2.5
	}
	assert m.len == 2
	assert m['b'] == 2.5
	m.free()
}

fn test_alias_of_map_init_with_allocator() {
	arena := mem.make_arena()
	m := Prices{
		'x':        1.0
		@allocator: arena.allocator()
	}
	assert m['x'] == 1.0
	arena.free()
}
