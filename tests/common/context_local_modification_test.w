fn set_index(i int) {
	context.user_index = i
	assert context.user_index == i
}

fn read_index() int {
	return context.user_index
}

fn set_and_read(i int) int {
	context.user_index = i
	return read_index()
}

fn pushed() int {
	push_context {
		context.user_index = 3
		return read_index()
	}
	return 0
}

fn test_context_local_modification() {
	context.user_index = 1
	set_index(5)
	assert context.user_index == 1
	assert set_and_read(7) == 7
	assert context.user_index == 1
	assert pushed() == 3
	assert context.user_index == 1
	assert read_index() == 1
}
