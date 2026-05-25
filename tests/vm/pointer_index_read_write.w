$import mem

fn main() {
	// Write then read back - round-trip
	ptr := mem.c_malloc(4)
	ptr[0] = 10
	ptr[1] = 20
	ptr[2] = 30
	ptr[3] = 40

	assert ptr[0] == 10
	assert ptr[1] == 20
	assert ptr[2] == 30
	assert ptr[3] == 40

	// Overwrite and verify
	ptr[1] = 99
	assert ptr[1] == 99
	assert ptr[0] == 10  // unchanged

	// Write zero
	ptr[0] = 0
	assert ptr[0] == 0

	mem.c_free(ptr)
}
