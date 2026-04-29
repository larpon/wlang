// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
libc :: $system_library 'libc'

fn malloc(size usize) &void $foreign libc

// C: void *calloc(size_t num, size_t size);
// calloc allocates `num * size` bytes and zero-initializes the block.
fn calloc(num usize, size usize) &void $foreign libc

fn realloc(ptr &void, size usize) &void $foreign libc

fn free(ptr &void) $foreign libc

// C: void *memcpy(void dest, const void src, size_t n);
fn memcpy(dest &void, src &void, n isize) &void $foreign libc

// C: void *memmove(void dest, const void src, size_t n);
fn memmove(dest &void, src &void, n isize) &void $foreign libc

// C: void *memset(void *dest, int c, size_t n);
// memset fills the first `n` bytes of `dest` with the byte value `c`.
fn memset(dest &void, c int, n isize) &void $foreign libc

// C: int memcmp(const void *a, const void *b, size_t n);
// memcmp returns <0, 0, or >0 if `a` is less than, equal to, or greater than `b`.
fn memcmp(a &void, b &void, n isize) int $foreign libc

