$import mem

enum Mode {
	one
	two
}

struct Thing {
	v int
}

fn (t Thing) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	return 'Thing(${t.v})'.clone(alloc)
}

fn describe(m Mode) string {
	return 'mode: ${m}'
}
