// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module originally contributed by Subhomoy Haldar see examples/ports/v/LICENSE

$import mem
$import math.bits
$import rand.config
$import rand.wyrand
$import time

// PRNG is a common interface for all PRNGs that can be used seamlessly with the rand modules's API.
// NOTE: Make sure all PRNG variants implement these to ensure _all_ functions can be used with the generator.
pub struct PRNG {
	obj         &void
	seed_       fn (obj &void, seed_data []u32)
	u8_         fn (obj &void) u8
	u16_        fn (obj &void) u16
	u32_        fn (obj &void) u32
	u64_        fn (obj &void) u64
	block_size_ fn (obj &void) int
	free_       fn (obj &void, a mem.Allocator)
}

// new_prng returns the generator `rng` as a `PRNG`.
pub fn new_prng(rng &$T) &PRNG {
	return &PRNG{
		obj:         rng
		seed_:       fn(obj &void, seed_data []u32) {
			(&T(obj)).seed(seed_data)
		}
		u8_:         fn(obj &void) u8 {
			return (&T(obj)).u8()
		}
		u16_:        fn(obj &void) u16 {
			return (&T(obj)).u16()
		}
		u32_:        fn(obj &void) u32 {
			return (&T(obj)).u32()
		}
		u64_:        fn(obj &void) u64 {
			return (&T(obj)).u64()
		}
		block_size_: fn(obj &void) int {
			return (&T(obj)).block_size()
		}
		free_:       fn(obj &void, a mem.Allocator) {
			(&T(obj)).free(a)
		}
	}
}

pub fn (rng &PRNG) seed(seed_data []u32) {
	rng.seed_(rng.obj, seed_data)
}

@[inline]
pub fn (rng &PRNG) u8() u8 {
	return rng.u8_(rng.obj)
}

@[inline]
pub fn (rng &PRNG) u16() u16 {
	return rng.u16_(rng.obj)
}

@[inline]
pub fn (rng &PRNG) u32() u32 {
	return rng.u32_(rng.obj)
}

@[inline]
pub fn (rng &PRNG) u64() u64 {
	return rng.u64_(rng.obj)
}

@[inline]
pub fn (rng &PRNG) block_size() int {
	return rng.block_size_(rng.obj)
}

pub fn (rng &PRNG) free(a mem.Allocator) {
	rng.free_(rng.obj, a)
}

// default_rng is used by the module level public APIs like rand.u8() etc.
default_rng := new_default(allocator: mem.default_allocator())

// new_default returns a new instance of the default RNG. If the seed is not provided, the current time will be used to seed the instance.
pub fn new_default(config_ config.PRNGConfigStruct) &PRNG {
	rng := &wyrand.WyRandRNG{
		@allocator: __pick_allocator(config_.allocator, context.@allocator)
	}
	rng.seed(config_.seed_)
	config_.seed_.free()
	return new_prng(rng)
}

// get_current_rng returns the PRNG instance currently in use. If it is not changed, it will be an instance of wyrand.WyRandRNG.
pub fn get_current_rng() &PRNG {
	return default_rng
}

// set_rng changes the default RNG from wyrand.WyRandRNG (or whatever the last RNG was).
// Note that this new RNG must be seeded manually with a constant seed or the
// `seed.time_seed_array()` method. Also, it is recommended to store the old RNG in a variable and
// should be restored if work with the custom RNG is complete. It is not necessary to restore if the
// program terminates soon afterwards.
pub fn set_rng(rng &PRNG) {
	default_rng = rng
}

// seed sets the given array of `u32` values as the seed for the `default_rng`.
// NOTE: the default_rng is already seeded with a *time dependent value*,
// so if you just need some randomness, for a game/simulation, and you do not need
// reproducibility, just use it, without calling rand.seed() to do explicit seeding.
// The default_rng is an instance of WyRandRNG which takes 2 u32 values.
// When using a custom RNG, make sure to use the correct number of u32s.
pub fn seed(seed []u32) {
	default_rng.seed(seed)
}

// bytes returns a buffer of `bytes_needed` random bytes
pub fn (rng &$T) bytes(bytes_needed int, a mem.Allocator) ![]u8 {
	if bytes_needed < 0 {
		return error('can not read < 0 random bytes')
	}

	alloc :: __pick_allocator(a, context.@allocator)
	buffer := []u8{len: bytes_needed, @allocator: alloc}
	read_internal(rng, &buffer)

	return buffer
}

// read fills in `buf` with a maximum of `buf.len` random bytes.
pub fn (rng &$T) read(buf &[]u8) {
	read_internal(rng, buf)
}

// i32n returns a uniformly distributed pseudorandom 32-bit signed positive `i32` in range `[0, max)`.
@[inline]
pub fn (rng &$T) i32n(max i32) !i32 {
	return i32(rng.intn(max)!)
}

