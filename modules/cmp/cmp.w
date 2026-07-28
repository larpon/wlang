// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// eq returns `true` if `a` and `b` are equal.
// NOTE: eq must currently be allocation free (no string interpolation, no `context.@allocator` etc.)
pub fn eq(a $T, b $T) bool {
	$if $typeof(T).kind == TypeInfoKind.struct {
		$for f in $typeof(T).fields {
			if !eq(a.$(f.name), b.$(f.name)) {
				return false
			}
		}
		return true
	} $else $if $typeof(T).kind == TypeInfoKind.array || $typeof(T).kind == TypeInfoKind.fixed_array {
		if a.len != b.len {
			return false
		}
		i := 0
		for i < a.len {
			if !eq(a[i], b[i]) {
				return false
			}
			i = i + 1
		}
		return true
	} $else $if $typeof(T).kind == TypeInfoKind.map {
		if a.len != b.len {
			return false
		}
		for k, v in a {
			if k !in b {
				return false
			}
			if !eq(v, b[k]) {
				return false
			}
		}
		return true
	} $else {
		return a == b
	}
}
