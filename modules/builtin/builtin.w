// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

libc :: $system_library 'libc'

fn sleep(seconds u32) u32 $foreign libc

fn exit(status int) $foreign libc

// fn puts(s &char) int $foreign libc

// TODO: some of this is only here to test the functionality of `include_builtin`.
// At some point these can be removed (and tests adjusted) when builtin evolves
// Currently we test:
// * `$import x` works and can be called inside `builtin`
// * defined `builtin` functions work and can be called without a module prefix
// * structs defined in `builtin` works
// * struct methods can be called in- and outside `builtin`
fn alloc(size usize) &void {
	return mem.malloc(size)
}

fn dealloc(ptr &void) {
	mem.free(ptr)
}

struct Context {
  user_index int = 0
  user_data  &void = nil
}

fn (c Context) test_method() int {
  return c.user_index + 1
}

struct Pop {
  gg u8 = 1
}

fn (p Pop) increase() {
  p.gg++
}
