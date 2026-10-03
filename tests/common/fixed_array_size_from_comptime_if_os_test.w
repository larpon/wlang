ne :: $if @os.linux { 2 } $else { 3 }

fn (fs [ne]int) make_zero() [ne]int {
	return [ne]int{}
}

fn test_fixed_array_size_from_comptime_if_os() {
	a := [ne]int{}
	b := a.make_zero()
	$if @os.linux {
		assert b.len == 2
	} $else {
		assert b.len == 3
	}
}
