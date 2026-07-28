// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// eq returns `true` if `a` and `b` are equal.
// NOTE: eq must currently be allocation free (no string interpolation, no `context.@allocator` etc.)
pub fn eq(a &$T, b &$T) bool {
	$if $typeof(T).kind == TypeInfoKind.struct {
		$for f in $typeof(T).fields {
			fa := (*a).$(f.name)
			fb := (*b).$(f.name)
			if !eq(&fa, &fb) {
				return false
			}
		}
		return true
	} $else {
		return *a == *b
	}
}
