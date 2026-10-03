$import mem

fn test_pointer_isize_cast_arithmetic() {
	p :: mem.malloc(16)
	distance :: isize(p + 8) - isize(p)
	assert distance == isize(8)
	println(int(distance))
	mem.free(p)
}
