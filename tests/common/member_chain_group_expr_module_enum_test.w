$import mem

fn test_member_chain_group_expr_module_enum() {
	assert (mem).AllocatorMode.alloc == .alloc
	assert (mem).AllocatorMode.free == .free
	assert (mem).AllocatorMode.resize == .resize
}
