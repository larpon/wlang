// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

libc :: $system_library 'libc'

fn sleep(seconds u32) u32 $foreign libc

fn exit(status int) $foreign libc

// fn puts(s &char) int $foreign libc

alias rune = u32

// length_in_bytes returns the number of bytes needed to store the code point.
// length_in_bytes returns `-1` if the data is not a valid code point.
fn (c rune) length_in_bytes() i8 {
  code :: u32(c)
  if code <= 0x7F {
    return 1
  } else if code <= 0x7FF {
    return 2
  } else if 0xD800 <= code && code <= 0xDFFF {
    // between min and max for surrogates
    return -1
  } else if code <= 0xFFFF {
    return 3
  } else if code <= 0x10FFFF {
    // 0x10FFFF is the maximum valid unicode code point
    return 4
  }
  return -1
}

fn (b bool) str() string {
  if b {
    return 'true'
  }
  return 'false'
}

// enum AllocatorMode {
//   alloc
//   free
//   resize
// }
//
// alias AllocatorFn = fn (user_data &void, mode AllocatorMode, size u64, ptr &void) &void
//
// struct Allocator {
//   on_alloc AllocatorFn
//   user_data &void
// }

struct context {
  user_index int = 0
  user_data  &void = nil
  // allocator Allocator
}

fn (c context) test_method() int {
  return c.user_index + 1
}

$load './string.w'
$load './array.w'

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
// TODO: /end
