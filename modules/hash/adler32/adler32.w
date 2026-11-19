// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `adler32` computes Adler-32 checksums of zlib streams (RFC 1950)
//
// ```w
// $import hash.adler32
//
// fn main() {
//   println(adler32.sum_string('hello').hex())
//   assert adler32.sum_string('Wikipedia') == u32(0x11E60398)
// }
// ```

pub c_adler32_begin :: u32(1)
c_adler32_mod :: u32(65521) // largest prime below 65536
c_adler32_block :: 5552 // max bytes summed before `s2` overflows 32 bits

// update returns the running checksum `adler` updated with `n` bytes at `p`.
pub fn update(adler u32, p &u8, n int) u32 {
	s1 := adler & u32(0xFFFF)
	s2 := adler >> u32(16)
	i := 0
	for i < n {
		end := i + c_adler32_block
		if end > n {
			end = n
		}
		for i < end {
			s1 = s1 + u32(p[i])
			s2 = s2 + s1
			i++
		}
		s1 = s1 % c_adler32_mod
		s2 = s2 % c_adler32_mod
	}
	return (s2 << u32(16)) | s1
}

// sum_bytes returns the Adler-32 checksum of `b`.
pub fn sum_bytes(b []u8) u32 {
	if b.len == 0 {
		return c_adler32_begin
	}
	return update(c_adler32_begin, &u8(b.data), b.len)
}

// sum_string returns the Adler-32 checksum of the bytes of `s`.
pub fn sum_string(s string) u32 {
	if s.len == u32(0) {
		return c_adler32_begin
	}
	return update(c_adler32_begin, &u8(s.str), int(s.len))
}
