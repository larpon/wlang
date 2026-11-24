// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `sha512` implements the SHA-512 and SHA-384 hash algorithms as defined in FIPS 180-4.
//
// ```w
// h := sha512.make_hasher()
// h.write('abc'.bytes())
// digest := h.digest()
// ```
$import mem

pub size :: 64 // SHA-512 digest size in bytes
pub size_384 :: 48 // SHA-384 digest size in bytes
pub block_size :: 128 // block size in bytes

c_round_constants :: [80]u64{
	0x428a2f98d728ae22, 0x7137449123ef65cd, 0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc,
	0x3956c25bf348b538, 0x59f111f1b605d019, 0x923f82a4af194f9b, 0xab1c5ed5da6d8118,
	0xd807aa98a3030242, 0x12835b0145706fbe, 0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2,
	0x72be5d74f27b896f, 0x80deb1fe3b1696b1, 0x9bdc06a725c71235, 0xc19bf174cf692694,
	0xe49b69c19ef14ad2, 0xefbe4786384f25e3, 0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65,
	0x2de92c6f592b0275, 0x4a7484aa6ea6e483, 0x5cb0a9dcbd41fbd4, 0x76f988da831153b5,
	0x983e5152ee66dfab, 0xa831c66d2db43210, 0xb00327c898fb213f, 0xbf597fc7beef0ee4,
	0xc6e00bf33da88fc2, 0xd5a79147930aa725, 0x06ca6351e003826f, 0x142929670a0e6e70,
	0x27b70a8546d22ffc, 0x2e1b21385c26c926, 0x4d2c6dfc5ac42aed, 0x53380d139d95b3df,
	0x650a73548baf63de, 0x766a0abb3c77b2a8, 0x81c2c92e47edaee6, 0x92722c851482353b,
	0xa2bfe8a14cf10364, 0xa81a664bbc423001, 0xc24b8b70d0f89791, 0xc76c51a30654be30,
	0xd192e819d6ef5218, 0xd69906245565a910, 0xf40e35855771202a, 0x106aa07032bbd1b8,
	0x19a4c116b8d2d0c8, 0x1e376c085141ab53, 0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8,
	0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb, 0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3,
	0x748f82ee5defb2fc, 0x78a5636f43172f60, 0x84c87814a1f0ab72, 0x8cc702081a6439ec,
	0x90befffa23631e28, 0xa4506cebde82bde9, 0xbef9a3f7b2c67915, 0xc67178f2e372532b,
	0xca273eceea26619c, 0xd186b8c721c0c207, 0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178,
	0x06f067aa72176fba, 0x0a637dc5a2c898a6, 0x113f9804bef90dae, 0x1b710b35131c471b,
	0x28db77f523047d84, 0x32caab7b40c72493, 0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c,
	0x4cc5d4becb3e42b6, 0x597f299cfc657e2a, 0x5fcb6fab3ad6faec, 0x6c44198c4a475817,
}

// Hasher is an allocation free running SHA-512 or SHA-384 hash.
pub struct Hasher {
	state       [8]u64
	block       [block_size]u8
	block_len   int
	total_len   u64 // bytes written so far
	digest_size int = size
}

// make_hasher returns a fresh SHA-512 `Hasher`.
pub fn make_hasher() Hasher {
	return Hasher{
		state: [8]u64{
			0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1,
			0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179,
		}
	}
}

// make_hasher384 returns a fresh SHA-384 `Hasher`.
pub fn make_hasher384() Hasher {
	return Hasher{
		state:       [8]u64{
			0xcbbb9d5dc1059ed8, 0x629a292a367cd507, 0x9159015a3070dd17, 0x152fecd8f70e5939,
			0x67332667ffc00b31, 0x8eb44a8768581511, 0xdb0c2e0d64f98fa7, 0x47b5481dbefa4fa4,
		}
		digest_size: size_384
	}
}

// reset resets `h`.
pub fn (h &Hasher) reset() {
	if h.digest_size == size_384 {
		*h = make_hasher384()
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
fn rotate_right(x u64, shift u64) u64 {
	return (x >> shift) | (x << (u64(64) - shift))
}

fn (h &Hasher) process_block() {
	words := [80]u64{}
	for i in 0..16 {
		word := u64(0)
		for j in 0..8 {
			word = (word << 8) | u64(h.block[i * 8 + j])
		}
		words[i] = word
	}
	for i in 16..80 {
		low :: words[i - 15]
		high :: words[i - 2]
		sigma0 :: rotate_right(low, 1) ^ rotate_right(low, 8) ^ (low >> 7)
		sigma1 :: rotate_right(high, 19) ^ rotate_right(high, 61) ^ (high >> 6)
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
	for i in 0..80 {
		sum1 :: rotate_right(e, 14) ^ rotate_right(e, 18) ^ rotate_right(e, 41)
		choice :: (e & f) ^ (~e & g)
		temp1 :: k + sum1 + choice + c_round_constants[i] + words[i]
		sum0 :: rotate_right(a, 28) ^ rotate_right(a, 34) ^ rotate_right(a, 39)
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

// digest returns the digest of all bytes written so far, a SHA-384 digest is the first `size_384` bytes.
// NOTE: `h` is not mutated so more bytes can safely be written after a call to digest
pub fn (h &Hasher) digest() [size]u8 {
	d := *h
	bit_len :: d.total_len * 8
	d.write_byte(0x80)
	for d.block_len != 112 {
		d.write_byte(0)
	}
	// length is 128 bits high 64 bits are zero for less than 2^61 bytes
	for _ in 0..8 {
		d.write_byte(0)
	}
	for i in 0..8 {
		d.write_byte(u8((bit_len >> u64(56 - i * 8)) & 0xFF))
	}
	out := [size]u8{}
	for i in 0..size {
		out[i] = u8((d.state[i / 8] >> u64(56 - (i % 8) * 8)) & 0xFF)
	}
	return out
}

// sum writes the digest to the first `h.size()` bytes of `out`.
pub fn (h &Hasher) sum(out &[]u8) ! {
	if out.len < h.digest_size {
		return error('sha512: digest output must be at least ${h.digest_size} bytes, got ${out.len}')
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

// sum returns the SHA-512 digest of `data`.
pub fn sum(data []u8, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	h := make_hasher()
	h.write(data)
	out := []u8{len: size, @allocator: alloc}
	h.sum(&out) or { panic(err.msg()) }
	return out
}

// sum384 returns the SHA-384 digest of `data`.
pub fn sum384(data []u8, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	h := make_hasher384()
	h.write(data)
	out := []u8{len: size_384, @allocator: alloc}
	h.sum(&out) or { panic(err.msg()) }
	return out
}
