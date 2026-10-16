// Test push_context save/restore

fn test_context_push() {
	context.user_index = 10
	push_context {
		context.user_index = 20
		assert context.user_index == 20
	}
	assert context.user_index == 10
}
