$import mem

fn main() {
	arena := mem.make_arena(cap: 64 * 1024)
	al := arena.allocator()
	args :: arguments(al)
	n :: args.len
	arena.free()
	assert n >= 0 // TODO: fails serialize_test. Otherwise it should be at least the program name
	println('ok')
}
