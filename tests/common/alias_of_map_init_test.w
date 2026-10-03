alias Prices = #[string]f64

fn test_alias_of_map_init() {
	m := Prices{}
	assert m.len == 0
	m['a'] = 1.5
	assert m.len == 1
	assert m['a'] == 1.5
	m.free()
}
