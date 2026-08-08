// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
c_arena_alignment :u64: 16

pub struct Arena {
	base            &void
	offset          u64
	cap             u64
	last_off        u64
	last_ptr        &void
	user_data       &void
	label           string
	arena_allocator Allocator
}

fn __align_up(n u64, a u64) u64 {
	return (n + a - 1) & ~(a - 1)
}

fn __arena_alloc(ar &Arena, size u64) &void {
	// A zero allocation still advances so all allocations has unique addresses (like `malloc(0)`)
	aligned := __align_up(size, c_arena_alignment)
	if aligned == 0 {
		aligned = c_arena_alignment
	}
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
	aligned := __align_up(size, c_arena_alignment)
	if aligned == 0 {
		aligned = c_arena_alignment
	}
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
	msg := join('arena out of memory: ', ar.label, da)
	msg = join(msg, ' failed to allocate ', da)
	msg = join(msg, size.str(da), da)
	msg = join(msg, ' bytes', da)
	panic(msg)
}

fn __arena_alloc_or_panic(ar &Arena, size u64) &void {
	p :: __arena_alloc(ar, size)
	if p == nil {
		__arena_oom(ar, size)
	}
	return p
}

fn __arena_resize_or_panic(ar &Arena, ptr &void, size u64) &void {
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
pub struct ArenaConfig {
	allocator Allocator // backs the arena buffer, defaults to `default_allocator()`
	user_data &void
	label     string = 'w-arena'
}

// make_arena allocates a `cap` sized arena buffer via `config.allocator`.
pub fn make_arena(cap u64, config ArenaConfig) Arena {
	arena_allocator :Allocator: __pick_allocator(config.allocator, default_allocator())
	buf := arena_allocator.alloc(cap)
	return Arena{
		base:            buf
		offset:          0
		cap:             cap
		last_off:        0
		last_ptr:        nil
		user_data:       config.user_data
		label:           config.label
		arena_allocator: arena_allocator
	}
}

pub fn (ar &Arena) allocator() Allocator {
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

pub fn (ar &Arena) reset() {
	ar.offset = 0
	ar.last_off = 0
	ar.last_ptr = nil
}

pub fn (ar &Arena) free() {
	if ar.base != nil {
		ar.arena_allocator.free(ar.base)
		ar.base = nil
		ar.offset = 0
		ar.cap = 0
		ar.last_off = 0
		ar.last_ptr = nil
	} else {
		// TODO: printing of Arena struct itself does not currently work because of `.str()` missing/not generated in CAT...
		panic(join('double free of Arena: ', ptr_str(ar), context.@allocator))
	}
}

c_temp_arena_cap :u64: 1048576 // 1 MiB

c_error_arena_cap :u64: 65536 // 64 KiB

// __new_lazy_arena returns an `Arena` whose `cap` sized buffer is allocated on first use.
// Until then `base` is `nil`, so only `__lazy_arena_proc` may allocate from it.
@[w_allocator_bootstrap]
fn __new_lazy_arena(label string, cap u64) &Arena {
	$if @backend.c {
		// 128 is a fixed upper bound on the 8-field `Arena` struct (at most 104 bytes)
		// TODO: using a literal here avoids `$sizeof`, which recurses when evaluated while the `mem` module itself compiles...
		ar :: &Arena(malloc(usize(128)))
		ar.base = nil
		ar.offset = 0
		ar.cap = cap
		ar.last_off = 0
		ar.last_ptr = nil
		ar.user_data = nil
		ar.label = label
		ar.arena_allocator = Allocator{}
		return ar
	} $else {
		ar :: &Arena{
			base:      nil
			offset:    0
			cap:       cap
			last_off:  0
			last_ptr:  nil
			user_data: nil
			label:     label
		}
		return ar
	}
}

pub fn new_temp_arena() &Arena {
	return __new_lazy_arena('w-temp-arena', c_temp_arena_cap)
}

// new_error_arena returns the arena backing `context.error_allocator`.
pub fn new_error_arena() &Arena {
	return __new_lazy_arena('w-error-arena', c_error_arena_cap)
}

fn __lazy_arena_ensure(ar &Arena) {
	if ar.base == nil {
		ar.arena_allocator = default_allocator()
		ar.base = ar.arena_allocator.alloc(ar.cap)
	}
}

fn __lazy_arena_proc(user_data &void, mode AllocatorMode, size u64, ptr &void) &void {
	ar :: &Arena(user_data)
	__lazy_arena_ensure(ar)
	// TODO: use `match` ...
	if mode == AllocatorMode.alloc {
		p :: __arena_alloc(ar, size)
		if p == nil {
			return default_allocator().alloc(size)
		}
		return p
	}
	if mode == AllocatorMode.resize {
		p :: __arena_resize(ar, ptr, size)
		if p == nil {
			return default_allocator().resize(ptr, size)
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

pub fn default_temp_allocator() Allocator {
	ar :: new_temp_arena()
	$if @d.trace_allocators {
		return Allocator{
			label:     'w-default-temp-arena'
			on_alloc:  __lazy_arena_proc
			user_data: ar
		}
	} $else {
		return Allocator{
			on_alloc:  __lazy_arena_proc
			user_data: ar
		}
	}
}

pub fn default_error_allocator() Allocator {
	ar :: new_error_arena()
	$if @d.trace_allocators {
		return Allocator{
			label:     'w-default-error-arena'
			on_alloc:  __lazy_arena_proc
			user_data: ar
		}
	} $else {
		return Allocator{
			on_alloc:  __lazy_arena_proc
			user_data: ar
		}
	}
}

// __free_lazy_arena releases the lazy arena behind `a`.
fn __free_lazy_arena(a Allocator) {
	if a.on_alloc != __lazy_arena_proc {
		return
	}
	ar :: &Arena(a.user_data)
	if ar.base != nil {
		ar.arena_allocator.free(ar.base)
		ar.base = nil
	}
	$if @backend.c {
		// `__new_lazy_arena` mallocs the `Arena` struct itself on the C backend...
		free(&void(ar))
	}
}
