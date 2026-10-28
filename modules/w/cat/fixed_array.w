// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Compile-time folding of `[N]T` length expressions (a subset port of `cat/fixed_array.v`).
$import strconv
$import mem
$import w
$import w.ast
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

// eval_const_int evaluates a compile-time integer-valued expression in `code_ast`
//.
fn (c &Cat) eval_const_int(code_ast &ast.Ast, expr_id ast.ExprId) ?i64 {
	if expr_id == ast.c_nothing {
		return none
	}
	e := code_ast.expr(expr_id)
	if e.kind == .group || (e.kind == .cast_expr && e.data.group.is_generated) {
		return c.eval_const_int(code_ast, e.data.group.left)
	}
	if e.kind == .prefix && e.data.prefix.operator.kind == .dash {
		v := c.eval_const_int(code_ast, e.data.prefix.right) or { return none }
		return -v
	}
	if e.kind == .basic_lit {
		if e.data.lit.lit_kind == .integer {
			raw := cat_strip_underscores(e.data.lit.value, c.allocator)
			n := strconv.common_parse_int(raw, 0, 64, false, false) or { return none }
			return n
		}
		return none
	}
	if e.kind == .ident {
		vid := c.top_level_decl_value(code_ast, e.data.ident.value, e.data.ident.scope_id)
		if vid != ast.c_nothing {
			if v := c.eval_const_int(code_ast, vid) {
				return v
			}
		}
		return none
	}
	if e.kind == .infix {
		l := c.eval_const_int(code_ast, e.data.infix.left) or { return none }
		r := c.eval_const_int(code_ast, e.data.infix.right) or { return none }
		k := e.data.infix.operator.kind
		if k == .plus {
			return l + r
		}
		if k == .dash {
			return l - r
		}
		if k == .star {
			return l * r
		}
		if k == .slash {
			if r == 0 {
				return none
			}
			return l / r
		}
		if k == .mod {
			if r == 0 {
				return none
			}
			return l % r
		}
		if k == .left_shift {
			if r < 0 || r >= 64 {
				return none
			}
			return i64(u64(l) << u64(r))
		}
		if k == .right_shift {
			if r < 0 || r >= 64 {
				return none
			}
			return l >> u64(r)
		}
		if k == .amp {
			return l & r
		}
		if k == .pipe {
			return l | r
		}
		if k == .xor {
			return l ^ r
		}
		return none
	}
	if e.kind == .prefix {
		r := c.eval_const_int(code_ast, e.data.prefix.right) or { return none }
		k := e.data.prefix.operator.kind
		if k == .dash {
			return -r
		}
		if k == .bit_not {
			return ~r
		}
		return none
	}
	if e.kind == .group {
		return c.eval_const_int(code_ast, e.data.group.left)
	}
	if e.kind == .member {
		if e.data.ident.value == w.c_array_len_field {
			if v := c.eval_const_len(code_ast, e.data.ident.left) {
				return v
			}
		}
		return none
	}
	return none
}

// eval_const_len returns the compile time length of the constant string or array `expr_id`, if it has one.
fn (c &Cat) eval_const_len(code_ast &ast.Ast, expr_id ast.ExprId) ?i64 {
	if expr_id == ast.c_nothing {
		return none
	}
	e := code_ast.expr(expr_id)
	if e.kind == .basic_lit {
		if e.data.lit.lit_kind == .string {
			return i64(e.data.lit.value.len)
		}
		return none
	}
	if e.kind == .array_init {
		if e.data.array_ini.is_fixed {
			rec := c.types_reg.get(e.data.array_ini.tid)
			if rec.kind == .fixed_array {
				if rec.data.fa.len >= 0 {
					return i64(rec.data.fa.len)
				}
				return c.eval_const_int(code_ast, rec.data.fa.len_expr)
			}
			return none
		}
		if e.data.array_ini.len_id != ast.c_nothing {
			return c.eval_const_int(code_ast, e.data.array_ini.len_id)
		}
		return i64(e.data.array_ini.exprs.len)
	}
	if e.kind == .ident {
		vid := c.top_level_decl_value(code_ast, e.data.ident.value, e.data.ident.scope_id)
		if vid != ast.c_nothing {
			if v := c.eval_const_len(code_ast, vid) {
				return v
			}
		}
		return none
	}
	if e.kind == .group {
		return c.eval_const_len(code_ast, e.data.group.left)
	}
	return none
}

