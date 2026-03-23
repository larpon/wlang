// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

libc :: $system_library 'libc'

fn sleep(seconds u32) u32 $foreign libc

fn exit(status int) $foreign libc

// fn puts(s &char) int $foreign libc

// struct Array {
//   data      &void = nil
//   len       int   = 0
//   cap       int   = 0
//   elem_size int   = 0
// }
//
// fn __new_array(mylen int, cap int, elem_size int) Array {
//   return Array{
//     data:      mem.malloc(cap * elem_size)
//     len:       mylen
//     cap:       cap
//     elem_size: elem_size
//   }
// }

struct Context {
  user_index int = 0
  user_data  &void = nil
}

fn (c Context) test_method() int {
  return c.user_index + 1
}

// TODO: /start
// Do not use anything until the "/end" mark below
// some of this is only here to test the functionality of `include_builtin`.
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

struct Pop {
  gg u8 = 1
}

fn (p Pop) increase() {
  p.gg++
}
// TODO: /end
