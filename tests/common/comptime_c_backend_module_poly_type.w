$import flag

struct Config {
	verbose bool
}

fn main() {
	m := flag.to_struct.<Config>(['-verbose'], skip: 0) or { panic(err.msg()) }
	assert m.res.verbose
	assert m.no_matches.len == 0
}
