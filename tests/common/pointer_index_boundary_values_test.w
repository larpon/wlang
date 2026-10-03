$import mem

fn test_pointer_index_boundary_values() {
	// Boundary byte values: 0, 127, 128, 255
	ptr := mem.malloc(4)
	ptr[0] = 0
	ptr[1] = 127
	ptr[2] = 128
	ptr[3] = 255

	assert ptr[0] == 0
	assert ptr[1] == 127
	assert ptr[2] == 128
	assert ptr[3] == 255

	mem.free(ptr)
}
