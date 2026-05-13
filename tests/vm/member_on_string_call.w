fn make_s() string {
	return 'hello'
}

fn main() {
	s := make_s()
	assert s.len == 5

	assert make_s().len == 5

	assert make_s().substr(0, 3) == 'hel'
}
