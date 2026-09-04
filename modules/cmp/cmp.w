// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// eq returns `true` if `a` and `b` are equal.
// NOTE: eq must currently be allocation free (no string interpolation, no `context.@allocator` etc.)
pub fn eq(a $T, b $T) bool {
	$if $typeof(T).has_eq {
		return a == b
	} $else $if $typeof(T).kind == TypeInfoKind.struct {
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

// exists returns `true` if `x` equals an element of `a`.
pub fn exists(x $T, a []$T) bool {
	i := 0
	for i < a.len {
		if eq(x, a[i]) {
			return true
		}
		i = i + 1
	}
	return false
}

// lt returns `true` if `a` is less than `b`.
// Only works for primitive types, define `fn (a &T) < (b &T) bool` for anything else.
pub fn lt(a $T, b $T) bool
$modify {
	ti := $typeof(T)
	if ti.kind != TypeInfoKind.primitive {
		$error('cmp.lt: `<` does not work with this type, define `fn (a &T) < (b &T) bool`')
		return false
	}
	return true
} {
	return a < b
}

// le returns `true` if `a` is less than or equal to `b`.
// Only works for primitive types, define `fn (a &T) <= (b &T) bool` for anything else.
pub fn le(a $T, b $T) bool
$modify {
	ti := $typeof(T)
	if ti.kind != TypeInfoKind.primitive {
		$error('cmp.le: `<=` does not work with this type, define `fn (a &T) <= (b &T) bool`')
		return false
	}
	return true
} {
	return a <= b
}

// gt returns `true` if `a` is greater than `b`.
// Only works for primitive types, define `fn (a &T) > (b &T) bool` for anything else.
pub fn gt(a $T, b $T) bool
$modify {
	ti := $typeof(T)
	if ti.kind != TypeInfoKind.primitive {
		$error('cmp.gt: `>` does not work with this type, define `fn (a &T) > (b &T) bool`')
		return false
	}
	return true
} {
	return a > b
}

// ge returns `true` if `a` is greater than or equal to `b`.
// Only works for primitive types, define `fn (a &T) >= (b &T) bool` for anything else.
pub fn ge(a $T, b $T) bool
$modify {
	ti := $typeof(T)
	if ti.kind != TypeInfoKind.primitive {
		$error('cmp.ge: `>=` does not work with this type, define `fn (a &T) >= (b &T) bool`')
		return false
	}
	return true
} {
	return a >= b
}
