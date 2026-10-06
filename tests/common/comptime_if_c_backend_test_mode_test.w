// `-b c` must build the `$if` condition with the C comptime backend, without a VM fallback note on stderr.
mode :: 5

fn test_comptime_if() {
	$if mode == 1 {
		println(1)
	}
	println(2)
}
