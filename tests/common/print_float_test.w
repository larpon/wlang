fn test_print_float() {
	x :f64: 5.0
	println(x) // Expected to print "5.0" for *all* backends (VM, C, ...)
}
