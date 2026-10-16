// Test that context propagates through function calls

fn check_default() {
	assert context.user_index == 0
}

fn check_value(expected int) {
	assert context.user_index == expected
}

fn test_context_propagation() {
	check_default()
	context.user_index = 77
	check_value(77)
	context.user_index = 200
	check_value(200)
}
