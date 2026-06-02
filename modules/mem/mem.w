// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
libc :: $system_library 'libc'

// c_malloc is the raw libc `malloc`.
fn c_malloc(size usize) &void $foreign libc 'malloc'

// c_calloc is the raw libc `calloc` (allocates `num * size` zero-initialized bytes).
// C signature: `void *calloc(size_t num, size_t size);`
fn c_calloc(num usize, size usize) &void $foreign libc 'calloc'

// c_realloc is the raw libc `realloc`.
fn c_realloc(ptr &void, size usize) &void $foreign libc 'realloc'

// c_free is the raw libc `free`.
fn c_free(ptr &void) $foreign libc 'free'

// c_memcpy is the raw libc `memcpy`.
// C signature: `void *memcpy(void dest, const void src, size_t n);`
fn c_memcpy(dest &void, src &void, n isize) &void $foreign libc 'memcpy'

// c_memmove is the raw libc `memmove`.
// C signature: `void *memmove(void dest, const void src, size_t n);`
fn c_memmove(dest &void, src &void, n isize) &void $foreign libc 'memmove'

// c_memset fills the first `n` bytes of `dest` with the byte value `c` (libc `memset`).
// C signature: `void *memset(void *dest, int c, size_t n);`
fn c_memset(dest &void, c int, n isize) &void $foreign libc 'memset'

// c_memcmp returns <0, 0, or >0 depending on byte-wise compare of `a` vs `b` (libc `memcmp`).
// C signature: `int memcmp(const void *a, const void *b, size_t n);`
fn c_memcmp(a &void, b &void, n isize) int $foreign libc 'memcmp'

// NOTE: no_v_gc_shim is sat either via user `-d ...` OR implicitly if V is compiled with `-gc none` ...
// TODO: Part of the ongoing process to get out of GC hell...
$if !@d.no_v_gc_shim {
  // TODO: encapsulate this under two `alloc`/`dealloc` functions, malloc et. al. should be private to `mem`.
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
}

// AllocatorFn is the callback signature for a `context.allocator`.
//
// `mode`  .alloc, .free, .resize
// `size`  allocation size. Ignored for .free
// `ptr`   pointer being freed/resized. Ignored for .alloc
// `user_data` is the (optional) `&void` supplied via `mem.make_allocator(...)`
//
// TODO: FIX THIS. IMPORTANT: an AllocatorFn must NOT call `mem.alloc/free/resize` inside its own body.
// (Will cause a stack overflow). Use the raw libc shims `mem.c_malloc/c_free/c_realloc`
alias AllocatorFn = fn (user_data &void, mode AllocatorMode, size u64, ptr &void) &void

@[params]
struct Allocator {
  on_alloc AllocatorFn
  user_data &void
}

// default_allocator_proc is `AllocatorFn` for the default allocator callback.
fn default_allocator_proc(user_data &void, mode AllocatorMode, size u64, ptr &void) &void {
  // TODO: fix and use match here:
  if mode == AllocatorMode.alloc {
    return gc_malloc(usize(size))
  } else if mode == AllocatorMode.resize {
    return gc_realloc(ptr, usize(size))
  }
  // .free
  gc_free(ptr)
  return nil
}

// default_allocator returns the default `Allocator`.
fn default_allocator() Allocator {
  return Allocator{
    on_alloc:  default_allocator_proc
    user_data: nil
  }
}

// make_allocator constructs an Allocator from a `proc` and `user_data`.
fn make_allocator(proc AllocatorFn, user_data &void) Allocator {
  return Allocator{
    on_alloc:  proc
    user_data: user_data
  }
}

// alloc_with allocates `size` bytes via an explicit `allocator` value.
fn alloc_with(allocator Allocator, size u64) &void {
  if allocator.on_alloc == nil {
    // TODO: should be an error?
    return gc_malloc(usize(size))
  }
  return allocator.on_alloc(allocator.user_data, AllocatorMode.alloc, size, nil)
}

// free_with releases `ptr` via an explicit `allocator` value.
fn free_with(allocator Allocator, ptr &void) {
  if allocator.on_alloc == nil {
    // TODO: should be an error?
    gc_free(ptr)
    return
  }
  allocator.on_alloc(allocator.user_data, AllocatorMode.free, 0, ptr)
}

// resize_with resizes `ptr` to `size` bytes via an explicit `allocator` value.
fn resize_with(allocator Allocator, ptr &void, size u64) &void {
  if allocator.on_alloc == nil {
    // TODO: should be an error?
    return gc_realloc(ptr, usize(size))
  }
  return allocator.on_alloc(allocator.user_data, AllocatorMode.resize, size, ptr)
}

// alloc allocates `size` bytes via `context.allocator`.
fn alloc(size u64) &void {
  if context.allocator.on_alloc == nil {
    // TODO: should be an error?
    return gc_malloc(usize(size))
  }
  return context.allocator.on_alloc(context.allocator.user_data, AllocatorMode.alloc, size, nil)
}

// free releases `ptr` via `context.allocator`.
fn free(ptr &void) {
  if context.allocator.on_alloc == nil {
    // TODO: should be an error?
    gc_free(ptr)
    return
  }
  context.allocator.on_alloc(context.allocator.user_data, AllocatorMode.free, 0, ptr)
}

// resize re-sizes `ptr` to `size` bytes via `context.allocator`.
fn resize(ptr &void, size u64) &void {
  if context.allocator.on_alloc == nil {
    // TODO: should be an error?
    return gc_realloc(ptr, usize(size))
  }
  return context.allocator.on_alloc(context.allocator.user_data, AllocatorMode.resize, size, ptr)
}
