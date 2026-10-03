mode :: 2

$if mode == 1 {
	$load '../parser/loaded.w'
} $else $if mode == 2 {
	// no load needed for mode 2
}

fn test_compile_time_if_else_if_top_level_load_with_main() {
	$if mode == 1 {
		c :: loaded()
		println(c)
		assert c == 'loaded'
	} $else $if mode == 2 {
		println('mode2')
		assert true
	}
}
