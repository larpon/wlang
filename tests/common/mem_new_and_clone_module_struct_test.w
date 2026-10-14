$import mem

fn test_mem_new_and_clone_module_struct() {
	cloned :: mem.clone(mem.make_arena(cap: 1024), context.@allocator)
	assert cloned.cap == 1024
	assert cloned.offset == 0
	assert cloned.base != nil

	fresh := mem.new.<mem.Arena>(context.@allocator)
	*fresh = mem.make_arena(cap: 2048)
	assert fresh.cap == 2048

	a :: fresh.allocator()
	raw :: a.alloc(64)
	assert raw != nil
	assert fresh.offset == 64

	fresh.free()
	cloned.free()
	context.@allocator.free(&void(fresh))
	context.@allocator.free(&void(cloned))
	println('ok')
}
