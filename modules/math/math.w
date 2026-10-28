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
