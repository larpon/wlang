$import w.types

c_kinds :: [14]types.Prim{.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32, .f64, .char}

// TODO:: fix these oddities:
// `f64` promotes to `char`?
// `char` promotes to nothing but itself?
// `i64` fill `isize` but not the other way around??
fn promotion_row(target types.Prim) []types.Prim {
	return match target {
		.i8 { [types.Prim.i8] }
		.i16 { [types.Prim.i8, .i16, .u8] }
		.i32 { [types.Prim.i8, .i16, .i32, .int, .u8, .u16] }
		.int { [types.Prim.i8, .i16, .i32, .int, .u8, .u16] }
		.i64 { [types.Prim.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64] }
		.isize { [types.Prim.i8, .i16, .i32, .int, .isize, .u8, .u16, .u32, .u64, .usize] }
		.u8 { [types.Prim.u8] }
		.u16 { [types.Prim.u8, .u16] }
		.u32 { [types.Prim.u8, .u16, .u32] }
		.u64 { [types.Prim.u8, .u16, .u32, .u64] }
		.usize { [types.Prim.u8, .u16, .u32, .u64, .usize] }
		.f32 { [types.Prim.i8, .i16, .i32, .int, .isize, .u8, .u16, .u32, .usize, .f32] }
		.f64 { [types.Prim.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32, .f64] }
		.char { [types.Prim.u8, .u16, .u32, .u64, .usize, .f32, .f64, .char] }
		else { []types.Prim{} }
	}
}

// promotes returns `true` if a `source` value promotes to `target`, at the given `&` depths.
fn promotes(ts &types.Types, source types.Prim, source_refs int, target types.Prim, target_refs int) bool {
	return ts.can_be_promoted_to(ts.with_refs(ts.add_primitive(source), source_refs), ts.with_refs(ts.add_primitive(target), target_refs))
}

fn test_numeric_promotion_matches_v() {
	ts := types.new_types(context.@allocator)
	defer {
		ts.free()
	}
	for _, target in c_kinds {
		accepted := promotion_row(target)
		defer {
			accepted.free()
		}
		assert accepted.len > 0, 'no matrix row for `${target}`'
		for _, source in c_kinds {
			expected := source in accepted
			actual := promotes(ts, source, 0, target, 0)
			assert actual == expected, '`${source}` -> `${target}`: expected ${expected}, got ${actual}'
		}
	}
}

fn test_untyped_int_fills_any_numeric_slot() {
	ts := types.new_types(context.@allocator)
	defer {
		ts.free()
	}
	for _, target in c_kinds {
		assert promotes(ts, .untyped_int, 0, target, 0), 'untyped int -> `${target}`'
	}
}

fn test_untyped_float_only_fills_float_slots() {
	ts := types.new_types(context.@allocator)
	defer {
		ts.free()
	}
	for _, target in c_kinds {
		expected := target == .f32 || target == .f64
		actual := promotes(ts, .untyped_float, 0, target, 0)
		assert actual == expected, 'untyped float -> `${target}`: expected ${expected}, got ${actual}'
	}
}

fn test_bool_does_not_promote_either_way() {
	ts := types.new_types(context.@allocator)
	defer {
		ts.free()
	}
	for _, kind in c_kinds {
		assert !promotes(ts, .bool, 0, kind, 0), '`bool` -> `${kind}`'
		assert !promotes(ts, kind, 0, .bool, 0), '`${kind}` -> `bool`'
	}
	for _, kind in [5]types.Prim{.untyped_int, .untyped_float, .untyped_rune, .untyped_bool, .bool} {
		assert !promotes(ts, kind, 0, .bool, 0), '`${kind}` -> `bool`'
		assert !promotes(ts, .bool, 0, kind, 0), '`bool` -> `${kind}`'
	}
	assert !promotes(ts, .untyped_bool, 0, .int, 0)
}

fn test_untyped_rune_promotes_to_nothing() {
	ts := types.new_types(context.@allocator)
	defer {
		ts.free()
	}
	for _, kind in c_kinds {
		assert !promotes(ts, .untyped_rune, 0, kind, 0), 'untyped rune -> `${kind}`'
	}
}

fn test_pointers_do_not_promote() {
	ts := types.new_types(context.@allocator)
	defer {
		ts.free()
	}
	assert !promotes(ts, .int, 1, .i64, 0)
	assert !promotes(ts, .int, 0, .i64, 1)
	assert !promotes(ts, .u8, 1, .u8, 1)
}
