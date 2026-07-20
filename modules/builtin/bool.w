// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// str returns `bool` as `string`.
pub fn (b bool) str(a mem.Allocator) string {
	if b {
		return 'true'.clone(a)
	}
	return 'false'.clone(a)
}
