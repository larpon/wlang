// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// string interpolation helper format specifiers (e.g. `${x:5d}`, `${f:.2f}`)
// Used by CAT desugaring of `${expr:spec}`

// __fmt_repeat returns `ch` repeated `n` times (empty when `n <= 0`).
fn __fmt_repeat(ch u8, n int, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  if n <= 0 {
    return ''
  }
  buf := alloc.alloc(u64(n + 1))
  i := 0
  for i < n {
    buf[i] = ch
    i = i + 1
  }
  buf[n] = u8(0)
  return string{str: buf, len: u32(n)}
}

// __fmt_pad pads `s` to `width` with `fill`, on the right when `left`, otherwise on the left.
fn __fmt_pad(s string, width int, left bool, fill u8, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  n :: int(s.len)
  if n >= width {
    return s
  }
  pad :: __fmt_repeat(fill, width - n, alloc)
  if left {
    return __str_concat(s, pad, alloc)
  }
  return __str_concat(pad, s, alloc)
}

// __fmt_digit returns the ascii digit for value `d` (0..35), upper-cased hex letters when `upper`.
fn __fmt_digit(d int, upper bool) u8 {
  if d < 10 {
    return u8(48 + d) // '0' + d
  }
  if upper {
    return u8(65 + d - 10) // 'A' + (d - 10)
  }
  return u8(97 + d - 10) // 'a' + (d - 10)
}

// __fmt_int formats signed `n` in base 10, padded to `width`.
fn __fmt_int(n i64, width int, left bool, zero bool, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  neg :: n < i64(0)
  mag := n
  if neg {
    mag = -n
  }
  digits := __u64_to_str(u64(mag), alloc)
  if zero && !left {
    sign_len :: if neg { 1 } else { 0 }
    target :: width - sign_len
    if int(digits.len) < target {
      pad :: __fmt_repeat(u8(48), target - int(digits.len), alloc)
      digits = __str_concat(pad, digits, alloc)
    }
    if neg {
      return __str_concat('-', digits, alloc)
    }
    return digits
  }
  body :: if neg { __str_concat('-', digits, alloc) } else { digits }
  return __fmt_pad(body, width, left, u8(32), alloc)
}

// __fmt_uint_digits builds the digit string of `n` in `base` (no padding).
fn __fmt_uint_digits(n u64, base int, upper bool, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  if n == u64(0) {
    return '0'
  }
  max :: 64
  buf := alloc.alloc(u64(max + 1))
  buf[max] = u8(0)
  index := max
  m := n
  b :: u64(base)
  for m > u64(0) {
    d :: int(m % b)
    index = index - 1
    buf[index] = __fmt_digit(d, upper)
    m = m / b
  }
  slen :: max - index
  mem.memmove(buf, buf + index, isize(slen + 1))
  return string{str: buf, len: u32(slen)}
}

// __fmt_uint formats `n` in `base` (2..16), padded to `width`.
fn __fmt_uint(n u64, base int, upper bool, width int, left bool, zero bool, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  digits := __fmt_uint_digits(n, base, upper, alloc)
  if zero && !left {
    if int(digits.len) < width {
      pad :: __fmt_repeat(u8(48), width - int(digits.len), alloc)
      digits = __str_concat(pad, digits, alloc)
    }
    return digits
  }
  return __fmt_pad(digits, width, left, u8(32), alloc)
}

// __fmt_str pads `s` to `width`.
fn __fmt_str(s string, width int, left bool, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  return __fmt_pad(s, width, left, u8(32), alloc)
}

// __fmt_char returns code point `c` as its UTF-8 string.
fn __fmt_char(c u32, a mem.Allocator) string {
  return __rune_str(c, a)
}

// __fmt_pow10 returns `10` to the power of `n` as `f64`.
fn __fmt_pow10(n int) f64 {
  r := 1.0
  i := 0
  for i < n {
    r = r * 10.0
    i = i + 1
  }
  return r
}

// __fmt_fixed formats `x` with exactly `prec` digits after the decimal point.
fn __fmt_fixed(x f64, prec int, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  neg :: x < 0.0
  ax := x
  if neg {
    ax = -x
  }
  scale :: __fmt_pow10(prec)
  total :: u64(ax * scale + 0.5)
  div :: u64(scale)
  int_part :: total / div
  frac_part :: total % div
  int_str :: __u64_to_str(int_part, alloc)
  res := int_str
  if prec > 0 {
    frac_str := __u64_to_str(frac_part, alloc)
    pad :: prec - int(frac_str.len)
    if pad > 0 {
      zeros :: __fmt_repeat(u8(48), pad, alloc)
      frac_str = __str_concat(zeros, frac_str, alloc)
    }
    res = __str_concat(__str_concat(int_str, '.', alloc), frac_str, alloc)
  }
  if neg {
    return __str_concat('-', res, alloc)
  }
  return res
}

// __fmt_f64 formats `x` in fixed notation with `prec` fractional digits, padded to `width`.
fn __fmt_f64(x f64, prec int, width int, left bool, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  body :: __fmt_fixed(x, prec, alloc)
  return __fmt_pad(body, width, left, u8(32), alloc)
}

// __fmt_f64_exp formats `x` in scientific notation (`d.ddddde±XX`) with `prec` mantissa digits.
fn __fmt_f64_exp(x f64, prec int, width int, left bool, a mem.Allocator) string {
  alloc :: __pick_allocator(a, context.allocator)
  neg :: x < 0.0
  ax := x
  if neg {
    ax = -x
  }
  exp := 0
  if ax != 0.0 {
    for ax >= 10.0 {
      ax = ax / 10.0
      exp = exp + 1
    }
    for ax < 1.0 {
      ax = ax * 10.0
      exp = exp - 1
    }
  }
  mant :: __fmt_fixed(ax, prec, alloc)
  esign :: if exp < 0 { '-' } else { '+' }
  eabs :: if exp < 0 { -exp } else { exp }
  estr := __u64_to_str(u64(eabs), alloc)
  if estr.len < u32(2) {
    estr = __str_concat('0', estr, alloc)
  }
  body :: __str_concat(__str_concat(__str_concat(mant, 'e', alloc), esign, alloc), estr, alloc)
  if neg {
    return __fmt_pad(__str_concat('-', body, alloc), width, left, u8(32), alloc)
  }
  return __fmt_pad(body, width, left, u8(32), alloc)
}
