$test {
	w_flags: -d url="http://x" // a comment starts after a space, outside quotes
}

fn test_w_flags_value_with_double_slash() {
	assert @d.url == 'http://x'
}
