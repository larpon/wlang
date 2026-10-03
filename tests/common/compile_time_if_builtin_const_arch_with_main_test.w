fn test_compile_time_if_builtin_const_arch_with_main() {
	$if @arch.amd64 {
		println('amd64')
		assert true
	} $else $if @arch.arm64 {
		println('arm64')
		assert true
	} $else {
		println('other arch')
		assert true
	}
}
