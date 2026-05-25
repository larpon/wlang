$import mem

fn main() {
	// Index with computed offsets
	ptr := mem.c_malloc(8)
	i := 0
	for i < 8 {
		ptr[i] = i + 65  // A=65, B=66, ...
		i = i + 1
	}

	assert ptr[0] == 65  // A
	assert ptr[3] == 68  // D
	assert ptr[7] == 72  // H

	// Index via variable
	idx := 5
	assert ptr[idx] == 70  // F

	mem.c_free(ptr)
}
