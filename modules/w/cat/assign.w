// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.types

fn (c &Cat) can_assign(from types.TypeId, to types.TypeId) bool {
	if from <= 0 || to <= 0 {
		return true
	}
	if c.is_same_type(from, to) {
		return true
	}
	from_unaliased := c.type_of_unaliased(from)
	to_unaliased := c.type_of_unaliased(to)
	if c.is_same_type(from_unaliased, to_unaliased) {
		return true
	}
	from_prim := c.type_prim(from_unaliased)
	to_prim := c.type_prim(to_unaliased)
	if from_prim.is_untyped() {
		match from_prim {
			.untyped_int { return to_prim.is_number() && !to_prim.is_untyped() }
			.untyped_float { return to_prim.is_float() }
			.untyped_bool { return to_prim == .bool }
			.untyped_rune { return to_prim.is_integer() }
			else { return false }
		}
	}
	if c.ts.is_nil(from_unaliased) {
		return c.type_ref_count(to_unaliased) > 0 || c.type_ref_count(to) > 0 || c.ts.kind_of(to_unaliased) == .fn_type || c.ts.is_nil(to_unaliased)
	}
	from_refs := c.type_ref_count(from_unaliased)
	to_refs := c.type_ref_count(to_unaliased)
	if from_refs == to_refs {
		// `[]T`/`#[K]V` are the builtin `array`/`map` structs
		from_base := c.ts.with_refs(from_unaliased, 0)
		to_base := c.ts.with_refs(to_unaliased, 0)
		from_base_kind :: c.ts.kind_of(from_base)
		to_decl := c.type_of_declaration(to_base)
		if (from_base_kind == .array && to_decl == c.type_of_declaration(c.type_of_builtin_struct('array')))
			|| (from_base_kind == .map_type && to_decl == c.type_of_declaration(c.type_of_builtin_struct('map'))) {
			return true
		}
	}
	from_base_prim :: c.type_prim(c.ts.with_refs(from_unaliased, 0))
	to_base_prim :: c.type_prim(c.ts.with_refs(to_unaliased, 0))
	if from_refs > 0 && from_refs == to_refs && (from_base_prim == .u8 || from_base_prim == .char || from_base_prim == .i8)
		&& (to_base_prim == .u8 || to_base_prim == .char || to_base_prim == .i8) {
		// `&u8`, `&char` and `&i8` C strings point at same bytes
		return true
	}
	if from_refs > 0 && to_refs == 1 && c.ts.is_voidptr(to_unaliased) {
		return true
	}
	if to_refs > 0 && from_refs == 1 && c.ts.is_voidptr(from_unaliased) {
		return true
	}
	if from_prim != .unknown && to_prim != .unknown {
		if from_prim == .bool || to_prim == .bool {
			return false
		}
		return c.ts.can_be_promoted_to(from_unaliased, to_unaliased)
	}
	from_kind :: c.ts.kind_of(from_unaliased)
	to_kind := c.ts.kind_of(to_unaliased)
	if from_kind == .fixed_array && to_kind == .fixed_array && from_refs == to_refs {
		from_fixed :: c.ts.get(from_unaliased).data.fa
		to_fixed :: c.ts.get(to_unaliased).data.fa
		return from_fixed.len == to_fixed.len && c.is_same_type(c.type_of_unaliased(from_fixed.value_type), c.type_of_unaliased(to_fixed.value_type))
	}
	if from_kind == .array && to_kind == .array && from_refs == to_refs {
		return c.is_same_type(c.type_of_unaliased(c.ts.get(from_unaliased).data.wrap.value_type), c.type_of_unaliased(c.ts.get(to_unaliased).data.wrap.value_type))
	}
	if from_kind == .fn_type && to_kind == .fn_type {
		return c.ts.fn_types_compatible(from_unaliased, to_unaliased)
	}
	if from_kind == .rune_type || to_kind == .rune_type {
		return (from_kind == .rune_type || from_prim == .u32) && (to_kind == .rune_type || to_prim == .u32) && from_refs == to_refs
	}
	return false
}

fn (c &Cat) is_fn_type_call(id ast.ExprId) bool {
	e :: c.fn_ctx.unit.code_ast.expr(id)
	if e.kind != .call {
		return false
	}
	fn_type := c.type_of_unaliased(c.type_of(e.data.call.left))
	return fn_type > 0 && c.ts.kind_of(fn_type) == .fn_type
}

