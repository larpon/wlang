// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
c_arena_alignment :u64: 16

struct Arena {
	base      &void
	offset    u64
	cap       u64
	last_off  u64
	last_ptr  &void
	user_data &void
	label     string
}

fn __align_up(n u64, a u64) u64 {
	return (n + a - 1) & ~(a - 1)
}

fn __arena_alloc(ar &Arena, size u64) &void {
	aligned :: __align_up(size, c_arena_alignment)
	if aligned < size || aligned > ar.cap - ar.offset {
		return nil
	}
	p :: ar.base + isize(ar.offset)
	ar.last_off = ar.offset
	ar.last_ptr = p
	ar.offset = ar.offset + aligned
	return p
}

// NOTE: contents are preserved only when `ptr` is the most recent allocation
fn __arena_resize(ar &Arena, ptr &void, size u64) &void {
	aligned :: __align_up(size, c_arena_alignment)
	if ptr != nil && ptr == ar.last_ptr {
		if aligned < size || aligned > ar.cap - ar.last_off {
			return nil
		}
		ar.offset = ar.last_off + aligned
		return ptr
	}
	return __arena_alloc(ar, size)
}

fn __arena_oom(ar &Arena, size u64) {
	da :: default_allocator()
	msg := __str_concat('arena out of memory: ', ar.label, da)
	msg = __str_concat(msg, ' failed to allocate ', da)
	msg = __str_concat(msg, size.str(da), da)
	msg = __str_concat(msg, ' bytes', da)
	panic(msg)
}

fn __arena_alloc_or_panic(ar &Arena, size u64) &void {
	// An allocation size of 0 (zero) should not result in the current address because next allocation then return the same address
	if size == 0 {
		return nil
	}
	p :: __arena_alloc(ar, size)
	if p == nil {
		__arena_oom(ar, size)
	}
	return p
}

fn __arena_resize_or_panic(ar &Arena, ptr &void, size u64) &void {
	// return `nil` as `realloc(p, 0)`
	if size == 0 {
		return nil
	}
	p :: __arena_resize(ar, ptr, size)
	if p == nil {
		__arena_oom(ar, size)
	}
	return p
}

fn __arena_proc(user_data &void, mode AllocatorMode, size u64, ptr &void) &void {
	ar :: &Arena(user_data)
	return match mode {
		.alloc {
			__arena_alloc_or_panic(ar, size)
		}
		.resize {
			__arena_resize_or_panic(ar, ptr, size)
		}
		.free {
			// Individual frees are no-ops. Reclaim via `reset` or `free`
			nil
		}
		.reset {
			ar.offset = 0
			ar.last_off = 0
			ar.last_ptr = nil
			nil
		}
	}
}

@[params]
struct ArenaConfig {
	alloc_fn  fn (usize) &void = malloc
	user_data &void
	label     string = 'w-arena'
}

// make_arena allocates a `cap` sized arena buffer via `cfg.alloc_fn`.
fn make_arena(cap u64, cfg ArenaConfig) Arena {
	buf := cfg.alloc_fn(usize(cap))
	return Arena{
		base:      buf
		offset:    0
		cap:       cap
		last_off:  0
		last_ptr:  nil
		user_data: cfg.user_data
		label:     cfg.label
	}
}

fn (ar &Arena) allocator() Allocator {
	$if @d.trace_allocators {
		return Allocator{
			label:     ar.label
			on_alloc:  __arena_proc
			user_data: ar
		}
	} $else {
		return Allocator{
			on_alloc:  __arena_proc
			user_data: ar
		}
	}
}

fn (ar &Arena) reset() {
	ar.offset = 0
	ar.last_off = 0
	ar.last_ptr = nil
}

fn (ar &Arena) free() {
	if ar.base != nil {
		c_free(ar.base)
		ar.base = nil
		ar.offset = 0
		ar.cap = 0
		ar.last_off = 0
		ar.last_ptr = nil
	} else {
		// TODO: printing of Arena struct itself does not currently work because of `.str()` missing/not generated in CAT...
		panic(__str_concat('double free of Arena: ', ptr_str(ar), context.@allocator))
	}
}

c_temp_arena_cap :u64: 1048576 // 1 MiB

fn new_temp_arena() &Arena {
	$if @backend.c {
		// 96 is a fixed upper bound on the 7-field `Arena` struct (at most 64 bytes)
		// TODO: using a literal here avoids `$sizeof`, which recurses when evaluated while the `mem` module itself compiles...
		ar :: &Arena(malloc(usize(96)))
		ar.base = nil
		ar.offset = 0
		ar.cap = 0
		ar.last_off = 0
		ar.last_ptr = nil
		ar.user_data = nil
		ar.label = 'w-temp-arena'
		return ar
	} $else {
		ar :: &Arena{
			base:      nil
			offset:    0
			cap:       0
			last_off:  0
			last_ptr:  nil
			user_data: nil
			label:     'w-temp-arena'
		}
		return ar
	}
}

fn __temp_arena_ensure(ar &Arena) {
	if ar.base == nil {
		ar.base = c_malloc(usize(c_temp_arena_cap))
		ar.cap = c_temp_arena_cap
	}
}

fn __temp_allocator_proc(user_data &void, mode AllocatorMode, size u64, ptr &void) &void {
	ar :: &Arena(user_data)
	__temp_arena_ensure(ar)
	// TODO: use `match` ...
	if mode == AllocatorMode.alloc {
		p :: __arena_alloc(ar, size)
		if p == nil {
			return c_malloc(usize(size))
		}
		return p
	}
	if mode == AllocatorMode.resize {
		p :: __arena_resize(ar, ptr, size)
		if p == nil {
			return c_realloc(ptr, usize(size))
		}
		return p
	}
	if mode == AllocatorMode.reset {
		ar.offset = 0
		ar.last_off = 0
		ar.last_ptr = nil
		return nil
	}
	// .free is a no-op; reclaim the whole arena via `reset`.
	return nil
}

fn default_temp_allocator() Allocator {
	ar :: new_temp_arena()
	$if @d.trace_allocators {
		return Allocator{
			label:     'w-default-temp-arena'
			on_alloc:  __temp_allocator_proc
			user_data: ar
		}
	} $else {
		return Allocator{
			on_alloc:  __temp_allocator_proc
			user_data: ar
		}
	}
}
