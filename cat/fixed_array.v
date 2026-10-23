// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.types
import w.facts { ScopeKey }

$if time_cat ? || time_all ? {
	import time
}

@[params]
pub struct FixedArraySizesConfig {
pub:
	types_only bool // `true` = resolve *declared* types only (e.g. omit array literals)
}

// resolve_fixed_array_sizes walks `code_ast` and replaces every `types.FixedArray.len_expr` with a known `len`.
// NOTE: also rewrites `Alias{}` literals into `[<length expr>]<Type>{}` if alias is for an FixedArray.
// Compliant with some of https://www.doc.ic.ac.uk/~susan/475/unmain.html :D
pub fn (mut c Cat) resolve_fixed_array_sizes(mut code_ast ast.AST, config FixedArraySizesConfig) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	key := ScopeKey.from_id(code_ast.scope_id)
	for i in 1 .. code_ast.exprs.len {
		mut expr := code_ast.exprs[i]
		// NOTE: rewriting of `Alias{}` (where `Alias` targets a `FixedArray`) is done in `rewrite_array_alias_init`
		if mut expr is ast.ArrayInitExpr {
			expr.type = c.resolve_fixed_array_sizes_in_type(code_ast, expr.type, key)
			if expr.is_fixed && !config.types_only {
				fa := expr.type as types.FixedArray
				if fa.len >= 0 && expr.exprs.len > fa.len {
					code_ast.errors << w.make_error(.cat, 'fixed-size array initializer has ${expr.exprs.len} values but type `${fa.ident()}` expects at most ${fa.len}',
						pos: expr.pos
					)
				}
				c.pad_fixed_array_init(mut code_ast, mut expr, fa, key)
			}
			code_ast.exprs[i] = ast.Expr(expr)
		} else if mut expr is ast.FnExpr {
			mut params := expr.params.clone()
			mut params_changed := false
			for j, p in params {
				rt := c.resolve_fixed_array_sizes_in_type(code_ast, p.type, key)
				if rt.ident() != p.type.ident() {
					params[j].type = rt
					params_changed = true
				}
			}
			mut new_return := expr.return_type
			mut rt_changed := false
			if rt := expr.return_type.get() {
				rr := c.resolve_fixed_array_sizes_in_type(code_ast, rt, key)
				if rr.ident() != rt.ident() {
					new_return = types.opt_type(rr)
					rt_changed = true
				}
			}
			if params_changed || rt_changed {
				expr.params = params
				expr.return_type = new_return
				code_ast.exprs[i] = ast.Expr(expr)
			}
		} else if mut expr is ast.CastExpr {
			resolved := c.resolve_fixed_array_sizes_in_type(code_ast, expr.type, key)
			if resolved.ident() != expr.type.ident() {
				expr.type = resolved
				code_ast.exprs[i] = ast.Expr(expr)
			}
		}
	}
	for i in 1 .. code_ast.stmts.len {
		mut stmt := code_ast.stmts[i]
		if mut stmt is ast.DeclStmt {
			if !stmt.type_hint.is_unknown() {
				resolved := c.resolve_fixed_array_sizes_in_type(code_ast, stmt.type_hint,
					key)
				if resolved.ident() != stmt.type_hint.ident() {
					stmt.type_hint = resolved
					code_ast.stmts[i] = ast.Stmt(stmt)
				}
			}
			// TODO: this could probably be done much smarter?:
			// Force `x :[<length expr>]<Type>: [...]` so the value has the FixedArray type for stages after this
			// Also handles `x :Alias: [...]` where `Alias` resolves to a `FixedArray`
			if stmt.value != ast.c_nothing && !config.types_only {
				mut fa_hint := ?types.FixedArray(none)
				if stmt.type_hint is types.FixedArray {
					fa_hint = stmt.type_hint as types.FixedArray
				} else if !stmt.type_hint.is_unknown() {
					resolved := c.facts.resolve_type(c.resolve_type(stmt.type_hint, key),
						key,
						ptr:   false
						alias: true
					)
					if resolved is types.FixedArray {
						fa_hint = resolved
					}
				}
				if fa := fa_hint {
					c.convert_dynamic_array_init_to_fixed_size_array_init(mut code_ast,
						stmt.value, fa, key)
				}
			}
		} else if mut stmt is ast.UnionOrStructDeclStmt {
			mut fields := stmt.fields.clone()
			mut changed := false
			for j, f in fields {
				rf := c.resolve_fixed_array_sizes_in_type(code_ast, f.type, key)
				if rf.ident() != f.type.ident() {
					fields[j].type = rf
					changed = true
				}
			}
			if changed {
				stmt.fields = fields
				code_ast.stmts[i] = ast.Stmt(stmt)
			}
		} else if mut stmt is ast.AliasDeclStmt {
			resolved := c.resolve_fixed_array_sizes_in_type(code_ast, stmt.target_type,
				key)
			if resolved.ident() != stmt.target_type.ident() {
				stmt.target_type = resolved
				code_ast.stmts[i] = ast.Stmt(stmt)
			}
		}
	}
}

