// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

c_i64_digits_max :: 20 // widest decimal `i64` including sign
pub c_builder_cap_max :: 2147483647

// Builder is an u8 array byte buffer used to build W strings more effectively (e.g. without repeated allocation)
pub alias Builder = []u8

// new_builder returns an empty `Builder`.
// TODO: as static method `Builder.new(...)`

pub fn new_builder(cap int, allocator mem.Allocator) Builder {
	out :Builder: []u8{cap: cap, @allocator: allocator}
	return out
}

// TODO: like handy some day: fn Builder.from_u8_array(...)

// write_byte writes a single byte to the string/bytes that is getting built.
@[inline]
pub fn (b &Builder) write_byte(c u8) {
	if b.len < b.cap {
		p := &u8(b.data)
		p[b.len] = c
		b.len++
		return
	}
	b << c
}

// write_ptr writes `len` bytes from `p` to the string/bytes that is getting built.
pub fn (b &Builder) write_ptr(p &u8, len int) {
	if len <= 0 {
		return
	}
	required := b.len + len
	b.ensure_cap(required)
	mem.memcpy(b.data + b.len * b.elem_size, p, isize(len))
	b.len = required
}

// write_string writes the bytes of `s` to the builder using `memcpy`.
@[inline]
pub fn (b Builder) write_string(s string) {
	b.write_ptr(s.str, int(s.len))
}

// writeln writes the bytes of `s` followed by a newline.
@[inline]
pub fn (b &Builder) writeln(s string) {
	b.write_ptr(s.str, int(s.len))
	b << u8(10)
}

// write_bytes writes the bytes of `data` to the builder using `memcpy`.
pub fn (b Builder) write_bytes(data []u8) {
	b.write_ptr(&u8(data.data), int(data.len))
}

// write_u8 writes a single byte to the string/bytes that is getting built.
@[inline]
pub fn (b &Builder) write_u8(data u8) {
	b << data
}

// write_rune writes the `rune` `r` UTF-8 encoded to the string/bytes that is getting built.
pub fn (b &Builder) write_rune(r rune) {
	cp := u32(r)
	if cp < 0x80 {
		b << u8(cp)
	} else if cp < 0x800 {
		b << u8(u32(0xC0) | (cp >> 6))
		b << u8(u32(0x80) | (cp & 0x3F))
	} else if cp < 0x10000 {
		b << u8(u32(0xE0) | (cp >> 12))
		b << u8(u32(0x80) | ((cp >> 6) & 0x3F))
		b << u8(u32(0x80) | (cp & 0x3F))
	} else {
		b << u8(u32(0xF0) | (cp >> 18))
		b << u8(u32(0x80) | ((cp >> 12) & 0x3F))
		b << u8(u32(0x80) | ((cp >> 6) & 0x3F))
		b << u8(u32(0x80) | (cp & 0x3F))
	}
}

// reserve reserves `b`'s capacity to fit `extra` more bytes by, at least, doubling it.
// reserve returns `false` and leaves `b` unmodified if `extra` bytes can not be allocated.
pub fn (b &Builder) reserve(extra int) bool {
	if extra < 0 || extra > c_builder_cap_max - b.len {
		return false
	}
	return b.try_ensure_cap(b.len + extra)
}

// write_i64 writes the decimal `n`.
pub fn (b Builder) write_i64(n i64) {
	digits := [c_i64_digits_max]u8{}
	i := c_i64_digits_max
	// magnitude is `u64` since `-N` overflow min `i64` value
	magnitude := if n < 0 { u64(0) - u64(n) } else { u64(n) }
	for {
		i--
		digits[i] = u8(`0`) + u8(magnitude % 10)
		magnitude = magnitude / 10
		if magnitude == 0 {
			break
		}
	}
	if n < 0 {
		i--
		digits[i] = u8(`-`)
	}
	b.write_ptr(&digits[i], c_i64_digits_max - i)
}

// write_int writes the decimal `n`.
@[inline]
pub fn (b Builder) write_int(n int) {
	b.write_i64(i64(n))
}

// write_hex_u64 writes the lower case hexadecimal `v`.
pub fn (b Builder) write_hex_u64(v u64) {
	hex_digits :: '0123456789abcdef'
	digits := [16]u8{}
	i := 16
	rest := v
	for {
		i--
		digits[i] = hex_digits.at(int(rest & 15))
		rest = rest >> 4
		if rest == 0 {
			break
		}
	}
	b.write_ptr(&digits[i], 16 - i)
}

// str_view returns the bytes of `b` as `string` (borrowing memory).
// NOTE: returned `string` is NOT NUL terminated and is only valid until `b` is written to, cleared or freed
@[inline]
pub fn (b Builder) str_view() string {
	return string{
		str: &u8(b.data)
		len: u32(b.len)
	}
}

// clear resets the builder length to zero, keeping its capacity for reuse.
@[shadow; inline]
pub fn (b Builder) clear() {
	b.len = 0
}

// clone returns a copy of the builder's bytes (via `allocator`) as a NULL terminated W string.
// NOTE: The returned string is independent of `b`
@[shadow]
pub fn (b Builder) clone(allocator mem.Allocator) string {
	// TODO: find a nice `if allocator { ... } else { context.@allocator ... }` scheme, apply everywhere...
	// alloc :: __pick_allocator(allocator, context.@allocator)
	new_str := allocator.alloc(u64(b.len + 1))
	if b.len > 0 {
		mem.memcpy(new_str, b.data, isize(b.len))
	}
	new_str[b.len] = 0
	return string{str: new_str, len: u32(b.len)}
}

// repeat returns a new string with a specific character `c` repeated `n` times.
pub fn repeat(c u8, n int, a mem.Allocator) string {
	if n <= 0 {
		return ''
	}
	alloc :: __pick_allocator(a, context.@allocator)
	bytes := &u8(alloc.alloc(u64(n + 1)))
	mem.memset(bytes, int(c), isize(n))
	bytes[n] = 0
	return string{
		str: bytes
		len: u32(n)
	}
}

$load './similarity.w'
