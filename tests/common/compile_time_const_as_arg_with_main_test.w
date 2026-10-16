fn add(a int, b int) int {
	return a + b
}

constant :: 40 // "::" assign at *compile time*
constant_value :: $run add(2, constant / 2) // == 22, call "add" function at *compile time* and assign value

fn test_compile_time_const_as_arg_with_main() {
	println(constant_value)
	c :: add(20, 2) + constant_value
	println(c)
	assert c == 44
}
