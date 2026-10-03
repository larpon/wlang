$import mem

struct Bag {
	alloc mem.Allocator
}

fn try_alloc(b &Bag) &void {
	if b.alloc.on_alloc != nil {
		// Method call on a struct-field receiver from inside an `if` branch.
		return b.alloc.alloc(8)
	}
	return nil
}

fn try_free(b &Bag, ptr &void) {
	if ptr != nil {
		// Same shape, inside an `else`-equivalent guarded branch.
		b.alloc.free(ptr)
	}
}

fn test_method_call_inside_if_branch() {
	b := Bag{alloc: context.@allocator}
	p := try_alloc(&b)
	assert p != nil
	try_free(&b, p)
}