// check_has_value checks that call `id` with type `from` returns a value, `false` otherwise.
fn (c &Cat) check_has_value(id ast.ExprId, from types.TypeId) bool {
	if from > 0 && !c.is_void(from) {
		return true
	}
	e :: c.fn_ctx.unit.code_ast.expr(id)
	if e.kind != .call {
		return true
	}
	fn_type := c.type_of_unaliased(c.type_of(e.data.call.left))
	if fn_type <= 0 || c.ts.kind_of(fn_type) != .fn_type || c.ts.get(fn_type).data.fnt.is_noreturn {
		return true
	}
	c.error('`${c.expr_source_snippet(id)}` returns no value and can not be used as a value'@error, e.pos)
	return false
}

// check_same_type_names checks if `from` and `to` have same name but come from different modules.
fn (c &Cat) check_same_type_names(from types.TypeId, to types.TypeId, pos w.Pos) bool {
	if c.type_source_name(from) != c.type_source_name(to) {
		return false
	}
	from_ident :: c.ts.fqi(c.ts.with_refs(from, 0)) or { return false }
	to_ident :: c.ts.fqi(c.ts.with_refs(to, 0)) or { return false }
	c.error_details('`${from_ident}` is not `${to_ident}`'@error, pos, 'both types are named `${c.type_source_name(from)}` but they are declared in different modules'@(c.allocator))
	return true
}

fn (c &Cat) check_value_type(id ast.ExprId, from types.TypeId, to types.TypeId, usage string) bool {
	if !c.check_has_value(id, from) {
		return false
	}
	if c.can_assign(from, to) {
		c.convert_type(id, from, to)
		return true
	}
	pos := c.fn_ctx.unit.code_ast.expr(id).pos
	if c.check_same_type_names(from, to, pos) {
		return false
	}
	if usage.starts_with('declare ') {
		c.error('cannot use a value of type `${c.type_source_name(c.type_of_default(from))}` to ${usage} of type `${c.type_source_name(to)}`${c.cast_hint(from, to)}'@error, pos)
	} else if usage == '' {
		c.error('expected a value of type `${c.type_source_name(to)}`, but got `${c.type_source_name(from)}`'@error, pos)
	} else {
		c.error('cannot use a value of type `${c.type_source_name(from)}` as ${usage} of type `${c.type_source_name(to)}`'@error, pos)
	}
	return false
}

fn (c &Cat) check_assign_value(id ast.ExprId, from types.TypeId, to types.TypeId) {
	if !c.check_has_value(id, from) {
		return
	}
	if c.can_assign(from, to) || (c.is_ptr_elem_target && c.is_integer(from) && c.is_integer(to)) {
		c.convert_type(id, from, to)
		return
	}
	pos := c.fn_ctx.unit.code_ast.expr(id).pos
	c.error('cannot assign value of type `${c.type_source_name(from)}` to a target of type `${c.type_source_name(to)}`${c.cast_hint(from, to)}'@error, pos)
}

fn (c &Cat) is_comptime_number(id ast.ExprId) bool {
	unit := c.fn_ctx.unit
	value :: c.make_comptime_value_eval(unit, c.cur_scope(), id, false) or { return false }
	return value.kind == .int || value.kind == .float
}

fn (c &Cat) check_param_value(id ast.ExprId, from types.TypeId, to types.TypeId, param string) {
	if !c.check_has_value(id, from) {
		return
	}
	if c.is_array_or_map_ref_of(to, from) && c.is_fresh_value(id) {
		// a new `[]T` or `#[K]V` passes to a `&[]T` or `&#[K]V` parameter as a temporary
		return
	}
	if c.can_assign(from, to) {
		c.convert_type(id, from, to)
		return
	}
	if c.is_array_or_map_ref_of(from, to) {
		// `&[]T` and `&#[K]V` pass as is, `[]T` and `#[K]V` parameters are references
		return
	}
	if c.is_in_run_call && c.type_ref_count(from) == 0 && c.type_ref_count(to) == 0 && c.is_number(from) && c.is_number(to)
		&& c.is_comptime_number(id) {
		// `$run` call converts compile time numbers to parameter types
		c.convert_type(id, from, to)
		return
	}
	pos := c.fn_ctx.unit.code_ast.expr(id).pos
	if c.check_same_type_names(from, to, pos) {
		return
	}
	hint := c.cast_hint(from, to)
	if c.type_ref_count(from) == 0 && c.type_ref_count(to) == 1 && c.is_same_type(c.ts.with_refs(to, 0), from) {
		hint = ', pass a reference with `&`'
	} else if c.is_string(to) && c.is_same_type(from, c.type_of_builtin(w.c_builtin_ierror_ident)) {
		hint = ', use `.msg()` for the error message'
	}
	c.error('cannot use `${c.type_source_name(from)}` as `${c.type_source_name(to)}` for parameter `${param}`${hint}'@error, pos)
}

