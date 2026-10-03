$import mem

struct Box {}

fn (b Box) get() &void {
	return mem.malloc(4)
}

fn test_inline_cast_method_call_index() {
	b :: Box{}

	p :: &u8(b.get())
	p[0] = 7
	assert p[0] == 7
	mem.free(p)

	raw :: b.get()
	q :: &u8(raw)
	q[0] = 7
	assert q[0] == 7
	mem.free(raw)
}
