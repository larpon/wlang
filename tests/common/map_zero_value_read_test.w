struct CountMap {
	m #[string]int
}

fn test_map_zero_value_read() {
	h := CountMap{}
	assert h.m['x'] == 0
	assert !('x' in h.m)
	assert h.m.len == 0
}
