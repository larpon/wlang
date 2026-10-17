fn test_empty_array_init() {
	a := []int{}
	assert a.len == 0
	assert a.cap == 0
}

fn test_empty_f64_array() {
	a := []f64{}
	assert a.len == 0
}

fn test_1_element_f64_array() {
	a := []f64{}
	a << 1.0
	assert a.len == 1
}
