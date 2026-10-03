$import flag

struct Config {
	verbose bool
}

fn test_comptime_c_backend_module_poly_type() {
	m := flag.to_struct.<Config>(['-verbose'], skip: 0) or { panic(err.msg()) }
	assert m.res.verbose
	assert m.no_matches.len == 0
}
