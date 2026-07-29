// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// any is a builtin W type for representing *anything*.
// Use the compiler intrinsic `$to.<T>(ptr)` to convert `any` types back to their original value
pub struct any {
	type TypeInfo
	data &void
}
