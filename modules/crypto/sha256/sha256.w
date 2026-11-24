// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `sha256` implements the SHA-256 and SHA-224 hash algorithms as defined in FIPS 180-4.
//
// ```w
// h := sha256.make_hasher()
// h.write('abc'.bytes())
// digest := h.digest()
// ```
$import mem

pub size :: 32 // SHA-256 digest size in bytes
pub size_224 :: 28 // SHA-224 digest size in bytes
pub block_size :: 64 // block size in bytes

c_round_constants :: [64]u32{
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

// Hasher is an allocation free running SHA-256 or SHA-224 hash.
pub struct Hasher {
	state       [8]u32
	block       [block_size]u8
	block_len   int
	total_len   u64 // bytes written so far
	digest_size int = size
}

// make_hasher returns a fresh SHA-256 `Hasher`.
pub fn make_hasher() Hasher {
	return Hasher{
		state: [8]u32{0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19}
	}
}

// make_hasher224 returns a fresh SHA-224 `Hasher`.
pub fn make_hasher224() Hasher {
	return Hasher{
		state:       [8]u32{0xc1059ed8, 0x367cd507, 0x3070dd17, 0xf70e5939, 0xffc00b31, 0x68581511, 0x64f98fa7, 0xbefa4fa4}
		digest_size: size_224
	}
}

// reset resets `h`.
pub fn (h &Hasher) reset() {
	if h.digest_size == size_224 {
		*h = make_hasher224()
	} else {
		*h = make_hasher()
	}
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
fn rotate_right(x u32, shift u32) u32 {
	return (x >> shift) | (x << (u32(32) - shift))
}

fn (h &Hasher) process_block() {
	words := [64]u32{}
	for i in 0..16 {
		words[i] = u32(h.block[i * 4]) << 24 | u32(h.block[i * 4 + 1]) << 16 | u32(h.block[i * 4 + 2]) << 8 | u32(h.block[i * 4 + 3])
	}
	for i in 16..64 {
		low :: words[i - 15]
		high :: words[i - 2]
		sigma0 :: rotate_right(low, 7) ^ rotate_right(low, 18) ^ (low >> 3)
		sigma1 :: rotate_right(high, 17) ^ rotate_right(high, 19) ^ (high >> 10)
		words[i] = words[i - 16] + sigma0 + words[i - 7] + sigma1
	}
	a := h.state[0]
	b := h.state[1]
	c := h.state[2]
	d := h.state[3]
	e := h.state[4]
	f := h.state[5]
	g := h.state[6]
	k := h.state[7]
	for i in 0..64 {
		sum1 :: rotate_right(e, 6) ^ rotate_right(e, 11) ^ rotate_right(e, 25)
		choice :: (e & f) ^ (~e & g)
		temp1 :: k + sum1 + choice + c_round_constants[i] + words[i]
		sum0 :: rotate_right(a, 2) ^ rotate_right(a, 13) ^ rotate_right(a, 22)
		majority :: (a & b) ^ (a & c) ^ (b & c)
		temp2 :: sum0 + majority
		k = g
		g = f
		f = e
		e = d + temp1
		d = c
		c = b
		b = a
		a = temp1 + temp2
	}
	h.state[0] += a
	h.state[1] += b
	h.state[2] += c
	h.state[3] += d
	h.state[4] += e
	h.state[5] += f
	h.state[6] += g
	h.state[7] += k
}

// digest returns the digest of all bytes written so far, a SHA-224 digest is the first `size_224` bytes.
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

// sum writes the digest to the first `h.size()` bytes of `out`.
pub fn (h &Hasher) sum(out &[]u8) ! {
	if out.len < h.digest_size {
		return error('sha256: digest output must be at least ${h.digest_size} bytes, got ${out.len}')
	}
	digest :: h.digest()
	for i in 0..h.digest_size {
		out[i] = digest[i]
	}
}

// size returns digest size in bytes.
pub fn (h &Hasher) size() int {
	return h.digest_size
}

// block_size returns the HMAC block size in bytes.
pub fn (h &Hasher) block_size() int {
	return block_size
}

// sum returns the SHA-256 digest of `data`.
pub fn sum(data []u8, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	h := make_hasher()
	h.write(data)
	out := []u8{len: size, @allocator: alloc}
	h.sum(&out) or { panic(err.msg()) }
	return out
}

// sum224 returns the SHA-224 digest of `data`.
pub fn sum224(data []u8, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	h := make_hasher224()
	h.write(data)
	out := []u8{len: size_224, @allocator: alloc}
	h.sum(&out) or { panic(err.msg()) }
	return out
}
