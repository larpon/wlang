fn fails() !#[string]int {
	return error('nope')
}

// Test for syntax ambiguity :(
// A map literal can be the last statement in an `or { }` block... *whoopsie*
fn test_or_block_map_literal_value() {
	only :: fails() or {
		#[string]int{}
	}
	assert only.len == 0

	after :: fails() or {
		assert err.msg() == 'nope'
		#[string]int{}
	}
	assert after.len == 0

	filled :: fails() or {
		#{'a': 1, 'b': 2}
	}
	assert filled.len == 2
	assert filled['b'] == 2
	println('ok')
}
