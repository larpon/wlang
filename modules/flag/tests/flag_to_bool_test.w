// Ported from V's `vlib/flag/flag_to_bool_test.v`
$import flag

struct BoolConfig {
	mix      bool
	nix      bool
	parallel bool = true @[long: 'no-parallel']
	cache    bool @[long: nocache]
	no_stay  bool @[long: 'stay']
}

fn test_bool_flags() ! {
	gnu_args_bool_flags := ['--no-parallel', '--nocache', '--stay', '--nix']
	m := flag.to_struct.<BoolConfig>(gnu_args_bool_flags, style: .long)!
	bf := m.res

	assert bf.mix == false
	assert bf.nix == true
	assert bf.parallel == false
	assert bf.cache == true
	assert bf.no_stay == true
}

fn main() {
	test_bool_flags() or { panic(err.msg()) }
}