// pad_fixed_array_init pads `expr` with `fa`'s default element value up to `fa.len`.
// NOTE: Cat pad (please keep comments in sync: `fixed_array_init_expr`): `fixed_array_init_expr` use this padding
fn (mut c Cat) pad_fixed_array_init(mut code_ast ast.AST, mut expr ast.ArrayInitExpr, fa types.FixedArray, key ScopeKey) {
	if fa.len <= 0 || expr.exprs.len >= fa.len || expr.init != ast.c_nothing {
		return
	}
	elem_type := c.facts.resolve_type(fa.value_type, key, ptr: false, alias: true)
	if d := elem_type.first_deferred(ignore_poly_args: true) {
		if !c.rewrite.is_comptime_compile {
			c.error_type(mut code_ast, 'unknown type `${d.ident}` in fixed size array initializer',
				pos: expr.pos
			)
			return
		}
	}
	base_elem := elem_type.with_refs(0)
	if base_elem is types.Deferred && base_elem.poly_args.len > 0 {
		return
	}
	if c.is_alias_placeholder(elem_type, key) {
		return
	}
	for _ in expr.exprs.len .. fa.len {
		expr.exprs << c.make_type_default_expr(mut code_ast, elem_type, key.id())
	}
}

// is_alias_placeholder returns `true` if `t` resolves to an `alias` with no target.
fn (c &Cat) is_alias_placeholder(t types.Type, key ScopeKey) bool {
	resolved := c.facts.resolve_type(t, key, ptr: false, alias: true)
	if resolved is types.FixedArray {
		return c.is_alias_placeholder(resolved.value_type, key)
	}
	if resolved is types.Primitive {
		return resolved.type == .unknown
	}
	return false
}

// pad_poly_fixed_array_inits pads fixed size array initializers (used to fix poly + fixed sized arrays *after* bake).
pub fn (mut c Cat) pad_poly_fixed_array_inits(mut code_ast ast.AST) {
	key := ScopeKey.from_id(code_ast.scope_id)
	mut padded := false
	for i in 1 .. code_ast.exprs.len {
		mut expr := code_ast.exprs[i]
		if mut expr is ast.ArrayInitExpr {
			if !expr.is_fixed {
				continue
			}
			expr.type = c.resolve_fixed_array_sizes_in_type(code_ast, expr.type, key)
			fa := expr.type as types.FixedArray
			before := expr.exprs.len
			c.pad_fixed_array_init(mut code_ast, mut expr, fa, key)
			padded = padded || expr.exprs.len != before
			code_ast.exprs[i] = ast.Expr(expr)
		}
	}
	if padded {
		c.fill_union_or_struct_init_defaults(mut code_ast)
	}
}

