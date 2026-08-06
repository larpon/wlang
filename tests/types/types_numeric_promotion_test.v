import w
import w.types

const c_kinds = [w.Type.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32,
	.f64, .char]

// TODO:: fix these oddities:
// `f64` promotes to `char`?
// `char` promotes to nothing but itself?
// `i64` fill `isize` but not the other way around??
const c_promotion_matrix = {
	w.Type.i8: [w.Type.i8]
	.i16:      [w.Type.i8, .i16, .u8]
	.i32:      [w.Type.i8, .i16, .i32, .int, .u8, .u16]
	.int:      [w.Type.i8, .i16, .i32, .int, .u8, .u16]
	.i64:      [w.Type.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64]
	.isize:    [w.Type.i8, .i16, .i32, .int, .isize, .u8, .u16, .u32, .u64, .usize]
	.u8:       [w.Type.u8]
	.u16:      [w.Type.u8, .u16]
	.u32:      [w.Type.u8, .u16, .u32]
	.u64:      [w.Type.u8, .u16, .u32, .u64]
	.usize:    [w.Type.u8, .u16, .u32, .u64, .usize]
	.f32:      [w.Type.i8, .i16, .i32, .int, .isize, .u8, .u16, .u32, .usize, .f32]
	.f64:      [w.Type.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32,
		.f64]
	.char:     [w.Type.u8, .u16, .u32, .u64, .usize, .f32, .f64, .char]
}

fn scalar(kind w.Type) types.Type {
	return types.Type(types.primitive(kind))
}

fn test_numeric_promotion_matches_v() {
	for target in c_kinds {
		accepted := c_promotion_matrix[target] or {
			assert false, 'no matrix row for `${target}`'
			continue
		}
		for source in c_kinds {
			expected := source in accepted
			actual := scalar(source).can_be_promoted_to(scalar(target))
			assert actual == expected, '`${source}` -> `${target}`: expected ${expected}, got ${actual}'
		}
	}
}

fn test_untyped_int_fills_any_numeric_slot() {
	for target in c_kinds {
		assert scalar(.untyped_int).can_be_promoted_to(scalar(target)), 'untyped int -> `${target}`'
	}
}

fn test_untyped_float_only_fills_float_slots() {
	for target in c_kinds {
		expected := target in [w.Type.f32, .f64]!
		actual := scalar(.untyped_float).can_be_promoted_to(scalar(target))
		assert actual == expected, 'untyped float -> `${target}`: expected ${expected}, got ${actual}'
	}
}

fn test_bool_does_not_promote_either_way() {
	for kind in c_kinds {
		assert !scalar(.bool).can_be_promoted_to(scalar(kind)), '`bool` -> `${kind}`'
		assert !scalar(kind).can_be_promoted_to(scalar(.bool)), '`${kind}` -> `bool`'
	}
	for kind in [w.Type.untyped_int, .untyped_float, .untyped_rune, .untyped_bool, .bool] {
		assert !scalar(kind).can_be_promoted_to(scalar(.bool)), '`${kind}` -> `bool`'
		assert !scalar(.bool).can_be_promoted_to(scalar(kind)), '`bool` -> `${kind}`'
	}
	assert !scalar(.untyped_bool).can_be_promoted_to(scalar(.int))
}

fn test_untyped_rune_promotes_to_nothing() {
	for kind in c_kinds {
		assert !scalar(.untyped_rune).can_be_promoted_to(scalar(kind)), 'untyped rune -> `${kind}`'
	}
}

fn test_pointers_do_not_promote() {
	assert !scalar(.int).ref().can_be_promoted_to(scalar(.i64))
	assert !scalar(.int).can_be_promoted_to(scalar(.i64).ref())
	assert !scalar(.u8).ref().can_be_promoted_to(scalar(.u8).ref())
}
