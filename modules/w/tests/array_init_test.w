fn test_array_init_with_elements() {
	a :: [1, 2, 3]
	assert a.len == 3
	assert a[0] == 1
	assert a[1] == 2
	assert a[2] == 3
}

fn test_array_init_empty() {
	a :: []int{}
	assert a.len == 0
}
