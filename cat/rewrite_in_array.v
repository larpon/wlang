// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.token
import w.types
import w.facts as _ { ScopeKey }

$if time_cat ? || time_all ? {
	import time
}

// rewrite_in_array_exprs rewrites `x in <array>` / `x !in <array>` into `==`/`||` (or `!=`/`&&`)
fn (mut c Cat) rewrite_in_array_exprs(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if c.facts.stats.desugar.in_expr == 0 {
		return
	}
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		expr := code_ast.exprs[i]
		if expr !is ast.InfixExpr {
			continue
		}
		infix := expr as ast.InfixExpr
		if infix.operator.kind !in [.key_in, .not_in]! {
			continue
		}
		elems := c.in_array_elems(mut code_ast, infix.right) or { continue }
		c.facts.stats.desugar.in_expr--
		right := code_ast.expr(infix.right)
		if right is ast.ArrayInitExpr && !right.is_fixed {
			c.facts.stats.desugar.array_init_expr--
		}
		c.rewrite_in_array_infix(mut code_ast, u32(i), infix, elems)
	}
}

// check_leftover_in_exprs checks for any left over `in`/`!in` from rewrite stage in `code_ast`.
fn (mut c Cat) check_leftover_in_exprs(mut code_ast ast.AST) {
	if c.facts.stats.desugar.in_expr == 0 {
		return
	}
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		expr := code_ast.exprs[i]
		if expr !is ast.InfixExpr {
			continue
		}
		infix := expr as ast.InfixExpr
		if infix.operator.kind !in [.key_in, .not_in]! {
			continue
		}
		code_ast.errors << w.make_error(.cat, 'the `${infix.operator.lexeme}` operator is only supported for map (`<key>, <value> ${infix.operator.lexeme} <map>`) and array (`<value> ${infix.operator.lexeme} <array>`) tests',
			pos: infix.pos
		)
	}
}

// in_array_elems returns the expressions to compare `x` against for `x in <right>`
fn (mut c Cat) in_array_elems(mut code_ast ast.AST, right_id ast.ExprId) ?[]ast.ExprId {
	right := code_ast.expr(right_id)
	if right is ast.ArrayInitExpr {
		// `[e0, e1, ...]` / `[N]T{e0, e1, ...}`
		if right.exprs.len > 0 {
			return right.exprs.clone()
		}
		// empty literal `[]T{}` (no elements, no `len`) is always `false`
		if !right.is_fixed && right.len == ast.c_nothing {
			return []ast.ExprId{}
		}
		return none
	}
	// fixed-array type `[N]T`
	if right is ast.IdentExpr {
		return c.in_fixed_array_elems(mut code_ast, right_id, right.scope_id, right.pos)
	}
	if right is ast.MemberExpr {
		return c.in_fixed_array_elems(mut code_ast, right_id, right.scope_id, right.pos)
	}
	return none
}

// in_fixed_array_elems returns the index expressions for `x in <right_id>` where `right_id` is a fixed array.
fn (mut c Cat) in_fixed_array_elems(mut code_ast ast.AST, right_id ast.ExprId, scope_id string, pos w.Pos) ?[]ast.ExprId {
	key := ScopeKey.from_id(scope_id)
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(right_id)) or { return none }
	rt := c.facts.resolve_type(t, key, alias: true)
	if rt !is types.FixedArray {
		return none
	}
	fixed := rt as types.FixedArray
	if fixed.len < 0 {
		return none
	}
	mut elems := []ast.ExprId{cap: fixed.len}
	for k := 0; k < fixed.len; k++ {
		idx := ast_literal(mut code_ast, .integer, '${k}', pos)
		elems << ast_index(mut code_ast, right_id, idx, pos)
	}
	return elems
}

// rewrite_in_array_infix replaces the `in`/`!in` infix at `id` with `in`  -> `(x == e0) || (x == e1) || ...`, `!in` -> `(x != e0) && (x != e1) && ...`.
// NOTE: `x` (left side) is compared *once* per element like hand written `||` code.
fn (mut c Cat) rewrite_in_array_infix(mut code_ast ast.AST, id ast.ExprId, infix ast.InfixExpr, elems []ast.ExprId) {
	pos := infix.pos
	negate := infix.operator.kind == .not_in
	mut acc := ast.c_nothing
	for ei in elems {
		cmp_tok := if negate { token.make(.ne, '!=', pos) } else { token.make(.eq, '==', pos) }
		cmp := code_ast.make_expr(ast.InfixExpr{
			pos:      pos
			left:     infix.left
			operator: cmp_tok
			right:    ei
		})
		if acc == ast.c_nothing {
			acc = cmp
		} else {
			join_tok := if negate {
				token.make(.and, '&&', pos)
			} else {
				token.make(.or, '||', pos)
			}
			acc = code_ast.make_expr(ast.InfixExpr{
				pos:      pos
				left:     acc
				operator: join_tok
				right:    cmp
			})
		}
	}
	if acc == ast.c_nothing {
		// empty array
		acc = code_ast.make_expr(ast.BasicLitExpr{
			pos:   pos
			kind:  .bool
			value: if negate { 'true' } else { 'false' }
		})
	}
	code_ast.set_expr(id, code_ast.expr(acc))
}