// top_level_decl_value returns the value ExprId of top-level declaration `ident`, or `ast.c_nothing`.
fn (c &Cat) top_level_decl_value(code_ast &ast.Ast, ident string, scope_id string) ast.ExprId {
	_ = scope_id
	for _, sid in code_ast.body {
		s := code_ast.stmt(sid)
		if s.kind == .decl && s.data.decl.ident == ident && s.data.decl.value != ast.c_nothing {
			return s.data.decl.value
		}
	}
	return ast.c_nothing
}

// resolved_fixed_array_len returns fixed array `rec`'s length with an unresolved `len_expr` folded.
fn (c &Cat) resolved_fixed_array_len(code_ast &ast.Ast, rec types.TypeRec) int {
	if rec.data.fa.len >= 0 {
		return rec.data.fa.len
	}
	if rec.data.fa.len_expr != ast.c_nothing {
		if v := c.eval_const_int(code_ast, rec.data.fa.len_expr) {
			if v > 0 {
				return int(v)
			}
		}
	}
	return rec.data.fa.len
}

// cat_strip_underscores returns `s` without `_` separator bytes (allocates only if any).
fn cat_strip_underscores(s string, al mem.Allocator) string {
	if !s.contains_u8(`_`) {
		return s
	}
	out := []u8{cap: int(s.len), @allocator: al}
	for i := 0; i < int(s.len); i++ {
		ch := s.str[i]
		if ch != `_` {
			out << ch
		}
	}
	return string{str: &u8(out.data), len: u32(out.len)}
}

// resolve_fixed_array_sizes walks `code_ast` and replaces every fixed array type's `len_expr` with a known `len`
// (and resolves the `Deferred` types in them, see `resolve_fixed_array_sizes_in_type`).
// `types_only` = resolve *declared* types only (e.g. omit array literals).
fn (c &Cat) resolve_fixed_array_sizes(code_ast &ast.Ast, types_only bool) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat resolve_fixed_array_sizes took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	key := code_ast.scope_id
	n_exprs := code_ast.exprs.len
	for i := ast.ExprId(1); i < n_exprs; i++ {
		e := code_ast.exprs[i]
		if e.kind == .array_init {
			rt := c.resolve_fixed_array_sizes_in_type(code_ast, e.data.array_ini.tid, key)
			if rt != e.data.array_ini.tid {
				patched := e
				patched.data.array_ini.tid = rt
				code_ast.set_expr(i, patched)
			}
			if e.data.array_ini.is_fixed && !types_only {
				fa := c.types_reg.get(rt)
				fa_len := c.resolved_fixed_array_len(code_ast, fa)
				if fa.kind == .fixed_array && fa_len >= 0 && e.data.array_ini.exprs.len > fa_len {
					c.error_type(code_ast, 'fixed-size array initializer has ${e.data.array_ini.exprs.len} values but type `${c.types_reg.ident(rt)}` expects at most ${fa_len}'@error,
						pos: e.pos
					)
				}
				c.pad_fixed_array_init(code_ast, i, key)
			}
		} else if e.kind == .fn_expr {
			// NOTE: port: the params are patched in place (the node owns the array)
			for j := 0; j < code_ast.fn_data(e).params.len; j++ {
				prm := code_ast.fn_data(e).params[j]
				rt := c.resolve_fixed_array_sizes_in_type(code_ast, prm.tid, key)
				if rt != prm.tid {
					prm.tid = rt
					code_ast.fn_data(e).params[j] = prm
				}
			}
			if code_ast.fn_data(e).return_tid > 0 {
				rr := c.resolve_fixed_array_sizes_in_type(code_ast, code_ast.fn_data(e).return_tid, key)
				if rr != code_ast.fn_data(e).return_tid {
					patched := code_ast.exprs[i]
					code_ast.fn_data(patched).return_tid = rr
					code_ast.set_expr(i, patched)
				}
			}
		} else if e.kind == .cast_expr {
			resolved := c.resolve_fixed_array_sizes_in_type(code_ast, e.data.group.tid, key)
			if resolved != e.data.group.tid {
				patched := e
				patched.data.group.tid = resolved
				code_ast.set_expr(i, patched)
			}
		}
	}
	n_stmts := code_ast.stmts.len
	for i := ast.StmtId(1); i < n_stmts; i++ {
		st := code_ast.stmts[i]
		if st.kind == .decl {
			if st.data.decl.type_hint_tid > 0 && !c.types_reg.is_unknown(st.data.decl.type_hint_tid) {
				resolved := c.resolve_fixed_array_sizes_in_type(code_ast, st.data.decl.type_hint_tid, key)
				if resolved != st.data.decl.type_hint_tid {
					patched := st
					patched.data.decl.type_hint_tid = resolved
					code_ast.set_stmt(i, patched)
				}
			}
			// TODO: this could probably be done much smarter?:
			// Force `x :[<length expr>]<Type>: [...]` so the value has the FixedArray type for stages after this
			// Also handles `x :Alias: [...]` where `Alias` resolves to a `FixedArray`
			hint := code_ast.stmts[i].data.decl.type_hint_tid
			if st.data.decl.value != ast.c_nothing && !types_only && hint > 0 && !c.types_reg.is_unknown(hint) {
				fa := c.fixed_array_tid_of(hint, st.data.decl.scope_id) or { continue }
				c.convert_dynamic_array_init_to_fixed_size_array_init(code_ast, st.data.decl.value, fa, key)
			}
		} else if st.kind == .struct_decl {
			// NOTE: port: the fields are patched in place (the node owns the array)
			for j := 0; j < code_ast.struct_decl_data(st).struct_fields.len; j++ {
				f := code_ast.struct_decl_data(st).struct_fields[j]
				rf := c.resolve_fixed_array_sizes_in_type(code_ast, f.tid, key)
				if rf != f.tid {
					f.tid = rf
					code_ast.struct_decl_data(st).struct_fields[j] = f
				}
			}
		} else if st.kind == .alias_decl {
			resolved := c.resolve_fixed_array_sizes_in_type(code_ast, st.data.alias_decl.target_tid, key)
			if resolved != st.data.alias_decl.target_tid {
				patched := st
				patched.data.alias_decl.target_tid = resolved
				code_ast.set_stmt(i, patched)
			}
		}
	}
}