// convert_dynamic_array_init_to_fixed_size_array_init converts dynamic array literal `expr_id`, into `fa` typed fixed size array literal.
fn (mut c Cat) convert_dynamic_array_init_to_fixed_size_array_init(mut code_ast ast.AST, expr_id ast.ExprId, fa types.FixedArray, key ScopeKey) {
	if expr_id == ast.c_nothing {
		return
	}
	value_expr := code_ast.expr(expr_id)
	if value_expr !is ast.ArrayInitExpr {
		return
	}
	array_init := value_expr as ast.ArrayInitExpr
	if array_init.is_fixed {
		return
	}
	if fa.len >= 0 && array_init.exprs.len > fa.len {
		code_ast.errors << w.make_error(.cat, 'fixed-size array initializer has ${array_init.exprs.len} values but type `${fa.ident()}` expects at most ${fa.len}',
			pos: array_init.pos
		)
		return
	}
	c.facts.stats.desugar.array_init_expr--
	mut adjusted := array_init
	adjusted.type = types.Type(fa)
	adjusted.is_fixed = true
	adjusted.len = code_ast.make_expr(ast.BasicLitExpr{
		pos:   array_init.pos
		kind:  .integer
		value: '${fa.len}'
	})
	c.pad_fixed_array_init(mut code_ast, mut adjusted, fa, key)
	code_ast.set_expr(expr_id, adjusted)
}

// rewrite_fixed_array_inits rewrites dynamic array literals passed where a fixed array is declared into a fixed array literal.
// This, for example, enables `field: [1, 2, 3]` assignments where field is declared `[3]u8`
pub fn (mut c Cat) rewrite_fixed_array_inits(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	for i in 1 .. code_ast.exprs.len {
		expr := code_ast.exprs[i]
		if expr is ast.CallExpr {
			c.rewrite_fixed_array_call_args(mut code_ast, expr)
			continue
		}
		if expr !is ast.UnionOrStructInitExpr {
			continue
		}
		init := expr as ast.UnionOrStructInitExpr
		key := ScopeKey.from_id(init.origin_scope_id)
		type_opt, _ := c.facts.find_type(init.type_ident, key)
		t := type_opt or { continue }
		resolved := c.facts.resolve_type(t, key, alias: true)
		for kv in init.fields {
			key_expr := code_ast.expr(kv.key)
			if key_expr !is ast.IdentExpr {
				continue
			}
			field_ident := (key_expr as ast.IdentExpr).value
			field_type := match resolved {
				types.Struct {
					if !resolved.has_field(field_ident) {
						continue
					}
					resolved.get_field_type(field_ident)
				}
				types.Union {
					if !resolved.has_field(field_ident) {
						continue
					}
					resolved.get_field_type(field_ident)
				}
				else {
					continue
				}
			}
			ft := c.facts.resolve_type(c.resolve_fixed_array_sizes_in_type(code_ast, field_type,
				key), key, ptr: false, alias: true)
			if ft is types.FixedArray {
				c.convert_dynamic_array_init_to_fixed_size_array_init(mut code_ast, kv.value,
					ft, key)
			}
		}
	}
}

// rewrite_fixed_array_call_args rewrites dynamic array literal arguments of `call` into fixed array literal.
// This, for example, enables `call([1, 2, 3])` arguments where the parameter type is declared `[3]u8`
fn (mut c Cat) rewrite_fixed_array_call_args(mut code_ast ast.AST, call ast.CallExpr) {
	fn_type := c.resolve_call_fn_type(code_ast, call) or { return }
	key := ScopeKey.from_id(call.scope_id)
	for arg_idx, arg_id in call.args {
		if arg_idx >= fn_type.params.len {
			break
		}
		pt := c.facts.resolve_type(c.resolve_fixed_array_sizes_in_type(code_ast, fn_type.params[arg_idx].type,
			key), key, ptr: false, alias: true)
		if pt is types.FixedArray {
			c.convert_dynamic_array_init_to_fixed_size_array_init(mut code_ast, arg_id,
				pt, key)
		}
	}
}

