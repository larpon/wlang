// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module util

import os

// article returns the indefinite article that goes in front of `word`.
pub fn article(word string) string {
	return if word.len > 0 && word[0] in [`a`, `e`, `i`, `o`, `u`] { 'an' } else { 'a' }
}

pub fn index(arr []u8, ch u8, offset int, direction i8) int {
	if offset >= arr.len || offset < 0 {
		return -1
	}
	if direction > 0 { // forward
		slice := arr[offset..]
		for i := 0; i < slice.len; i++ {
			if slice[i] == ch {
				return offset + i
			}
		}
	} else { // backward
		slice := arr[..offset]
		for i := slice.len - 1; i >= 0; i-- {
			if slice[i] == ch {
				return i
			}
		}
	}
	return -1
}

pub const c_u8_size = sizeof(u8)
pub const c_u16_size = sizeof(u16)

union U16Bytes {
	value u16
	bytes [c_u16_size]u8
}

pub fn u16_to_fixed(v u16) [2]u8 {
	u16b := U16Bytes{
		value: v
	}
	return unsafe { u16b.bytes }
}

pub fn fixed_to_u16(b [2]u8) u16 {
	u16b := U16Bytes{
		bytes: b
	}
	return unsafe { u16b.value }
}

pub const c_u32_size = sizeof(u32)

union U32Bytes {
	value u32
	bytes [c_u32_size]u8
	// bytes [4]u8
}

pub fn u32_to_fixed(v u32) [4]u8 {
	u32b := U32Bytes{
		value: v
	}
	return unsafe { u32b.bytes }
}

pub fn fixed_to_u32(b [4]u8) u32 {
	u32b := U32Bytes{
		bytes: b
	}
	return unsafe { u32b.value }
}

pub const c_u64_size = sizeof(u64)

union U64Bytes {
	value u64
	bytes [c_u64_size]u8
	// bytes [8]u8
}

pub fn u64_to_fixed(v u64) [8]u8 {
	u64b := U64Bytes{
		value: v
	}
	return unsafe { u64b.bytes }
}

pub fn fixed_to_u64(b [8]u8) u64 {
	u64b := U64Bytes{
		bytes: b
	}
	return unsafe { u64b.value }
}

// @[inline]
// pub fn clamp_int(x int, a int, b int) int {
// 	if x < a {
// 		return a
// 	}
// 	if x > b {
// 		return b
// 	}
// 	return x
// }
//
// @[inline]
// pub fn clamp_f64(x f64, a f64, b f64) f64 {
// 	if x < a {
// 		return a
// 	}
// 	if x > b {
// 		return b
// 	}
// 	return x
// }

@[params]
pub struct WEXEConfig {
pub:
	setenv bool // set `W_EXE` when exe is resolved
}

// wexe_path returns the path of a W executable.
// Priorities are:
// * `W_EXE` (if set)
// * executable that started the process
pub fn wexe_path(config WEXEConfig) string {
	mut wexe := os.getenv('W_EXE')
	if wexe == '' {
		wexe = os.real_path(os.executable())
		if config.setenv {
			os.setenv('W_EXE', wexe, true)
		}
	}
	return wexe
}
