$import mem

struct Outer {
	inner Inner
}

struct Inner {
	a mem.Allocator
}

struct AA {
	bb BB
}

struct BB {
	cc CC
}

struct CC {
	v int
}

fn test_member_chain_forward_decl_struct_field() {
	o :: Outer{
		inner: Inner{a: mem.default_allocator()}
	}
	p := o.inner.a.alloc(u64(64))
	o.inner.a.free(p)

	a :: AA{bb: BB{cc: CC{v: 42}}}
	assert a.bb.cc.v == 42

	println('ok')
}