// resolve_fixed_array_sizes_in_type recursively resolves any unresolved `FixedArray.len` in `t`.
fn (c &Cat) resolve_fixed_array_sizes_in_type(code_ast &ast.AST, t types.Type, key ScopeKey) types.Type {
	return match t {
		types.FixedArray {
			value_type := c.resolve_fixed_array_sizes_in_type(code_ast, t.value_type,
				key)
			mut len := t.len
			if len < 0 && t.len_expr != 0 {
				if v := c.eval_const_int(code_ast, ast.ExprId(t.len_expr), key) {
					if v > 0 {
						len = int(v)
					}
				}
			}
			types.Type(types.FixedArray{
				value_type: value_type
				len:        len
				len_expr:   t.len_expr
				refs:       t.refs
			})
		}
		types.Array {
			types.Type(types.Array{
				value_type: c.resolve_fixed_array_sizes_in_type(code_ast, t.value_type,
					key)
				refs:       t.refs
			})
		}
		types.Alias {
			types.Type(types.Alias{
				ident:       t.ident
				target_type: c.resolve_fixed_array_sizes_in_type(code_ast, t.target_type,
					key)
				refs:        t.refs
			})
		}
		types.Deferred {
			c.resolve_type(t, key)
		}
		else {
			t
		}
	}
}

// resolve_fixed_array_lens_in_type recursively resolves any unresolved `FixedArray.len` in `t` while leaving every `Deferred` type intact.
fn (c &Cat) resolve_fixed_array_lens_in_type(code_ast &ast.AST, t types.Type, key ScopeKey) types.Type {
	return match t {
		types.FixedArray {
			value_type := c.resolve_fixed_array_lens_in_type(code_ast, t.value_type, key)
			mut len := t.len
			if len < 0 && t.len_expr != 0 {
				if v := c.eval_const_int(code_ast, ast.ExprId(t.len_expr), key) {
					if v > 0 {
						len = int(v)
					}
				}
			}
			types.Type(types.FixedArray{
				value_type: value_type
				len:        len
				len_expr:   t.len_expr
				refs:       t.refs
			})
		}
		types.Array {
			types.Type(types.Array{
				value_type: c.resolve_fixed_array_lens_in_type(code_ast, t.value_type,
					key)
				refs:       t.refs
			})
		}
		types.Alias {
			types.Type(types.Alias{
				ident:       t.ident
				target_type: c.resolve_fixed_array_lens_in_type(code_ast, t.target_type,
					key)
				refs:        t.refs
			})
		}
		else {
			t
		}
	}
}

// check_fixed_array_lengths checks that fixed-size array lengths are comptime constants.
// `resolve_fixed_array_sizes` (`.resolve_types` stage) leaves `[-1]T`.
fn (mut c Cat) check_fixed_array_lengths(mut code_ast ast.AST) {
	mut reported := map[string]bool{}
	for i in 1 .. code_ast.stmts.len {
		stmt := code_ast.stmts[i]
		if stmt is ast.DeclStmt {
			if len_expr := unresolved_fixed_len_expr(stmt.type_hint) {
				c.error_fixed_array_len(mut code_ast, stmt.pos, len_expr, mut reported)
			}
		} else if stmt is ast.UnionOrStructDeclStmt {
			for field in stmt.fields {
				if len_expr := unresolved_fixed_len_expr(field.type) {
					c.error_fixed_array_len(mut code_ast, field.pos, len_expr, mut reported)
				}
			}
		}
	}
	for i in 1 .. code_ast.exprs.len {
		expr := code_ast.exprs[i]
		if expr is ast.ArrayInitExpr {
			if !expr.is_fixed {
				continue
			}
			if len_expr := unresolved_fixed_len_expr(expr.type) {
				if expr.pos.line == 0 && reported.len > 0 {
					continue // a generated init of a declaration that is reported above
				}
				c.error_fixed_array_len(mut code_ast, expr.pos, len_expr, mut reported)
			}
		}
	}
}

