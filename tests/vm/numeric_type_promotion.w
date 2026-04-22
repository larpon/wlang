$import mem

fn main() {
	// u8 values from pointer indexing should promote to int for arithmetic
	ptr := mem.malloc(4)
	ptr[0] = 10
	ptr[1] = 20
	ptr[2] = 5

	// u8 + int -> int
	sum := ptr[0] + 100
	assert sum == 110

	// u8 > int comparison
	assert ptr[1] > 0
	assert ptr[2] > 3

	// u8 + u8 -> int
	total := ptr[0] + ptr[1]
	assert total == 30

	// u8 * int -> int
	product := ptr[0] * 3
	assert product == 30

	// u8 - int -> int
	diff := ptr[1] - 5
	assert diff == 15

	// int - u8 -> int
	diff2 := 100 - ptr[0]
	assert diff2 == 90

	mem.free(ptr)
}
