// Ported from V's `vlib/flag/flag_to_tail_bool_test.v` (V `.v` style is W `.w` style)
$import flag

struct CliOptions {
	show_help bool @[long: 'help'; short: h]
}

struct CliOptions2 {
	show_help bool @[long: 'help'; short: h]
	long      string
}

fn test_w_style_short_tail_bool() ! {
	m := flag.to_struct.<CliOptions>(['some.exe', '-h'],
		skip:  1
		style: .w
		mode:  .relaxed
	)!

	if m.no_matches.len > 0 {
		assert false
	}
	if m.res.show_help {
		assert true
	} else {
		assert false
	}
}

fn test_w_style_long_tail_bool() ! {
	m := flag.to_struct.<CliOptions>(['some.exe', '-help'],
		skip:  1
		style: .w
		mode:  .relaxed
	)!

	if m.no_matches.len > 0 {
		assert false
	}
	if m.res.show_help {
		assert true
	} else {
		assert false
	}
}

fn test_w_style_short_bool() ! {
	m := flag.to_struct.<CliOptions2>(['some.exe', '-h', '-long', 'val'],
		skip:  1
		style: .w
		mode:  .relaxed
	)!

	if m.no_matches.len > 0 {
		assert false
	}
	if m.res.show_help {
		assert true
	} else {
		assert false
	}
	assert m.res.long == 'val'
}

fn test_w_style_long_bool() ! {
	m := flag.to_struct.<CliOptions2>(['some.exe', '-help', '-long', 'val'],
		skip:  1
		style: .w
		mode:  .relaxed
	)!

	if m.no_matches.len > 0 {
		assert false
	}
	if m.res.show_help {
		assert true
	} else {
		assert false
	}
	assert m.res.long == 'val'
}

fn main() {
	test_w_style_short_tail_bool() or { panic(err.msg()) }
	test_w_style_long_tail_bool() or { panic(err.msg()) }
	test_w_style_short_bool() or { panic(err.msg()) }
	test_w_style_long_bool() or { panic(err.msg()) }
}
