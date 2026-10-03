fn test_compile_time_const_code_root() {
	root :: @code.root

	assert root.len > 0

	assert !root.ends_with('.w')
	assert root.ends_with('tests/common')
}
