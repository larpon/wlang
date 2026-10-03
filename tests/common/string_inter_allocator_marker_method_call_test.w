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

fn test_string_inter_allocator_marker_method_call() {
	h := &AllocatorOwner{
		al: mem.default_allocator()
	}
	n := h.name('x')
	assert n == 'name: x'
	println(n)
}
