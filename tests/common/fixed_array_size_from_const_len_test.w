chars :: 'abcd'
words :: ['one', 'two', 'three']
padded :: [8]u8{1, 2}

by_string :: [chars.len]int{1, 2, 3, 4}
by_array :: [words.len]string{'x', 'y', 'z'}
by_fixed :: [padded.len]u8{}
by_expr :: [chars.len * 2 - words.len]int{}

fn test_fixed_array_size_from_const_len() {
	assert by_string.len == 4
	assert by_array.len == 3
	assert by_fixed.len == 8
	assert by_expr.len == 5
	assert by_string[3] == 4
	assert by_array[2] == 'z'
	assert by_fixed[7] == u8(0)
}
