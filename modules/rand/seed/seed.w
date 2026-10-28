// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

$import mem
$import time

// nr_next returns a next value based on the previous value `prev`.
@[inline]
fn nr_next(prev u32) u32 {
	return prev * 1664525 + 1013904223
}

// time_seed_array returns the required number of u32s generated from system time.
pub fn time_seed_array(count int, a mem.Allocator) []u32 {
	alloc :: __pick_allocator(a, context.@allocator)
	ctime := time.sys_mono_now()
	seed_ := u32(ctime >> 32 ^ (ctime & 0x0000_0000_FFFF_FFFF))
	seed_data := []u32{cap: count, @allocator: alloc}
	for _ in 0..count {
		seed_ = nr_next(seed_)
		seed_data << nr_next(seed_)
	}
	return seed_data
}

// time_seed_32 returns a 32-bit seed generated from system time.
pub fn time_seed_32() u32 {
	sa := time_seed_array(1)
	res := sa[0]
	sa.free()
	return res
}

// time_seed_64 returns a 64-bit seed generated from system time.
pub fn time_seed_64() u64 {
	seed_data := time_seed_array(2)
	lower := u64(seed_data[0])
	upper := u64(seed_data[1])
	seed_data.free()
	res := lower | (upper << 32)
	return res
}
