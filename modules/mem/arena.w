// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
c_arena_alignment :u64: 16

$c libc {
	#include <stdatomic.h>
	#include <stdint.h>
	#define w_mem_atomic_exchange_ptr(x, y) ((void*)atomic_exchange_explicit((_Atomic(uintptr_t)*)(x), (uintptr_t)(y), memory_order_seq_cst))
}

fn c_atomic_exchange_ptr(x &void, y &void) &void $foreign libc 'w_mem_atomic_exchange_ptr'

pub struct Arena {
	base            &void
	offset          u64
	cap             u64
	last_off        u64
	last_ptr        &void
	user_data       &void
	label           string
	arena_allocator Allocator
	grow            bool // TODO: add different grow patterns so it is not always just double up...
}

@[inline]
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

fn __arena_old_size(ar &Arena, ptr &void, lazy bool) u64 {
	if ptr == nil || ar.base == nil {
		return 0
	}
	at := usize(ptr)
	end := usize(ar.base) + usize(ar.offset)
	if at >= usize(ar.base) && at < end {
		return u64(end - at)
	}
	if !lazy {
		return 0
	}
	block := &void(usize(*(&u64(ar.base))))
	for block != nil {
		block_end := usize(block) + usize(*(&u64(block + 8)))
		if at >= usize(block) && at < block_end {
			return u64(block_end - at)
		}
		block = &void(usize(*(&u64(block))))
	}
	return 0
}

// __arena_copy copies contents of `ptr` (at most `old_size` bytes) to new block `np`.
fn __arena_copy(np &void, ptr &void, old_size u64, size u64) {
	if np == nil || old_size == 0 {
		return
	}
	n := if old_size < size { old_size } else { size }
	memcpy(np, ptr, isize(n))
}

// __arena_resize resizes the arena `ar`.
fn __arena_resize(ar &Arena, ptr &void, size u64, lazy bool) &void {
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
	old_size := __arena_old_size(ar, ptr, lazy)
	np :: __arena_alloc(ar, size)
	__arena_copy(np, ptr, old_size, size)
	return np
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
	p :: __arena_resize(ar, ptr, size, false)
	if p == nil {
		__arena_oom(ar, size)
	}
	return p
}

fn __arena_proc(user_data &void, mode AllocatorMode, size u64, ptr &void) &void {
	ar := &Arena(user_data)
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
	cap       u64 = 65536 // size of the buffer
	grow      bool
	allocator Allocator // defaults to `default_allocator()`
	user_data &void
	label     string = 'w-arena'
}

// make_arena returns an arena with a `config.cap` sized buffer allocated via `config.allocator`.
pub fn make_arena(config ArenaConfig) Arena {
	arena_allocator :Allocator: __pick_allocator(config.allocator, default_allocator())
	buf := &void(nil)
	if !config.grow {
		buf = arena_allocator.alloc(config.cap)
	}
	return Arena{
		base:            buf
		offset:          0
		cap:             config.cap
		last_off:        0
		last_ptr:        nil
		user_data:       config.user_data
		label:           config.label
		arena_allocator: arena_allocator
		grow:            config.grow
	}
}

pub fn (ar &Arena) allocator() Allocator {
	if ar.grow {
		return ar.allocator_with(__lazy_arena_proc)
	}
	return ar.allocator_with(__arena_proc)
}

fn (ar &Arena) allocator_with(proc AllocatorFn) Allocator {
	$if @d.trace_allocators {
		return Allocator{
			label:     ar.label
			on_alloc:  proc
			user_data: ar
		}
	} $else {
		return Allocator{
			on_alloc:  proc
			user_data: ar
		}
	}
}

pub fn (ar &Arena) reset() {
	if ar.grow && ar.base != nil {
		__lazy_arena_free_chain(ar)
		ar.offset = c_arena_alignment
		ar.last_off = c_arena_alignment
		ar.last_ptr = nil
		return
	}
	ar.offset = 0
	ar.last_off = 0
	ar.last_ptr = nil
}

pub fn (ar &Arena) free() {
	if ar.grow {
		// allocate on first use
		if ar.base != nil {
			__lazy_arena_free_chain(ar)
			ar.arena_allocator.free(ar.base)
		}
		ar.base = nil
		ar.offset = 0
		ar.last_off = 0
		ar.last_ptr = nil
		return
	}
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
// `base` is `nil` until first use. NOTE: should only be used by `__lazy_arena_proc`
@[w_allocator_bootstrap]
fn __new_lazy_arena(label string, cap u64) &Arena {
	// `Arena` struct outlives this call, so it is currently heap allocated and not a local.
	// We allocate 128 bytes for the 8-field `Arena` struct (at most 104 bytes).
	// TODO: Needs to be fixed maybe we can return it on the stack now?
	// TODO: using a literal here avoids `$sizeof`, which recurses when evaluated while the `mem`
	// module itself compiles...
	ar := &Arena(malloc(usize(128)))
	ar.base = nil
	ar.offset = 0
	ar.cap = cap
	ar.last_off = 0
	ar.last_ptr = nil
	ar.user_data = nil
	ar.label = label
	ar.arena_allocator = Allocator{}
	ar.grow = true
	return ar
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
		if ar.arena_allocator.on_alloc == nil {
			ar.arena_allocator = default_allocator()
		}
		ar.base = ar.arena_allocator.alloc(ar.cap)
		prev := &u64(ar.base)
		*prev = u64(0)
		block_cap := &u64(ar.base + 8)
		*block_cap = ar.cap
		ar.offset = c_arena_alignment
		ar.last_off = c_arena_alignment
		ar.last_ptr = nil
	}
}

