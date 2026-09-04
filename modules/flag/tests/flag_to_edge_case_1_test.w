// Ported from V's `vlib/flag/flag_to_edge_case_1_test.v`
$import flag

pub struct AppImageOptions {
	verbosity    int @[short: v; xdoc: 'Verbosity level 1-3']
	dump_usage   bool @[long: help; short: h; xdoc: 'Show this help message and exit']
	show_version bool @[long: version; xdoc: 'Output version information and exit']
	input        string @[tail]
	output       string @[short: o; xdoc: 'Path to output (dir/file)']
	assets       []string @[short: a; xdoc: 'Asset dir(s) to include in build']
}

fn test_edge_case() ! {
	edge_case := ['appimage', '-v', '3', '-o', '/tmp/lol.appimage', '/home/user/Projects/game/']
	m := flag.to_struct.<AppImageOptions>(edge_case, skip: 1)!
	aio := m.res
	assert aio.verbosity == 3
	assert aio.output == '/tmp/lol.appimage'
	assert aio.input == '/home/user/Projects/game/'
	assert aio.dump_usage == false
	assert aio.show_version == false
	assert aio.assets.len == 0
	assert m.no_matches.len == 0
}

fn main() {
	test_edge_case() or { panic(err.msg()) }
}