// rewrite_cmp_in_array rewrites `x in <array>` / `x !in <array>` with aggregate elements while the
// `cmp` rewrite runs, so the element compares go through `cmp.eq` (a raw byte compare is wrong for
// padded structs and nested arrays/maps). Other element types keep the late `in` desugars.
fn (mut c Cat) rewrite_cmp_in_array(mut code_ast ast.AST, expr_id ast.ExprId, infix ast.InfixExpr, scope_id string, mut prefix []ast.StmtId) {
	key := ScopeKey.from_id(scope_id)
	lt := c.infer_type_from_expr(code_ast, key, code_ast.expr(infix.left)) or { return }
	resolved := c.map_concrete(lt, key)
	if resolved.is_ref() {
		return
	}
	if resolved !is types.Struct && resolved !is types.Union && resolved !is types.Array
		&& resolved !is types.FixedArray && resolved !is types.Map {
		return
	}
	pos := infix.pos
	if elems := c.in_array_elems(mut code_ast, infix.right) {
		// array literal / fixed array: unroll to `==`/`||`, the recursion below turns
		// the generated compares into `cmp.eq` calls
		c.facts.stats.desugar.in_expr--
		right := code_ast.expr(infix.right)
		if right is ast.ArrayInitExpr && !right.is_fixed {
			c.facts.stats.desugar.array_init_expr--
		}
		c.rewrite_in_array_infix(mut code_ast, expr_id, infix, elems)
		c.rewrite_cmp_expr(mut code_ast, expr_id, scope_id, mut prefix)
		return
	}
	rt := c.infer_type_from_expr(code_ast, key, code_ast.expr(infix.right)) or { return }
	rresolved := c.map_concrete(rt, key)
	if rresolved !is types.Array {
		return
	}
	if resolved is types.Union && !c.user_op_idents[resolved.ident()]['=='] {
		c.error_type(mut code_ast, '`${infix.operator.lexeme}` on an array of unions needs `fn (a &${resolved.ident()}) == (b &${resolved.ident()}) bool`',
			pos: pos
		)
		return
	}
	// dynamic array: `x in a` -> `cmp.exists(x, a)` (negated for `!in`)
	callee := ast_member(mut code_ast, ast_ident(mut code_ast, w.c_cmp_module, scope_id,
		pos), w.c_cmp_exists_fn, scope_id, pos)
	call := ast.CallExpr{
		pos:      pos
		callee:   callee
		args:     [infix.left, infix.right]
		scope_id: scope_id
	}
	c.facts.stats.desugar.in_expr--
	if infix.operator.kind == .not_in {
		call_id := code_ast.make_expr(call)
		not_id := ast_not(mut code_ast, call_id, pos)
		code_ast.set_expr(expr_id, code_ast.expr(not_id))
		code_ast.set_expr(not_id, ast.MarkExpr{ pos: pos, kind: .deleted })
	} else {
		code_ast.set_expr(expr_id, call)
	}
	c.rewrite.cmp_rewritten = true
}

// dyn_array_type_of returns the dynamic array type of `right_id` when it is an `[]T` typed ident.
fn (c &Cat) dyn_array_type_of(code_ast &ast.AST, right_id ast.ExprId) ?types.Array {
	right := code_ast.expr(right_id)
	if right is ast.IdentExpr {
		key := ScopeKey.from_id(right.scope_id)
		var_opt, _ := c.facts.find_var(right.value, key)
		if v := var_opt {
			t := c.facts.resolve_type(v.type, key, alias: true)
			if t is types.Array {
				return t
			}
		}
	}
	return none
}

// array_exists_elem_kind returns the `__array_exists` `elem_kind` for `elem_c`.
// `1` = string elements, `0` = raw `elem_size` byte compare, `none` = unsupported element type.
fn (c &Cat) array_exists_elem_kind(elem_c types.Type) ?int {
	if elem_c.refs() > 0 {
		// reference element is a raw address
		return 0
	}
	return match elem_c {
		types.String { 1 }
		// enum is integer (or `as u8`, ...), rune is `u32`
		types.Primitive, types.Enum, types.Rune { 0 }
		else { none }
	}
}

// make_array_exists_expr desugars a `x in a` / `x !in a` on a dynamic array into:
// `__array_exists(&a, &__k, kind)` (negated for `!in`).
fn (mut c Cat) make_array_exists_expr(mut code_ast ast.AST, expr_id ast.ExprId, infix ast.InfixExpr, atype types.Array) []ast.StmtId {
	mut stmts := []ast.StmtId{}
	array_target := code_ast.expr(infix.right)
	if array_target is ast.IdentExpr {
		array_ident := array_target.value
		array_scope := array_target.scope_id
		pos := infix.pos
		key := ScopeKey.from_id(array_scope)
		elem_c := c.map_concrete(atype.value_type, key)
		elem_kind := c.array_exists_elem_kind(elem_c) or { return stmts }

		stmts << c.extract_map_reads(mut code_ast, infix.left, array_scope)
		elem_expr_s, elem_c_s := c.map_key_store(mut code_ast, infix.left, elem_c, array_scope,
			pos)
		k_ident := '__ahas_k_${c.rewrite.desugar_counter}'
		c.rewrite.desugar_counter++
		stmts << ast_decl(mut code_ast, k_ident, elem_expr_s, array_scope, pos)
		c.upsert_var(array_scope, k_ident, elem_c_s) or {
			c.error_type(mut code_ast, err.msg(), pos: pos)
		}

		addr_a := ast_addr_of(mut code_ast, ast_ident(mut code_ast, array_ident, array_scope,
			pos), pos)
		addr_k := ast_addr_of(mut code_ast, ast_ident(mut code_ast, k_ident, array_scope,
			pos), pos)
		kind_lit := ast_literal(mut code_ast, .integer, '${elem_kind}', pos)
		call := ast_fn_call(mut code_ast, w.c_builtin_array_exists_fn, [addr_a, addr_k, kind_lit],
			array_scope, pos)
		final := if infix.operator.kind == .not_in {
			ast_not(mut code_ast, call, pos)
		} else {
			call
		}
		c.facts.stats.desugar.in_expr--
		code_ast.delete_expr(infix.right)
		code_ast.set_expr(expr_id, code_ast.expr(final))
	}
	return stmts
}
