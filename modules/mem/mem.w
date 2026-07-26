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
pub fn malloc(size usize) &void {
	return c_malloc(size)
}

// calloc allocates `num * size` (zero initialized) bytes.
pub fn calloc(num usize, size usize) &void {
	return c_calloc(num, size)
}

// free releases memory returned by `malloc`/`realloc`.
pub fn free(ptr &void) {
	c_free(ptr)
}

// realloc grows/shrinks `ptr` to `size` bytes.
pub fn realloc(ptr &void, size usize) &void {
	return c_realloc(ptr, size)
}

// c_memcpy is the raw libc `memcpy`.
// C signature: `void *memcpy(void dest, const void src, size_t n);`
fn c_memcpy(dest &void, src &void, n isize) &void $foreign libc 'memcpy'

pub fn memcpy(dest &void, src &void, n isize) &void {
	return c_memcpy(dest, src, n)
}

// c_memmove is the raw libc `memmove`.
// C signature: `void *memmove(void dest, const void src, size_t n);`
fn c_memmove(dest &void, src &void, n isize) &void $foreign libc 'memmove'

pub fn memmove(dest &void, src &void, n isize) &void {
	return c_memmove(dest, src, n)
}

// c_memset fills the first `n` bytes of `dest` with the byte value `c` (libc `memset`).
// C signature: `void *memset(void *dest, int c, size_t n);`
fn c_memset(dest &void, c int, n isize) &void $foreign libc 'memset'

pub fn memset(dest &void, c int, n isize) &void {
	return c_memset(dest, c, n)
}

// c_memcmp returns <0, 0, or >0 depending on byte-wise compare of `a` vs `b` (libc `memcmp`).
// C signature: `int memcmp(const void *a, const void *b, size_t n);`
fn c_memcmp(a &void, b &void, n isize) int $foreign libc 'memcmp'

pub fn memcmp(a &void, b &void, n isize) int {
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

pub enum AllocatorMode {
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
pub alias AllocatorFn = fn (user_data &void, mode AllocatorMode, size u64, ptr &void) &void

$if @d.trace_allocators {
	@[params]
	pub struct Allocator {
		label     string = 'w-unknown'
		on_alloc  AllocatorFn
		user_data &void
	}
} $else {
	@[params]
	pub struct Allocator {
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
pub fn default_allocator() Allocator {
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
pub struct AllocatorConfig {
	on_alloc  AllocatorFn
	user_data &void
	label     string = 'w-custom'
}

// TODO: make it Allocator.make() instead ...
// make_allocator constructs an Allocator from `cfg`.
pub fn make_allocator(cfg AllocatorConfig) Allocator {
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
pub fn (a Allocator) alloc(size u64) &void {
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
pub fn (a Allocator) free(ptr &void) {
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
pub fn (a Allocator) resize(ptr &void, size u64) &void {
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

pub fn (a Allocator) reset() {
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

// new heap allocates `T` (via `a` or `context.@allocator`) and returns the pointer to it.
// NOTE: type `T` is passed explicitly.
// For example:
//  `p := mem.new.<Point>()`
//  `n := mem.new.<int>(arena.allocator())`
pub fn new(a Allocator) &$T {
	return &T{@allocator: a}
}

// clone heap allocates `T` (via `a` or `context.@allocator`), copies `v` into it and returns the pointer to it.
// For example:
//  `p := mem.clone(42)`
//  `q := mem.clone(Point{x: 1, y: 2}, arena.allocator())`
pub fn clone(v $T, a Allocator) &$T
$modify {
	ti := $typeof(T)
	if ti.name.starts_with('&') {
		$error('mem.clone: `T` must not be a reference type, cloning a reference copies the pointer, not the value it points to')
		return false
	}
	return true
} {
	p := &T{@allocator: a}
	*p = v
	return p
}

$load './arena.w'
