$import mem
$import mem.leak

fn test_balanced_allocations_are_ok() {
	la := leak.make_allocator()
	a :: la.allocator()
	p :: a.alloc(10)
	q :: a.alloc(20)
	assert la.live == 2
	assert la.live_bytes == 30
	a.free(p)
	a.free(q)
	assert la.ok()
	assert la.allocs == 2
	assert la.frees == 2
	assert la.peak_bytes == 30
}

fn test_a_missing_free_is_a_leak() {
	la := leak.make_allocator()
	a :: la.allocator()
	p :: a.alloc(8)
	_ := a.alloc(16)
	a.free(p)
	assert !la.ok()
	assert la.live == 1
	assert la.live_bytes == 16
	la.free_leaks()
	assert la.ok()
}

fn test_double_and_foreign_frees_are_bad() {
	la := leak.make_allocator()
	a :: la.allocator()
	p :: a.alloc(8)
	a.free(p)
	a.free(p)
	assert la.bad_frees == 1
	other :: mem.malloc(8)
	a.free(other)
	assert la.bad_frees == 2
	mem.free(other)
	assert !la.ok()
	assert la.live == 0
}

fn test_resize_keeps_contents_and_tracking() {
	la := leak.make_allocator()
	a :: la.allocator()
	p := &u8(a.alloc(4))
	p[0] = 7
	p[3] = 9
	q := &u8(a.resize(p, 4, 4096))
	assert q[0] == 7
	assert q[3] == 9
	assert la.live == 1
	assert la.live_bytes == 4096
	a.free(q)
	r :: a.resize(nil, 0, 12)
	assert la.live_bytes == 12
	a.free(r)
	assert la.ok()
}

fn test_resize_with_a_wrong_old_size() {
	la := leak.make_allocator()
	a :: la.allocator()
	p := &u8(a.alloc(16))
	p[15] = 3
	q := &u8(a.resize(p, 8, 32))
	assert q[15] == 3
	assert la.bad_resizes == 1
	a.free(q)
	assert la.live == 0
	assert !la.ok()
	assert la.summary(context.temp_allocator).contains('1 bad resize(s)')
}

fn test_strings_through_the_leak_allocator() {
	la := leak.make_allocator()
	a :: la.allocator()
	s :: 'hello world'.substr(0, 5, a)
	assert s == 'hello'
	assert !la.ok()
	a.free(s.str)
	assert la.ok(), la.summary(context.temp_allocator)
}
