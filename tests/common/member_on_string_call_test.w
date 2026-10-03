fn make_s() string {
	return 'hello'
}

fn test_member_on_string_call() {
	s := make_s()
	assert s.len == 5

	assert make_s().len == 5

	assert make_s().substr(0, 3) == 'hel'
}
