// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// This module implements a FNV-1a hash.
// (see https://en.wikipedia.org/wiki/Fowler–Noll–Vo_hash_function)

c_fnv64_prime :: u64(1099511628211)
c_fnv64_offset_basis :: u64(14695981039346656037)
c_fnv32_offset_basis :: u32(2166136261)
c_fnv32_prime :: u32(16777619)

// sum32_string returns a fnv1a hash of the string, described by `data`
@[inline]
pub fn sum32_string(data string) u32 {
	hash := c_fnv32_offset_basis
	for i := 0; i < int(data.len); i++ {
		hash = (hash ^ u32(data.str[i])) * c_fnv32_prime
	}
	return hash
}

// sum32 returns a fnv1a hash of the memory block, described by the dynamic
// byte array `data`.
@[inline]
pub fn sum32(data []u8) u32 {
	hash := c_fnv32_offset_basis
	for i := 0; i < data.len; i++ {
		hash = (hash ^ u32(data[i])) * c_fnv32_prime
	}
	return hash
}

// sum32_bytes returns a fnv1a hash of `data_len` bytes starting at
// the address in the given &byte pointer `data`.
@[inline]
pub fn sum32_bytes(data &u8, data_len int) u32 {
	hash := c_fnv32_offset_basis
	for i := 0; i < data_len; i++ {
		hash = (hash ^ u32(data[i])) * c_fnv32_prime
	}
	return hash
}

// sum64_string returns a fnv1a hash of the string, described by `data`
@[inline]
pub fn sum64_string(data string) u64 {
	hash := c_fnv64_offset_basis
	for i := 0; i < int(data.len); i++ {
		hash = (hash ^ u64(data.str[i])) * c_fnv64_prime
	}
	return hash
}

// sum64 returns a fnv1a hash of the memory block, described by the dynamic
// byte array `data`.
@[inline]
pub fn sum64(data []u8) u64 {
	hash := c_fnv64_offset_basis
	for i := 0; i < data.len; i++ {
		hash = (hash ^ u64(data[i])) * c_fnv64_prime
	}
	return hash
}

// sum64_bytes returns a fnv1a hash of `data_len` bytes starting at
// the address in the given &byte pointer `data`.
@[inline]
pub fn sum64_bytes(data &u8, data_len int) u64 {
	hash := c_fnv64_offset_basis
	for i := 0; i < data_len; i++ {
		hash = (hash ^ u64(data[i])) * c_fnv64_prime
	}
	return hash
}
