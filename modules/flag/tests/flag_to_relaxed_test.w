// Ported from V's `vlib/flag/flag_to_relaxed_test.v`
$import flag

struct Config {
	mix   bool
	sound string
	beep  bool
	path  string @[tail]
}

fn test_flag_relaxed_mode() ! {
	one_ok_gnu_arg_no_tail := ['-flip', '--g', '/path/to', '--mix', '-ver']
	two_ok_gnu_arg_no_tail := ['-flip', '--g', '--sound=blop', '/path/to', '--mix', '-ver']
	one_ok_gnu_arg_tail := ['-flip', '--g', '/path/to', '--mix', '-ver', 'tail']
	two_ok_gnu_arg_tail := ['-flip', '--g', '--sound=blop', '/path/to', '--mix', '-ver', 'tail']

	// Test `mode: .relaxed`
	m1 := flag.to_struct.<Config>(one_ok_gnu_arg_no_tail, mode: .relaxed)!
	assert m1.res.mix == true
	assert m1.res.sound == ''
	assert m1.res.beep == false
	assert m1.res.path == ''
	assert m1.no_matches == ['-flip', '--g', '/path/to', '-ver']

	m2 := flag.to_struct.<Config>(two_ok_gnu_arg_no_tail, mode: .relaxed)!
	assert m2.res.mix == true
	assert m2.res.sound == 'blop'
	assert m2.res.beep == false
	assert m2.res.path == ''
	assert m2.no_matches == ['-flip', '--g', '/path/to', '-ver']

	m3 := flag.to_struct.<Config>(one_ok_gnu_arg_tail, mode: .relaxed)!
	assert m3.res.mix == true
	assert m3.res.sound == ''
	assert m3.res.beep == false
	assert m3.res.path == 'tail'
	assert m3.no_matches == ['-flip', '--g', '/path/to', '-ver']

	m4 := flag.to_struct.<Config>(two_ok_gnu_arg_tail, mode: .relaxed)!
	assert m4.res.mix == true
	assert m4.res.sound == 'blop'
	assert m4.res.beep == false
	assert m4.res.path == 'tail'
	assert m4.no_matches == ['-flip', '--g', '/path/to', '-ver']
}

fn main() {
	test_flag_relaxed_mode() or { panic(err.msg()) }
}
