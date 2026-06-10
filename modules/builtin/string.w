// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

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
	alloc :: __pick_allocator(a, context.allocator)
	new_str := alloc.alloc(u64(slen + 1))
	mem.memcpy(new_str, s.str + start, slen)
	new_str[slen] = 0
	return string{str: new_str, len: slen}
}
