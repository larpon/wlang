// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

kernel32 :: $system_library 'kernel32'
$c kernel32 {
	#define WIN32_LEAN_AND_MEAN
	#include <windows.h>
	$flag .ld -lkernel32
}

msvcrt :: $system_library 'msvcrt'
$c msvcrt {
	#include <wchar.h>
	#include <direct.h>
	#include <io.h>
}

fn MultiByteToWideChar(codepage u32, flags u32, src &char, src_len int, dst &u16, dst_len int) int $foreign kernel32

fn WideCharToMultiByte(codepage u32, flags u32, src &u16, src_len int, dst &char, dst_len int, default_char &char, used &int) int $foreign kernel32

fn wcslen(s &u16) usize $foreign msvcrt

fn __utf8_decode(p &u8, off int, clen int) u32 {
	if clen == 1 {
		return u32(p[off])
	} else if clen == 2 {
		return (u32(p[off]) & u32(0x1F)) << u32(6) | (u32(p[off + 1]) & u32(0x3F))
	} else if clen == 3 {
		return (u32(p[off]) & u32(0x0F)) << u32(12) | (u32(p[off + 1]) & u32(0x3F)) << u32(6) | (u32(p[off + 2]) & u32(0x3F))
	}
	return (u32(p[off]) & u32(0x07)) << u32(18) | (u32(p[off + 1]) & u32(0x3F)) << u32(12) | (u32(p[off + 2]) & u32(0x3F)) << u32(6) | (u32(p[off + 3]) & u32(0x3F))
}

// __utf8_encode writes the UTF-8 encoding of code point `c` into `buf` at `off` and returns the byte count.
fn __utf8_encode(buf &u8, off int, c u32) int {
	n :: int(rune(c).length_in_bytes())
	if n == 1 {
		buf[off] = u8(c)
	} else if n == 2 {
		buf[off] = u8(u32(0xC0) | (c >> u32(6)))
		buf[off + 1] = u8(u32(0x80) | (c & u32(0x3F)))
	} else if n == 3 {
		buf[off] = u8(u32(0xE0) | (c >> u32(12)))
		buf[off + 1] = u8(u32(0x80) | ((c >> u32(6)) & u32(0x3F)))
		buf[off + 2] = u8(u32(0x80) | (c & u32(0x3F)))
	} else {
		buf[off] = u8(u32(0xF0) | (c >> u32(18)))
		buf[off + 1] = u8(u32(0x80) | ((c >> u32(12)) & u32(0x3F)))
		buf[off + 2] = u8(u32(0x80) | ((c >> u32(6)) & u32(0x3F)))
		buf[off + 3] = u8(u32(0x80) | (c & u32(0x3F)))
	}
	return n
}

@[params]
pub struct ToWideConfig {
	from_ansi bool
	allocator mem.Allocator = mem.default_allocator()
}

// to_wide returns a pointer to a UTF-16 (`&u16`) copy of the string receiver.
// W strings are UTF-8 internally; most Windows APIs that accept strings need UTF-16.
pub fn (s string) to_wide(cfg ToWideConfig) &u16 {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	$if @os.windows {
		src_encoding :: if cfg.from_ansi { u32(0) } else { u32(65001) }
		num_chars :: MultiByteToWideChar(src_encoding, 0, &char(s.str), int(s.len), nil, 0)
		wstr := &u16(alloc.alloc(u64((num_chars + 1) * 2)))
		if wstr != nil {
			MultiByteToWideChar(src_encoding, 0, &char(s.str), int(s.len), wstr, num_chars)
			wstr[num_chars] = u16(0)
		}
		return wstr
	} $else {
		// code points above U+FFFF are surrogate pairs, invalid UTF-8 is U+FFFD like on Windows
		units := 0
		i := u32(0)
		for i < s.len {
			r :: s.utf8_rune_at(i)
			units += r.code.utf16_len()
			i += r.len
		}
		result := &u16(alloc.alloc(u64((units + 1) * 2)))
		i = 0
		j := 0
		for i < s.len {
			r :: s.utf8_rune_at(i)
			j += __utf16_encode(result, j, u32(r.code))
			i += r.len
		}
		result[units] = u16(0)
		return result
	}
}

// string_from_wide2 creates a UTF-8 `string` from a UTF-16 `&u16` of known length `len`.
pub fn string_from_wide2(wstr &u16, len int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		num_chars :: WideCharToMultiByte(u32(65001), 0, wstr, len, nil, 0, nil, nil)
		str_to := alloc.alloc(u64(num_chars + 1))
		if str_to != nil {
			WideCharToMultiByte(u32(65001), 0, wstr, len, &char(str_to), num_chars, nil, nil)
			str_to[num_chars] = u8(0)
		}
		return string{str: str_to, len: u32(num_chars)}
	} $else {
		// a surrogate pair is one code point, a lone surrogate is U+FFFD like on Windows
		total := 0
		i := 0
		for i < len {
			c :: __utf16_rune_at(wstr, i, len)
			total += int(rune(c).length_in_bytes())
			i += rune(c).utf16_len()
		}
		buf := alloc.alloc(u64(total + 1))
		off := 0
		i = 0
		for i < len {
			c :: __utf16_rune_at(wstr, i, len)
			off += __utf8_encode(buf, off, c)
			i += rune(c).utf16_len()
		}
		buf[total] = u8(0)
		return string{str: buf, len: u32(total)}
	}
}

// string_from_wide creates a UTF-8 `string` from a NUL-terminated UTF-16 `&u16`.
pub fn string_from_wide(wstr &u16, a mem.Allocator) string {
	$if @os.windows {
		return string_from_wide2(wstr, int(wcslen(wstr)), a)
	} $else {
		i := 0
		for wstr[i] != u16(0) {
			i = i + 1
		}
		return string_from_wide2(wstr, i, a)
	}
}

// wide_to_ansi returns an ANSI (CP_ACP) `[]u8` for the UTF-16 `&u16` on Windows.
// On other platforms it returns the UTF-8 bytes of the string instead.
pub fn wide_to_ansi(wstr &u16, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		num_bytes :: WideCharToMultiByte(u32(0), 0, wstr, -1, nil, 0, nil, nil)
		if num_bytes != 0 {
			str_to := []u8{len: num_bytes, @allocator: alloc}
			WideCharToMultiByte(u32(0), 0, wstr, -1, &char(str_to.data), str_to.len, nil, nil)
			return str_to
		}
		return []u8{}
	} $else {
		s :: string_from_wide(wstr, alloc)
		str_to :: []u8{len: int(s.len) + 1, @allocator: alloc}
		mem.memcpy(str_to.data, s.str, isize(s.len))
		return str_to
	}
}
