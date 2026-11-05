fn test(c chan int, s $T) {
	println('hi from generic fn test, T: ${$typeof(T).name}')
	println('s: ${s}')
	assert true
	c <- 123
}

fn test_go_generic_fn() {
	c := chan int{}
	spawn test.<string>(c, 'abcd')
	x :: <-c
	assert x == 123
	println('bye')
}

fn main() {
	test_go_generic_fn()
}
