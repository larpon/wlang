$import mem

fn main() {
	alloc := mem.default_allocator()
	arr := []int{@allocator: alloc}
	arr << 1
	alloc.free() // <- takes an argument
}