// u32n returns a uniformly distributed pseudorandom 32-bit unsigned positive `u32` in range `[0, max)`.
pub fn (rng &$T) u32n(max u32) !u32 {
	if max == 0 {
		return error('max must be positive integer')
	}
	// Owing to the pigeon-hole principle, we can't simply do
	// val := rng.u32() % max.
	// It'll wreck the properties of the distribution unless
	// max evenly divides 2^32. So we divide evenly to
	// the closest power of two. Then we loop until we find
	// an int in the required range
	bit_len :: bits.len_32(max)
	if bit_len == 32 {
		for {
			value := rng.u32()
			if value < max {
				return value
			}
		}
	} else {
		mask := if bit_len == 31 {
			u32(0x7FFFFFFF)
		} else {
			(u32(1) << (bit_len + 1)) - 1
		}
		for {
			value :: rng.u32() & mask
			if value < max {
				return value
			}
		}
	}
	return u32(0)
}

// u64n returns a uniformly distributed pseudorandom 64-bit signed positive `u64` in range `[0, max)`.
pub fn (rng &$T) u64n(max u64) !u64 {
	if max == 0 {
		return error('max must be positive integer')
	}
	bit_len :: bits.len_64(max)
	if bit_len == 64 {
		for {
			value := rng.u64()
			if value < max {
				return value
			}
		}
	} else {
		mask := if bit_len == 63 {
			u64(0x7FFFFFFFFFFFFFFF)
		} else {
			(u64(1) << (bit_len + 1)) - 1
		}
		for {
			value :: rng.u64() & mask
			if value < max {
				return value
			}
		}
	}
	return u64(0)
}

// u32_in_range returns a uniformly distributed pseudorandom 32-bit unsigned `u32` in range `[min, max)`.
pub fn (rng &$T) u32_in_range(min u32, max u32) !u32 {
	if max <= min {
		return error('max must be greater than min')
	}
	return min + rng.u32n(max - min)!
}

// u64_in_range returns a uniformly distributed pseudorandom 64-bit unsigned `u64` in range `[min, max)`.
pub fn (rng &$T) u64_in_range(min u64, max u64) !u64 {
	if max <= min {
		return error('max must be greater than min')
	}
	return min + rng.u64n(max - min)!
}

// i8 returns a (possibly negative) pseudorandom 8-bit `i8`.
@[inline]
pub fn (rng &$T) i8() i8 {
	return i8(rng.u8())
}

// i16 returns a (possibly negative) pseudorandom 16-bit `i16`.
@[inline]
pub fn (rng &$T) i16() i16 {
	return i16(rng.u16())
}

// i32 returns a (possibly negative) pseudorandom 32-bit `i32`.
@[inline]
pub fn (rng &$T) i32() i32 {
	return i32(rng.u32())
}

// int returns a (possibly negative) pseudorandom 32-bit `int`.
@[inline]
pub fn (rng &$T) int() int {
	return int(rng.u32())
}

// i64 returns a (possibly negative) pseudorandom 64-bit `i64`.
@[inline]
pub fn (rng &$T) i64() i64 {
	return i64(rng.u64())
}

// int31 returns a positive pseudorandom 31-bit `int`.
@[inline]
pub fn (rng &$T) int31() int {
	return int(rng.u32() & u32(0x7FFFFFFF)) // Set the 32nd bit to 0.
}

// int63 returns a positive pseudorandom 63-bit `i64`.
@[inline]
pub fn (rng &$T) int63() i64 {
	return i64(rng.u64() & u64(0x7FFFFFFFFFFFFFFF)) // Set the 64th bit to 0.
}

// intn returns a pseudorandom `int` in range `[0, max)`.
pub fn (rng &$T) intn(max int) !int {
	if max <= 0 {
		return error('max has to be positive.')
	}
	return int(rng.u32n(u32(max))!)
}

// i64n returns a pseudorandom int that lies in `[0, max)`.
pub fn (rng &$T) i64n(max i64) !i64 {
	if max <= 0 {
		return error('max has to be positive.')
	}
	return i64(rng.u64n(u64(max))!)
}

// int_in_range returns a pseudorandom `int` in range `[min, max)`.
pub fn (rng &$T) int_in_range(min int, max int) !int {
	if max <= min {
		return error('max must be greater than min')
	}
	// This supports negative ranges like [-10, -5) because the difference is positive
	return min + rng.intn(max - min)!
}

// int_in_range returns a pseudorandom `int` in range `[min, max)`.
pub fn (rng &$T) i32_in_range(min i32, max i32) !i32 {
	if max <= min {
		return error('max must be greater than min')
	}
	// This supports negative ranges like [-10, -5) because the difference is positive
	return min + i32(rng.intn(max - min)!)
}

// i64_in_range returns a pseudorandom `i64` in range `[min, max)`.
pub fn (rng &$T) i64_in_range(min i64, max i64) !i64 {
	if max <= min {
		return error('max must be greater than min')
	}
	return min + rng.i64n(max - min)!
}

// smallest mantissa with exponent 0 (un normalized)
reciprocal_2_23rd :: 1.0 / f64(u32(1) << 23)
reciprocal_2_52nd :: 1.0 / f64(u64(1) << 52)
ieee754_mantissa_f32_mask :: (u32(1) << 23) - 1 // 23 bits for f32
ieee754_mantissa_f64_mask :: (u64(1) << 52) - 1 // 52 bits for f64

// f32 returns a pseudorandom `f32` value in range `[0, 1)`
// using rng.u32() multiplied by an f64 constant.
@[inline]
pub fn (rng &$T) f32() f32 {
	return f32(f64(rng.u32() >> 9) * reciprocal_2_23rd)
}

