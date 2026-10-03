$if @os.linux {
	fn touch() {
		mem.free(nil)
	}

	$import mem
} $else {
	fn touch() {
		println(math.pi.str())
	}

	$import math
}

fn test_comptime_if_discarded_comptime_fn() {
	touch()
	println('ok')
}
