// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `ring` module provides a handy scratch-like allocator meant for short lived values, like error messages.
//
// The ring allocator bumps like an arena, but at the end of the buffer it wraps around to the start
// and write over oldest bytes instead of growing.
//
// A value allocated by the ring is only valid until `cap` bytes have been handed out (until it wraps around).
//
// `Ring` is not locked so they can be used, as an example, for handling errors in threads:
//
// ```w
// r := ring.make_ring(u64(65536))
// push_context {
//   context.error_allocator = r.allocator()
//   // thread error messages will now not take up more than 64 KiB
// }
// r.free()
// ```
$import mem

c_ring_alignment :: u64(16)

c_min_cap :: u64(1024)

// Ring represents a fixed size "ring" allocator (allocator that recycles it's own addresses).
pub struct Ring {
	base     &u8 // `c_ring_alignment` aligned start of `raw`
	raw      &u8 // memory of `owner`
	cap      u64
	offset   u64
	last_off u64
	last_ptr &void
	wraps    u64 // times ring has wrapped around
	owner    mem.Allocator // `base` memory allocator
}

// align_up returns `n` rounded up to a multiple of `a`.
@[inline]
fn align_up(n u64, a u64) u64 {
	return (n + a - 1) & ~(a - 1)
}

// make_ring returns a `Ring` of at least `c_min_cap` bytes, taken from `a`.
pub fn make_ring(cap u64, a mem.Allocator) Ring {
	alloc :: __pick_allocator(a, context.@allocator)
	c := align_up(cap, c_ring_alignment)
	if c < c_min_cap {
		c = c_min_cap
	}
	// `malloc` of 32-bit target 8 byte aligned
	raw := &u8(alloc.alloc(c + c_ring_alignment - 1))
	return Ring{
		base:     if raw == nil { raw } else { &u8(usize(align_up(u64(usize(raw)), c_ring_alignment))) }
		raw:      raw
		cap:      c
		offset:   u64(0)
		last_off: u64(0)
		last_ptr: nil
		wraps:    u64(0)
		owner:    alloc
	}
}

// new_ring returns a heap allocated `Ring` of `cap` bytes.
pub fn new_ring(cap u64, a mem.Allocator) &Ring {
	alloc :: __pick_allocator(a, context.@allocator)
	r := &Ring{@allocator: alloc}
	*r = make_ring(cap, alloc)
	return r
}

// free_ring releases `r` and its buffer.
pub fn free_ring(r &Ring, a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	r.free()
	alloc.free(&void(r))
}

// free releases `r`'s *internals*.
pub fn (r &Ring) free() {
	if r.raw != nil {
		r.owner.free(&void(r.raw))
		r.raw = nil
		r.base = nil
	}
	r.cap = u64(0)
	r.offset = u64(0)
	r.last_ptr = nil
}

// reset resets `r`, next allocation thwn start at the beginning of the buffer.
@[inline]
pub fn (r &Ring) reset() {
	r.offset = u64(0)
	r.last_off = u64(0)
	r.last_ptr = nil
}

// wrap_count returns how many times `r` has wrapped around.
@[inline]
pub fn (r &Ring) wrap_count() u64 {
	return r.wraps
}

// used returns how many bytes are used since `r`'s last wrap or reset.
@[inline]
pub fn (r &Ring) used() u64 {
	return r.offset
}

// __ring_alloc hands out `size` bytes (wrapping around if needed).
fn __ring_alloc(r &Ring, size u64) &void {
	aligned := align_up(size, c_ring_alignment)
	if aligned == u64(0) {
		aligned = c_ring_alignment
	}
	if aligned > r.cap || r.base == nil {
		// TODO: panic('Ring allocation exceeded `cap`') - what to do??
		return nil
	}
	if r.offset + aligned > r.cap {
		r.offset = u64(0)
		r.wraps = r.wraps + u64(1)
	}
	p :: r.base + isize(r.offset)
	r.last_off = r.offset
	r.last_ptr = &void(p)
	r.offset = r.offset + aligned
	return &void(p)
}

// __ring_resize grows or shrinks the most recent allocation.
fn __ring_resize(r &Ring, ptr &void, old_size u64, size u64) &void {
	aligned := align_up(size, c_ring_alignment)
	if aligned == u64(0) {
		aligned = c_ring_alignment
	}
	if ptr != nil && ptr == r.last_ptr && r.last_off + aligned <= r.cap {
		r.offset = r.last_off + aligned
		return ptr
	}
	np :: __ring_alloc(r, size)
	if np != nil && ptr != nil {
		// a wrapped `np` can overlap `ptr`
		mem.memmove(np, ptr, isize(if old_size < size { old_size } else { size }))
	}
	return np
}

fn __ring_proc(user_data &void, mode mem.AllocatorMode, size u64, old_size u64, ptr &void) &void {
	r :: &Ring(user_data)
	return match mode {
		.alloc {
			__ring_alloc(r, size)
		}
		.resize {
			__ring_resize(r, ptr, old_size, size)
		}
		.free {
			nil
		}
		.reset {
			r.reset()
			nil
		}
	}
}

// allocator returns the `mem.Allocator` that hands out `r`'s memory.
pub fn (r &Ring) allocator() mem.Allocator {
	return mem.make_allocator(on_alloc: __ring_proc, user_data: &void(r), label: 'w-ring')
}
