// Test .long (GNU) parse style
// Ported from V's `vlib/flag/gnu_style_flags_test.v`
$import flag

struct Config {
	f           f32
	f2          f64
	mix         bool
	some_test   string = 'abc' @[long: test]
	path        string @[tail]
	amount      int = 1
	version_str string @[long: version]
}

// tail_of returns `a` without its first element.
fn tail_of(a []string) []string {
	out := []string{cap: a.len - 1}
	for i := 1; i < a.len; i++ {
		out << a[i]
	}
	return out
}

fn exe_and_gnu_args() []string {
	return [
		'/path/to/exe',
		'--f=10.2',
		'--mix',
		'--f2=2',
		'--test=test',
		'--amount=5',
		'--version=1.2.3',
	]
}

fn exe_and_gnu_args_with_tail() []string {
	return [
		'/path/to/exe', '--f2=2',
		'--f=10.2', '--mix',
		'--test=test', '--amount=6',
		'--version=1.2.3', '/path/to/x',
		'/path/to/y', '/path/to/z',
	]
}

fn test_pure_gnu_long(args []string, skip u16) ! {
	m := flag.to_struct.<Config>(args, skip: skip, style: .long)!
	config := m.res
	assert config.f == f32(10.2)
	assert config.f2 == 2.0
	assert config.mix == true
	assert config.some_test == 'test'
	assert config.path == ''
	assert config.amount == 5
	assert config.version_str == '1.2.3'
}

fn test_pure_gnu_long_with_tail(args []string, skip u16) ! {
	m := flag.to_struct.<Config>(args, skip: skip, style: .long)!
	config := m.res
	assert config.path == '/path/to/x' // path is of type `string`, not `[]string`
	assert m.no_matches[0] == '/path/to/y'
	assert m.no_matches[1] == '/path/to/z'

	assert config.amount == 6
}

fn main() {
	test_pure_gnu_long(exe_and_gnu_args(), u16(1)) or { panic(err.msg()) }
	test_pure_gnu_long(tail_of(exe_and_gnu_args()), u16(0)) or { panic(err.msg()) }
	test_pure_gnu_long_with_tail(exe_and_gnu_args_with_tail(), u16(1)) or { panic(err.msg()) }
	test_pure_gnu_long_with_tail(tail_of(exe_and_gnu_args_with_tail()), u16(0)) or {
		panic(err.msg())
	}
}
