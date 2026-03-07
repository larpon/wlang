// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

libc :: $system_library 'libc'

fn sleep(seconds u32) u32 $foreign libc

fn exit(status int) $foreign libc

// TODO: some of this is only here to test the functionality of `include_builtin`...
// Currently we test:
// * `$import x` works and can be called inside `builtin`
// * that defined `builtin` functions work and can be called without a module prefix
// * that structs defined in `builtin` works
fn alloc(size usize) &void {
	return mem.malloc(size)
}

fn dealloc(ptr &void) {
	mem.free(ptr)
}

struct Pop {
  gg u8 = 1
}

// TODO:
// fn (p Pop) increase() {
//   p.gg++
// }
