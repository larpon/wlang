$import mem

struct Inner {
	n int
}

struct Outer {
	inner &Inner
	alloc mem.Allocator
}

fn test_heap_init_allocator_after_nested_heap_init() {
	alloc := mem.default_allocator()
	o := &Outer{
		inner:      &Inner{
			n:          7
			@allocator: alloc
		}
		alloc:      alloc
		@allocator: alloc
	}
	assert o.inner.n == 7
	alloc.free(o.inner)
	alloc.free(o)
}
