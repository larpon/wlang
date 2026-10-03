fn fails() ![]int {
	return error('nope')
}

// Test for syntax ambiguity :(
// An array literal can be the last statement in an `or { }` block... *whoopsie*
fn test_or_block_array_literal_value() {
	only :: fails() or {
		[]int{}
	}
	assert only.len == 0

	after :: fails() or {
		assert err.msg() == 'nope'
		[]int{}
	}
	assert after.len == 0

	filled :: fails() or {
		assert err.msg().len == 4
		[1, 2, 3]
	}
	assert filled.len == 3
	assert filled[2] == 3

	assert filled[0] == 1
	println('ok')
}
