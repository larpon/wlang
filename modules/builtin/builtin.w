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

// IError builtin error value `err` inside an `or { }`
struct IError {
  code    int
  message string
}

fn (e IError) msg() string {
  return e.message
}

@[params]
struct IErrorExtra {
  code int
}

// error builds an `IError` for, for example: `or { return error('boom') }` or `or { return error('oops', code: 3) }`.
fn error(message string, e IErrorExtra) IError {
  return IError{code: e.code, message: message}
}

fn __pick_allocator(a mem.Allocator, b mem.Allocator) mem.Allocator {
  return if a.on_alloc != nil { a } else { b }
}

$load './bool.w'
$load './int.w'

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

// arguments returns the command-line arguments passed to the program.
fn arguments() []string {
  res := []string{}
  $if @d.__w_args {
    raw :string: @d.__w_args
    start := 0
    i := 0
    for i < int(raw.len) {
      if raw.str[i] == u8(10) {
        res << raw.substr(start, i)
        start = i + 1
      }
      i = i + 1
    }
    res << raw.substr(start, i)
  }
  return res
}
