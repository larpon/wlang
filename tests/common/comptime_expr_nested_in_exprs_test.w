struct SizeField {
	n int
}

fn test_comptime_expr_nested_in_exprs() {
	h :: SizeField{n: $sizeof(int)}
	assert h.n == 4

	p :: &SizeField{n: $sizeof(int)}
	assert p.n == 4

	arr :: [$sizeof(int), 2]
	assert arr[0] == 4

	m := #[string]int{}
	m['a'] = $sizeof(int)
	assert m['a'] == 4

	c :: u8($sizeof(int))
	assert c == u8(4)

	nums :: [1, 2, 3, 4, 5]
	assert nums[$sizeof(int)] == 5

	neg :: -$sizeof(int)
	assert neg == -4

	println('sizes: ${h.n} ${arr[0]} ${$sizeof(int)}')
}
