// Ported from V's `vlib/flag/flag_to_misc_test.v` (V `.v` style is W `.w` style)
$import flag

struct Config {
	mix           bool
	linker_option string @[only: m]
	mix_hard      bool @[json: muh] // Test that no other attributes get picked up
	def_test      string = 'def' @[long: test; short: t]
	device        []string @[short: d]
	paths         []string @[tail]
	amount        int = 1
	verbosity     int @[repeats; short: v]
	show_version  bool @[long: version]
	no_long_beef  bool @[only: n]
}

struct LongConfig {
	f            f32
	mix          bool
	some_test    string = 'abc' @[long: test]
	path         string @[tail]
	amount       int = 1
	show_version bool @[long: version]
}

struct IgnoreConfig {
	some_test    string = 'abc' @[ignore]
	path         string @[tail]
	amount       int = 1
	show_version bool
}

fn posix_and_gnu_args() []string {
	return ['-vv', 'vvv', '-mwindows', '-d', 'one', '--device=two', '--amount=8', '-d', 'three']
}

fn posix_and_gnu_args_with_subcmd() []string {
	return [
		'/path/to/exe',
		'subcmd',
		'-vv',
		'vvv',
		'-mwindows',
		'-d',
		'one',
		'--device=two',
		'--amount=8',
		'-d',
		'three',
	]
}

fn gnu_args_error() []string {
	return ['--f=10.2', '--mix', '--test=test', '--amount=5', '--version', 'other', 'oo']
}

fn test_flags() ! {
	// Test .short_long parse style
	m1 := flag.to_struct.<Config>(posix_and_gnu_args_with_subcmd(), skip: 1)!
	config1 := m1.res
	device1 := config1.device
	assert config1.mix == false
	assert config1.verbosity == 5
	assert config1.amount == 8
	assert config1.def_test == 'def'
	assert 'one' in device1
	assert 'two' in device1
	assert 'three' in device1
	assert config1.linker_option == 'windows'

	m2 := flag.to_struct.<Config>(posix_and_gnu_args())!
	config2 := m2.res
	device2 := config2.device
	assert config2.mix == false
	assert config2.verbosity == 5
	assert config2.amount == 8
	assert config2.def_test == 'def'
	assert 'one' in device2
	assert 'two' in device2
	assert 'three' in device2
	assert config2.device.len == 3
	assert config2.linker_option == 'windows'

	posix_and_gnu_args_plus_test := [
		'-vv', 'vvv', '-mwindows', '-d', 'one', '--device=two',
		'--amount=8', '-d', 'three', '--test=ok', '-d', 'four',
	]
	m3 := flag.to_struct.<Config>(posix_and_gnu_args_plus_test)!
	config3 := m3.res
	assert config3.mix == false
	assert config3.verbosity == 5
	assert config3.amount == 8
	assert config3.def_test == 'ok'
	assert config3.device.len == 4
	assert 'one' == config3.device[0]
	assert 'two' == config3.device[1]
	assert 'three' == config3.device[2]
	assert 'four' == config3.device[3]
	assert config3.linker_option == 'windows'

	posix_and_gnu_args_with_paths := [
		'/path/to/exe', '-vv', 'vvv', '-mwindows', '-d', 'one',
		'--device=two', '--amount=8', '-d', 'three', '/path/to/a', '/path/to/b',
	]
	m4 := flag.to_struct.<Config>(posix_and_gnu_args_with_paths, skip: 1)!
	config4 := m4.res
	assert config4.verbosity == 5
	assert config4.amount == 8
	assert config4.def_test == 'def'
	assert config4.device.len == 3
	assert 'one' == config4.device[0]
	assert 'two' == config4.device[1]
	assert 'three' == config4.device[2]
	assert config4.linker_option == 'windows'
	assert config4.paths.len == 2
	assert config4.paths[0] == '/path/to/a'
	assert config4.paths[1] == '/path/to/b'
}

fn test_long_flags() ! {
	// Test .long parse style
	gnu_args := ['--f=10.2', '--mix', '--test=test', '--amount=5', '--version', 'other']
	m := flag.to_struct.<LongConfig>(gnu_args, style: .long)!
	lc1 := m.res
	assert lc1.f == f32(10.2)
	assert lc1.mix == true
	assert lc1.some_test == 'test'
	assert lc1.path == 'other'
	assert lc1.amount == 5
	assert lc1.show_version == true
}

