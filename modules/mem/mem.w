// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
libc :: $system_library 'libc'

fn malloc(size usize) &void $foreign libc

fn realloc(ptr &void, size usize) &void $foreign libc

fn free(ptr &void) $foreign libc

// C: void *memcpy(void dest, const void src, size_t n);
fn memcpy(dest &void, src &void, n isize) &void $foreign libc

// C: void *memmove(void dest, const void src, size_t n);
fn memmove(dest &void, src &void, n isize) &void $foreign libc

