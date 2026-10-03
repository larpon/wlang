fn test_context_allocator_field() {
	context.user_index = 7
	assert context.user_index == 7

	// A default allocator is set during context init
	assert context.@allocator.on_alloc != nil
	assert context.@allocator.user_data == nil
}
