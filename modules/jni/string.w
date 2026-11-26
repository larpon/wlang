// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

c_stack_chars :: 256 // UTF-16 units converted without a heap buffer

// string returns a new Java string of UTF-8 string `s`.
pub fn (env &Env) string(s string) !String {
	stack := [c_stack_chars]u16{}
	units := &u16(&stack[0])
	heap := &void(nil)
	if s.len > c_stack_chars {
		// UTF-16 never needs more units than UTF-8 bytes
		heap = context.@allocator.alloc(u64(s.len) * 2)
		units = &u16(heap)
	}
	defer {
		if heap != nil {
			context.@allocator.free(heap)
		}
	}
	n := 0
	i := u32(0)
	for i < s.len {
		c := s[i]
		if c < 0x80 {
			units[n] = u16(c)
			n++
			i++
			continue
		}
		r := decode_utf8(s, i)
		i += u32(r.len)
		if r.code >= 0x10000 {
			v := r.code - 0x10000
			units[n] = u16(0xd800 + (v >> 10))
			units[n + 1] = u16(0xdc00 + (v & 0x3ff))
			n += 2
		} else {
			units[n] = u16(r.code)
			n++
		}
	}
	ref := FnP_pi(fn_at(env, 163))(env, &void(units), i32(n))
	if ref == nil {
		env.check()!
		return error('jni: NewString failed', code: c_error_jni)
	}
	return String{
		ref: ref
	}
}

// TODO: use W's type??
struct DecodedRune {
	code u32
	len  int
}

// decode_utf8 returns the code point at byte `i` of `s`, U+FFFD for an invalid sequence.
fn decode_utf8(s string, i u32) DecodedRune {
	c := u32(s[i])
	n := if c >= 0xf0 && c < 0xf8 {
		4
	} else if c >= 0xe0 {
		3
	} else if c >= 0xc0 {
		2
	} else {
		0
	}
	if n == 0 || i + u32(n) > s.len {
		return DecodedRune{
			code: 0xfffd
			len:  1
		}
	}
	code := c & (u32(0x7f) >> u32(n))
	for k in 1..n {
		next := u32(s[i + u32(k)])
		if next & 0xc0 != 0x80 {
			return DecodedRune{
				code: 0xfffd
				len:  1
			}
		}
		code = (code << 6) | (next & 0x3f)
	}
	return DecodedRune{
		code: code
		len:  n
	}
}

// string_length returns the UTF-16 length of Java string `s`.
pub fn (env &Env) string_length(s String) int {
	return int(FnI_p(fn_at(env, 164))(env, s.ref))
}

// read_string returns Java string `s` as UTF-8. A lone surrogate becomes U+FFFD.
pub fn (env &Env) read_string(s String, a mem.Allocator) !string {
	alloc :: __pick_allocator(a, context.@allocator)
	if s.ref == nil {
		return error('jni: read_string of `null`', code: c_error_jni)
	}
	n := int(FnI_p(fn_at(env, 164))(env, s.ref))
	stack := [c_stack_chars]u16{}
	units := &u16(&stack[0])
	heap := &void(nil)
	if n > c_stack_chars {
		heap = context.@allocator.alloc(u64(n) * 2)
		units = &u16(heap)
	}
	defer {
		if heap != nil {
			context.@allocator.free(heap)
		}
	}
	FnV_piip(fn_at(env, 220))(env, s.ref, 0, i32(n), &void(units))
	env.check()!
	// a UTF-16 unit is at most 3 UTF-8 bytes, a surrogate pair 4
	out := &u8(alloc.alloc(u64(n) * 3 + 1))
	len := 0
	i := 0
	for i < n {
		code := u32(units[i])
		i++
		if code >= 0xd800 && code < 0xdc00 && i < n && units[i] >= 0xdc00 && units[i] < 0xe000 {
			code = 0x10000 + ((code - 0xd800) << 10) + (u32(units[i]) - 0xdc00)
			i++
		} else if code >= 0xd800 && code < 0xe000 {
			code = 0xfffd
		}
		if code < 0x80 {
			out[len] = u8(code)
			len++
		} else if code < 0x800 {
			out[len] = u8(0xc0 | (code >> 6))
			out[len + 1] = u8(0x80 | (code & 0x3f))
			len += 2
		} else if code < 0x10000 {
			out[len] = u8(0xe0 | (code >> 12))
			out[len + 1] = u8(0x80 | ((code >> 6) & 0x3f))
			out[len + 2] = u8(0x80 | (code & 0x3f))
			len += 3
		} else {
			out[len] = u8(0xf0 | (code >> 18))
			out[len + 1] = u8(0x80 | ((code >> 12) & 0x3f))
			out[len + 2] = u8(0x80 | ((code >> 6) & 0x3f))
			out[len + 3] = u8(0x80 | (code & 0x3f))
			len += 4
		}
	}
	out[len] = 0
	return string{
		str: out
		len: u32(len)
	}
}
