$import mem

fn main() {
	ptr := mem.c_malloc(4)
	ptr[0] = 65
	x := ptr[0].something
}
