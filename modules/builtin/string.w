// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strconv

// string is the internal W string implementation.
// Strings in W are immutable and have no grow/free path, thus no allocator needed.
struct string {
	str &u8
	len u32
}

fn (s string) substr(start int, end int, a mem.Allocator) string {
	s_len := int(s.len)
	if start < 0 || start > s_len {
		// TODO: hide behind no-bounds-check
		panic('string.substr: start index out of range')
	}
	if end < start || end > s_len {
		// TODO: hide behind no-bounds-check
		panic('string.substr: end index out of range')
	}
	slen := end - start
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(slen + 1))
	mem.memcpy(new_str, s.str + start, slen)
	new_str[slen] = 0
	return string{str: new_str, len: slen}
}

// is_empty returns `true` if `s` has no characters.
fn (s string) is_empty() bool {
	return s.len == 0
}

// cstring_to_wstring copies a NULL terminated C string `p` into a W `string`.
fn cstring_to_wstring(p &u8, a mem.Allocator) string {
	n := 0
	for p[n] != u8(0) {
		n = n + 1
	}
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(n + 1))
	mem.memcpy(new_str, p, isize(n))
	new_str[n] = 0
	return string{str: new_str, len: n}
}

// at returns the byte at index `i`.
fn (s string) at(i int) u8 {
	if i < 0 || i >= int(s.len) {
		panic('string.at: index out of range')
	}
	return s.str[i]
}

// int returns the value of the string as an integer.
// Example: `'1'.int() == 1`
// NOTE: Base is implied by the prefix (`0x`, `0o`, `0b`, leading `0`)
fn (s string) int() int {
	return int(strconv.common_parse_int(s, 0, 32, false, false) or { 0 })
}

// index_u8 returns the index of the first `c` in `s`, or `-1` if absent.
fn (s string) index_u8(c u8) int {
	for i := 0; i < int(s.len); i++ {
		if s.str[i] == c {
			return i
		}
	}
	return -1
}

// contains_u8 returns `true` if `s` holds the byte `c`.
fn (s string) contains_u8(c u8) bool {
	return s.index_u8(c) >= 0
}

// starts_with returns `true` if `s` begins with `prefix`.
fn (s string) starts_with(prefix string) bool {
	if prefix.len > s.len {
		return false
	}
	for i := 0; i < int(prefix.len); i++ {
		if s.str[i] != prefix.str[i] {
			return false
		}
	}
	return true
}

// ends_with returns `true` if `s` ends with `suffix`.
fn (s string) ends_with(suffix string) bool {
	if suffix.len > s.len {
		return false
	}
	offset := int(s.len) - int(suffix.len)
	for i := 0; i < int(suffix.len); i++ {
		if s.str[offset + i] != suffix.str[i] {
			return false
		}
	}
	return true
}

// clone returns a heap copy of `s`.
fn (s string) clone(a mem.Allocator) string {
	n := int(s.len)
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(n + 1))
	mem.memcpy(new_str, s.str, n)
	new_str[n] = 0
	return string{str: new_str, len: n}
}

// to_upper returns a heap copy of `s` with ASCII lowercase letters uppercased.
fn (s string) to_upper(a mem.Allocator) string {
	n := int(s.len)
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(n + 1))
	for i := 0; i < n; i++ {
		c := s.str[i]
		if c >= u8(97) && c <= u8(122) {
			new_str[i] = c - u8(32)
		} else {
			new_str[i] = c
		}
	}
	new_str[n] = 0
	return string{str: new_str, len: n}
}

// to_lower returns a heap copy of `s` with ASCII uppercase letters lowercased.
fn (s string) to_lower(a mem.Allocator) string {
	n := int(s.len)
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(n + 1))
	for i := 0; i < n; i++ {
		c := s.str[i]
		if c >= u8(65) && c <= u8(90) {
			new_str[i] = c + u8(32)
		} else {
			new_str[i] = c
		}
	}
	new_str[n] = 0
	return string{str: new_str, len: n}
}

// __str_join concatenates all `parts` into one (heap allocated) string with a single allocation.
// NOTE: this is used for CAT desugaring of string interpolation (`'${a}${b}'`) and generated `str()` methods.
// `parts` is read only and not freed...
fn __str_join(parts []string, al mem.Allocator) string {
	alloc :: __pick_allocator(al, context.@allocator)
	total := 0
	for p in parts {
		total = total + int(p.len)
	}
	buf := alloc.alloc(u64(total + 1))
	off := 0
	for p in parts {
		plen :: int(p.len)
		if plen > 0 {
			mem.memcpy(buf + off, p.str, plen)
			off = off + plen
		}
	}
	buf[total] = 0
	return string{str: buf, len: u32(total)}
}

// join concatenates all `parts` into one (heap allocated) string with a single allocation via `a`
fn join(parts ...string, a mem.Allocator) string {
	return __str_join(parts, a)
}

// repeat returns a heap string of `s` concatenated `count` times.
fn (s string) repeat(count int, a mem.Allocator) string {
	n := int(s.len)
	total := n * count
	if total < 0 {
		total = 0
	}
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(total + 1))
	for i := 0; i < count; i++ {
		mem.memcpy(new_str + i * n, s.str, n)
	}
	new_str[total] = 0
	return string{str: new_str, len: total}
}
