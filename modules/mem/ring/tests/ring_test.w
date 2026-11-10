$import mem
$import './../../ring' as ring

alloc_calls := 0
free_calls := 0

fn counting_proc(user_data &void, mode mem.AllocatorMode, size u64, old_size u64, ptr &void) &void {
	if mode == .alloc {
		alloc_calls = alloc_calls + 1
		return mem.malloc(usize(size))
	}
	if mode == .free {
		free_calls = free_calls + 1
		mem.free(ptr)
	}
	return nil
}

fn test_make_ring_rounds_cap() {
	small := ring.make_ring(u64(8))
	assert small.cap == u64(1024)
	small.free()

	odd := ring.make_ring(u64(2000))
	assert odd.cap == u64(2000)
	odd.free()

	unaligned := ring.make_ring(u64(2001))
	assert unaligned.cap == u64(2016)
	unaligned.free()
}

fn test_fresh_ring() {
	r := ring.make_ring(u64(1024))
	assert r.used() == u64(0)
	assert r.wrap_count() == u64(0)
	r.free()
}

fn test_alignment() {
	r := ring.make_ring(u64(4096))
	a :: r.allocator()
	p1 :: a.alloc(u64(1))
	assert r.used() == u64(16)
	p2 :: a.alloc(u64(17))
	assert r.used() == u64(48)
	p3 :: a.alloc(u64(16))
	assert r.used() == u64(64)
	assert usize(p1) % 16 == usize(0)
	assert usize(p2) % 16 == usize(0)
	assert usize(p2) - usize(p1) == usize(16)
	assert usize(p3) - usize(p2) == usize(32)
	r.free()
}

fn test_zero_size_advances() {
	r := ring.make_ring(u64(1024))
	a :: r.allocator()
	p :: a.alloc(u64(0))
	q :: a.alloc(u64(0))
	assert p != nil
	assert q != p
	assert r.used() == u64(32)
	r.free()
}

fn test_wrap_around() {
	r := ring.make_ring(u64(1024))
	a :: r.allocator()
	first :: a.alloc(u64(64))
	for _ in 0..15 {
		assert a.alloc(u64(64)) != nil
	}
	assert r.used() == u64(1024)
	assert r.wrap_count() == u64(0)

	again :: a.alloc(u64(64))
	assert again == first
	assert r.wrap_count() == u64(1)
	assert r.used() == u64(64)
	r.free()
}

fn test_wraps_on_rest_not_fit() {
	r := ring.make_ring(u64(1024))
	a :: r.allocator()
	first :: a.alloc(u64(1000))
	assert r.used() == u64(1008)
	// 16 bytes left, 32 does not fit - so value should wrap around
	next :: a.alloc(u64(32))
	assert next == first
	assert r.wrap_count() == u64(1)
	assert r.used() == u64(32)
	r.free()
}

fn test_wrap_in_one_value() {
	r := ring.make_ring(u64(1024))
	a :: r.allocator()
	p :: a.alloc(u64(1024))
	assert p != nil
	assert r.used() == u64(1024)
	assert a.alloc(u64(1)) == p
	assert r.wrap_count() == u64(1)
	r.free()
}

fn test_overallocation_is_nil() {
	r := ring.make_ring(u64(1024))
	a :: r.allocator()
	a.alloc(u64(64))
	assert a.alloc(u64(1025)) == nil

	assert r.used() == u64(64)
	assert r.wrap_count() == u64(0)
	r.free()
}

fn test_values_kept_until_wrap() {
	r := ring.make_ring(u64(1024))
	a :: r.allocator()
	p := &u8(a.alloc(u64(16)))
	for i in 0..16 {
		p[i] = u8(i + 1)
	}

	for _ in 0..63 {
		q := &u8(a.alloc(u64(16)))
		q[0] = u8(0xff)
	}
	for i in 0..16 {
		assert p[i] == u8(i + 1)
	}

	q := &u8(a.alloc(u64(16)))
	q[0] = u8(0xee)
	assert &void(q) == &void(p)
	assert p[0] == u8(0xee)
	r.free()
}

fn test_resize() {
	r := ring.make_ring(u64(4096))
	a :: r.allocator()
	p := &u8(a.alloc(u64(32)))
	p[0] = u8(7)
	q :: a.resize(&void(p), u64(32), u64(64))
	assert q == &void(p)
	assert p[0] == u8(7)
	assert r.used() == u64(64)
	// shrinking recent value give bytes back
	assert a.resize(q, u64(64), u64(16)) == q
	assert r.used() == u64(16)
	r.free()
}

