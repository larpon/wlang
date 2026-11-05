fn test_array_literal_in_string_interpolation() {
	assert '${[1, 2, 3]}'@temp == '[1, 2, 3]'
	s :: '${[4, 5]} and ${[6]}'
	assert s == '[4, 5] and [6]'
	assert '${[[7, 8], [9]]}'@temp == '[[7, 8], [9]]'
	assert '${[1.5, 2.5]}'@temp == '[1.5, 2.5]'
	n := 10
	assert '${[n, n + 1][1]}'@temp == '11'
}
