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

// check_leftover_index_or_exprs checks for any left over `<x>[<i>] or { }` from the rewrite stage in `code_ast`.
fn (mut c Cat) check_leftover_index_or_exprs(mut code_ast ast.AST) {
	if c.facts.stats.desugar.index_or_expr == 0 {
		return
	}
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		expr := code_ast.exprs[i]
		if expr !is ast.IndexExpr {
			continue
		}
		idx := expr as ast.IndexExpr
		if idx.or_block == ast.c_nothing {
			continue
		}
		code_ast.errors << w.make_error(.cat, '`or { }` blocks are only supported on array and string index expressions',
			pos: idx.pos
		)
	}
}

// rewrite_index_or_exprs rewrites `<arr>[<i>] or { <block> }` into `if <i> >= 0 && <i> < <len> { <arr>[<i>] } else { <block> }` for arrays, fixed arrays and strings.
// NOTE: `<arr>` and `<i>` are evaluated per use like hand written bounds-check code.
fn (mut c Cat) rewrite_index_or_exprs(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if c.facts.stats.desugar.index_or_expr == 0 {
		return
	}
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		expr := code_ast.exprs[i]
		if expr !is ast.IndexExpr {
			continue
		}
		idx := expr as ast.IndexExpr
		if idx.or_block == ast.c_nothing {
			continue
		}
		// unresolved/unsupported left types *should* be caught by the checker...
		scope_id := c.expr_scope_id(code_ast, idx.left) or { continue }
		len_expr := c.index_or_len_expr(mut code_ast, idx, scope_id) or { continue }
		c.rewrite_index_or_expr(mut code_ast, u32(i), idx, len_expr, scope_id)
	}
}

fn (mut c Cat) index_or_len_expr(mut code_ast ast.AST, idx ast.IndexExpr, scope_id string) ?ast.ExprId {
	key := ScopeKey.from_id(scope_id)
	left := code_ast.expr(idx.left)
	t := c.infer_type_from_expr(code_ast, key, left) or { return none }
	rt := c.facts.resolve_type(t, key, alias: true)
	if rt is types.FixedArray {
		if rt.len < 0 {
			return none
		}
		return ast_literal(mut code_ast, .integer, '${rt.len}', idx.pos)
	}
	if rt is types.Array || rt is types.String {
		return ast_member(mut code_ast, idx.left, 'len', scope_id, idx.pos)
	}
	return none
}

// rewrite_index_or_expr rewrites `IndexExpr` `id` as a bounds checked `if` expression.
fn (mut c Cat) rewrite_index_or_expr(mut code_ast ast.AST, id ast.ExprId, idx ast.IndexExpr, len_expr ast.ExprId, scope_id string) {
	c.facts.stats.desugar.index_or_expr--
	pos := idx.pos
	mut cond := ast.c_nothing
	lit := integer_literal_string(code_ast, code_ast.expr(idx.index)) or { '' }
	if lit.starts_with('-') {
		cond = ast_literal(mut code_ast, .bool, 'false', pos)
	} else {
		ge := code_ast.make_expr(ast.InfixExpr{
			pos:      pos
			left:     idx.index
			operator: token.make(.ge, '>=', pos)
			right:    ast_literal(mut code_ast, .integer, '0', pos)
		})
		lt := code_ast.make_expr(ast.InfixExpr{
			pos:      pos
			left:     idx.index
			operator: token.make(.lt, '<', pos)
			right:    len_expr
		})
		cond = code_ast.make_expr(ast.InfixExpr{
			pos:      pos
			left:     ge
			operator: token.make(.and, '&&', pos)
			right:    lt
		})
	}
	get := ast_index(mut code_ast, idx.left, idx.index, pos)
	body := code_ast.make_stmt(ast.BlockStmt{
		pos:       pos
		body:      [ast_expr_stmt(mut code_ast, get, pos)]
		is_scoped: false
		scope_id:  scope_id
	})
	code_ast.set_expr(id, ast.IfExpr{
		pos:     pos
		is_expr: true
		cond:    cond
		body:    body
		else:    idx.or_block
	})
}
