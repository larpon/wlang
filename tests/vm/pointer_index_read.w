$import mem

fn main() {
	// Basic byte read/write from allocated memory
	ptr := mem.c_malloc(5)
	ptr[0] = 104  // 'h'
	ptr[1] = 101  // 'e'
	ptr[2] = 108  // 'l'
	ptr[3] = 108  // 'l'
	ptr[4] = 111  // 'o'

	assert ptr[0] == 104
	assert ptr[1] == 101
	assert ptr[2] == 108
	assert ptr[3] == 108
	assert ptr[4] == 111

	mem.c_free(ptr)
}
