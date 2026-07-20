// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
libm :: $system_library 'libm'
$c libm {
	$flag .ld -lm
}

fn c_powf(x f32, y f32) f32 $foreign libm 'powf'

// powf returns `x`, raised to the power of `y`.
pub fn powf(x f32, y f32) f32 {
	return c_powf(x, y)
}
