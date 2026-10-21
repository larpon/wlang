fn test_compile_time_const_code_file_with_main() {
	f :: @code.file_abs
	l :: @code.line
	println(f)
	println(l)
	assert l == 3
	assert f == '${@code.dir}/compile_time_const_code_file_with_main_test.w'@temp
}
