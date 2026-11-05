fn nested_write() {
	x := 42
	context.@allocator.user_data = &void(&x)
	assert context.@allocator.user_data != nil
	p :: &int(context.@allocator.user_data)
	assert *p == 42
}

fn direct_write() {
	context.user_index = 99
	assert context.user_index == 99
}

fn test_context_by_value() {
	context.user_index = 1
	assert context.@allocator.user_data == nil
	nested_write()

	assert context.@allocator.user_data == nil
	direct_write()
	assert context.user_index == 1
	y := 43
	push_context {
		context.user_index = 2
		context.@allocator.user_data = &void(&y)
		assert context.user_index == 2
		assert context.@allocator.user_data != nil
		q :: &int(context.@allocator.user_data)
		assert *q == 43
	}

	assert context.user_index == 1
	assert context.@allocator.user_data == nil
	println('ok')
}
