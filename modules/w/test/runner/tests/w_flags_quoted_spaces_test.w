$test {
	w_flags: -d gap="a  b"
}

fn test_w_flags_quoted_value_keeps_spaces() {
	assert @d.gap == 'a  b'
}
