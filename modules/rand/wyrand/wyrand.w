// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

$import mem
$import rand.seed

// Redefinition of some constants that we will need for pseudorandom number generation.
wyp0 :: u64(0x2d358dccaa6c78a5)
wyp1 :: u64(0x8bb84b93962eacc9)

pub seed_len :: 2

// WyRandRNG is a RNG based on the WyHash hashing algorithm.
pub struct WyRandRNG {
	state      u64 = seed.time_seed_64()
	bytes_left int
	buffer     u64
}

// seed sets the seed, needs only two `u32`s in little-endian format as [lower, higher].
pub fn (rng &WyRandRNG) seed(seed_data []u32) {
	if seed_data.len != 2 {
		eprintln('WyRandRNG needs 2 32-bit unsigned integers as the seed.')
		exit(1)
	}
	rng.state = u64(seed_data[0]) | (u64(seed_data[1]) << 32)
	rng.bytes_left = 0
	rng.buffer = 0
}

// byte returns a uniformly distributed pseudorandom 8-bit unsigned positive `byte`.
@[inline]
pub fn (rng &WyRandRNG) u8() u8 {
	// Can we extract a value from the buffer?
	if rng.bytes_left >= 1 {
		rng.bytes_left -= 1
		value := u8(rng.buffer)
		rng.buffer >>= 8
		return value
	}
	// Add a new value to the buffer
	rng.buffer = rng.u64()
	rng.bytes_left = 7
	value := u8(rng.buffer)
	rng.buffer >>= 8
	return value
}

// u16 returns a pseudorandom 16bit int in range `[0, 2¹⁶)`.
@[inline]
pub fn (rng &WyRandRNG) u16() u16 {
	if rng.bytes_left >= 2 {
		rng.bytes_left -= 2
		value := u16(rng.buffer)
		rng.buffer >>= 16
		return value
	}
	ans := rng.u64()
	rng.buffer = ans >> 16
	rng.bytes_left = 6
	return u16(ans)
}

// u32 returns a pseudorandom 32bit int in range `[0, 2³²)`.
@[inline]
pub fn (rng &WyRandRNG) u32() u32 {
	if rng.bytes_left >= 4 {
		rng.bytes_left -= 4
		value := u32(rng.buffer)
		rng.buffer >>= 32
		return value
	}
	ans := rng.u64()
	rng.buffer = ans >> 32
	rng.bytes_left = 4
	return u32(ans)
}

// block_size returns the number of bits that the RNG can produce in a single iteration.
@[inline]
pub fn (rng &WyRandRNG) block_size() int {
	return 64
}

// free should be called when the generator is no longer needed
pub fn (rng &WyRandRNG) free(a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	alloc.free(&void(rng))
}

// wymum is the portable branch of `_wymum` from V's wyhash C header.
fn wymum(a &u64, b &u64) {
	ha := *a >> 32
	hb := *b >> 32
	la := u64(u32(*a))
	lb := u64(u32(*b))
	rh := ha * hb
	rm0 := ha * lb
	rm1 := hb * la
	rl := la * lb
	t := rl + (rm0 << 32)
	c := if t < rl { u64(1) } else { u64(0) }
	lo := t + (rm1 << 32)
	c += if lo < t { u64(1) } else { u64(0) }
	hi := rh + (rm0 >> 32) + (rm1 >> 32) + c
	*a = lo
	*b = hi
}

// wymix is `_wymix` from V's wyhash C header.
fn wymix(a u64, b u64) u64 {
	ma := a
	mb := b
	wymum(&ma, &mb)
	return ma ^ mb
}

// u64 returns a pseudorandom 64bit int in range `[0, 2⁶⁴)`.
@[inline]
pub fn (rng &WyRandRNG) u64() u64 {
	seed1 := rng.state
	seed1 += wyp0
	rng.state = seed1
	return wymix(seed1 ^ wyp1, seed1)
}
