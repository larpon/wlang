// Test .short (POSIX) parse style
// Ported from V's `vlib/flag/posix_style_flags_test.v`
$import flag

struct Config {
	linker_option string @[short: m]
	test          string = 'def' @[short: t]
	device        []string @[short: d]
	paths         []string @[tail]
	verbosity     int @[repeats; short: v]
	not_mapped    string = 'not changed'
	x             bool
	b             bool @[only: y]
	u             int @[short: z]
}

// tail_of returns `a` without its first element.
fn tail_of(a []string) []string {
	out := []string{cap: a.len - 1}
	for i := 1; i < a.len; i++ {
		out << a[i]
	}
	return out
}

fn exe_and_posix_args() []string {
	return [
		'/path/to/exe', '-vv',
		'vvv', '-mwindows',
		'-t', 'abc',
		'-done', '-d',
		'two', '-dthree',
		'-xyz', '2',
	]
}

fn exe_and_posix_args_with_tail() []string {
	return [
		'/path/to/exe', '-vvv',
		'vvv', '-t',
		'abc', '-done',
		'-d', 'two',
		'-dthree', '/path/to/x',
		'/path/to/y', '/path/to/z',
	]
}

fn test_pure_posix_short() ! {
	m := flag.to_struct.<Config>(exe_and_posix_args(), skip: 1, style: .short)!
	config := m.res
	device := config.device
	assert config.verbosity == 5
	assert config.test == 'abc'
	assert 'one' in device
	assert 'two' in device
	assert 'three' in device
	assert config.linker_option == 'windows'
	assert config.not_mapped == 'not changed'
	assert config.paths.len == 0
	assert config.x
	assert config.b
	assert config.u == 2
}

fn test_pure_posix_multi_short(args []string) ! {
	m := flag.to_struct.<Config>(args, style: .short)!
	config := m.res
	device := config.device
	assert config.verbosity == 5
	assert config.test == 'def'
	assert 'one' in device
	assert 'two' in device
	assert config.linker_option == ''
	assert config.not_mapped == 'not changed'
	assert config.paths.len == 0
	assert config.x
	assert config.b
	assert config.u == 2
}

fn test_pure_posix_multi_short_err_1() ! {
	posix_multi_short_args_1_err := ['-zxy']
	failed := false
	m := flag.to_struct.<Config>(posix_multi_short_args_1_err, style: .short) or {
		assert err.msg() == 'can not assign non-integer value `xy` from flag `-zxy` to `Config.u`'
		failed = true
		flag.Mapped.<Config>{}
	}
	assert m.no_matches.len == 0
	assert failed
}

fn test_pure_posix_short_no_exe() ! {
	m := flag.to_struct.<Config>(tail_of(exe_and_posix_args()), style: .short)!
	config := m.res
	device := config.device
	assert config.verbosity == 5
	assert config.test == 'abc'
	assert 'one' in device
	assert 'two' in device
	assert 'three' in device
	assert config.linker_option == 'windows'
	assert config.not_mapped == 'not changed'
	assert config.paths.len == 0
}

fn test_pure_posix_short_with_tail(args []string, skip u16) ! {
	m := flag.to_struct.<Config>(args, skip: skip, style: .short)!
	config := m.res
	device := config.device
	assert config.verbosity == 6
	assert config.test == 'abc'
	assert 'one' in device
	assert 'two' in device
	assert 'three' in device
	assert config.linker_option == ''
	assert config.not_mapped == 'not changed'
	assert config.paths.len == 3
	assert config.paths[0] == '/path/to/x'
	assert config.paths[1] == '/path/to/y'
	assert config.paths[2] == '/path/to/z'
}

fn main() {
	test_pure_posix_short() or { panic(err.msg()) }
	test_pure_posix_multi_short(['-vv', 'vvv', '-done', '-d', 'two', '-yxz2']) or { panic(err.msg()) }
	test_pure_posix_multi_short(['-vv', 'vvv', '-done', '-d', 'two', '-yxz', '2']) or {
		panic(err.msg())
	}
	test_pure_posix_multi_short(['-vv', 'vvv', '-xyz', '2', '-done', '-d', 'two']) or {
		panic(err.msg())
	}
	test_pure_posix_multi_short(['-yxz2', '-vv', 'vvv', '-done', '-d', 'two']) or { panic(err.msg()) }
	test_pure_posix_multi_short_err_1() or { panic(err.msg()) }
	test_pure_posix_short_no_exe() or { panic(err.msg()) }
	test_pure_posix_short_with_tail(exe_and_posix_args_with_tail(), u16(1)) or { panic(err.msg()) }
	test_pure_posix_short_with_tail(tail_of(exe_and_posix_args_with_tail()), u16(0)) or {
		panic(err.msg())
	}
}
