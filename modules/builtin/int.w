// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// $import strconv // for -> ./ftoa.w // TODO: blocked by massive test index shifts and leaks with `-gc none`...

// __u64_to_str builds the decimal `string` of `n` into a buffer filled from the end (port of V's `impl_i64_to_string`).
fn __u64_to_str(n u64, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  max :: 20
  buf := alloc.alloc(u64(max + 1)) // &u8
  buf[max] = 0
  index := max
  if n == 0 {
    index = index - 1
    buf[index] = u8(48) // '0'
  } else {
    m := n
    for m > u64(0) {
      index = index - 1
      buf[index] = u8(u64(48) + (m % u64(10))) // '0' + digit
      m = m / u64(10)
    }
  }
  slen := max - index
  mem.memmove(buf, buf + index, isize(slen + 1))
  return string{str: buf, len: u32(slen)}
}

// __i64_to_str builds the decimal `string` of the signed `n`, prepending `-` for negatives.
fn __i64_to_str(n i64, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  max :: 21 // 20 digits + sign
  buf := alloc.alloc(u64(max + 1)) // &u8
  buf[max] = 0
  index := max
  neg :: n < 0
  // magnitude as u64, correct even at the most-negative value
  m := if neg { u64(-(n + 1)) + u64(1) } else { u64(n) }
  if m == 0 {
    index = index - 1
    buf[index] = u8(48) // '0'
  } else {
    for m > u64(0) {
      index = index - 1
      buf[index] = u8(u64(48) + (m % u64(10))) // '0' + digit
      m = m / u64(10)
    }
  }
  if neg {
    index = index - 1
    buf[index] = u8(45) // '-'
  }
  slen := max - index
  mem.memmove(buf, buf + index, isize(slen + 1))
  return string{str: buf, len: u32(slen)}
}

// __u64_to_hex builds a zero-padded hexadecimal `string` of `nn`, `len` nibbles wide (port of V's `u64_to_hex`).
fn __u64_to_hex(nn u64, len int, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  buf := alloc.alloc(u64(len + 1)) // &u8
  buf[len] = 0
  n := nn
  i := len - 1
  for i >= 0 {
    d :: u8(n & u64(0xF))
    buf[i] = if d < u8(10) { d + u8(48) } else { d + u8(87) } // '0' / 'a' - 10
    n = n >> u64(4)
    i = i - 1
  }
  return string{str: buf, len: u32(len)}
}

// __u64_to_hex_no_leading_zeros builds a hexadecimal `string` of `nn` without leading zeros (port of V's helper).
fn __u64_to_hex_no_leading_zeros(nn u64, len int, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  buf := alloc.alloc(u64(len + 1)) // &u8
  buf[len] = 0
  n := nn
  i := len - 1
  for i >= 0 {
    d :: u8(n & u64(0xF))
    buf[i] = if d < u8(10) { d + u8(48) } else { d + u8(87) } // '0' / 'a' - 10
    n = n >> u64(4)
    if n == u64(0) {
      break
    }
    i = i - 1
  }
  res_len :: len - i
  mem.memmove(buf, buf + i, isize(res_len + 1))
  return string{str: buf, len: u32(res_len)}
}

fn ptr_str(p &void, a mem.Allocator) string {
  return __u64_to_hex_no_leading_zeros(u64(p), 16, a)
}

// str returns `f64` as `string`
fn (n f64) str(a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  buf := alloc.alloc(u64(32)) // &u8
  fmt :: '%g'
  len :: snprintf(buf, usize(32), fmt.str, n)
  return string{str: buf, len: u32(len)}

  // TODO: ftoa.w: blocked by massive test index shifts and leaks with `-gc none`...
  // bits :: f64_bits(n)
  // if bits == double_minus_zero {
  //   return '-0.0'
  // }
  // if bits == double_plus_zero {
  //   return '0.0'
  // }
  // abs_n :: f64_abs(n)
  // if abs_n >= 0.0001 && abs_n < 1.0e6 {
  //   return f64_to_str_l(n, alloc)
  // }
  // return ftoa_64(n, alloc)
}

// str returns `f32` as `string`
fn (n f32) str(a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  return f64(n).str(a)
  // TODO: ftoa.w: blocked by massive test index shifts and leaks with `-gc none`...

  // bits :: f32_bits(n)
  // if bits == single_minus_zero {
  //   return '-0.0'
  // }
  // if bits == single_plus_zero {
  //   return '0.0'
  // }
  // abs_n :: f32_abs(n)
  // if abs_n >= f32(0.0001) && abs_n < f32(1.0e6) {
  //   return f32_to_str_l(n, alloc)
  // }
  // return ftoa_32(n, alloc)
}

