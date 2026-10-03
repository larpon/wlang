fn half(n int) !int {
	if n % 2 != 0 {
		return error('odd')
	}
	return n / 2
}

fn test_or_blocks_on_both_sides_of_infix() {
	assert half(4) or { 0 } == half(4) or { 0 }
	assert half(3) or { 7 } == half(14) or { 0 }
	assert half(4) or { 0 } != half(5) or { 1 }
}
