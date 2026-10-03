$import mem

fn test_enum_shorthand_qualified_left_hand_side() {
	assert mem.AllocatorMode.alloc == .alloc
	assert mem.AllocatorMode.free == .free
	assert mem.AllocatorMode.resize == .resize
}
