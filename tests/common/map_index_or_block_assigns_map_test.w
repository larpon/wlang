fn test_map_index_or_block_assigns_map() {
	m := #[string]int{}
	v :: m['k'] or {
		m['k'] = 3
		4
	}
	assert v == 4
	w :: m['k'] or { 0 }
	assert w == 3
	assert m.len == 1
	println('ok')
}
