// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `sha1` implements the SHA-1 hash algorithm as defined in FIPS 180-4.
//
// NOTE: SHA-1 is considered broken for collision resistance. Use it for legacy formats and HMAC-SHA1 only.
//
// ```w
// h := sha1.make_hasher()
// h.write('abc'.bytes())
// digest := h.digest()
// ```
$import mem

pub size :: 20 // digest size in bytes
pub block_size :: 64 // block size in bytes

// Hasher is an allocation free running SHA-1 hash.
pub struct Hasher {
	state     [5]u32
	block     [block_size]u8
	block_len int
	total_len u64 // bytes written
}

// make_hasher returns a fresh `Hasher`.
pub fn make_hasher() Hasher {
	return Hasher{
		state: [5]u32{0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0}
	}
}

// reset resets `h`.
pub fn (h &Hasher) reset() {
	*h = make_hasher()
}

// write_byte adds `b` to the hash.
@[inline]
pub fn (h &Hasher) write_byte(b u8) {
	h.block[h.block_len] = b
	h.block_len++
	h.total_len++
	if h.block_len == block_size {
		h.process_block()
		h.block_len = 0
	}
}

// write adds `data` to the hash.
pub fn (h &Hasher) write(data []u8) {
	for b in data {
		h.write_byte(b)
	}
}

@[inline]
fn rotate_left(x u32, shift u32) u32 {
	return (x << shift) | (x >> (u32(32) - shift))
}

fn (h &Hasher) process_block() {
	words := [80]u32{}
	for i in 0..16 {
		words[i] = u32(h.block[i * 4]) << 24 | u32(h.block[i * 4 + 1]) << 16 | u32(h.block[i * 4 + 2]) << 8 | u32(h.block[i * 4 + 3])
	}
	for i in 16..80 {
		words[i] = rotate_left(words[i - 3] ^ words[i - 8] ^ words[i - 14] ^ words[i - 16], 1)
	}
	a := h.state[0]
	b := h.state[1]
	c := h.state[2]
	d := h.state[3]
	e := h.state[4]
	for i in 0..80 {
		f := u32(0)
		k := u32(0)
		if i < 20 {
			f = (b & c) | (~b & d)
			k = 0x5a827999
		} else if i < 40 {
			f = b ^ c ^ d
			k = 0x6ed9eba1
		} else if i < 60 {
			f = (b & c) | (b & d) | (c & d)
			k = 0x8f1bbcdc
		} else {
			f = b ^ c ^ d
			k = 0xca62c1d6
		}
		mixed :: rotate_left(a, 5) + f + e + k + words[i]
		e = d
		d = c
		c = rotate_left(b, 30)
		b = a
		a = mixed
	}
	h.state[0] += a
	h.state[1] += b
	h.state[2] += c
	h.state[3] += d
	h.state[4] += e
}

// digest returns the digest of all bytes written so far.
// NOTE: `h` is not mutated so more bytes can safely be written after a call to digest
pub fn (h &Hasher) digest() [size]u8 {
	d := *h
	bit_len :: d.total_len * 8
	d.write_byte(0x80)
	for d.block_len != 56 {
		d.write_byte(0)
	}
	for i in 0..8 {
		d.write_byte(u8((bit_len >> u64(56 - i * 8)) & 0xFF))
	}
	out := [size]u8{}
	for i in 0..size {
		out[i] = u8((d.state[i / 4] >> u32(24 - (i % 4) * 8)) & 0xFF)
	}
	return out
}

// sum writes the digest to the first `size` bytes of `out`.
pub fn (h &Hasher) sum(out &[]u8) ! {
	if out.len < size {
		return error('sha1: digest output must be at least ${size} bytes, got ${out.len}')
	}
	digest :: h.digest()
	for i in 0..size {
		out[i] = digest[i]
	}
}

// size returns digest size in bytes.
pub fn (h &Hasher) size() int {
	return size
}

// block_size returns the HMAC block size in bytes.
pub fn (h &Hasher) block_size() int {
	return block_size
}

// sum returns the SHA-1 digest of `data`.
pub fn sum(data []u8, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	h := make_hasher()
	h.write(data)
	out := []u8{len: size, @allocator: alloc}
	h.sum(&out) or { panic(err.msg()) }
	return out
}
