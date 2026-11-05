fn get_a() !string {
	return 'x'
}

fn get_o() ?string {
	return 'x'
}

fn get_b() string {
	return 'x'
}

fn get_n() !int {
	return 5
}

fn run() ! {
	assert get_a()! == get_b()
	assert get_b() == get_a()!
	assert get_a()! != 'y'
	assert get_a()! == get_a()!
	assert get_n()! + 1 == 6
}

fn test_result_call_string_cmp() {
	run() or { panic(err.msg()) }
	b :: get_a() or { 'z' }
	assert (get_o() or { 'z' }) == b
}
