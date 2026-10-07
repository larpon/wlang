fn shrink(a []int) {
	v := a
	v.len = 1
	assert v.len == 1
}

fn shrink_map(m #[string]int) {
	mm := m
	mm['x'] = 1
	assert mm.len == 1
}

fn test_array_param_assign_copies() {
	a := [1, 2, 3]
	shrink(a)
	assert a.len == 3
}

fn test_map_param_assign_copies() {
	m := #[string]int{}
	shrink_map(m)
	assert m.len == 0
}