// f32cp returns a pseudorandom `f32` value in range `[0, 1)`
// with full precision (mantissa random between 0 and 1
// and the exponent varies as well.)
// See https://allendowney.com/research/rand/ for background on the method.
pub fn (rng &$T) f32cp() f32 {
	x := rng.u32()
	exp := u32(126)
	mask := u32(1) << 31

	// check if prng returns 0; rare but keep looking for precision
	if x == 0 {
		x = rng.u32()
		exp -= 31
	}
	// count leading one bits and scale exponent accordingly
	for {
		if x & mask != 0 {
			mask >>= 1
			exp -= 1
		} else {
			break
		}
	}
	// if we used any high-order mantissa bits; replace x
	if exp < (126 - 8) {
		x = rng.u32()
	}

	// Assumes little-endian IEEE floating point.
	x = (exp << 23) | (x >> 8) & ieee754_mantissa_f32_mask
	return bits.f32_from_bits(x)
}

// f64 returns a pseudorandom `f64` value in range `[0, 1)`
// using rng.u64() multiplied by a constant.
@[inline]
pub fn (rng &$T) f64() f64 {
	return f64(rng.u64() >> 12) * reciprocal_2_52nd
}

// f64cp returns a pseudorandom `f64` value in range `[0, 1)`
// with full precision (mantissa random between 0 and 1
// and the exponent varies as well.)
// See https://allendowney.com/research/rand/ for background on the method.
pub fn (rng &$T) f64cp() f64 {
	x := rng.u64()
	exp := u64(1022)
	mask := u64(1) << 63
	bitcount := u32(0)

	// check if prng returns 0; unlikely.
	if x == 0 {
		x = rng.u64()
		exp -= 31
	}
	// count leading one bits and scale exponent accordingly
	for {
		if x & mask != 0 {
			mask >>= 1
			bitcount += 1
		} else {
			break
		}
	}
	exp -= bitcount
	if bitcount > 11 {
		x = rng.u64()
	}
	x = (exp << 52) | (x & ieee754_mantissa_f64_mask)
	return bits.f64_from_bits(x)
}

// f32n returns a pseudorandom `f32` value in range `[0, max]`.
pub fn (rng &$T) f32n(max f32) !f32 {
	if max < 0 {
		return error('max has to be non-negative.')
	}
	return rng.f32() * max
}

// f64n returns a pseudorandom `f64` value in range `[0, max]`.
pub fn (rng &$T) f64n(max f64) !f64 {
	if max < 0 {
		return error('max has to be non-negative.')
	}
	return rng.f64() * max
}

// f32_in_range returns a pseudorandom `f32` in range `[min, max]`.
pub fn (rng &$T) f32_in_range(min f32, max f32) !f32 {
	if max < min {
		return error('max must be greater than or equal to min')
	}
	return min + rng.f32n(max - min)!
}

// i64_in_range returns a pseudorandom `i64` in range `[min, max]`.
pub fn (rng &$T) f64_in_range(min f64, max f64) !f64 {
	if max < min {
		return error('max must be greater than or equal to min')
	}
	return min + rng.f64n(max - min)!
}

// ulid generates an unique lexicographically sortable identifier.
// See https://github.com/ulid/spec .
// NOTE: ULIDs can leak timing information, if you make them public, because
// you can infer the rate at which some resource is being created, like
// users or business transactions.
// (https://news.ycombinator.com/item?id=14526173)
pub fn (rng &$T) ulid(a mem.Allocator) string {
	return internal_ulid_at_millisecond(rng, u64(time.utc().unix_milli()), a)
}

// ulid_at_millisecond does the same as `ulid` but takes a custom Unix millisecond timestamp via `unix_milli`.
pub fn (rng &$T) ulid_at_millisecond(unix_time_milli u64, a mem.Allocator) string {
	return internal_ulid_at_millisecond(rng, unix_time_milli, a)
}

// string_from_set returns a string of length `len` containing random characters sampled from the given `charset`.
pub fn (rng &$T) string_from_set(charset string, len int, a mem.Allocator) string {
	return internal_string_from_set(rng, charset, len, a)
}

// string returns a string of length `len` containing random characters in range `[a-zA-Z]`.
pub fn (rng &$T) string(len int, a mem.Allocator) string {
	return internal_string_from_set(rng, english_letters, len, a)
}

// hex returns a hexadecimal number of length `len` containing random characters in range `[a-f0-9]`.
pub fn (rng &$T) hex(len int, a mem.Allocator) string {
	return internal_string_from_set(rng, hex_chars, len, a)
}

// ascii returns a random string of the printable ASCII characters with length `len`.
pub fn (rng &$T) ascii(len int, a mem.Allocator) string {
	return internal_string_from_set(rng, ascii_chars, len, a)
}

// fill_buffer_from_set fills the mutable `buf` with random characters from the given `charset`
pub fn (rng &$T) fill_buffer_from_set(charset string, buf &[]u8) {
	internal_fill_buffer_from_set(rng, charset, buf)
}

// bernoulli returns true with a probability p. Note that 0 <= p <= 1.
pub fn (rng &$T) bernoulli(p f64) !bool {
	if p < 0 || p > 1 {
		return error('${p} is not a valid probability value.'@error)
	}
	return rng.f64() <= p
}

