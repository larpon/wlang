// Ported from V's `vlib/flag/flag_to_tail_test.v`
$import flag

struct ConfigTail {
	mix  bool
	path string @[tail]
}

struct ConfigTails {
	mix   bool
	paths []string @[tail]
}

fn test_flag_tail() ! {
	posix_and_gnu_args_no_tail := ['-f']
	posix_and_gnu_args_tail := ['-f', 'tail']
	posix_and_gnu_args_tails := ['-f', 'tail0', 'tail1', 'tail2']
	skip_posix_and_gnu_args_tail := ['skipme', '-f', 'tail']
	skip_posix_and_gnu_args_tails := ['skipme', '-f', 'tail0', 'tail1', 'tail2']

	// Test `@[tail]` edge-cases
	m1 := flag.to_struct.<ConfigTail>(posix_and_gnu_args_tail)!
	assert m1.res.mix == false
	assert m1.res.path == 'tail'
	assert m1.no_matches == ['-f']

	m2 := flag.to_struct.<ConfigTails>(posix_and_gnu_args_tails)!
	assert m2.res.mix == false
	assert m2.res.paths == ['tail0', 'tail1', 'tail2']
	assert m2.no_matches == ['-f']

	m3 := flag.to_struct.<ConfigTail>(skip_posix_and_gnu_args_tail, skip: 1)!
	assert m3.res.mix == false
	assert m3.res.path == 'tail'
	assert m3.no_matches == ['-f']

	m4 := flag.to_struct.<ConfigTails>(skip_posix_and_gnu_args_tails, skip: 1)!
	assert m4.res.mix == false
	assert m4.res.paths == ['tail0', 'tail1', 'tail2']
	assert m4.no_matches == ['-f']

	m5 := flag.to_struct.<ConfigTail>(posix_and_gnu_args_tail, skip: 1)!
	assert m5.res.mix == false
	assert m5.res.path == 'tail'
	assert m5.no_matches.len == 0

	m6 := flag.to_struct.<ConfigTails>(posix_and_gnu_args_tails, skip: 1)!
	assert m6.res.mix == false
	assert m6.res.paths == ['tail0', 'tail1', 'tail2']
	assert m6.no_matches.len == 0

	m7 := flag.to_struct.<ConfigTail>(posix_and_gnu_args_no_tail)!
	assert m7.res.mix == false
	assert m7.res.path == ''
	assert m7.no_matches == ['-f']

	m8 := flag.to_struct.<ConfigTail>(posix_and_gnu_args_no_tail, skip: 1)!
	assert m8.res.mix == false
	assert m8.res.path == ''
	assert m8.no_matches.len == 0
}

fn main() {
	test_flag_tail() or { panic(err.msg()) }
}
