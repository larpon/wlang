// Test that callee context modifications don't leak to the caller

fn modify_context() {
	context.user_index = 999
	assert context.user_index == 999
}

fn test_context_scoping() {
	context.user_index = 1
	modify_context()
	assert context.user_index == 1
}
