$import mem

fn test_arena_resize_keeps_contents() {
	ar := mem.make_arena(cap: u64(4096))
	a :: ar.allocator()
	p := &u8(a.alloc(u64(4)))
	p[0] = u8(42)
	p[3] = u8(43)
	a.alloc(u64(16))
	q := &u8(a.resize(p, u64(4), u64(64)))
	assert q != p
	assert q[0] == u8(42)
	assert q[3] == u8(43)
	r := &u8(a.resize(q, u64(64), u64(128)))
	assert r == q
	assert r[3] == u8(43)
	a.alloc(u64(16))
	s :: &u8(a.resize(r, u64(128), u64(2)))
	assert s[0] == u8(42)
	ar.free()
}

fn test_lazy_arena_resize_keeps_contents() {
	a := context.temp_allocator
	p := &u8(a.alloc(u64(4)))
	p[0] = u8(7)
	p[3] = u8(9)
	a.alloc(u64(2000000))
	q :: &u8(a.resize(p, u64(4), u64(64)))
	assert q[0] == u8(7)
	assert q[3] == u8(9)
	r := &u8(a.alloc(u64(8)))
	r[0] = u8(5)
	a.alloc(u64(16))
	t :: &u8(a.resize(r, u64(8), u64(32)))
	assert t[0] == u8(5)
}
