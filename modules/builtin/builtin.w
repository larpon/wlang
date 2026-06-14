// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

libc :: $system_library 'libc'

fn sleep(seconds u32) u32 $foreign libc

fn exit(status int) $foreign libc

// fn puts(s &char) int $foreign libc

struct context {
  user_index int = 0
  user_data  &void = nil
  allocator mem.Allocator = mem.default_allocator()
}

fn (c context) test_method() int {
  return c.user_index + 1
}

fn __pick_allocator(a mem.Allocator, b mem.Allocator) mem.Allocator {
  return if a.on_alloc != nil { a } else { b }
}

$load './bool.w'
$load './rune.w'
$load './string.w'
$load './array.w'
$load './map.w'

// TODO: implement to replace PrintStmt
// fn print(msg string) {}
// fn println(msg string) {}
// fn eprint(msg string) {}
// fn eprintln(msg string) {}

fn panic(msg string) {
  eprintln('--- W panic ---')
  eprintln(msg)
  exit(1)
}
