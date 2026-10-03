$import mem

fn test_pointer_index_write() {
	// Basic byte write to allocated memory
	ptr := mem.malloc(6)
	ptr[0] = 72 // 'H'
	ptr[1] = 101 // 'e'
	ptr[2] = 108 // 'l'
	ptr[3] = 108 // 'l'
	ptr[4] = 111 // 'o'
	ptr[5] = 0 // null terminator

	assert ptr[0] == 72
	assert ptr[1] == 101
	assert ptr[2] == 108
	assert ptr[3] == 108
	assert ptr[4] == 111
	assert ptr[5] == 0

	mem.free(ptr)
}