// pad_fixed_array_init pads the fixed size array init `expr_id` with `fa`'s default element value up to `fa.len`.
fn (c &Cat) pad_fixed_array_init(code_ast &ast.Ast, expr_id ast.ExprId, key string) {
	expr := code_ast.expr(expr_id)
	fa := c.types_reg.get(expr.data.array_ini.tid)
	if fa.kind != .fixed_array {
		return
	}
	fa_len := c.resolved_fixed_array_len(code_ast, fa)
	if fa_len <= 0 || expr.data.array_ini.exprs.len >= fa_len || expr.data.array_ini.init_id != ast.c_nothing {
		return
	}
	elem_type := c.facts.resolve_type(fa.data.fa.value_type, key, ptr: false, alias: true)
	if d := c.types_reg.first_deferred(elem_type, ignore_poly_args: true) {
		if !c.rewrite_state.is_comptime_compile {
			c.error_type(code_ast, 'unknown type `${c.types_reg.get(d).data.named.ident}` in fixed size array initializer'@error,
				pos: expr.pos
			)
			return
		}
	}
	base_elem := c.types_reg.get(c.types_reg.with_refs(elem_type, 0))
	if base_elem.kind == .deferred && base_elem.data.named.poly_args.len > 0 {
		return
	}
	exprs := expr.data.array_ini.exprs.clone(code_ast.allocator)
	for _ in expr.data.array_ini.exprs.len..fa_len {
		exprs << c.make_type_default_expr(code_ast, elem_type, key)
	}
	patched := code_ast.expr(expr_id)
	patched.data.array_ini.exprs = exprs
	code_ast.set_expr(expr_id, patched)
}

