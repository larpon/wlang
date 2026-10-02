fn test_main() {
	a := chan [2]int{cap: 10}
	c := [2]int{1, 2}
	println(a.try_push(c))
	d := [2]int{0, 0}
	println(a.try_pop(&d))
	println(d)
	assert d == [2]int{1, 2}
}

fn main() {
	test_main()
}
