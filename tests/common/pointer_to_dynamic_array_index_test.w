fn test_pointer_to_dynamic_array_index() {
	arr := [1, 2, 3]
	pa := &arr
	assert pa[1] == 2
	assert pa.len == 3
	pa[2] = 9
	assert arr[2] == 9
	assert pa[2] == 9
}
