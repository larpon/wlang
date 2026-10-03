$load './testloadasyncmod.w'

fn test_load_async_array_wait() {
	assert wait_squares() == 4
	println('ok')
}
