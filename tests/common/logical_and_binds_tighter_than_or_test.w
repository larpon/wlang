fn test_logical_and_binds_tighter_than_or() {
	assert true || true && false
	assert !(false && true || false)
	x := 3
	assert x == 3 && false || x == 3 && true
}

fn test_zero_string_literal_is_a_string() {
	s := string{}
	assert s.len == 0
	s = 'abc'
	assert s == 'abc'
	t := if s.len > 1 { string{} } else { 'x' }
	assert t.len == 0
}
