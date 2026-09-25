$import mem

struct Holder {
	al mem.Allocator
}

fn (h &Holder) allocator() mem.Allocator {
	return h.al
}

fn (h &Holder) name(s string) string {
	return 'name: ${s}'@(h.allocator())
}

fn main() {
	h := &Holder{
		al: mem.default_allocator()
	}
	n := h.name('x')
	assert n == 'name: x'
	println(n)
}
