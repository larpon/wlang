// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
libm :: $system_library 'libm'
$c libm {
	#include <math.h>
	$flag .ld -lm
}

$load './math_f32.w'
$load './pi.w'

// min returns the minimum of `a` and `b`
@[inline]
pub fn min(a $T, b $T) $T {
	return if a < b { a } else { b }
}

// max returns the maximum of `a` and `b`
@[inline]
pub fn max(a $T, b $T) $T {
	return if a > b { a } else { b }
}

// clamp returns `x` clamped to `lo`..`hi`
@[inline]
pub fn clamp(x $T, lo $T, hi $T) $T {
	return if x < lo {
		lo
	} else if x > hi {
		hi
	} else {
		x
	}
}

pub fn abs(num f64) f64 {
	if num < 0 {
		return -num
	} else {
		return num
	}
}

fn c_pow(x f64, y f64) f64 $foreign libm 'pow'

// pow returns `x`, raised to the power of `y`.
@[inline]
pub fn pow(x f64, y f64) f64 {
	return c_pow(x, y)
}

fn c_sqrt(x f64) f64 $foreign libm 'sqrt'

// sqrt returns the square root of `x`.
@[inline]
pub fn sqrt(x f64) f64 {
	return c_sqrt(x)
}

fn c_log(x f64) f64 $foreign libm 'log'

// log returns the natural logarithm of `x`.
@[inline]
pub fn log(x f64) f64 {
	return c_log(x)
}

fn c_sin(x f64) f64 $foreign libm 'sin'

// sin returns the sine of the radian argument `x`.
@[inline]
pub fn sin(x f64) f64 {
	return c_sin(x)
}

fn c_cos(x f64) f64 $foreign libm 'cos'

// cos returns the cosine of the radian argument `x`.
@[inline]
pub fn cos(x f64) f64 {
	return c_cos(x)
}

fn c_floor(x f64) f64 $foreign libm 'floor'

// floor returns the greatest integer value less than or equal to `x`.
@[inline]
pub fn floor(x f64) f64 {
	return c_floor(x)
}

fn c_ceil(x f64) f64 $foreign libm 'ceil'

// ceil returns the least integer value greater than or equal to `x`.
@[inline]
pub fn ceil(x f64) f64 {
	return c_ceil(x)
}

fn c_tan(x f64) f64 $foreign libm 'tan'

// tan returns the tangent of the radian argument `x`.
@[inline]
pub fn tan(x f64) f64 {
	return c_tan(x)
}

fn c_exp(x f64) f64 $foreign libm 'exp'

// exp returns e raised to the power of `x`.
@[inline]
pub fn exp(x f64) f64 {
	return c_exp(x)
}

fn c_atan(x f64) f64 $foreign libm 'atan'

// atan returns the arc tangent of `x` in radians.
@[inline]
pub fn atan(x f64) f64 {
	return c_atan(x)
}

fn c_asin(x f64) f64 $foreign libm 'asin'

// asin returns the arc sine of `x` in radians.
@[inline]
pub fn asin(x f64) f64 {
	return c_asin(x)
}

fn c_acos(x f64) f64 $foreign libm 'acos'

// acos returns the arc cosine of `x` in radians.
@[inline]
pub fn acos(x f64) f64 {
	return c_acos(x)
}

fn c_tanh(x f64) f64 $foreign libm 'tanh'

// tanh returns the hyperbolic tangent of `x`.
@[inline]
pub fn tanh(x f64) f64 {
	return c_tanh(x)
}

fn c_log10(x f64) f64 $foreign libm 'log10'

// log10 returns the base 10 logarithm of `x`.
@[inline]
pub fn log10(x f64) f64 {
	return c_log10(x)
}

fn c_log2(x f64) f64 $foreign libm 'log2'

// log2 returns the base 2 logarithm of `x`.
@[inline]
pub fn log2(x f64) f64 {
	return c_log2(x)
}

fn c_round(x f64) f64 $foreign libm 'round'

// round returns `x` rounded half away from zero to the nearest integer value.
@[inline]
pub fn round(x f64) f64 {
	return c_round(x)
}

fn c_trunc(x f64) f64 $foreign libm 'trunc'

// trunc returns the integer value of `x` rounded toward zero.
@[inline]
pub fn trunc(x f64) f64 {
	return c_trunc(x)
}

fn c_atan2(y f64, x f64) f64 $foreign libm 'atan2'

// atan2 returns the angle in radians from the positive x axis to the point `x`,`y`.
@[inline]
pub fn atan2(y f64, x f64) f64 {
	return c_atan2(y, x)
}

fn c_fmod(x f64, y f64) f64 $foreign libm 'fmod'

// fmod returns the remainder of `x` / `y` with the sign of `x`.
@[inline]
pub fn fmod(x f64, y f64) f64 {
	return c_fmod(x, y)
}
