// Test .go_flag (GO `flag` module) parse style
// Ported from V's `vlib/flag/go_flag_style_flags_test.v`
$import flag

struct Prefs {
	flag       bool
	flag_value string
	version    bool @[short: v]
	is_live    bool @[long: live]
	is_done    bool @[long: done]
	test       string
	defines    []string @[long: define; short: d]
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

fn exe_and_go_flag_args() []string {
	return [
		'/path/to/exe',
		'-version',
		'-d',
		'ident=val',
		'-o',
		'/path/to',
		'-test',
		'abc',
		'-done',
		'-define',
		'two',
		'-live',
		'--flag',
		'--flag-value=ok',
	]
}

fn exe_and_go_flag_args_with_tail() []string {
	return [
		'/path/to/exe', '-version', '--flag', '--flag-value=ok', '-d', 'ident=val', '-test',
		'abc', '-done', '-d', 'two', '-live', 'run', '/path/to',
	]
}

fn test_go_flag_style(args []string, skip u16) ! {
	m := flag.to_struct.<Prefs>(args, skip: skip, style: .go_flag)!
	prefs := m.res
	assert prefs.flag
	assert prefs.flag_value == 'ok'
	assert prefs.version
	assert prefs.is_live
	assert prefs.is_done
	assert prefs.test == 'abc'
	assert prefs.defines.len == 2
	assert prefs.defines[0] == 'ident=val'
	assert prefs.defines[1] == 'two'
	assert prefs.tail.len == 0
	assert prefs.out == '/path/to'
	assert prefs.not_mapped == 'not changed'
}

fn test_go_flag_style_with_tail(args []string, skip u16) ! {
	m := flag.to_struct.<Prefs>(args, skip: skip, style: .go_flag)!
	prefs := m.res
	assert prefs.flag
	assert prefs.flag_value == 'ok'
	assert prefs.version
	assert prefs.is_live
	assert prefs.is_done
	assert prefs.test == 'abc'
	assert prefs.not_mapped == 'not changed'
	assert prefs.defines.len == 2
	assert prefs.defines[0] == 'ident=val'
	assert prefs.defines[1] == 'two'
	assert prefs.out == ''
	assert prefs.not_mapped == 'not changed'
	assert prefs.tail.len == 2
	assert prefs.tail[0] == 'run'
	assert prefs.tail[1] == '/path/to'
}

fn main() {
	test_go_flag_style(exe_and_go_flag_args(), u16(1)) or { panic(err.msg()) }
	test_go_flag_style(tail_of(exe_and_go_flag_args()), u16(0)) or { panic(err.msg()) }
	test_go_flag_style_with_tail(exe_and_go_flag_args_with_tail(), u16(1)) or { panic(err.msg()) }
	test_go_flag_style_with_tail(tail_of(exe_and_go_flag_args_with_tail()), u16(0)) or {
		panic(err.msg())
	}
}
