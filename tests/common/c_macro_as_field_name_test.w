$test {
	backends: c
	w_flags: -prod
}

struct Targets {
	linux int
	unix  int
	i386  int
}

fn test_c_macro_as_field_name() {
	t :: Targets{linux: 1, unix: 2, i386: 3}
	assert t.linux + t.unix + t.i386 == 6
}
