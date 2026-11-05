struct Pt {
	x int
}

mode :: 5

fn show(p Pt) string {
	s :: '${p}'
	return s
}

fn test_comptime_if_struct_string_inter_in_fn() {
	$if mode == 1 {
		println(1)
	}
	assert show(Pt{x: 3}) == 'Pt {\n  x: 3\n}'
}
