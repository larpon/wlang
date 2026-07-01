$import mem

fn main() {
	p :: mem.malloc(16)
	distance :: isize(p + 8) - isize(p)
	assert distance == isize(8)
	println(int(distance))
	mem.free(p)
}
