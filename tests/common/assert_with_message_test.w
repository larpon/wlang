c_reason :: 'a constant reason'

fn positive(n int) bool {
	return n > 0
}

fn test_assert_with_message() {
	x := 1
	assert x == 1, 'x must be 1'
	assert x == 1 // no message
	assert positive(x), 'x must be positive, got ${x}'
	assert x == 1, c_reason
	assert x == 1, '${c_reason}: ${x}'@temp
}
