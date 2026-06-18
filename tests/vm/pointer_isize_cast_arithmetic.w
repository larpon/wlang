$import mem

fn main() {
	p :: mem.c_malloc(16)
	distance :: isize(p + 8) - isize(p)
	assert distance == isize(8)
	println(int(distance))
	mem.c_free(p)
}
