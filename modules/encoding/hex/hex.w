// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// A (pure) W module for converting between bytes and their ASCII hex representation.

c_hex_digits :: '0123456789abcdef'

// decode converts a hex string into an array of bytes. The expected
// input format is 2 ASCII characters for each output byte. If the provided
// string length is not a multiple of 2, an implicit `0` is prepended to it.
// A leading `0x`/`0X` prefix is skipped.
pub fn decode(s string, a mem.Allocator) ![]u8 {
	start := 0
	if s.len >= 2 && s.at(0) == `0` && (s.at(1) == `x` || s.at(1) == `X`) {
		start = 2
	}
	n :: int(s.len) - start
	alloc :: __pick_allocator(a, context.@allocator)
	bytes := []u8{cap: (n + 1) >> 1, @allocator: alloc}
	if n == 0 {
		return bytes
	}
	// The first byte is a single nibble if `n` is odd.
	val := __char2nibble(s.at(start)) or {
		bytes.free()
		return err
	}
	i := start + 1
	if (n & 1) == 0 {
		lo :: __char2nibble(s.at(i)) or {
			bytes.free()
			return err
		}
		val = (val << u8(4)) | lo
		i = i + 1
	}
	bytes << val
	for i < int(s.len) {
		n1 :: __char2nibble(s.at(i)) or {
			bytes.free()
			return err
		}
		n0 :: __char2nibble(s.at(i + 1)) or {
			bytes.free()
			return err
		}
		bytes << ((n1 << u8(4)) | n0)
		i = i + 2
	}
	return bytes
}

// encode converts an array of bytes into a string of ASCII hex bytes. The
// output is lowercase and always a string with length a multiple of 2.
pub fn encode(bytes []u8, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	n :: int(bytes.len)
	buf := &u8(alloc.alloc(u64(n * 2 + 1)))
	for i := 0; i < n; i++ {
		b :: bytes[i]
		buf[i * 2] = c_hex_digits.at(int(b >> u8(4)))
		buf[i * 2 + 1] = c_hex_digits.at(int(b & u8(0x0f)))
	}
	buf[n * 2] = 0
	return string{
		str: buf
		len: u32(n * 2)
	}
}

// __char2nibble converts an ASCII hex character to its hex value.
fn __char2nibble(b u8) !u8 {
	if b >= u8(`0`) && b <= u8(`9`) {
		return b - u8(`0`)
	}
	if b >= u8(`A`) && b <= u8(`F`) {
		return b - u8(`A`) + u8(10)
	}
	if b >= u8(`a`) && b <= u8(`f`) {
		return b - u8(`a`) + u8(10)
	}
	return error('hex: invalid hex char code ${b}'@error)
}
