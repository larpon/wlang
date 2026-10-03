fn count_down(a $T) $T {
	if a <= 0 {
		return a
	}
	return count_down(a - 1)
}

fn walk(a &$T, n int) $T {
	if n <= 0 {
		return *a
	}
	return walk(a, n - 1)
}

fn depth(xs []$T, i int) int {
	if i >= xs.len {
		return 0
	}
	return 1 + depth(xs, i + 1)
}

fn test_poly_fn_self_recursion_same_type() {
	assert count_down(5) == 0
	assert count_down(2.5) == -0.5
	x := 41
	assert walk(&x, 3) == 41
	f := 1.5
	assert walk(&f, 2) == 1.5
	a := [1, 2, 3]
	assert depth(a, 0) == 3
	s := ['a', 'b']
	assert depth(s, 0) == 2
	println('${count_down(5)} ${walk(&x, 3)} ${depth(a, 0)} ${depth(s, 0)}')
}
