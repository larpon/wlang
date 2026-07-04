// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
libc :: $system_library 'libc'
$c libc {
	$flag .ld -lc
}

// TODO: make all these C funcs private (expose as W wrappers):

// c_malloc is the raw libc `malloc`.
fn c_malloc(size usize) &void $foreign libc 'malloc'

// c_calloc is the raw libc `calloc` (allocates `num * size` zero-initialized bytes).
// C signature: `void *calloc(size_t num, size_t size);`
fn c_calloc(num usize, size usize) &void $foreign libc 'calloc'

// c_realloc is the raw libc `realloc`.
fn c_realloc(ptr &void, size usize) &void $foreign libc 'realloc'

// c_free is the raw libc `free`.
fn c_free(ptr &void) $foreign libc 'free'

// malloc allocates `size` (uninitialized) bytes.
fn malloc(size usize) &void {
	return c_malloc(size)
}

// calloc allocates `num * size` (zero initialized) bytes.
fn calloc(num usize, size usize) &void {
	return c_calloc(num, size)
}

// free releases memory returned by `malloc`/`realloc`.
fn free(ptr &void) {
	c_free(ptr)
}

// realloc grows/shrinks `ptr` to `size` bytes.
fn realloc(ptr &void, size usize) &void {
	return c_realloc(ptr, size)
}

// c_memcpy is the raw libc `memcpy`.
// C signature: `void *memcpy(void dest, const void src, size_t n);`
fn c_memcpy(dest &void, src &void, n isize) &void $foreign libc 'memcpy'

fn memcpy(dest &void, src &void, n isize) &void {
	return c_memcpy(dest, src, n)
}

// c_memmove is the raw libc `memmove`.
// C signature: `void *memmove(void dest, const void src, size_t n);`
fn c_memmove(dest &void, src &void, n isize) &void $foreign libc 'memmove'

fn memmove(dest &void, src &void, n isize) &void {
	return c_memmove(dest, src, n)
}

// c_memset fills the first `n` bytes of `dest` with the byte value `c` (libc `memset`).
// C signature: `void *memset(void *dest, int c, size_t n);`
fn c_memset(dest &void, c int, n isize) &void $foreign libc 'memset'

fn memset(dest &void, c int, n isize) &void {
	return c_memset(dest, c, n)
}

// c_memcmp returns <0, 0, or >0 depending on byte-wise compare of `a` vs `b` (libc `memcmp`).
// C signature: `int memcmp(const void *a, const void *b, size_t n);`
fn c_memcmp(a &void, b &void, n isize) int $foreign libc 'memcmp'

fn memcmp(a &void, b &void, n isize) int {
	return c_memcmp(a, b, n)
}

// NOTE: no_v_gc_shim is sat either via user `-d ...` OR implicitly if V is compiled with `-gc none` ...
// TODO: Part of the ongoing process to get out of GC hell...
$if !@d.no_v_gc_shim {
	// TODO: figure out all this memory/allocator mess, (c_)malloc et. al. should be private to `mem`.
	// gc_malloc / gc_calloc / gc_realloc / gc_free are GC-aware allocator stubs used in FFI.
	fn gc_malloc(size usize) &void $foreign libc '__w_gc_malloc'

	fn gc_calloc(num usize, size usize) &void $foreign libc '__w_gc_calloc'

	fn gc_realloc(ptr &void, size usize) &void $foreign libc '__w_gc_realloc'

	fn gc_free(ptr &void) $foreign libc '__w_gc_free'
} $else {
	fn gc_malloc(size usize) &void $foreign libc 'malloc'

	fn gc_calloc(num usize, size usize) &void $foreign libc 'calloc'

	fn gc_realloc(ptr &void, size usize) &void $foreign libc 'realloc'

	fn gc_free(ptr &void) $foreign libc 'free'
}

enum AllocatorMode {
	alloc
	free
	resize
	reset // TODO: for arena rewind, it it feasible? Take `free == nil` to do the same?
}

// AllocatorFn is the callback signature for a `context.@allocator`.
//
// `mode`  .alloc, .free, .resize
// `size`  allocation size. Ignored for .free
// `ptr`   pointer being freed/resized. Ignored for .alloc
// `user_data` is the (optional) `&void` supplied via `mem.make_allocator(...)`
//
// TODO: FIX THIS. IMPORTANT: an AllocatorFn must NOT call `context.@allocator.alloc/free/resize` inside its own body.
// (Will cause a stack overflow). Use `mem.malloc/mem.free/mem.realloc`
alias AllocatorFn = fn (user_data &void, mode AllocatorMode, size u64, ptr &void) &void