// pad_poly_fixed_array_inits pads fixed size array initializers (used to fix poly + fixed sized arrays *after* bake).
fn (c &Cat) pad_poly_fixed_array_inits(code_ast &ast.Ast) {
	key := code_ast.scope_id
	padded := false
	n := code_ast.exprs.len
	for i := ast.ExprId(1); i < n; i++ {
		e := code_ast.exprs[i]
		if e.kind != .array_init || !e.data.array_ini.is_fixed {
			continue
		}
		rt := c.resolve_fixed_array_sizes_in_type(code_ast, e.data.array_ini.tid, key)
		if rt != e.data.array_ini.tid {
			patched := e
			patched.data.array_ini.tid = rt
			code_ast.set_expr(i, patched)
		}
		before := code_ast.exprs[i].data.array_ini.exprs.len
		c.pad_fixed_array_init(code_ast, i, key)
		if code_ast.exprs[i].data.array_ini.exprs.len != before {
			padded = true
		}
	}
	if padded {
		c.fill_union_or_struct_init_defaults(code_ast)
	}
}

// resolve_fixed_array_sizes_in_type recursively resolves any unresolved `FixedArray.len` in `t`
// (and the `Deferred` types in it).
// The id is returned unchanged if nothing resolves (the registry does not intern).
// NOTE: port: no `Alias` arm, an alias is a `Deferred` in the AST and `upsert_type` builds its record
fn (c &Cat) resolve_fixed_array_sizes_in_type(code_ast &ast.Ast, tid types.TypeId, key string) types.TypeId {
	if tid <= 0 {
		return tid
	}
	rec := c.types_reg.get(tid)
	if rec.kind == .fixed_array {
		value_type := c.resolve_fixed_array_sizes_in_type(code_ast, rec.data.fa.value_type, key)
		len := c.resolved_fixed_array_len(code_ast, rec)
		if value_type == rec.data.fa.value_type && len == rec.data.fa.len {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_fixed_array(value_type, len, rec.data.fa.len_expr), rec.refs)
	}
	if rec.kind == .array {
		value_type := c.resolve_fixed_array_sizes_in_type(code_ast, rec.data.wrap.value_type, key)
		if value_type == rec.data.wrap.value_type {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_array(value_type), rec.refs)
	}
	if rec.kind == .deferred {
		return c.infer.resolve_type(tid, key)
	}
	return tid
}

// rewrite_fixed_array_inits rewrites dynamic array literals passed where a fixed array is declared into a fixed array literal.
// This, for example, enables `field: [1, 2, 3]` assignments where field is declared `[3]u8`
fn (c &Cat) rewrite_fixed_array_inits(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_fixed_array_inits took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		e := code_ast.exprs[i]
		if e.kind == .call {
			c.rewrite_fixed_array_call_args(code_ast, e)
			continue
		}
		if e.kind != .struct_init {
			continue
		}
		scope_id := if e.data.struct_ini.origin_scope_id != '' {
			e.data.struct_ini.origin_scope_id
		} else {
			code_ast.scope_id
		}
		t := c.facts.find_type(e.data.struct_ini.value, scope_id)
		if t <= 0 {
			continue
		}
		resolved := c.facts.resolve_type(t, scope_id, ptr: false, alias: true)
		rrec := c.types_reg.get(resolved)
		if rrec.kind != .struct_type && rrec.kind != .union_type {
			continue
		}
		for _, kv in e.data.struct_ini.kvs {
			key_expr := code_ast.expr(kv.key)
			if key_expr.kind != .ident {
				continue
			}
			if !c.types_reg.has_field(resolved, key_expr.data.ident.value) {
				continue
			}
			ft := c.types_reg.field_type(resolved, key_expr.data.ident.value)
			fa := c.fixed_array_tid_of(ft, scope_id) or { continue }
			c.convert_dynamic_array_init_to_fixed_size_array_init(code_ast, kv.value, fa, scope_id)
		}
	}
}

// rewrite_fixed_array_call_args rewrites dynamic array literal arguments of `call` into fixed array literal.
// This, for example, enables `call([1, 2, 3])` arguments where the parameter type is declared `[3]u8`
fn (c &Cat) rewrite_fixed_array_call_args(code_ast &ast.Ast, call ast.Expr) {
	ft := c.resolve_call_fn_type(code_ast, call) or { return }
	params := c.types_reg.get(ft).data.fnt.params
	for j, arg in call.data.call.exprs {
		if j >= params.len {
			break
		}
		fa := c.fixed_array_tid_of(params[j].tid, call.data.call.scope_id) or { continue }
		c.convert_dynamic_array_init_to_fixed_size_array_init(code_ast, arg, fa, call.data.call.scope_id)
	}
}

