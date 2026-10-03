fn first_first() int {
	return [[1, 1, 1]][0][0]
}

fn test_array_literal_nested_index_fn() {
	a := [[1, 1, 1]][0][0]
	assert a == 1
	b := [[10, 20], [30, 40]][1][0]
	assert b == 30
	c := first_first()
	assert c == 1
	println(a)
	println(b)
	println(c)
}
