fn test_map_index_or_block_array_init() {
	m := #[string][]int{}
	list := m['a'] or { []int{} }
	list << 1
	m['a'] = list
	assert m['a'].len == 1
	println(m['a'].len)
}
