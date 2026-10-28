// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

@[inline]
fn imax(a int, b int) int {
	return if a > b { a } else { b }
}

@[inline]
fn imin(a int, b int) int {
	return if a < b { a } else { b }
}

@[inline]
fn umax(a u32, b u32) u32 {
	return if a > b { a } else { b }
}

@[inline]
fn umin(a u32, b u32) u32 {
	return if a < b { a } else { b }
}

@[inline]
fn iabs(v int) int {
	return if v > 0 { v } else { -v }
}
