// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os

// index returns the index of `ch` in `arr`, searching from `offset` forward (`direction` > 0)
// or backward, or -1.
pub fn index(arr []u8, ch u8, offset int, direction i8) int {
	if offset >= arr.len || offset < 0 {
		return -1
	}
	if direction > 0 { // forward
		for i := offset; i < arr.len; i++ {
			if arr[i] == ch {
				return i
			}
		}
	} else { // backward
		for i := offset - 1; i >= 0; i-- {
			if arr[i] == ch {
				return i
			}
		}
	}
	return -1
}

@[params]
pub struct WEXEConfig {
	setenv    bool // set `W_EXE` when exe is resolved
	allocator mem.Allocator
}

// wexe_path returns the path of a W executable.
// Priorities are:
// * `W_EXE` (if set)
// * executable that started the process
pub fn wexe_path(config WEXEConfig) string {
	a :: __pick_allocator(config.allocator, context.@allocator)
	wexe := os.getenv('W_EXE', a) or { '' }
	if wexe == '' {
		wexe = os.real_path(os.executable(a), a)
		if config.setenv {
			os.setenv('W_EXE', wexe, true)
		}
	}
	return wexe
}
