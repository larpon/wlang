fn test_raw_string_keeps_escapes() {
	s := r'a\nb\t\\'
	assert s.len == 8
	assert s.at(1) == `\\`
	assert s.at(2) == `n`
}

fn test_raw_string_keeps_interpolation() {
	x :: 1
	s := r'${x}'
	assert s.len == 4
	assert s.at(0) == `$`
}

fn test_raw_string_double_quotes() {
	s := r"it's \"
	assert s.len == 6
	assert s.at(2) == `'`
	assert s.at(5) == `\\`
}

fn test_raw_string_empty_and_multiline() {
	assert r''.len == 0
	s := r'a
b'
	assert s.len == 3
	assert s.at(1) == `\n`
}

fn test_ident_r_is_not_a_raw_string() {
	r :: 'r'
	assert r.len == 1
}