// normal returns a normally distributed pseudorandom f64 with mean `mu` and standard deviation `sigma`.
// By default, `mu` is 0.0 and `sigma` is 1.0.
// NOTE: Use normal_pair() instead if you're generating a lot of normal variates.
pub fn (rng &$T) normal(conf config.NormalConfigStruct) !f64 {
	pair :: rng.normal_pair(conf)!
	return pair.x
}

// NormalPairRetRes is a pair of normally distributed numbers.
pub struct NormalPairRetRes {
	x f64
	y f64
}

// normal_pair returns a pair of normally distributed pseudorandom f64 with mean `mu` and standard deviation `sigma`.
// By default, `mu` is 0.0 and `sigma` is 1.0.
pub fn (rng &$T) normal_pair(conf config.NormalConfigStruct) !NormalPairRetRes {
	if conf.sigma <= 0 {
		return error('Standard deviation must be positive')
	}
	// This is an implementation of the Marsaglia polar method
	// See: https://doi.org/10.1137%2F1006063
	// Also: https://en.wikipedia.org/wiki/Marsaglia_polar_method
	for {
		u :: rng.f64_in_range(-1, 1) or { 0.0 }
		v :: rng.f64_in_range(-1, 1) or { 0.0 }

		s := u * u + v * v
		if s >= 1 || s == 0 {
			continue
		}
		t :: msqrt(-2 * mlog(s) / s)
		x :: conf.mu + conf.sigma * t * u
		y :: conf.mu + conf.sigma * t * v
		return NormalPairRetRes{
			x: x
			y: y
		}
	}
	return error('Implementation error. Please file an issue.')
}

// binomial returns the number of successful trials out of n when the probability of success for each trial is p.
pub fn (rng &$T) binomial(n int, p f64) !int {
	if p < 0 || p > 1 {
		return error('${p} is not a valid probability value.'@error)
	}
	count := 0
	for _ in 0..n {
		if rng.bernoulli(p)! {
			count++
		}
	}
	return count
}

// exponential returns an exponentially distributed random number with the rate parameter lambda.
// It is expected that lambda is positive.
pub fn (rng &$T) exponential(lambda f64) f64 {
	if lambda <= 0 {
		panic('The rate (lambda) must be positive.')
	}
	// Use the inverse transform sampling method
	return -mlog(rng.f64()) / lambda
}

// shuffle randomly permutates the elements in `a`. The range for shuffling is
// optional and the entire array is shuffled by default. Leave the end as 0 to
// shuffle all elements until the end.
pub fn (rng &$T) shuffle(a &[]$U, config_ config.ShuffleConfigStruct) ! {
	config_.validate_for(a)!
	new_end := if config_.end == 0 { a.len } else { config_.end }

	// We implement the Fisher-Yates shuffle:
	// https://en.wikipedia.org/wiki/Fisher%E2%80%93Yates_shuffle#The_modern_algorithm

	for i in config_.start..new_end - 1 {
		x :: rng.int_in_range(i, new_end) or { i }
		// swap
		a_i :: a[i]
		a[i] = a[x]
		a[x] = a_i
	}
}

// shuffle_clone returns a random permutation of the elements in `a`.
// The permutation is done on a fresh clone of `a`, so `a` remains unchanged.
pub fn (rng &$T) shuffle_clone(a []$U, config_ config.ShuffleConfigStruct) ![]$U {
	res := a.clone()
	rng.shuffle(&res, config_)!
	return res
}

// choose samples k elements from the array without replacement.
// This means the indices cannot repeat and it restricts the sample size to be less than or equal to the size of the given array.
// Note that if the array has repeating elements, then the sample may have repeats as well.
pub fn (rng &$T) choose(array_ []$U, k int) ![]$U {
	n :: array_.len
	if k > n {
		return error('Cannot choose ${k} elements without replacement from a ${n}-element array.'@error)
	}
	results := []$U{len: k}
	indices := []int{len: n}
	for i in 0..n {
		indices[i] = i
	}
	rng.shuffle(&indices)!
	for i in 0..k {
		results[i] = array_[indices[i]]
	}
	indices.free()
	return results
}

// element returns a random element from the given array.
// Note that all the positions in the array have an equal chance of being selected. This means that if the array has repeating elements, then the probability of selecting a particular element is not uniform.
pub fn (rng &$T) element(array_ []$U) !$U {
	if array_.len == 0 {
		return error('Cannot choose an element from an empty array.')
	}
	return array_[rng.intn(array_.len)!]
}

// sample samples k elements from the array with replacement.
// This means the elements can repeat and the size of the sample may exceed the size of the array.
pub fn (rng &$T) sample(array_ []$U, k int) []$U {
	results := []$U{len: k}
	for i in 0..k {
		results[i] = array_[rng.intn(array_.len) or { 0 }]
	}
	return results
}

// u8 returns a uniformly distributed pseudorandom 8-bit unsigned positive `u8`.
@[inline]
pub fn u8() u8 {
	return default_rng.u8()
}

// u16 returns a uniformly distributed pseudorandom 16-bit unsigned positive `u16`.
@[inline]
pub fn u16() u16 {
	return default_rng.u16()
}

// u32 returns a uniformly distributed `u32` in range `[0, 2³²)`.
@[inline]
pub fn u32() u32 {
	return default_rng.u32()
}

