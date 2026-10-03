fn test_compile_time_if_builtin_const_os_with_main() {
	$if @os.linux {
		println('linux')
		assert true
	} $else $if @os.windows {
		println('windows')
		assert true
	} $else $if @os.macos {
		println('macos')
		assert true
	} $else {
		println('unknown os')
		assert true
	}
}