$if @d.trace_allocators {
	@[params]
	struct Allocator {
		label     string = 'w-unknown'
		on_alloc  AllocatorFn
		user_data &void
	}
} $else {
	@[params]
	struct Allocator {
		on_alloc  AllocatorFn
		user_data &void
	}
}

// __default_allocator_proc is `AllocatorFn` for the default allocator callback.
fn __default_allocator_proc(user_data &void, mode AllocatorMode, size u64, ptr &void) &void {
	return match mode {
		.alloc {
			gc_malloc(usize(size))
		}
		.resize {
			gc_realloc(ptr, usize(size))
		}
		.free {
			gc_free(ptr)
			nil
		}
		.reset {
			nil
		}
	}
}

// default_allocator returns the default `Allocator`.
fn default_allocator() Allocator {
	$if @d.trace_allocators {
		return Allocator{
			label:     'w-default'
			on_alloc:  __default_allocator_proc
			user_data: nil
		}
	} $else {
		return Allocator{
			on_alloc:  __default_allocator_proc
			user_data: nil
		}
	}
}

// AllocatorConfig configures `make_allocator`.
@[params]
struct AllocatorConfig {
	on_alloc  AllocatorFn
	user_data &void
	label     string = 'w-custom'
}

// TODO: make it Allocator.make() instead ...
// make_allocator constructs an Allocator from `cfg`.
fn make_allocator(cfg AllocatorConfig) Allocator {
	assert cfg.on_alloc != nil
	$if @d.trace_allocators {
		return Allocator{
			label:     cfg.label
			on_alloc:  cfg.on_alloc
			user_data: cfg.user_data
		}
	} $else {
		return Allocator{
			on_alloc:  cfg.on_alloc
			user_data: cfg.user_data
		}
	}
}

// alloc allocates `size` bytes via `a`.
@[w_allocator]
fn (a Allocator) alloc(size u64) &void {
	if a.on_alloc == nil {
		$if @d.trace_allocators {
			eprint(a.label)
			eprintln(' alloc use default')
		}
		return gc_malloc(usize(size))
	}
	$if @d.trace_allocators {
		eprint(a.label)
		eprintln(' alloc use on_alloc')
	}
	return a.on_alloc(a.user_data, AllocatorMode.alloc, size, nil)
}

// free releases `ptr` via `a`.
@[w_allocator]
fn (a Allocator) free(ptr &void) {
	if a.on_alloc == nil {
		$if @d.trace_allocators {
			eprint(a.label)
			eprintln(' free use default')
		}
		gc_free(ptr)
		return
	}
	$if @d.trace_allocators {
		eprint(a.label)
		eprintln(' free use on_alloc')
	}
	a.on_alloc(a.user_data, AllocatorMode.free, 0, ptr)
}

// resize re-sizes `ptr` to `size` bytes via `a`.
@[w_allocator]
fn (a Allocator) resize(ptr &void, size u64) &void {
	if a.on_alloc == nil {
		$if @d.trace_allocators {
			eprint(a.label)
			eprintln(' resize use default')
		}
		return gc_realloc(ptr, usize(size))
	}
	$if @d.trace_allocators {
		eprint(a.label)
		eprintln(' resize use on_alloc')
	}
	return a.on_alloc(a.user_data, AllocatorMode.resize, size, ptr)
}

fn (a Allocator) reset() {
	if a.on_alloc == nil {
		$if @d.trace_allocators {
			eprint(a.label)
			eprintln(' reset use default')
		}
		return
	}
	$if @d.trace_allocators {
		eprint(a.label)
		eprintln(' reset use on_alloc')
	}
	a.on_alloc(a.user_data, AllocatorMode.reset, 0, nil)
}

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
	if ar.offset + aligned > ar.cap {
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
		if ar.last_off + aligned > ar.cap {
			return nil
		}
		ar.offset = ar.last_off + aligned
		return ptr
	}
	return __arena_alloc(ar, size)
}

fn __arena_proc(user_data &void, mode AllocatorMode, size u64, ptr &void) &void {
	ar :: &Arena(user_data)
	return match mode {
		.alloc {
			__arena_alloc(ar, size)
		}
		.resize {
			__arena_resize(ar, ptr, size)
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