// u64 returns a uniformly distributed `u64` in range `[0, 2⁶⁴)`.
@[inline]
pub fn u64() u64 {
	return default_rng.u64()
}

// u32n returns a uniformly distributed pseudorandom 32-bit signed positive `u32` in range `[0, max)`.
@[inline]
pub fn u32n(max u32) !u32 {
	return default_rng.u32n(max)
}

// u64n returns a uniformly distributed pseudorandom 64-bit signed positive `u64` in range `[0, max)`.
@[inline]
pub fn u64n(max u64) !u64 {
	return default_rng.u64n(max)
}

// u32_in_range returns a uniformly distributed pseudorandom 32-bit unsigned `u32` in range `[min, max)`.
@[inline]
pub fn u32_in_range(min u32, max u32) !u32 {
	return default_rng.u32_in_range(min, max)
}

// u64_in_range returns a uniformly distributed pseudorandom 64-bit unsigned `u64` in range `[min, max)`.
@[inline]
pub fn u64_in_range(min u64, max u64) !u64 {
	return default_rng.u64_in_range(min, max)
}

// i8 returns a uniformly distributed pseudorandom 8-bit signed (possibly negative) `i8`.
@[inline]
pub fn i8() i8 {
	return default_rng.i8()
}

// i16 returns a uniformly distributed pseudorandom 16-bit signed (possibly negative) `i16`.
@[inline]
pub fn i16() i16 {
	return default_rng.i16()
}

// i32 returns a uniformly distributed pseudorandom 32-bit signed (possibly negative) `i32`.
@[inline]
pub fn i32() i32 {
	return default_rng.i32()
}

// int returns a uniformly distributed pseudorandom 32-bit signed (possibly negative) `int`.
@[inline]
pub fn int() int {
	return default_rng.int()
}

// i32n returns a uniformly distributed pseudorandom 32-bit signed positive `i32` in range `[0, max)`.
@[inline]
pub fn i32n(max i32) !i32 {
	return default_rng.i32n(max)
}

// intn returns a uniformly distributed pseudorandom 32-bit signed positive `int` in range `[0, max)`.
@[inline]
pub fn intn(max int) !int {
	return default_rng.intn(max)
}

// int_in_range returns a uniformly distributed pseudorandom  32-bit signed int in range `[min, max)`.
// Both `min` and `max` can be negative, but we must have `min < max`.
@[inline]
pub fn int_in_range(min int, max int) !int {
	return default_rng.int_in_range(min, max)
}

// int_in_range returns a uniformly distributed pseudorandom  32-bit signed int in range `[min, max)`.
// Both `min` and `max` can be negative, but we must have `min < max`.
@[inline]
pub fn i32_in_range(min i32, max i32) !i32 {
	return default_rng.i32_in_range(min, max)
}

// int31 returns a uniformly distributed pseudorandom 31-bit signed positive `int`.
@[inline]
pub fn int31() int {
	return default_rng.int31()
}

// i64 returns a uniformly distributed pseudorandom 64-bit signed (possibly negative) `i64`.
@[inline]
pub fn i64() i64 {
	return default_rng.i64()
}

// i64n returns a uniformly distributed pseudorandom 64-bit signed positive `i64` in range `[0, max)`.
@[inline]
pub fn i64n(max i64) !i64 {
	return default_rng.i64n(max)
}

// i64_in_range returns a uniformly distributed pseudorandom 64-bit signed `i64` in range `[min, max)`.
@[inline]
pub fn i64_in_range(min i64, max i64) !i64 {
	return default_rng.i64_in_range(min, max)
}

// int63 returns a uniformly distributed pseudorandom 63-bit signed positive `i64`.
@[inline]
pub fn int63() i64 {
	return default_rng.int63()
}

// f32 returns a uniformly distributed 32-bit floating point in range `[0, 1)`.
@[inline]
pub fn f32() f32 {
	return default_rng.f32()
}

// f32cp returns a uniformly distributed 32-bit floating point in range `[0, 1)` with full precision mantissa.
@[inline]
pub fn f32cp() f32 {
	return default_rng.f32cp()
}

// f64 returns a uniformly distributed 64-bit floating point in range `[0, 1)`.
@[inline]
pub fn f64() f64 {
	return default_rng.f64()
}

// f64 returns a uniformly distributed 64-bit floating point in range `[0, 1)` with full precision mantissa.
@[inline]
pub fn f64cp() f64 {
	return default_rng.f64cp()
}

// f32n returns a uniformly distributed 32-bit floating point in range `[0, max)`.
@[inline]
pub fn f32n(max f32) !f32 {
	return default_rng.f32n(max)
}

// f64n returns a uniformly distributed 64-bit floating point in range `[0, max)`.
@[inline]
pub fn f64n(max f64) !f64 {
	return default_rng.f64n(max)
}

// f32_in_range returns a uniformly distributed 32-bit floating point in range `[min, max)`.
@[inline]
pub fn f32_in_range(min f32, max f32) !f32 {
	return default_rng.f32_in_range(min, max)
}

// f64_in_range returns a uniformly distributed 64-bit floating point in range `[min, max)`.
@[inline]
pub fn f64_in_range(min f64, max f64) !f64 {
	return default_rng.f64_in_range(min, max)
}

