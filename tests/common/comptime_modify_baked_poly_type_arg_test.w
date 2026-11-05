$import flag

struct Opts {
	verbose bool
	name    string
}

fn test_comptime_modify_baked_poly_type_arg() {
	m :: flag.to_struct.<Opts>(['--verbose', '--name', 'w'], style: .v_flag_parser) or {
		panic(err.msg())
	}
	assert m.res.verbose
	assert m.res.name == 'w'
	assert m.no_matches.len == 0
	println('${m.res.verbose} ${m.res.name} ${m.no_matches.len}')
}