// fixed_array_tid_of returns `tid` resolved to a by-value fixed array TypeId, `none` otherwise.
fn (c &Cat) fixed_array_tid_of(tid types.TypeId, scope_id string) ?types.TypeId {
	if tid <= 0 {
		return none
	}
	resolved := c.facts.resolve_type(tid, scope_id, ptr: false, alias: true)
	rec := c.types_reg.get(resolved)
	if rec.kind != .fixed_array || rec.refs > 0 {
		return none
	}
	return resolved
}

// convert_dynamic_array_init_to_fixed_size_array_init marks the `[...]` literal at `expr_id` as
// the fixed array `fa_tid`, so every stage after this sees a fixed array initializer.
fn (c &Cat) convert_dynamic_array_init_to_fixed_size_array_init(code_ast &ast.Ast, expr_id ast.ExprId, fa_tid types.TypeId, key string) {
	if expr_id == ast.c_nothing {
		return
	}
	value_expr := code_ast.expr(expr_id)
	if value_expr.kind != .array_init || value_expr.data.array_ini.is_fixed {
		return
	}
	fa_len := c.types_reg.get(fa_tid).data.fa.len
	if fa_len >= 0 && value_expr.data.array_ini.exprs.len > fa_len {
		code_ast.errors << w.make_error(.cat, 'fixed-size array initializer has ${value_expr.data.array_ini.exprs.len} values but type `${c.types_reg.ident(fa_tid)}` expects at most ${fa_len}',
			pos: value_expr.pos
		)
		return
	}
	c.facts.stats.desugar.array_init_expr--
	code_ast.set_expr(expr_id, ast.Expr{
		kind: .array_init
		pos:  value_expr.pos
		data: ast.ExprData{
			array_ini: ast.ArrayInitData{
				tid:      fa_tid
				init_id:  value_expr.data.array_ini.init_id
				cap_id:   value_expr.data.array_ini.cap_id
				len_id:   value_expr.data.array_ini.len_id
				alloc_id: value_expr.data.array_ini.alloc_id
				is_fixed: true
				exprs:    value_expr.data.array_ini.exprs
			}
		}
	})
	c.pad_fixed_array_init(code_ast, expr_id, key)
}

fn (c &Cat) check_fixed_array_lengths(code_ast &ast.Ast) {
	reported := #[string]bool{@allocator: c.allocator}
	defer {
		reported.free()
	}
	for i := 1; i < code_ast.stmts.len; i++ {
		st := code_ast.stmts[i]
		if st.kind == .decl {
			if len_expr := c.unresolved_fixed_len_expr(st.data.decl.type_hint_tid) {
				c.error_fixed_array_len(code_ast, st.pos, len_expr, reported)
			}
		} else if st.kind == .struct_decl {
			for _, field in code_ast.struct_decl_data(st).struct_fields {
				if len_expr := c.unresolved_fixed_len_expr(field.tid) {
					c.error_fixed_array_len(code_ast, field.pos, len_expr, reported)
				}
			}
		}
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .array_init {
			if !expr.data.array_ini.is_fixed {
				continue
			}
			if len_expr := c.unresolved_fixed_len_expr(expr.data.array_ini.tid) {
				if expr.pos.line == 0 && reported.len > 0 {
					continue // a generated init of a declaration that is reported above
				}
				c.error_fixed_array_len(code_ast, expr.pos, len_expr, reported)
			}
		}
	}
}

