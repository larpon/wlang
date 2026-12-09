$import mem.leak

fn test_chan_free_frees_all() {
	la := leak.make_allocator()
	push_context {
		context.@allocator = la.allocator()
		buffered := chan int{cap: 2}
		buffered <- 1
		buffered.close()
		assert <-buffered or { -1 } == 1
		buffered.free()
		unbuffered := chan int{}
		unbuffered.close()
		unbuffered.free()
	}
	assert la.ok(), la.summary(context.temp_allocator)
}
