// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Port of the host's `cat/rewrite_in_array.v` (`rewrite_cmp_in_array` is in `rewrite_cmp.w`).
$import w
$import w.ast
$import w.token
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

// rewrite_in_array_exprs rewrites `x in <array>` / `x !in <array>` into `==`/`||` (or `!=`/`&&`)
fn (c &Cat) rewrite_in_array_exprs(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_in_array_exprs took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if c.facts.stats.desugar.in_expr == u16(0) {
		return
	}
	n := code_ast.exprs.len
	for i := ast.ExprId(1); i < n; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .infix {
			continue
		}
		op := expr.data.infix.operator.kind
		if op != .key_in && op != .not_in {
			continue
		}
		elems := c.in_array_elems(code_ast, expr.data.infix.right) or { continue }
		c.facts.stats.desugar.in_expr--
		right := code_ast.expr(expr.data.infix.right)
		if right.kind == .array_init && !right.data.array_ini.is_fixed {
			c.facts.stats.desugar.array_init_expr--
		}
		c.rewrite_in_array_infix(code_ast, i, expr, elems)
		elems.free()
	}
}

// check_leftover_in_exprs checks for any left over `in`/`!in` from rewrite stage in `code_ast`.
fn (c &Cat) check_leftover_in_exprs(code_ast &ast.Ast) {
	if c.facts.stats.desugar.in_expr == u16(0) {
		return
	}
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .infix {
			continue
		}
		op := expr.data.infix.operator
		if op.kind != .key_in && op.kind != .not_in {
			continue
		}
		code_ast.errors << w.make_error(.cat, 'the `${op.lexeme}` operator is only supported for map (`<key>, <value> ${op.lexeme} <map>`) and array (`<value> ${op.lexeme} <array>`) tests',
			pos: expr.pos
		)
	}
}

// dyn_array_type_of returns the dynamic array TypeId of `right_id` when it is an `[]T` typed ident.
fn (c &Cat) dyn_array_type_of(code_ast &ast.Ast, right_id ast.ExprId) ?types.TypeId {
	right := code_ast.expr(right_id)
	if right.kind != .ident {
		return none
	}
	tid := c.facts.find_var(right.data.ident.value, right.data.ident.scope_id)
	if tid <= 0 {
		return none
	}
	resolved := c.facts.resolve_type(tid, right.data.ident.scope_id, ptr: false, alias: true)
	if c.types_reg.kind_of(resolved) != .array {
		return none
	}
	return resolved
}

// array_exists_elem_kind returns the `__array_exists` `elem_kind` for `elem_c`.
// `1` = string elements, `0` = raw `elem_size` byte compare, `none` = unsupported element type.
fn (c &Cat) array_exists_elem_kind(elem_c types.TypeId) ?int {
	rec := c.types_reg.get(elem_c)
	if rec.refs > 0 {
		// reference element is a raw address
		return 0
	}
	if rec.kind == .string_type {
		return 1
	}
	// enum is integer (or `as u8`, ...), rune is `u32`
	if rec.kind == .primitive || rec.kind == .enum_type || rec.kind == .rune_type {
		return 0
	}
	return none
}

// make_array_exists_expr desugars a `x in a` / `x !in a` on a dynamic array into:
// `__array_exists(&a, &__k, kind)` (negated for `!in`).
fn (c &Cat) make_array_exists_expr(code_ast &ast.Ast, expr_id ast.ExprId, infix ast.Expr, atype types.TypeId) []ast.StmtId {
	stmts := []ast.StmtId{@allocator: c.allocator}
	array_target := code_ast.expr(infix.data.infix.right)
	if array_target.kind != .ident {
		return stmts
	}
	array_ident := array_target.data.ident.value
	array_scope := array_target.data.ident.scope_id
	pos := infix.pos
	elem_c := c.infer.map_concrete(c.types_reg.get(atype).data.wrap.value_type, array_scope)
	elem_kind := c.array_exists_elem_kind(elem_c) or { return stmts }

	move_stmts(stmts, c.extract_map_reads(code_ast, infix.data.infix.left, array_scope))
	key_store := c.map_key_store(code_ast, infix.data.infix.left, elem_c, array_scope, pos)
	k_ident := c.facts.intern('__ahas_k_${c.rewrite_state.desugar_counter}'@(c.allocator))
	c.rewrite_state.desugar_counter++
	stmts << ast_decl(code_ast, k_ident, key_store.expr, array_scope, pos)
	c.upsert_var(array_scope, k_ident, key_store.tid) or { c.error_type(code_ast, err.msg(), pos: pos) }

	args := []ast.ExprId{cap: 3, @allocator: c.allocator}
	args << ast_addr_of(code_ast, ast_ident(code_ast, array_ident, array_scope, pos), pos)
	args << ast_addr_of(code_ast, ast_ident(code_ast, k_ident, array_scope, pos), pos)
	args << ast_literal(code_ast, .integer, code_ast.own('${elem_kind}'@(c.allocator)), pos)
	call := ast_fn_call(code_ast, w.c_builtin_array_exists_fn, args, array_scope, pos)
	final := if infix.data.infix.operator.kind == .not_in {
		ast_not(code_ast, call, pos)
	} else {
		call
	}
	c.facts.stats.desugar.in_expr--
	code_ast.set_expr(expr_id, code_ast.expr(final))
	return stmts
}

