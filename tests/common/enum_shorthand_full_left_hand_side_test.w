$import mem

fn test_enum_shorthand_full_left_hand_side() {
	assert mem.AllocatorMode.alloc == .alloc
	assert mem.AllocatorMode.free == .free
	assert mem.AllocatorMode.resize == .resize
}
