@[params]
struct CountOpts {
	scale int = 1
}

fn count_all(values ...int, opts CountOpts) int {
	return int(values.len) * opts.scale
}

fn make_count_opts() CountOpts {
	return CountOpts{
		scale: 10
	}
}

fn test_comptime_run_struct_after_variadic() {
	assert count_all(1, 2, $run make_count_opts()) == 20
	assert count_all(1, 2, 3) == 3
}