// bytes returns a buffer of `bytes_needed` random bytes.
pub fn bytes(bytes_needed int, a mem.Allocator) ![]u8 {
	return default_rng.bytes(bytes_needed, a)
}

// read fills in `buf` a maximum of `buf.len` random bytes.
pub fn read(buf &[]u8) {
	read_internal(default_rng, buf)
}

english_letters :: 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ'
hex_chars :: '0123456789abcdef'
ascii_chars :: '!"#$%&\'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ\\^_`abcdefghijklmnopqrstuvwxyz{|}~'

// ulid generates an unique lexicographically sortable identifier.
// See https://github.com/ulid/spec .
// NOTE: ULIDs can leak timing information, if you make them public, because
// you can infer the rate at which some resource is being created, like
// users or business transactions.
// (https://news.ycombinator.com/item?id=14526173)
pub fn ulid(a mem.Allocator) string {
	return default_rng.ulid(a)
}

// ulid_at_millisecond does the same as `ulid` but takes a custom Unix millisecond timestamp via `unix_milli`.
pub fn ulid_at_millisecond(unix_time_milli u64, a mem.Allocator) string {
	return default_rng.ulid_at_millisecond(unix_time_milli, a)
}

// string_from_set returns a string of length `len` containing random characters sampled from the given `charset`.
pub fn string_from_set(charset string, len int, a mem.Allocator) string {
	return default_rng.string_from_set(charset, len, a)
}

// fill_buffer_from_set fills the array `buf` with random characters sampled from the given `charset`
@[inline]
pub fn fill_buffer_from_set(charset string, buf &[]u8) {
	default_rng.fill_buffer_from_set(charset, buf)
}

// string returns a string of length `len` containing random characters in range `[a-zA-Z]`.
pub fn string(len int, a mem.Allocator) string {
	return string_from_set(english_letters, len, a)
}

// hex returns a hexadecimal number of length `len` containing random characters in range `[a-f0-9]`.
pub fn hex(len int, a mem.Allocator) string {
	return string_from_set(hex_chars, len, a)
}

// ascii returns a random string of the printable ASCII characters with length `len`.
pub fn ascii(len int, a mem.Allocator) string {
	return string_from_set(ascii_chars, len, a)
}

// shuffle randomly permutates the elements in `a`.
// The range for shuffling is optional and the entire array is shuffled by default.
// Leave the end as 0 to shuffle all elements until the end.
pub fn shuffle(a &[]$T, config_ config.ShuffleConfigStruct) ! {
	default_rng.shuffle(a, config_)!
}

// shuffle_clone returns a random permutation of the elements in `a`.
// The permutation is done on a fresh clone of `a`, so `a` remains unchanged.
pub fn shuffle_clone(a []$T, config_ config.ShuffleConfigStruct) ![]$T {
	return default_rng.shuffle_clone(a, config_)
}

// choose samples k elements from the array without replacement.
// This means the indices cannot repeat and it restricts the sample size to be less than or equal to the size of the given array.
// Note that if the array has repeating elements, then the sample may have repeats as well.
pub fn choose(array_ []$T, k int) ![]$T {
	return default_rng.choose(array_, k)
}

// element returns a random element from the given array.
// Note that all the positions in the array have an equal chance of being selected. This means that if the array has repeating elements, then the probability of selecting a particular element is not uniform.
pub fn element(array_ []$T) !$T {
	return default_rng.element(array_)
}

// sample samples k elements from the array with replacement.
// This means the elements can repeat and the size of the sample may exceed the size of the array.
pub fn sample(array_ []$T, k int) []$T {
	return default_rng.sample(array_, k)
}

// bernoulli returns true with a probability p. Note that 0 <= p <= 1.
pub fn bernoulli(p f64) !bool {
	return default_rng.bernoulli(p)
}

// normal returns a normally distributed pseudorandom f64 with mean `mu` and standard deviation `sigma`.
// By default, `mu` is 0.0 and `sigma` is 1.0.
// NOTE: Use normal_pair() instead if you're generating a lot of normal variates.
pub fn normal(config_ config.NormalConfigStruct) !f64 {
	return default_rng.normal(config_)
}

// normal_pair returns a pair of normally distributed pseudorandom f64 with mean `mu` and standard deviation `sigma`.
// By default, `mu` is 0.0 and `sigma` is 1.0.
pub fn normal_pair(config_ config.NormalConfigStruct) !NormalPairRetRes {
	return default_rng.normal_pair(config_)
}

// binomial returns the number of successful trials out of n when the probability of success for each trial is p.
pub fn binomial(n int, p f64) !int {
	return default_rng.binomial(n, p)
}

// exponential returns an exponentially distributed random number with the rate parameter `lambda`.
// It is expected that lambda is positive.
pub fn exponential(lambda f64) f64 {
	return default_rng.exponential(lambda)
}

// uuid_v4 generates a random (v4) UUID.
// See https://en.wikipedia.org/wiki/Universally_unique_identifier#Version_4_(random)
// See https://datatracker.ietf.org/doc/html/rfc9562#name-uuid-version-4
pub fn uuid_v4(a mem.Allocator) string {
	rand_1 := default_rng.u64()
	rand_2 := default_rng.u64()
	return internal_uuid(4, rand_1, rand_2, a)
}

