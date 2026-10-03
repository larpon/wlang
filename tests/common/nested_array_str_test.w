fn test_nested_array_str() {
	a := [[1, 2], [3]]
	println(a.str())

	b := [[[1]], [[2, 3]]]
	println(b.str())

	c := [#{1: 2}, #{3: 4}]
	println(c.str())
}
