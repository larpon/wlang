// Test calling a method on the implicit context

fn test_context_method() {
	assert context.test_method() == 1
	context.user_index = 10
	assert context.test_method() == 11
	context.user_index = 99
	assert context.test_method() == 100
}