// str returns the hex string of the address held in `p`
fn (p &void) str(a mem.Allocator) string {
  if p == nil {
    return 'nil'
  }
  return __u64_to_hex_no_leading_zeros(u64(p), 16, a)
}

// str returns the hex string of the address held in `p`
fn (p &u8) str(a mem.Allocator) string {
  if p == nil {
    return 'nil'
  }
  return __u64_to_hex_no_leading_zeros(u64(p), 16, a)
}

// str returns the hex string of the address held in `p`
fn (p &char) str(a mem.Allocator) string {
  if p == nil {
    return 'nil'
  }
  return __u64_to_hex_no_leading_zeros(u64(p), 16, a)
}

// str returns `int` as `string`.
fn (n int) str(a mem.Allocator) string {
  return __i64_to_str(i64(n), a)
}

// str returns `i64` as `string`.
fn (n i64) str(a mem.Allocator) string {
  return __i64_to_str(n, a)
}

// str returns `i32` as `string`.
fn (n i32) str(a mem.Allocator) string {
  return __i64_to_str(i64(n), a)
}

// str returns `i16` as `string`.
fn (n i16) str(a mem.Allocator) string {
  return __i64_to_str(i64(n), a)
}

// str returns `i8` as `string`.
fn (n i8) str(a mem.Allocator) string {
  return __i64_to_str(i64(n), a)
}

// str returns `isize` as `string`.
fn (n isize) str(a mem.Allocator) string {
  return __i64_to_str(i64(n), a)
}

// str returns `u64` as `string`.
fn (n u64) str(a mem.Allocator) string {
  return __u64_to_str(n, a)
}

// str returns `u32` as `string`.
fn (n u32) str(a mem.Allocator) string {
  return __u64_to_str(u64(n), a)
}

// str returns `u16` as `string`.
fn (n u16) str(a mem.Allocator) string {
  return __u64_to_str(u64(n), a)
}

// str returns `u8` as `string`.
fn (n u8) str(a mem.Allocator) string {
  return __u64_to_str(u64(n), a)
}

// str returns `usize` as `string`.
fn (n usize) str(a mem.Allocator) string {
  return __u64_to_str(u64(n), a)
}

// hex returns `u8` as `string`.
fn (n u8) hex(a mem.Allocator) string {
  if n == 0 {
    return '00'
  }
  return __u64_to_hex(u64(n), 2, a)
}

// to_lower lowercases an ASCII letter byte (e.g. `B`.to_lower() == `b`).
// NOTE: a u8 value *outside* the lowercase ASCII range is undefined behavior
fn (c u8) to_lower() u8 {
  return c | 32
}

// hex returns `i8` as `string`.
fn (n i8) hex(a mem.Allocator) string {
  if n == 0 {
    return '00'
  }
  return __u64_to_hex(u64(n), 2, a)
}

// hex returns `u16` as `string`.
fn (n u16) hex(a mem.Allocator) string {
  if n == 0 {
    return '0'
  }
  return __u64_to_hex_no_leading_zeros(u64(n), 4, a)
}

// hex returns `i16` as `string`.
fn (n i16) hex(a mem.Allocator) string {
  return u16(n).hex(a)
}

// hex returns `u32` as `string`.
fn (n u32) hex(a mem.Allocator) string {
  if n == 0 {
    return '0'
  }
  return __u64_to_hex_no_leading_zeros(u64(n), 8, a)
}

// hex returns `i32` as `string`.
fn (n i32) hex(a mem.Allocator) string {
  return u32(n).hex(a)
}

// hex returns `int` as `string`.
fn (n int) hex(a mem.Allocator) string {
  return u32(n).hex(a)
}

// hex returns `u64` as `string`.
fn (n u64) hex(a mem.Allocator) string {
  if n == 0 {
    return '0'
  }
  return __u64_to_hex_no_leading_zeros(n, 16, a)
}

// hex returns `i64` as `string`.
fn (n i64) hex(a mem.Allocator) string {
  return u64(n).hex(a)
}

// str returns `char` as `string`.
fn (c char) str(a mem.Allocator) string {
  return __u64_to_str(u64(c), a)
}

// hex returns `char` as `string`.
fn (c char) hex(a mem.Allocator) string {
  if c == 0 {
    return '00'
  }
  return __u64_to_hex(u64(c), 2, a)
}
