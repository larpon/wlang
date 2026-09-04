// Test .v_flag_parser (V flag.FlagParser) parse style
// Ported from V's `vlib/flag/v_flag_parser_style_flags_test.v` (V `.v` style is W `.w` style)
$import flag

struct Prefs {
	version    bool @[short: v]
	is_live    bool @[long: live]
	is_done    bool @[long: done]
	dump_usage bool @[long: 'help'; short: h]
	test       string
	pop_flags  []string @[long: pop; short: p]
	tail       []string @[tail]
	out        string @[only: o]
	not_mapped string = 'not changed'
}

// tail_of returns `a` without its first element.
fn tail_of(a []string) []string {
	out := []string{cap: a.len - 1}
	for i := 1; i < a.len; i++ {
		out << a[i]
	}
	return out
}

fn exe_and_v_flag_parser_args() []string {
	return [
		'/path/to/exe', '--version', '-p', 'ident=val',
		'--o', '/path/to', '--test', 'abc',
		'--done', '--pop', 'two', '--live',
	]
}

fn exe_and_v_flag_parser_args_with_tail() []string {
	return [
		'/path/to/exe',
		'--version',
		'-p',
		'ident=val',
		'--test',
		'abc',
		'--done',
		'-p',
		'two',
		'--live',
		'run',
		'/path/to',
		'platforms;android-21',
	]
}

fn test_long_v_style(args []string, skip u16) ! {
	m := flag.to_struct.<Prefs>(args, skip: skip, style: .v_flag_parser)!
	prefs := m.res
	assert prefs.version
	assert prefs.is_live
	assert prefs.is_done
	assert prefs.dump_usage == false
	assert prefs.test == 'abc'
	assert prefs.pop_flags.len == 2
	assert prefs.pop_flags[0] == 'ident=val'
	assert prefs.pop_flags[1] == 'two'
	assert prefs.tail.len == 0
	assert prefs.out == '/path/to'
	assert prefs.not_mapped == 'not changed'
}

fn test_long_v_style_with_tail(args []string, skip u16) ! {
	m := flag.to_struct.<Prefs>(args, skip: skip, style: .v_flag_parser)!
	prefs := m.res
	assert prefs.version
	assert prefs.is_live
	assert prefs.is_done
	assert prefs.dump_usage == false
	assert prefs.test == 'abc'
	assert prefs.not_mapped == 'not changed'
	assert prefs.pop_flags.len == 2
	assert prefs.pop_flags[0] == 'ident=val'
	assert prefs.pop_flags[1] == 'two'
	assert prefs.out == ''
	assert prefs.not_mapped == 'not changed'
	assert prefs.tail.len == 3
	assert prefs.tail[0] == 'run'
	assert prefs.tail[1] == '/path/to'
	assert prefs.tail[2] == 'platforms;android-21'
}

fn test_long_v_style_with_exe_and_short_alias() ! {
	m := flag.to_struct.<Prefs>(['/path/to/exe', '-h'],
		skip:  1
		style: .v_flag_parser
	)!
	prefs := m.res
	assert prefs.version == false
	assert prefs.is_live == false
	assert prefs.is_done == false
	assert prefs.dump_usage == true
	assert prefs.test == ''
	assert prefs.not_mapped == 'not changed'
	assert prefs.pop_flags.len == 0
	assert prefs.out == ''
	assert prefs.not_mapped == 'not changed'
	assert prefs.tail.len == 0
}

fn test_long_v_style_error_message() ! {
	failed1 := false
	m1 := flag.to_struct.<Prefs>(tail_of(exe_and_v_flag_parser_args()), style: .w) or {
		assert err.msg() == 'long delimiter `--` encountered in flag `--version` in .w (W) style parsing mode. Maybe you meant `.v_flag_parser`?'
		failed1 = true
		flag.Mapped.<Prefs>{}
	}
	assert m1.no_matches.len == 0
	assert failed1

	failed2 := false
	m2 := flag.to_struct.<Prefs>(['--o=error'], style: .v_flag_parser) or {
		assert err.msg() == '`=` in flag `--o=error` is not supported in V `flag.FlagParser` (long) style parsing mode. Use `--flag value` instead'
		failed2 = true
		flag.Mapped.<Prefs>{}
	}
	assert m2.no_matches.len == 0
	assert failed2
}

fn main() {
	test_long_v_style(exe_and_v_flag_parser_args(), u16(1)) or { panic(err.msg()) }
	test_long_v_style(tail_of(exe_and_v_flag_parser_args()), u16(0)) or { panic(err.msg()) }
	test_long_v_style_with_tail(exe_and_v_flag_parser_args_with_tail(), u16(1)) or {
		panic(err.msg())
	}
	test_long_v_style_with_tail(tail_of(exe_and_v_flag_parser_args_with_tail()), u16(0)) or {
		panic(err.msg())
	}
	test_long_v_style_with_exe_and_short_alias() or { panic(err.msg()) }
	test_long_v_style_error_message() or { panic(err.msg()) }
}
