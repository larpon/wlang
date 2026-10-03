fn test_compile_time_const_code_file_with_main() {
	f :: @code.file
	l :: @code.line
	println(f)
	println(l)
	assert l == 3
}
