fn next(n &int) !bool {
	*n = *n + 1
	if *n > 3 {
		return error('done')
	}
	return *n < 3
}

fn count_while(n &int) !int {
	count := 0
	for next(n)! {
		count++
	}
	return count
}

fn count_c_style(n &int) !int {
	count := 0
	for i := 0; next(n)!; i++ {
		count++
	}
	return count
}

fn test_for_cond_propagate() {
	n := 0
	assert count_while(&n) or { -1 } == 2
	assert count_while(&n) or { -1 } == -1
	m := 1
	assert count_c_style(&m) or { -1 } == 1
	k := 0
	count := 0
	for next(&k) or { false } {
		count++
	}
	assert count == 2
}
