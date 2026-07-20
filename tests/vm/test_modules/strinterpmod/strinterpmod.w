$import mem

pub enum Mode {
	one
	two
}

pub struct Thing {
	v int
}

pub fn (t Thing) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	return 'Thing(${t.v})'.clone(alloc)
}

pub fn describe(m Mode) string {
	return 'mode: ${m}'
}