// error_fixed_array_len reports the unresolved fixed-size array length `len_expr` at `pos` (once per line).
fn (mut c Cat) error_fixed_array_len(mut code_ast ast.AST, pos w.Pos, len_expr u32, mut reported map[string]bool) {
	key := '${pos.input_id}:${pos.line}'
	if key in reported {
		return
	}
	reported[key] = true
	if len_expr != 0 {
		if v := c.eval_const_int(code_ast, ast.ExprId(len_expr), ScopeKey.from_id(code_ast.scope_id)) {
			code_ast.errors << w.make_error(.cat, 'fixed array size must be greater than zero, got `${v}`',
				pos: pos
			)
			return
		}
	}
	code_ast.errors << w.make_error(.cat, 'fixed-size array length is not a compile time constant',
		pos:     pos
		details: w.Details{
			text: 'a length has to be a literal, a `::` constant, arithmetic of constants, or the `.len` of a constant'
		}
	)
}

// unresolved_fixed_len_expr returns the length expression of the first fixed-size array in `t` with an unresolved
// length, or `none` if every length in `t` is resolved.
fn unresolved_fixed_len_expr(t types.Type) ?u32 {
	return match t {
		types.FixedArray {
			if t.len < 0 {
				t.len_expr
			} else {
				unresolved_fixed_len_expr(t.value_type)
			}
		}
		types.Array {
			unresolved_fixed_len_expr(t.value_type)
		}
		types.Alias {
			unresolved_fixed_len_expr(t.target_type)
		}
		else {
			none
		}
	}
}

// indexed_fixed_array returns the `[N]T` (also through a `&[N]T`) `expr` indexes and the scope of its left side.
fn (c &Cat) indexed_fixed_array(code_ast &ast.AST, expr ast.IndexExpr) ?(types.FixedArray, ScopeKey) {
	left_expr := code_ast.expr(expr.left)
	key := if left_expr is ast.IdentExpr {
		ScopeKey.from_id(left_expr.scope_id)
	} else {
		ScopeKey.from_id(code_ast.scope_id)
	}
	left_type := c.infer_type_from_expr(code_ast, key, left_expr) or { return none }
	resolved := c.facts.resolve_type(left_type, key, ptr: false, alias: true)
	fa := if resolved is types.FixedArray {
		resolved
	} else if resolved.is_ref() {
		inner := resolved.with_refs(0)
		if inner is types.FixedArray {
			inner
		} else {
			return none
		}
	} else {
		return none
	}
	if fa.len < 0 {
		return none
	}
	return fa, key
}

// check_fixed_array_index_bounds reports a CAT error for constant out-of-bounds access.
pub fn (c &Cat) check_fixed_array_index_bounds(mut code_ast ast.AST, expr ast.IndexExpr) {
	fa, key := c.indexed_fixed_array(code_ast, expr) or { return }
	idx := c.eval_const_int(code_ast, expr.index, key) or { return }
	if idx < 0 || idx >= fa.len {
		code_ast.errors << w.make_error(.cat, 'fixed-size array index ${idx} out of bounds for `${fa.ident()}`',
			pos: expr.pos
		)
	}
}

// rewrite_fixed_array_indexes rewrites `f[i]` of a `[N]T` (or `&[N]T`) with a non constant `i` into
// `f[__fixed_index(i64(i), N)]`, which panics if `i` is out of range. A constant `i` is checked by the checker.
fn (mut c Cat) rewrite_fixed_array_indexes(mut code_ast ast.AST) {
	if c.facts.env.has_define(w.c_no_bounds_checking_define) {
		return
	}
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		expr := code_ast.exprs[i]
		if expr !is ast.IndexExpr {
			continue
		}
		idx := expr as ast.IndexExpr
		if idx.or_block != ast.c_nothing || c.is_fixed_index_call(code_ast, idx.index) {
			continue
		}
		fa, key := c.indexed_fixed_array(code_ast, idx) or { continue }
		if _ := c.eval_const_int(code_ast, idx.index, key) {
			continue
		}
		i64_index := ast_cast(mut code_ast, types.primitive(.i64), idx.index, idx.pos)
		len_lit := ast_literal(mut code_ast, .integer, '${fa.len}', idx.pos)
		mut checked := idx
		checked.index = ast_fn_call(mut code_ast, w.c_builtin_fixed_index_fn, [
			i64_index,
			len_lit,
		], key.id(), idx.pos)
		code_ast.set_expr(ast.ExprId(u32(i)), checked)
	}
}

