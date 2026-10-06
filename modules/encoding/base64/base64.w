// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENCE
$import mem

c_enc_table :: 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
c_url_enc_table :: 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'

// encode encodes `data` to base64.
// Example: assert base64.encode('V in base 64'.bytes()) == 'ViBpbiBiYXNlIDY0'
pub fn encode(data []u8, a mem.Allocator) string {
	return __encode(data.data, int(data.len), false, __pick_allocator(a, context.@allocator))
}

// encode_str is the `string` variant of `encode`.
pub fn encode_str(data string, a mem.Allocator) string {
	return __encode(data.str, int(data.len), false, __pick_allocator(a, context.@allocator))
}

// url_encode encodes `data` to base64 with the URL and file name safe alphabet (`-` and `_`
// instead of `+` and `/`) and without `=` padding.
pub fn url_encode(data []u8, a mem.Allocator) string {
	return __encode(data.data, int(data.len), true, __pick_allocator(a, context.@allocator))
}

// url_encode_str is the `string` variant of `url_encode`.
pub fn url_encode_str(data string, a mem.Allocator) string {
	return __encode(data.str, int(data.len), true, __pick_allocator(a, context.@allocator))
}

// decode decodes the base64 encoded `data`. It returns an empty array if the length of `data`
// is not a multiple of 4. Characters outside the base64 alphabets decode as `A` (zero bits).
// Example: assert base64.decode('ViBpbiBiYXNlIDY0') == 'V in base 64'.bytes()
pub fn decode(data string, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	n :: __decoded_len(data.str, int(data.len))
	bytes := []u8{len: n, @allocator: alloc}
	if n > 0 {
		__decode(data.str, int(data.len), &u8(bytes.data))
	}
	return bytes
}

// decode_str is the `string` variant of `decode`.
pub fn decode_str(data string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	n :: __decoded_len(data.str, int(data.len))
	buf := &u8(alloc.alloc(u64(n + 1)))
	if n > 0 {
		__decode(data.str, int(data.len), buf)
	}
	buf[n] = 0
	return string{
		str: buf
		len: u32(n)
	}
}

// url_decode decodes `data` encoded by `url_encode` (the `=` padding is optional).
pub fn url_decode(data string, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	padded := __url_padded(data, alloc)
	defer {
		alloc.free(padded.str)
	}
	return decode(padded, alloc)
}

// url_decode_str is the `string` variant of `url_decode`.
pub fn url_decode_str(data string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	padded := __url_padded(data, alloc)
	defer {
		alloc.free(padded.str)
	}
	return decode_str(padded, alloc)
}

// __encode returns the `n` bytes at `src` encoded with the standard (or `url`) alphabet.
fn __encode(src &u8, n int, url bool, alloc mem.Allocator) string {
	table :: if url { c_url_enc_table } else { c_enc_table }
	size := 4 * ((n + 2) / 3)
	if url && n % 3 != 0 {
		size -= 3 - n % 3
	}
	buf := &u8(alloc.alloc(u64(size + 1)))
	i := 0
	o := 0
	for i + 2 < n {
		v :: (u32(src[i]) << 16) | (u32(src[i + 1]) << 8) | u32(src[i + 2])
		buf[o] = table.at(int((v >> 18) & 63))
		buf[o + 1] = table.at(int((v >> 12) & 63))
		buf[o + 2] = table.at(int((v >> 6) & 63))
		buf[o + 3] = table.at(int(v & 63))
		i += 3
		o += 4
	}
	rest :: n - i
	if rest > 0 {
		v := u32(src[i]) << 16
		if rest == 2 {
			v = v | (u32(src[i + 1]) << 8)
		}
		buf[o] = table.at(int((v >> 18) & 63))
		buf[o + 1] = table.at(int((v >> 12) & 63))
		o += 2
		if rest == 2 {
			buf[o] = table.at(int((v >> 6) & 63))
			o++
		}
		if !url {
			for o < size {
				buf[o] = `=`
				o++
			}
		}
	}
	buf[size] = 0
	return string{
		str: buf
		len: u32(size)
	}
}

// __decoded_len returns the number of bytes the `n` base64 characters at `src` decode to, `0`
// if `n` is not a positive multiple of 4.
fn __decoded_len(src &u8, n int) int {
	if n < 4 || n % 4 != 0 {
		return 0
	}
	padding := 0
	if src[n - 1] == `=` {
		padding = if src[n - 2] == `=` { 2 } else { 1 }
	}
	return n / 4 * 3 - padding
}

// __decode decodes the `n` base64 characters at `src` into `dst`, which has room for
// `__decoded_len(src, n)` bytes.
fn __decode(src &u8, n int, dst &u8) {
	out_len :: __decoded_len(src, n)
	o := 0
	for i := 0; i < n; i += 4 {
		v :: (u32(__digit(src[i])) << 18) | (u32(__digit(src[i + 1])) << 12) | (u32(__digit(src[i + 2])) << 6) | u32(__digit(src[i + 3]))
		if o < out_len {
			dst[o] = u8(v >> 16)
		}
		if o + 1 < out_len {
			dst[o + 1] = u8((v >> 8) & 0xff)
		}
		if o + 2 < out_len {
			dst[o + 2] = u8(v & 0xff)
		}
		o += 3
	}
}

// __digit returns the 6 bit value of the base64 character `c` (both alphabets), `0` for others.
fn __digit(c u8) u8 {
	if c >= `A` && c <= `Z` {
		return c - `A`
	}
	if c >= `a` && c <= `z` {
		return c - `a` + 26
	}
	if c >= `0` && c <= `9` {
		return c - `0` + 52
	}
	if c == `+` || c == `-` || c == `.` {
		return 62
	}
	if c == `/` || c == `_` || c == `,` {
		return 63
	}
	return 0
}

// __url_padded returns a copy of `data` padded with `=` to a multiple of 4 characters.
fn __url_padded(data string, alloc mem.Allocator) string {
	n :: int(data.len)
	pad :: match n % 4 {
		2 { 2 }
		3 { 1 }
		else { 0 }
	}
	buf := &u8(alloc.alloc(u64(n + pad + 1)))
	mem.memcpy(buf, data.str, isize(n))
	for i in 0..pad {
		buf[n + i] = `=`
	}
	buf[n + pad] = 0
	return string{
		str: buf
		len: u32(n + pad)
	}
}
