fn test_member_chain_context_allocator_method() {
	p := context.@allocator.alloc(64)
	assert p != nil
	context.@allocator.free(p)

	p2 := context.@allocator.alloc(8)
	resized := context.@allocator.resize(p2, 8, 32)
	assert resized != nil
	context.@allocator.free(resized)
}
