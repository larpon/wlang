$import w.types

c_kinds :: [14]types.Prim{.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32, .f64, .char}

// TODO:: fix these oddities:
// `f64` promotes to `char`?
// `char` promotes to nothing but itself?
// `i64` fill `isize` but not the other way around??
c_promotion_matrix :: #{
	types.Prim.i8: [types.Prim.i8]
	types.Prim.i16: [types.Prim.i8, .i16, .u8]
	types.Prim.i32: [types.Prim.i8, .i16, .i32, .int, .u8, .u16]
	types.Prim.int: [types.Prim.i8, .i16, .i32, .int, .u8, .u16]
	types.Prim.i64: [types.Prim.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64]
	types.Prim.isize: [types.Prim.i8, .i16, .i32, .int, .isize, .u8, .u16, .u32, .u64, .usize]
	types.Prim.u8: [types.Prim.u8]
	types.Prim.u16: [types.Prim.u8, .u16]
	types.Prim.u32: [types.Prim.u8, .u16, .u32]
	types.Prim.u64: [types.Prim.u8, .u16, .u32, .u64]
	types.Prim.usize: [types.Prim.u8, .u16, .u32, .u64, .usize]
	types.Prim.f32: [types.Prim.i8, .i16, .i32, .int, .isize, .u8, .u16, .u32, .usize, .f32]
	types.Prim.f64: [types.Prim.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32, .f64]
	types.Prim.char: [types.Prim.u8, .u16, .u32, .u64, .usize, .f32, .f64, .char]
}

// scalar returns the `TypeId` of the primitive `kind` in `ts`.
fn scalar(ts &types.Types, kind types.Prim) types.TypeId {
	return ts.add_primitive(kind)
}

fn test_numeric_promotion_matches_v() {
	ts := types.new_types()
	defer {
		ts.free()
	}
	for _, target in c_kinds {
		accepted := c_promotion_matrix[target] or {
			assert false, 'no matrix row for `${target}`'
			continue
		}
		for _, source in c_kinds {
			expected := source in accepted
			actual := ts.can_be_promoted_to(scalar(ts, source), scalar(ts, target))
			assert actual == expected, '`${source}` -> `${target}`: expected ${expected}, got ${actual}'
		}
	}
}

fn test_untyped_int_fills_any_numeric_slot() {
	ts := types.new_types()
	defer {
		ts.free()
	}
	for _, target in c_kinds {
		assert ts.can_be_promoted_to(scalar(ts, .untyped_int), scalar(ts, target)), 'untyped int -> `${target}`'
	}
}

fn test_untyped_float_only_fills_float_slots() {
	ts := types.new_types()
	defer {
		ts.free()
	}
	for _, target in c_kinds {
		expected := target in [types.Prim.f32, .f64]
		actual := ts.can_be_promoted_to(scalar(ts, .untyped_float), scalar(ts, target))
		assert actual == expected, 'untyped float -> `${target}`: expected ${expected}, got ${actual}'
	}
}

fn test_bool_does_not_promote_either_way() {
	ts := types.new_types()
	defer {
		ts.free()
	}
	for _, kind in c_kinds {
		assert !ts.can_be_promoted_to(scalar(ts, .bool), scalar(ts, kind)), '`bool` -> `${kind}`'
		assert !ts.can_be_promoted_to(scalar(ts, kind), scalar(ts, .bool)), '`${kind}` -> `bool`'
	}
	for _, kind in [types.Prim.untyped_int, .untyped_float, .untyped_rune, .untyped_bool, .bool] {
		assert !ts.can_be_promoted_to(scalar(ts, kind), scalar(ts, .bool)), '`${kind}` -> `bool`'
		assert !ts.can_be_promoted_to(scalar(ts, .bool), scalar(ts, kind)), '`bool` -> `${kind}`'
	}
	assert !ts.can_be_promoted_to(scalar(ts, .untyped_bool), scalar(ts, .int))
}

fn test_untyped_rune_promotes_to_nothing() {
	ts := types.new_types()
	defer {
		ts.free()
	}
	for _, kind in c_kinds {
		assert !ts.can_be_promoted_to(scalar(ts, .untyped_rune), scalar(ts, kind)), 'untyped rune -> `${kind}`'
	}
}

fn test_pointers_do_not_promote() {
	ts := types.new_types()
	defer {
		ts.free()
	}
	assert !ts.can_be_promoted_to(ts.with_refs(scalar(ts, .int), 1), scalar(ts, .i64))
	assert !ts.can_be_promoted_to(scalar(ts, .int), ts.with_refs(scalar(ts, .i64), 1))
	assert !ts.can_be_promoted_to(ts.with_refs(scalar(ts, .u8), 1), ts.with_refs(scalar(ts, .u8), 1))
}