// in_array_elems returns the expressions to compare `x` against for `x in <right>`
fn (c &Cat) in_array_elems(code_ast &ast.Ast, right_id ast.ExprId) ?[]ast.ExprId {
	right := code_ast.expr(right_id)
	if right.kind == .array_init {
		// `[e0, e1, ...]` / `[N]T{e0, e1, ...}`
		if right.data.array_ini.exprs.len > 0 {
			return right.data.array_ini.exprs.clone(c.allocator)
		}
		// empty literal `[]T{}` (no elements, no `len`) is always `false`
		if !right.data.array_ini.is_fixed && right.data.array_ini.len_id == ast.c_nothing {
			return []int{@allocator: c.allocator}
		}
		return none
	}
	// fixed-array type `[N]T`
	if right.kind == .ident || right.kind == .member {
		return c.in_fixed_array_elems(code_ast, right_id, right.data.ident.scope_id, right.pos)
	}
	return none
}

// in_fixed_array_elems returns the index expressions for `x in <right_id>` where `right_id` is a fixed array.
fn (c &Cat) in_fixed_array_elems(code_ast &ast.Ast, right_id ast.ExprId, scope_id string, pos w.Pos) ?[]int {
	t := c.infer.infer_type_from_expr(code_ast, scope_id, right_id) or { return none }
	rt := c.types_reg.unwrap_alias(c.facts.resolve_type(t, scope_id))
	rec := c.types_reg.get(rt)
	if rec.kind != .fixed_array {
		return none
	}
	if rec.data.fa.len < 0 {
		return none
	}
	elems := []ast.ExprId{cap: rec.data.fa.len, @allocator: c.allocator}
	for k := 0; k < rec.data.fa.len; k++ {
		idx := ast_literal(code_ast, .integer, c.facts.intern('${k}'@(c.allocator)), pos)
		elems << ast_index(code_ast, right_id, idx, pos)
	}
	return elems
}

// rewrite_in_array_infix replaces the `in`/`!in` infix at `id` with `in`  -> `(x == e0) || (x == e1) || ...`, `!in` -> `(x != e0) && (x != e1) && ...`.
// NOTE: `x` (left side) is compared *once* per element like hand written `||` code.
fn (c &Cat) rewrite_in_array_infix(code_ast &ast.Ast, id ast.ExprId, expr ast.Expr, elems []ast.ExprId) {
	pos := expr.pos
	negate := expr.data.infix.operator.kind == .not_in
	acc := ast.c_nothing
	for _, ei in elems {
		cmp_tok := if negate {
			token.make(.ne, '!=', pos)
		} else {
			token.make(.eq, '==', pos)
		}
		cmp := code_ast.make_expr(ast.Expr{
			kind: .infix
			pos:  pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     expr.data.infix.left
					right:    ei
					operator: cmp_tok
				}
			}
		})
		if acc == ast.c_nothing {
			acc = cmp
		} else {
			join_tok := if negate {
				token.make(.and, '&&', pos)
			} else {
				token.make(.or, '||', pos)
			}
			acc = code_ast.make_expr(ast.Expr{
				kind: .infix
				pos:  pos
				data: ast.ExprData{
					infix: ast.InfixData{
						left:     acc
						right:    cmp
						operator: join_tok
					}
				}
			})
		}
	}
	if acc == ast.c_nothing {
		// empty array
		acc = ast_literal(code_ast, .bool, if negate { 'true' } else { 'false' }, pos)
	}
	code_ast.set_expr(id, code_ast.expr(acc))
}
