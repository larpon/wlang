$import mem

struct AllocatorOwner {
	al mem.Allocator
}

fn (h &AllocatorOwner) allocator() mem.Allocator {
	return h.al
}

fn (h &AllocatorOwner) name(s string) string {
	return 'name: ${s}'@(h.allocator())
}

fn main() {
	h := &AllocatorOwner{
		al: mem.default_allocator()
	}
	n := h.name('x')
	assert n == 'name: x'
	println(n)
}