fn test_resize_of_an_older_value_moves_it() {
	r := ring.make_ring(u64(4096))
	a :: r.allocator()
	p := &u8(a.alloc(u64(32)))
	p[0] = u8(7)
	p[31] = u8(9)
	other :: a.alloc(u64(32))
	moved :: &u8(a.resize(&void(p), u64(32), u64(128)))
	assert moved != p
	assert &void(moved) != other
	assert moved[0] == u8(7)
	assert moved[31] == u8(9)
	assert r.used() == u64(192)
	r.free()
}

fn test_resize_past_the_end_wraps() {
	r := ring.make_ring(u64(1024))
	a :: r.allocator()
	a.alloc(u64(960))
	last := &u8(a.alloc(u64(32)))
	last[0] = u8(5)
	assert r.used() == u64(992)
	// recent value can not grow past the end
	moved :: &u8(a.resize(&void(last), u64(32), u64(128)))
	assert moved != last
	assert moved[0] == u8(5)
	assert r.wrap_count() == u64(1)
	assert r.used() == u64(128)
	r.free()
}

fn test_resize_of_nil_allocates() {
	r := ring.make_ring(u64(1024))
	a :: r.allocator()
	p :: a.resize(nil, u64(0), u64(32))
	assert p != nil
	assert r.used() == u64(32)
	r.free()
}

fn test_free_is_a_no_op() {
	r := ring.make_ring(u64(4096))
	a :: r.allocator()
	p :: a.alloc(u64(64))
	a.free(p)
	assert r.used() == u64(64)
	assert a.alloc(u64(64)) != p
	r.free()
}

fn test_reset() {
	r := ring.make_ring(u64(1024))
	a :: r.allocator()
	first :: a.alloc(u64(64))
	a.alloc(u64(64))
	r.reset()
	assert r.used() == u64(0)
	assert a.alloc(u64(64)) == first
	// reset shopuld not wrap
	assert r.wrap_count() == u64(0)

	// allocator reset is same as ring
	a.reset()
	assert r.used() == u64(0)
	assert a.alloc(u64(64)) == first
	r.free()
}

fn test_free_returns_the_buffer() {
	counting := mem.make_allocator(on_alloc: counting_proc)
	r := ring.make_ring(u64(2048), counting)
	assert alloc_calls == 1
	a :: r.allocator()
	for _ in 0..1000 {
		a.alloc(u64(48))
	}

	assert alloc_calls == 1
	r.free()
	assert free_calls == 1
	assert r.cap == u64(0)
	assert r.used() == u64(0)
	// multi-free does nothing
	assert a.alloc(u64(16)) == nil
	r.free()
	assert free_calls == 1
	alloc_calls = 0
	free_calls = 0
}

fn test_heap_ring() {
	counting := mem.make_allocator(on_alloc: counting_proc)
	r := ring.new_ring(u64(2048), counting)
	assert r.cap == u64(2048)
	a :: r.allocator()
	assert a.alloc(u64(32)) != nil
	ring.free_ring(r, counting)

	assert free_calls == alloc_calls
	alloc_calls = 0
	free_calls = 0
}

fn test_default_allocator() {
	r := ring.make_ring(u64(1024))
	assert r.allocator().alloc(u64(16)) != nil
	r.free()

	h := ring.new_ring(u64(1024))
	assert h.allocator().alloc(u64(16)) != nil
	ring.free_ring(h)
}

fn fails(n int) !int {
	return error('some call failed (errno ${n})'@error, code: n)
}

fn test_as_error_allocator() {
	r := ring.make_ring(u64(65536))
	push_context {
		context.error_allocator = r.allocator()
		for _ in 0..20000 {
			v :: fails(11) or {
				assert err.msg() == 'some call failed (errno 11)'
				assert err.code == 11
				0
			}
			assert v == 0
		}
	}

	// many messages wrap 64 KiB many times
	assert r.wrap_count() >= u64(5)
	assert r.used() <= u64(65536)
	r.free()
}

fn test_as_temp_allocator() {
	r := ring.make_ring(u64(4096))
	push_context {
		context.temp_allocator = r.allocator()
		for i in 0..1000 {
			s :: 'value ${i}'@temp
			assert s == 'value ${i}'@temp
		}
	}
	assert r.wrap_count() >= u64(1)
	assert r.used() <= u64(4096)
	r.free()
}
