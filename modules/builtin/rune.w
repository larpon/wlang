// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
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
