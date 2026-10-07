fn test_comptime_run_type_declared_after_use() {
	assert xs == 2
}

struct Sx {
	v int
}

xs :: $run make() // `$run` calls `make` that is defined *after* the `$run` call statement...

fn make() int {
	s := Sx{
		v: 2
	}
	return s.v
}
