$import mem

fn test_pointer_index_read() {
	// Basic byte read/write from allocated memory
	ptr := mem.malloc(5)
	ptr[0] = 104 // 'h'
	ptr[1] = 101 // 'e'
	ptr[2] = 108 // 'l'
	ptr[3] = 108 // 'l'
	ptr[4] = 111 // 'o'

	assert ptr[0] == 104
	assert ptr[1] == 101
	assert ptr[2] == 108
	assert ptr[3] == 108
	assert ptr[4] == 111

	mem.free(ptr)
}