// error_fixed_array_len reports the unresolved fixed-size array length `len_expr` at `pos` (once per line).
fn (c &Cat) error_fixed_array_len(code_ast &ast.Ast, pos w.Pos, len_expr ast.ExprId, reported #[string]bool) {
	key := c.facts.intern('${int(pos.input_id)}:${pos.line}'@(c.allocator))
	if key in reported {
		return
	}
	reported[key] = true
	if len_expr != ast.c_nothing {
		if v := c.eval_const_int(code_ast, len_expr) {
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
fn (c &Cat) unresolved_fixed_len_expr(t types.TypeId) ?ast.ExprId {
	if t <= 0 {
		return none
	}
	rec := c.types_reg.get(t)
	if rec.kind == .fixed_array {
		if rec.data.fa.len < 0 {
			return rec.data.fa.len_expr
		}
		return c.unresolved_fixed_len_expr(rec.data.fa.value_type)!
	} else if rec.kind == .array {
		return c.unresolved_fixed_len_expr(rec.data.wrap.value_type)!
	} else if rec.kind == .alias_type {
		return c.unresolved_fixed_len_expr(rec.data.al.value_type)!
	}
	return none
}

// check_fixed_array_index_bounds reports a CAT error for constant out-of-bounds access.
@[inline]
fn (c &Cat) index_left_scope_id(code_ast &ast.Ast, expr ast.Expr) string {
	left_expr := code_ast.expr(expr.data.index.left)
	return if left_expr.kind == .ident { left_expr.data.ident.scope_id } else { code_ast.scope_id }
}

// indexed_fixed_array returns the `[N]T` (also through a `&[N]T`) index expression `expr` indexes, or `0`.
fn (c &Cat) indexed_fixed_array(code_ast &ast.Ast, expr ast.Expr) types.TypeId {
	key := c.index_left_scope_id(code_ast, expr)
	left_type := c.infer.infer_type_from_expr(code_ast, key, expr.data.index.left) or { return 0 }
	resolved := c.facts.resolve_type(left_type, key, ptr: false, alias: true)
	fa_tid := c.types_reg.with_refs(resolved, 0)
	fa := c.types_reg.get(fa_tid)
	if fa.kind != .fixed_array || fa.data.fa.len < 0 {
		return 0
	}
	return fa_tid
}

// rewrite_fixed_array_indexes rewrites `f[i]` of a `[N]T` (or `&[N]T`) with a non constant `i` into
// `f[__fixed_index(i64(i), N)]`, which panics if `i` is out of range, unless `-no-bounds-checking` is passed.
// Constant `i` is checked by the checker.
fn (c &Cat) rewrite_fixed_array_indexes(code_ast &ast.Ast) {
	if c.facts.env.has_define(w.c_no_bounds_checking_define) {
		return
	}
	n := code_ast.exprs.len
	for i := ast.ExprId(1); i < n; i++ {
		if code_ast.expr_kind(i) != .index {
			continue
		}
		expr := code_ast.expr(i)
		if expr.data.index.or_block != ast.c_nothing || c.is_fixed_index_call(code_ast, expr.data.index.right) {
			continue
		}
		fa_tid := c.indexed_fixed_array(code_ast, expr)
		if fa_tid <= 0 {
			continue
		}
		if _ := c.eval_const_int(code_ast, expr.data.index.right) {
			continue
		}
		pos := expr.pos
		i64_index := ast_cast(code_ast, c.types_reg.add_primitive(.i64), expr.data.index.right, pos)
		len_lit := ast_literal(code_ast, .integer, '${c.types_reg.get(fa_tid).data.fa.len}'@(code_ast.allocator), pos)
		args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
		args << i64_index
		args << len_lit
		checked := expr
		checked.data.index.right = ast_fn_call(code_ast, w.c_builtin_fixed_index_fn, args, c.index_left_scope_id(code_ast, expr), pos)
		code_ast.set_expr(i, checked)
	}
}

// is_fixed_index_call returns `true` if `id` is a `__fixed_index(...)` call (`rewrite_fixed_array_indexes`).
fn (c &Cat) is_fixed_index_call(code_ast &ast.Ast, id ast.ExprId) bool {
	if code_ast.expr_kind(id) != .call {
		return false
	}
	callee := code_ast.expr(code_ast.expr_ref(id).data.call.left)
	return callee.kind == .ident && callee.data.ident.value == w.c_builtin_fixed_index_fn
}

fn (c &Cat) check_fixed_array_index_bounds(code_ast &ast.Ast, expr ast.Expr) {
	fa_tid := c.indexed_fixed_array(code_ast, expr)
	if fa_tid <= 0 {
		return
	}
	fa := c.types_reg.get(fa_tid)
	idx := c.eval_const_int(code_ast, expr.data.index.right) or { return }
	if idx < 0 || idx >= fa.data.fa.len {
		code_ast.errors << w.make_error(.cat, 'fixed-size array index ${idx} out of bounds for `${c.types_reg.ident(fa_tid)}`',
			pos: expr.pos
		)
	}
}
