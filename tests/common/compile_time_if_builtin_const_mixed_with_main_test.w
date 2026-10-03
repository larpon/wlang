debug :: true

fn test_compile_time_if_builtin_const_mixed_with_main() {
	$if @os.linux && debug {
		println('linux debug')
		assert true
	} $else {
		println('other')
		assert true
	}
}
