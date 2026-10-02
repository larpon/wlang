// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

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
pub fn (b &Builder) write_byte(c u8) {
	b << c
}

// write_ptr writes `len` bytes from `p` to the string/bytes that is getting built.
pub fn (b &Builder) write_ptr(p &u8, len int) {
	if len <= 0 {
		return
	}
	// TODO: expose (port from V?) a low-level "extend by N" helper on `array` to avoid touching fields here...
	required := b.len + len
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
	mem.memcpy(b.data + b.len * b.elem_size, p, isize(len))
	b.len = required
}

// write_string writes the bytes of `s` to the builder using `memcpy`.
pub fn (b &Builder) write_string(s string) {
	b.write_ptr(s.str, int(s.len))
}

// writeln writes the bytes of `s` followed by a newline.
pub fn (b &Builder) writeln(s string) {
	b.write_ptr(s.str, int(s.len))
	b << u8(10)
}

// write_bytes writes the bytes of `data` to the builder using `memcpy`.
pub fn (b &Builder) write_bytes(data []u8) {
	b.write_ptr(&u8(data.data), int(data.len))
}

// write_u8 writes a single byte to the string/bytes that is getting built.
pub fn (b &Builder) write_u8(data u8) {
	b << data
}

// write_rune writes the `rune` `r` to the string/bytes that is getting built.
// TODO: UTF-8 support, only ASCII range is currently supported.
pub fn (b &Builder) write_rune(r rune) {
	b << u8(r)
}

// clear resets the builder length to zero, keeping its capacity for reuse.
@[shadow]
pub fn (b &Builder) clear() {
	b.len = 0
}

// clone returns a copy of the builder's bytes (via `allocator`) as a NULL terminated W string.
// NOTE: The returned string is independent of `b`
@[shadow]
pub fn (b &Builder) clone(allocator mem.Allocator) string {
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