@[inline]
fn internal_uuid(version u8, rand_1 u64, rand_2 u64, a mem.Allocator) string {
	// 0                   1                   2                   3
	// 0 1 2 3 4 5 6 7 8 9 0 1 2 3 4 5 6 7 8 9 0 1 2 3 4 5 6 7 8 9 0 1
	// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
	// |                            rand_1                             |
	// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
	// |           rand_1              |  ver  |        rand_1         |
	// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
	// |var|                        rand_2                             |
	// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
	// |                            rand_2                             |
	// +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
	parts := [8]u16{}
	parts[0] = u16(rand_1 >> 48)
	parts[1] = u16(rand_1 >> 32)
	parts[2] = u16(rand_1 >> 16)
	parts[3] = u16(rand_1)
	parts[4] = u16(rand_2 >> 48)
	parts[5] = u16(rand_2 >> 32)
	parts[6] = u16(rand_2 >> 16)
	parts[7] = u16(rand_2)
	parts[3] = (parts[3] & 0x0FFF) | (u16(version) << 12) // set version
	parts[4] = (parts[4] & 0x3FFF) | 0x8000 // set variant = 0b10
	alloc :: __pick_allocator(a, context.@allocator)
	buf := &u8(alloc.alloc(37))
	start := 0
	for i in 0..8 {
		val :: parts[i]
		buf[start] = hex_chars[(val >> 12) & 0xF]
		buf[start + 1] = hex_chars[(val >> 8) & 0xF]
		buf[start + 2] = hex_chars[(val >> 4) & 0xF]
		buf[start + 3] = hex_chars[val & 0xF]
		start += 4
		// insert `-` at specified locations
		if start in [4]int{8, 13, 18, 23} {
			buf[start] = `-`
			start++
		}
	}
	buf[36] = 0
	return string{
		str: buf
		len: 36
	}
}

// uuid_v7 generates a time-ordered (v7) UUID.
// See https://datatracker.ietf.org/doc/html/rfc9562#name-uuid-version-7
pub fn uuid_v7(a mem.Allocator) string {
	timestamp_48 :: u64(time.now().unix_milli()) << 16
	rand_1 := timestamp_48 | default_rng.u16()
	rand_2 := default_rng.u64()
	return internal_uuid(7, rand_1, rand_2, a)
}

pub struct UUIDSession {
	counter u8 // 6 bits session counter
}

// new_uuid_v7_session create a new session for generating uuid_v7.
// The 12 bits `rand_a` in the RFC 9652, is replaced by 6 bits
// sub-millisecond timestamp + 6 bits session counter.
// See https://git.postgresql.org/gitweb/?p=postgresql.git;a=commitdiff;h=78c5e141e9c139fc2ff36a220334e4aa25e1b0eb
pub fn new_uuid_v7_session() UUIDSession {
	return UUIDSession{}
}

// next get a new uuid_v7 from current session.
pub fn (u &UUIDSession) next(a mem.Allocator) string {
	timestamp :: u64(time.now().unix_nano())
	// make place for holding 4 bits `version`
	timestamp_shift_4bits :: (timestamp & 0xFFFF_FFFF_FFFF_0000) | ((timestamp & 0x0000_0000_0000_FFFF) >> 4)
	rand_1 := (timestamp_shift_4bits & 0xFFFF_FFFF_FFFF_FFC0) | u64(u.counter & 0x3F) // 6 bits session counter
	rand_2 := default_rng.u64()
	u.counter++
	return internal_uuid(7, rand_1, rand_2, a)
}

ulid_encoding :: '0123456789ABCDEFGHJKMNPQRSTVWXYZ'

fn internal_ulid_at_millisecond(rng &$T, unix_time_milli u64, a mem.Allocator) string {
	buflen :: 26
	alloc :: __pick_allocator(a, context.@allocator)
	buf := &u8(alloc.alloc(27))
	t := unix_time_milli
	i := 9
	for i >= 0 {
		buf[i] = ulid_encoding[t & 0x1F]
		t = t >> 5
		i--
	}
	// first rand set
	x := rng.u64()
	i = 10
	for i < 19 {
		buf[i] = ulid_encoding[x & 0x1F]
		x = x >> 5
		i++
	}
	// second rand set
	x = rng.u64()
	for i < 26 {
		buf[i] = ulid_encoding[x & 0x1F]
		x = x >> 5
		i++
	}
	buf[26] = 0
	return string{
		str: buf
		len: buflen
	}
}

fn internal_string_from_set(rng &$T, charset string, len int, a mem.Allocator) string {
	if len == 0 {
		return ''
	}
	alloc :: __pick_allocator(a, context.@allocator)
	buf := &u8(alloc.alloc(u64(len + 1)))
	for i in 0..len {
		buf[i] = charset[rng.u32() % u32(charset.len)]
	}
	buf[len] = 0
	return string{
		str: buf
		len: len
	}
}

fn internal_fill_buffer_from_set(rng &$T, charset string, buf &[]u8) {
	if buf.len == 0 {
		return
	}
	blen :: buf.len
	for i in 0..blen {
		buf[i] = charset[rng.u32() % u32(charset.len)]
	}
}

// NOTE: W has no module `init()`/`at_exit`, `default_rng` is a module global initialized at program start