fn test_flag_error_messages() ! {
	// Test error for GNU long flag in .short (Posix) mode
	emsg1 := ''
	me1 := flag.to_struct.<Config>(posix_and_gnu_args_with_subcmd(), skip: 1, style: .short) or {
		emsg1 = err.msg()
		flag.Mapped.<Config>{}
	}
	assert me1.no_matches.len == 0
	assert emsg1 == 'long delimiter `--` encountered in flag `--device=two` in .short (POSIX) style parsing mode'

	// Test double mapping of flags
	posix_args_error := ['/path/to/exe', '-vv', 'vvv', '-mwindows', '-m', 'gnu']
	emsg2 := ''
	me2 := flag.to_struct.<Config>(posix_args_error, skip: 1) or {
		emsg2 = err.msg()
		flag.Mapped.<Config>{}
	}
	assert me2.no_matches.len == 0
	assert emsg2 == 'flag `-m gnu` is already mapped to field `linker_option` via `-m windows`'

	all_style_enums := [
		flag.Style.short,
		.short_long,
		.long,
		.w,
		.v_flag_parser,
	]
	for e_num in all_style_enums {
		// Test no match for non-flag as first arg (usually the `/path/to/executable`) - which must be skipped with `.skip`
		hit_error := false
		m := flag.to_struct.<Config>(posix_and_gnu_args_with_subcmd(), style: e_num) or {
			hit_error = true
			flag.Mapped.<Config>{}
		}
		if !hit_error {
			// index 0 = executable, index 1 = subcmd
			assert m.no_matches == ['/path/to/exe', 'subcmd']
		}
	}

	mixed_args := [
		'/path/to/exe',
		'-vv',
		'vvv',
		'-version',
		'--mix',
		'--mix-all=all',
		'-ldflags',
		'-m',
		'2',
		'-fgh',
		'["test", "test"]',
		'-m',
		'{map: 2, ml-q:"hello"}',
	]
	posix_gnu_style_enums := [flag.Style.short, .short_long, .long]
	for e_num in posix_gnu_style_enums {
		emsg := ''
		me := flag.to_struct.<Config>(mixed_args, skip: 1, style: e_num) or {
			emsg = err.msg()
			flag.Mapped.<Config>{}
		}
		assert me.no_matches.len == 0
		if e_num == flag.Style.short {
			assert emsg == 'long delimiter `--` encountered in flag `--mix` in .short (POSIX) style parsing mode'
		} else if e_num == flag.Style.long {
			assert emsg == 'short delimiter `-` encountered in flag `-vv` in .long (GNU) style parsing mode'
		} else {
			assert emsg == 'flag `-m {map: 2, ml-q:"hello"}` is already mapped to field `linker_option` via `-m 2`'
		}
	}

	m5 := flag.to_struct.<LongConfig>(gnu_args_error(), style: .long)!
	assert m5.no_matches == ['oo']

	emsg6 := ''
	me6 := flag.to_struct.<LongConfig>(['--version=1.2.3'], style: .long) or {
		emsg6 = err.msg()
		flag.Mapped.<LongConfig>{}
	}
	assert me6.no_matches.len == 0
	assert emsg6 == 'flag `--version=1.2.3` can not be assigned to bool field "show_version"'

	ignore_args_error := ['--show-version', '--some-test=ouch', '--amount=5', 'end']
	m7 := flag.to_struct.<IgnoreConfig>(ignore_args_error, style: .long)!
	assert m7.no_matches == ['--some-test=ouch']
}

fn test_flag_no_error_messages_when_relaxed() ! {
	// Test that there's no errors in `mode: .relaxed`
	m1 := flag.to_struct.<Config>(posix_and_gnu_args_with_subcmd(),
		skip:  1
		style: .short
		mode:  .relaxed
	)!
	assert m1.no_matches == ['subcmd', '--device=two', '--amount=8']

	m2 := flag.to_struct.<LongConfig>(gnu_args_error(),
		style: .long
		mode:  .relaxed
	)!
	assert m2.no_matches == ['oo']

	// Type errors should not be ignored, only non-matching flags/args
	emsg3 := ''
	me3 := flag.to_struct.<LongConfig>(['--version=1.2.3'],
		style: .long
		mode:  .relaxed
	) or {
		emsg3 = err.msg()
		flag.Mapped.<LongConfig>{}
	}
	assert me3.no_matches.len == 0
	assert emsg3 == 'flag `--version=1.2.3` can not be assigned to bool field "show_version"'

	ignore_args_error := ['--show-version', '--some-test=ouch', '--amount=5', 'end']
	m4 := flag.to_struct.<IgnoreConfig>(ignore_args_error,
		style: .long
		mode:  .relaxed
	)!
	assert m4.no_matches == ['--some-test=ouch']
}

fn main() {
	test_flags() or { panic(err.msg()) }
	test_long_flags() or { panic(err.msg()) }
	test_flag_error_messages() or { panic(err.msg()) }
	test_flag_no_error_messages_when_relaxed() or { panic(err.msg()) }
}
