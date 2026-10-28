// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
libm :: $system_library 'libm'
$c libm {
	#include <math.h>
	$flag .ld -lm
}

fn c_powf(x f32, y f32) f32 $foreign libm 'powf'

// powf returns `x`, raised to the power of `y`.
@[inline]
pub fn powf(x f32, y f32) f32 {
	return c_powf(x, y)
}

fn c_sqrtf(x f32) f32 $foreign libm 'sqrtf'

// sqrtf returns the square root of `x`.
@[inline]
pub fn sqrtf(x f32) f32 {
	return c_sqrtf(x)
}

fn c_sinf(x f32) f32 $foreign libm 'sinf'

// sinf returns the sine of the radian argument `x`.
@[inline]
pub fn sinf(x f32) f32 {
	return c_sinf(x)
}

fn c_atan2f(y f32, x f32) f32 $foreign libm 'atan2f'

// atan2f returns the angle in radians from the positive x axis to the point `x`,`y`.
@[inline]
pub fn atan2f(y f32, x f32) f32 {
	return c_atan2f(y, x)
}
