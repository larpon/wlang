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

fn c_cosf(x f32) f32 $foreign libm 'cosf'

// cosf returns the cosine of the radian argument `x`.
@[inline]
pub fn cosf(x f32) f32 {
	return c_cosf(x)
}

fn c_tanf(x f32) f32 $foreign libm 'tanf'

// tanf returns the tangent of the radian argument `x`.
@[inline]
pub fn tanf(x f32) f32 {
	return c_tanf(x)
}

fn c_expf(x f32) f32 $foreign libm 'expf'

// expf returns e raised to the power of `x`.
@[inline]
pub fn expf(x f32) f32 {
	return c_expf(x)
}

fn c_logf(x f32) f32 $foreign libm 'logf'

// logf returns the natural logarithm of `x`.
@[inline]
pub fn logf(x f32) f32 {
	return c_logf(x)
}

fn c_log10f(x f32) f32 $foreign libm 'log10f'

// log10f returns the base 10 logarithm of `x`.
@[inline]
pub fn log10f(x f32) f32 {
	return c_log10f(x)
}

fn c_floorf(x f32) f32 $foreign libm 'floorf'

// floorf returns the greatest integer value less than or equal to `x`.
@[inline]
pub fn floorf(x f32) f32 {
	return c_floorf(x)
}

fn c_tanhf(x f32) f32 $foreign libm 'tanhf'

// tanhf returns the hyperbolic tangent of `x`.
@[inline]
pub fn tanhf(x f32) f32 {
	return c_tanhf(x)
}