fn __lazy_arena_grow(ar &Arena, need u64) {
	block := ar.cap
	if __align_up(need, c_arena_alignment) + c_arena_alignment > block {
		block = __align_up(need, c_arena_alignment) + c_arena_alignment
	}
	nb :: ar.arena_allocator.alloc(block)
	prev := &u64(nb)
	*prev = u64(usize(ar.base))
	block_cap := &u64(nb + 8)
	*block_cap = block
	ar.base = nb
	ar.cap = block
	ar.offset = c_arena_alignment
	ar.last_off = c_arena_alignment
	ar.last_ptr = nil
}

fn __lazy_arena_free_chain(ar &Arena) {
	prev_slot := &u64(ar.base)
	base := &void(usize(*prev_slot))
	*prev_slot = u64(0)
	for base != nil {
		next :: &void(usize(*(&u64(base))))
		ar.arena_allocator.free(base)
		base = next
	}
}

fn __lazy_arena_proc(user_data &void, mode AllocatorMode, size u64, ptr &void) &void {
	ar := &Arena(user_data)
	match mode {
		.alloc {
			__lazy_arena_ensure(ar)
			p :: __arena_alloc(ar, size)
			if p == nil {
				__lazy_arena_grow(ar, size)
				return __arena_alloc(ar, size)
			}
			return p
		}
		.resize {
			__lazy_arena_ensure(ar)
			p :: __arena_resize(ar, ptr, size, true)
			if p != nil {
				return p
			}
			old_size := __arena_old_size(ar, ptr, true)
			__lazy_arena_grow(ar, size)
			np :: __arena_alloc(ar, size)
			__arena_copy(np, ptr, old_size, size)
			return np
		}
		.reset {
			if ar.base == nil {
				return nil
			}
			__lazy_arena_free_chain(ar)
			ar.offset = c_arena_alignment
			ar.last_off = c_arena_alignment
			ar.last_ptr = nil
		}
		.free {
			// a no-op, reclaim arena via `reset`
		}
	}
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

$if @backend.c {
	// NOTE: currently C backend is the only backend to run `spawn`ed calls in real OS threads.
	// This is a hack-ish solution for keeping track of temp/error arenas in threads

	// __thread_arena_blocks is a chain of blocks of finished thread arenas, freed by `__free_lazy_arena`
	__thread_arena_blocks := &void(nil)

	// __thread_arena returns a new lazy arena for a spawned thread if `a` is a default lazy arena, else `a`
	fn __thread_arena(a Allocator) Allocator {
		if a.on_alloc != __lazy_arena_proc {
			return a
		}
		parent := &Arena(a.user_data)
		thread_alloc := a
		thread_alloc.user_data = __new_lazy_arena(parent.label, parent.cap)
		return thread_alloc
	}

	// __thread_arena_end moves the blocks of the thread arena `a` (from `__thread_arena`) to `__thread_arena_blocks`,
	// memory from the thread stays valid until the program returns
	fn __thread_arena_end(a Allocator) {
		if a.on_alloc != __lazy_arena_proc {
			return
		}
		ar := &Arena(a.user_data)
		if ar.base != nil {
			tail := ar.base
			for {
				prev :: &void(usize(*(&u64(tail))))
				if prev == nil {
					break
				}
				tail = prev
			}
			old :: c_atomic_exchange_ptr(&__thread_arena_blocks, ar.base)
			link := &u64(tail)
			*link = u64(usize(old))
		}
		free(&void(ar))
	}
}

// __free_lazy_arena releases the lazy arena behind `a`.
fn __free_lazy_arena(a Allocator) {
	if a.on_alloc != __lazy_arena_proc {
		return
	}
	ar := &Arena(a.user_data)
	if ar.base != nil {
		__lazy_arena_free_chain(ar)
		ar.arena_allocator.free(ar.base)
		ar.base = nil
	}
	$if @backend.c {
		blocks := c_atomic_exchange_ptr(&__thread_arena_blocks, nil)
		for blocks != nil {
			next :: &void(usize(*(&u64(blocks))))
			free(blocks)
			blocks = next
		}
	}

	// `__new_lazy_arena` allocates the `Arena` struct itself
	free(&void(ar))
}
