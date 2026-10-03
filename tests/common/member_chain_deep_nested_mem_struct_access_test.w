$import mem

struct Inner {
	allocator mem.Allocator
}

struct Mid {
	inner Inner
}

struct Outer {
	mid Mid
}

fn test_member_chain_deep_nested_mem_struct_access() {
	o :: Outer{
		mid: Mid{
			inner: Inner{allocator: mem.default_allocator()}
		}
	}
	p := o.mid.inner.allocator.alloc(u64(32))
	o.mid.inner.allocator.free(p)
	println('ok')
}