fn read_32(rng &$T, buf &[]u8) {
	p32 := &u32(buf.data)
	u32s :: buf.len / 4
	for i in 0..u32s {
		p32[i] = rng.u32()
	}
	for i in u32s * 4..buf.len {
		buf[i] = rng.u8()
	}
}

fn read_64(rng &$T, buf &[]u8) {
	p64 := &u64(buf.data)
	if u64(p64) & 0xF != 0 {
		for i in 0..buf.len {
			buf[i] = rng.u8()
		}
		return
	}
	u64s :: buf.len / 8
	for i in 0..u64s {
		p64[i] = rng.u64()
	}
	for i in u64s * 8..buf.len {
		buf[i] = rng.u8()
	}
}

fn read_internal(rng &$T, buf &[]u8) {
	match rng.block_size() {
		32 {
			read_32(rng, buf)
		}
		64 {
			read_64(rng, buf)
		}
		else {
			for i in 0..buf.len {
				buf[i] = rng.u8()
			}
		}
	}
}

// NOTE: mini_math.v exists, so that we can avoid `import math`,
// just for the math.log and math.sqrt functions needed for the
// non uniform random number redistribution functions.
// Importing math is relatively heavy, both in terms of compilation
// speed (more source to process), and in terms of increases in the
// generated executable sizes (if the rest of the program does not use
// math already; many programs do not need math, for example the
// compiler itself does not, while needing random number generation.

sqrt2 :: 1.41421356237309504880168872420969807856967187537694807317667974

@[inline]
fn msqrt(a f64) f64 {
	if a == 0 {
		return a
	}
	x := a
	fe :: frexp(x)
	z :: fe.f
	ex :: fe.e
	w :: x
	// approximate square root of number between 0.5 and 1
	// relative error of approximation = 7.47e-3
	x = 4.173075996388649989089e-1 + 5.9016206709064458299663e-1 * z // adjust for odd powers of 2
	if (ex & 1) != 0 {
		x *= sqrt2
	}
	x = scalbn(x, ex >> 1)
	// newton iterations
	x = 0.5 * (x + w / x)
	x = 0.5 * (x + w / x)
	x = 0.5 * (x + w / x)
	return x
}

// a simplified approximation (without the edge cases), see math.log
fn mlog(a f64) f64 {
	ln2_lo := 1.90821492927058770002e-10
	ln2_hi :: 0.693147180369123816490
	l1 :: 0.6666666666666735130
	l2 :: 0.3999999999940941908
	l3 :: 0.2857142874366239149
	l4 :: 0.2222219843214978396
	l5 :: 0.1818357216161805012
	l6 := 0.1531383769920937332
	l7 := 0.1479819860511658591
	x := a
	fe :: frexp(x)
	f1 := fe.f
	ki := fe.e
	if f1 < sqrt2 / 2 {
		f1 *= 2
		ki--
	}
	f := f1 - 1
	k :: f64(ki)
	s :: f / (2 + f)
	s2 :: s * s
	s4 :: s2 * s2
	t1 :: s2 * (l1 + s4 * (l3 + s4 * (l5 + s4 * l7)))
	t2 :: s4 * (l2 + s4 * (l4 + s4 * l6))
	r := t1 + t2
	hfsq :: 0.5 * f * f
	return k * ln2_hi - ((hfsq - (s * (hfsq + r) + k * ln2_lo)) - f)
}

// FrexpRetRes is the fraction and the exponent `frexp` returns.
struct FrexpRetRes {
	f f64
	e int
}

fn frexp(x f64) FrexpRetRes {
	y := f64_bits(x)
	ee :: int((y >> 52) & 0x7ff)
	if ee == 0 {
		if x != 0.0 {
			x1p64 := f64_from_bits(u64(0x43f0000000000000))
			r :: frexp(x * x1p64)
			return FrexpRetRes{
				f: r.f
				e: r.e - 64
			}
		}
		return FrexpRetRes{
			f: x
			e: 0
		}
	} else if ee == 0x7ff {
		return FrexpRetRes{
			f: x
			e: 0
		}
	}
	e_ :: ee - 0x3fe
	y &= u64(0x800fffffffffffff)
	y |= u64(0x3fe0000000000000)
	return FrexpRetRes{
		f: f64_from_bits(y)
		e: e_
	}
}

fn scalbn(x f64, n_ int) f64 {
	n := n_
	x1p1023 :: f64_from_bits(u64(0x7fe0000000000000))
	x1p53 :: f64_from_bits(u64(0x4340000000000000))
	x1p_1022 :: f64_from_bits(u64(0x0010000000000000))
	y := x
	if n > 1023 {
		y *= x1p1023
		n -= 1023
		if n > 1023 {
			y *= x1p1023
			n -= 1023
			if n > 1023 {
				n = 1023
			}
		}
	} else if n < -1022 {
		/*
		make sure final n < -53 to avoid double
	rounding in the subnormal range
		*/
		y *= x1p_1022 * x1p53
		n += 1022 - 53
		if n < -1022 {
			y *= x1p_1022 * x1p53
			n += 1022 - 53
			if n < -1022 {
				n = -1022
			}
		}
	}
	return y * f64_from_bits(u64((0x3ff + n)) << 52)
}

@[inline]
fn f64_from_bits(b u64) f64 {
	return $to.<f64>(&b)
}

@[inline]
fn f64_bits(f f64) u64 {
	return $to.<u64>(&f)
}
