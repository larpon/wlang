// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// Builder is an u8 array byte buffer used to build W strings more effectively (e.g. without repeated allocation)
alias Builder = []u8

// new_builder returns an empty `Builder`.
// TODO: 1. `cap` is currently ignored it should be handed to `__new_array` when the W parser can do `[]u8{cap: ...}`)
// TODO: 2. As static method `Builder.new(...)`
// TODO: 3. Pass allocator
fn new_builder(cap int, allocator mem.Allocator) Builder {
  out :Builder: []u8{/*allocator: allocator*/}
  return out
}

// TODO: like handy some day: fn Builder.from_u8_array(...)

// write_byte writes a single byte to the string/bytes that is getting built.
fn (b &Builder) write_byte(c u8) {
  b << c
}

// write_string writes the bytes of `s` to the builder using `memcpy`.
fn (b &Builder) write_string(s string) {
  if s.len == 0 {
    return
  }
  // TODO: expose (port from V?) a low-level "extend by N" helper on `array` to avoid touching fields here...
  required := b.len + int(s.len)
  for b.cap < required {
    new_cap := if b.cap > 0 { b.cap * 2 } else { 2 }
    new_data := b.allocator.alloc(u64(new_cap) * u64(b.elem_size))
    if b.data != nil {
      mem.memcpy(new_data, b.data, isize(b.len) * isize(b.elem_size))
      b.allocator.free(b.data)
    }
    b.data = new_data
    b.cap = new_cap
  }
  mem.memcpy(b.data + b.len * b.elem_size, s.str, isize(s.len))
  b.len = required
}

// write_rune writes the `rune` `r` to the string/bytes that is getting built.
// TODO: UTF-8 support, only ASCII range is currently supported.
fn (b &Builder) write_rune(r rune) {
  b << u8(r)
}

// copy returns a copy of the builder's bytes (via `allocator`) as a NULL terminated W string.
// NOTE: The returned string is independent of `b`
fn (b Builder) copy(allocator mem.Allocator) string {
  // TODO: find a nice `if allocator { ... } else { context.allocator ... }` scheme, apply everywhere...
  new_str := allocator.alloc(u64(b.len + 1))
  if b.len > 0 {
    mem.memcpy(new_str, b.data, isize(b.len))
  }
  new_str[b.len] = 0
  return string{str: new_str, len: u32(b.len)}
}
