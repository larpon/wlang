fn f(a []int) {
	v := a
	v.len = 1
}

fn test_array_param_assign() {
	a := [1, 2, 3]
	f(a)
	println(a.len)
}
