// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

alias rune = u32

// __rune_str returns the UTF-8 encoding of code point `c` as a `string`.
// NOTE: not a `rune` method, becuase it shadows `u32.str()` which is not allowed in W ... what to do?
fn __rune_str(c u32, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  n :: if c <= u32(0x7F) {
    1
  } else if c <= u32(0x7FF) {
    2
  } else if c <= u32(0xFFFF) {
    3
  } else {
    4
  }
  size :: n + 1
  buf := alloc.alloc(u64(size))
  if n == 1 {
    buf[0] = u8(c)
  } else if n == 2 {
    buf[0] = u8(u32(0xC0) | (c >> u32(6)))
    buf[1] = u8(u32(0x80) | (c & u32(0x3F)))
  } else if n == 3 {
    buf[0] = u8(u32(0xE0) | (c >> u32(12)))
    buf[1] = u8(u32(0x80) | ((c >> u32(6)) & u32(0x3F)))
    buf[2] = u8(u32(0x80) | (c & u32(0x3F)))
  } else {
    buf[0] = u8(u32(0xF0) | (c >> u32(18)))
    buf[1] = u8(u32(0x80) | ((c >> u32(12)) & u32(0x3F)))
    buf[2] = u8(u32(0x80) | ((c >> u32(6)) & u32(0x3F)))
    buf[3] = u8(u32(0x80) | (c & u32(0x3F)))
  }
  buf[n] = u8(0)
  return string{str: buf, len: u32(n)}
}

// length_in_bytes returns the number of bytes needed to store the code point.
// length_in_bytes returns `-1` if the data is not a valid code point.
// TODO: this has been inlined in many cases due to a method resolution bug...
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
