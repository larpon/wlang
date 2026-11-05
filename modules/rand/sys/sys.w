// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

$import mem
$import math.bits
$import rand.seed

libc :: $system_library 'libc'
$c libc {
	#include <stdlib.h>
}

fn c_rand() int $foreign libc 'rand'

fn c_srand(seed_ u32) $foreign libc 'srand'

// Implementation note:
// ====================
// C.rand returns a pseudorandom integer from 0 (inclusive) to C.RAND_MAX (exclusive)
// C.rand() is okay to use within its defined range.
// (See: https://web.archive.org/web/20180801210127/http://eternallyconfuzzled.com/arts/jsw_art_rand.aspx)
// The problem is, this value varies with the libc implementation. On windows,
// for example, RAND_MAX is usually a measly 32767, whereas on (newer) linux it's generally
// 2147483647. The repetition period also varies wildly. In order to provide more entropy
// without altering the underlying algorithm too much, this implementation simply
// requests for more random bits until the necessary width for the integers is achieved.

pub seed_len :: 1

// NOTE: `C.RAND_MAX` is a C macro, so the VM can not look it up
rand_limit :: $if @os.windows {
	u64(32767)
} $else {
	u64(2147483647)
}
rand_bitsize :: bits.len_64(rand_limit)
rand_bytesize :: rand_bitsize / 8
u16_iter_count :: calculate_iterations_for(16)
u32_iter_count :: calculate_iterations_for(32)
u64_iter_count :: calculate_iterations_for(64)

@[inline]
fn calculate_iterations_for(bits_ int) int {
	base :: bits_ / rand_bitsize
	extra :: if bits_ % rand_bitsize == 0 { 0 } else { 1 }
	return base + extra
}

// SysRNG is the PRNG provided by default in the libc implementiation that V uses.
pub struct SysRNG {
	bytes_left int
	buffer     u64
	seed_      u32 = seed.time_seed_32()
}

// r.seed() sets the seed of the accepting SysRNG to the given data.
pub fn (r &SysRNG) seed(seed_data []u32) {
	if seed_data.len != 1 {
		eprintln('SysRNG needs one 32-bit unsigned integer as the seed.')
		exit(1)
	}
	r.seed_ = seed_data[0]
	c_srand(r.seed_)
}

// r.default_rand() exposes the default behavior of the system's RNG
// (equivalent to calling C.rand()). Recommended for testing/comparison
// b/w V and other languages using libc and not for regular use.
// This is also a one-off feature of SysRNG, similar to the global seed
// situation. Other generators will not have this.
@[inline]
pub fn (r &SysRNG) default_rand() int {
	return c_rand()
}

// byte returns a uniformly distributed pseudorandom 8-bit unsigned positive `byte`.
@[inline]
pub fn (r &SysRNG) u8() u8 {
	if r.bytes_left >= 1 {
		r.bytes_left -= 1
		value := u8(r.buffer)
		r.buffer >>= 8
		return value
	}
	r.buffer = u64(r.default_rand())
	r.bytes_left = rand_bytesize - 1
	value :: u8(r.buffer)
	r.buffer >>= 8
	return value
}

// u16 returns a uniformly distributed pseudorandom 16-bit unsigned positive `u16`.
@[inline]
pub fn (r &SysRNG) u16() u16 {
	if r.bytes_left >= 2 {
		r.bytes_left -= 2
		value :: u16(r.buffer)
		r.buffer >>= 16
		return value
	}
	result := u16(c_rand())
	for i in 1..u16_iter_count {
		result = result ^ (u16(c_rand()) << (rand_bitsize * i))
	}
	return result
}

// u32 returns a uniformly distributed pseudorandom 32-bit unsigned positive `u32`.
@[inline]
pub fn (r &SysRNG) u32() u32 {
	result := u32(c_rand())
	for i in 1..u32_iter_count {
		result = result ^ (u32(c_rand()) << (rand_bitsize * i))
	}
	return result
}

// u64 returns a uniformly distributed pseudorandom 64-bit unsigned positive `u64`.
@[inline]
pub fn (r &SysRNG) u64() u64 {
	result := u64(c_rand())
	for i in 1..u64_iter_count {
		result = result ^ (u64(c_rand()) << (rand_bitsize * i))
	}
	return result
}

// block_size returns the number of bits that the RNG can produce in a single iteration.
@[inline]
pub fn (r &SysRNG) block_size() int {
	return rand_bitsize
}

// free should be called when the generator is no longer needed
pub fn (rng &SysRNG) free(a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	alloc.free(&void(rng))
}
