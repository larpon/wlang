fn find(a []int, i int) int {
	v :: a[i] or { return -1 }
	return v * 10
}

fn find_logged(a []int, i int) int {
	defer {
		println('cleanup ${i}')
	}
	v :: a[i] or {
		println('miss ${i}')
		return -1
	}
	return v * 10
}

fn first_byte(s string) u8 {
	b :: s[0] or { return `\0` }
	return b
}

fn test_index_or_block_return() {
	a := [1, 2, 3]
	assert find(a, 1) == 20
	assert find(a, 8) == -1
	assert find(a, -2) == -1

	assert find_logged(a, 1) == 20
	assert find_logged(a, 8) == -1

	assert first_byte('abc') == `a`
	assert first_byte('') == `\0`
}
