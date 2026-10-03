fn test_fixed_array_len_println() {
	a :: [3]int{}
	assert a.len == 3
	println(a.len)
}
