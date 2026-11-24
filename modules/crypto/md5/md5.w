// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `md5` implements the MD5 hash algorithm as defined in RFC 1321.
//
// NOTE: MD5 is broken for security use. Use it for checksums and legacy formats only.
//
// ```w
// h := md5.make_hasher()
// h.write('abc'.bytes())
// digest := h.digest()
// ```
$import mem

pub size :: 16 // digest size in bytes
pub block_size :: 64 // block size in bytes

c_shifts :: [64]u32{
	// rotation amounts of all rounds
	7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
	5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
	4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
	6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
}
c_sines :: [64]u32{
	// constants of all rounds
	0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
	0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
	0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
	0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
	0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
	0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
	0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
	0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
}

// Hasher is an allocation free running MD5 hash.
pub struct Hasher {
	state     [4]u32
	block     [block_size]u8
	block_len int
	total_len u64 // bytes written
}

// make_hasher returns a fresh `Hasher`.
pub fn make_hasher() Hasher {
	return Hasher{
		state: [4]u32{0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476}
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

fn (h &Hasher) process_block() {
	words := [16]u32{}
	for i in 0..16 {
		words[i] = u32(h.block[i * 4]) | u32(h.block[i * 4 + 1]) << 8 | u32(h.block[i * 4 + 2]) << 16 | u32(h.block[i * 4 + 3]) << 24
	}
	a := h.state[0]
	b := h.state[1]
	c := h.state[2]
	d := h.state[3]
	for i in 0..64 {
		f := u32(0)
		g := 0
		if i < 16 {
			f = (b & c) | (~b & d)
			g = i
		} else if i < 32 {
			f = (d & b) | (~d & c)
			g = (5 * i + 1) & 15
		} else if i < 48 {
			f = b ^ c ^ d
			g = (3 * i + 5) & 15
		} else {
			f = c ^ (b | ~d)
			g = (7 * i) & 15
		}
		mixed :: a + f + c_sines[i] + words[g]
		shift :: c_shifts[i]
		a = d
		d = c
		c = b
		b = b + ((mixed << shift) | (mixed >> (u32(32) - shift)))
	}
	h.state[0] += a
	h.state[1] += b
	h.state[2] += c
	h.state[3] += d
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
		d.write_byte(u8((bit_len >> u64(i * 8)) & 0xFF))
	}
	out := [size]u8{}
	for i in 0..size {
		out[i] = u8((d.state[i / 4] >> u32((i % 4) * 8)) & 0xFF)
	}
	return out
}

// sum writes the digest to the first `size` bytes of `out`.
pub fn (h &Hasher) sum(out &[]u8) ! {
	if out.len < size {
		return error('md5: digest output must be at least ${size} bytes, got ${out.len}')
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

// sum returns the MD5 digest of `data`.
pub fn sum(data []u8, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	h := make_hasher()
	h.write(data)
	out := []u8{len: size, @allocator: alloc}
	h.sum(&out) or { panic(err.msg()) }
	return out
}
