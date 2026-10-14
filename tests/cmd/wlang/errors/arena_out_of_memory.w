$import mem

fn main() {
	arena := mem.make_arena(cap: 64)
	a := arena.allocator()
	p := a.alloc(32)
	assert p != nil
	q := a.alloc(64) // exceeds the 64 byte capacity which should result in a panic
	assert q != nil
	println('unreachable')
}