fn (c &Cat) check_field_value(id ast.ExprId, from types.TypeId, to types.TypeId, field string) {
	if !c.check_has_value(id, from) {
		return
	}
	if c.can_assign(from, to) || (c.type_prim(from).is_integer() && c.type_prim(to).is_integer()) {
		c.convert_type(id, from, to)
		return
	}
	pos := c.fn_ctx.unit.code_ast.expr(id).pos
	c.error('cannot assign a `${c.type_source_name(from)}` value to field `${field}` of type `${c.type_source_name(to)}`'@error, pos)
}

fn (c &Cat) check_push_value(id ast.ExprId, from types.TypeId, to types.TypeId) {
	if c.can_assign(from, to) {
		c.convert_type(id, from, to)
		return
	}
	pos := c.fn_ctx.unit.code_ast.expr(id).pos
	c.error('cannot push a value of type `${c.type_source_name(from)}` to an array of `${c.type_source_name(to)}`'@error, pos)
}

fn (c &Cat) check_return_value(id ast.ExprId, from types.TypeId, to types.TypeId) {
	if c.can_assign(from, to) {
		c.convert_type(id, from, to)
		return
	}
	pos := c.fn_ctx.unit.code_ast.expr(id).pos
	if c.type_prim(to) != .unknown || c.type_ref_count(to) > 0 {
		c.error('cannot return value of type `${c.type_source_name(from)}` from function declared to return `${c.type_source_name(to)}`. Use an explicit cast like `${c.type_source_name(to)}(<expr>)`'@error, pos)
		return
	}
	c.error('cannot return value of type `${c.type_source_name(from)}` from function declared to return `${c.type_source_name(to)}`'@error, pos)
}

// cast_hint returns a hint for an explicit cast from `from` to `to`, or `''`.
fn (c &Cat) cast_hint(from types.TypeId, to types.TypeId) string {
	if c.type_ref_count(to) > 0 || c.type_ref_count(from) > 0 {
		return ''
	}
	if c.is_number(from) && c.is_number(to) {
		return ', use an explicit `${c.type_source_name(to)}(...)` cast'@(c.allocator)
	}
	if c.ts.kind_of(c.type_of_unaliased(to)) == .enum_type && c.is_integer(from) {
		return ', use an explicit `${c.type_source_name(to)}(...)` cast'@(c.allocator)
	}
	if c.is_string(to) && c.is_number(from) {
		return ', use `.str()` for a string conversion'
	}
	if c.is_bool(to) != c.is_bool(from) && (c.is_number(from) || c.is_number(to)) {
		return ', `bool` does not convert to, or from, any other type'
	}
	return ''
}

// is_array_or_map_ref_of returns `true` if `from` is `&[]T` or `&#[K]V` and `to` is `[]T` or `#[K]V`.
fn (c &Cat) is_array_or_map_ref_of(from types.TypeId, to types.TypeId) bool {
	if from <= 0 || to <= 0 {
		return false
	}
	from_unaliased := c.type_of_unaliased(from)
	to_unaliased := c.type_of_unaliased(to)
	if c.type_ref_count(from_unaliased) != 1 || c.type_ref_count(to_unaliased) != 0 {
		return false
	}
	kind :: c.ts.kind_of(to_unaliased)
	return (kind == .array || kind == .map_type) && c.is_same_type(c.ts.with_refs(from_unaliased, 0), to_unaliased)
}

// is_fresh_value returns `true` if `id` is a new value, a literal or a call result, not a variable, field or element.
fn (c &Cat) is_fresh_value(id ast.ExprId) bool {
	e :: c.fn_ctx.unit.code_ast.expr(id)
	return match e.kind {
		.array_init, .map_init, .struct_init, .call { true }
		.group { c.is_fresh_value(e.data.group.left) }
		else { false }
	}
}