// is_fixed_index_call returns `true` if `id` is a `__fixed_index(...)` call (`rewrite_fixed_array_indexes`).
fn (c &Cat) is_fixed_index_call(code_ast &ast.AST, id ast.ExprId) bool {
	call := code_ast.expr(id)
	if call is ast.CallExpr {
		callee := code_ast.expr(call.callee)
		return callee is ast.IdentExpr && callee.value == w.c_builtin_fixed_index_fn
	}
	return false
}

// eval_const_int evaluates a compile-time integer-valued expression in `code_ast`.
fn (c &Cat) eval_const_int(code_ast &ast.AST, expr_id ast.ExprId, key ScopeKey) ?i64 {
	if expr_id == ast.c_nothing {
		return none
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.BasicLitExpr {
			if expr.kind == .integer {
				signed, magnitude, negative := w.parse_integer_literal(expr.value) or {
					return none
				}
				if !negative && magnitude > u64(max_i64) {
					return none
				}
				return signed
			}
		}
		ast.IdentExpr {
			for sid in code_ast.body {
				s := code_ast.stmt(sid)
				if s is ast.DeclStmt && s.ident == expr.value && s.value != ast.c_nothing {
					return c.eval_const_int(code_ast, s.value, key)
				}
			}
		}
		ast.InfixExpr {
			l := c.eval_const_int(code_ast, expr.left, key) or { return none }
			r := c.eval_const_int(code_ast, expr.right, key) or { return none }
			return match expr.operator.kind {
				.plus {
					?i64(l + r)
				}
				.dash {
					?i64(l - r)
				}
				.star {
					?i64(l * r)
				}
				.slash {
					if r == 0 {
						none
					} else {
						?i64(l / r)
					}
				}
				.mod {
					if r == 0 {
						none
					} else {
						?i64(l % r)
					}
				}
				.left_shift {
					if r < 0 || r >= 64 {
						none
					} else {
						?i64(u64(l) << r)
					}
				}
				.right_shift {
					if r < 0 || r >= 64 {
						none
					} else {
						?i64(l >> r)
					}
				}
				.amp {
					?i64(l & r)
				}
				.pipe {
					?i64(l | r)
				}
				.xor {
					?i64(l ^ r)
				}
				else {
					none
				}
			}
		}
		ast.PrefixExpr {
			r := c.eval_const_int(code_ast, expr.right, key) or { return none }
			return match expr.operator.kind {
				.dash { ?i64(-r) }
				.bit_not { ?i64(~r) }
				else { none }
			}
		}
		ast.GroupExpr {
			return c.eval_const_int(code_ast, expr.expr, key)
		}
		ast.MemberExpr {
			if expr.ident == w.c_array_len_field {
				return c.eval_const_len(code_ast, expr.left, key)
			}
		}
		else {}
	}
	return none
}

// eval_const_len returns the compile time length of the constant string or array `expr_id`, if it has one.
fn (c &Cat) eval_const_len(code_ast &ast.AST, expr_id ast.ExprId, key ScopeKey) ?i64 {
	if expr_id == ast.c_nothing {
		return none
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.BasicLitExpr {
			if expr.kind == .string {
				return i64(expr.value.len)
			}
		}
		ast.ArrayInitExpr {
			if expr.is_fixed {
				t := expr.type
				if t is types.FixedArray {
					if t.len >= 0 {
						return i64(t.len)
					}
					return c.eval_const_int(code_ast, ast.ExprId(t.len_expr), key)
				}
				return none
			}
			if expr.len != ast.c_nothing {
				return c.eval_const_int(code_ast, expr.len, key)
			}
			return i64(expr.exprs.len)
		}
		ast.IdentExpr {
			for sid in code_ast.body {
				s := code_ast.stmt(sid)
				if s is ast.DeclStmt && s.ident == expr.value && s.value != ast.c_nothing {
					return c.eval_const_len(code_ast, s.value, key)
				}
			}
		}
		ast.GroupExpr {
			return c.eval_const_len(code_ast, expr.expr, key)
		}
		else {}
	}
	return none
}
