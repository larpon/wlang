// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w.ast
import w.token
import w.types
import w.facts as _ { ScopeKey }

// rewrite_in_array_exprs rewrites `x in <array>` / `x !in <array>` into `==`/`||` (or `!=`/`&&`)
fn (mut c Cat) rewrite_in_array_exprs(mut code_ast ast.AST) {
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
		c.rewrite_in_array_infix(mut code_ast, u32(i), infix, elems)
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
		key := ScopeKey.from_id(right.scope_id)
		t := c.infer_type_from_expr(code_ast, key, right) or { return none }
		rt := c.facts.resolve_type(t, key, alias: true)
		if rt is types.FixedArray {
			if rt.len < 0 {
				return none
			}
			pos := right.pos
			mut elems := []ast.ExprId{cap: rt.len}
			for k := 0; k < rt.len; k++ {
				idx := ast_literal(mut code_ast, .integer, '${k}', pos)
				elems << ast_index(mut code_ast, right_id, idx, pos)
			}
			return elems
		}
	}
	return none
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
