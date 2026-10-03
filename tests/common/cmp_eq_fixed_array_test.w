fn test_fixed_array_equality() {
	f1 := [3]int{init: 7}
	f2 := [3]int{init: 7}
	assert f1 == f2
	f3 := [3]int{init: 7}
	f3[1] = 9
	assert f1 != f3
	println('ok')
}
