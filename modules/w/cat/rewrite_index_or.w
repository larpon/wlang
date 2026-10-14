// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Port of the host's `cat/rewrite_index_or.v`.
$import w
$import w.ast
$import w.token

$if @d.time_cat || @d.time_all {
	$import time
}

// check_leftover_index_or_exprs checks for any left over `<x>[<i>] or { }` from the rewrite stage in `code_ast`.
fn (c &Cat) check_leftover_index_or_exprs(code_ast &ast.Ast) {
	if c.facts.stats.desugar.index_or_expr == u16(0) {
		return
	}
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .index {
			continue
		}
		if expr.data.index.or_block == ast.c_nothing {
			continue
		}
		code_ast.errors << w.make_error(.cat, '`or { }` blocks are only supported on array and string index expressions',
			pos: expr.pos
		)
	}
}

// rewrite_index_or_exprs rewrites `<arr>[<i>] or { <block> }` into `if <i> >= 0 && <i> < <len> { <arr>[<i>] } else { <block> }` for arrays, fixed arrays and strings.
// NOTE: `<arr>` and `<i>` are evaluated per use like hand written bounds-check code.
fn (c &Cat) rewrite_index_or_exprs(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_index_or_exprs took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if c.facts.stats.desugar.index_or_expr == u16(0) {
		return
	}
	n := code_ast.exprs.len
	for i := ast.ExprId(1); i < n; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .index {
			continue
		}
		if expr.data.index.or_block == ast.c_nothing {
			continue
		}
		// unresolved/unsupported left types *should* be caught by the checker...
		scope_id := c.expr_scope_id(code_ast, expr.data.index.left) or { '' }
		if scope_id == '' {
			continue
		}
		len_expr := c.index_or_len_expr(code_ast, expr, scope_id) or { ast.c_nothing }
		if len_expr == ast.c_nothing {
			continue
		}
		c.rewrite_index_or_expr(code_ast, i, expr, len_expr, scope_id)
	}
}

fn (c &Cat) index_or_len_expr(code_ast &ast.Ast, idx ast.Expr, scope_id string) ?ast.ExprId {
	tid := c.infer.infer_type_from_expr(code_ast, scope_id, idx.data.index.left) or { return none }
	rt := c.facts.resolve_type(tid, scope_id, ptr: false, alias: true)
	rec := c.types_reg.get(rt)
	if rec.refs > 0 {
		return none
	}
	if rec.kind == .fixed_array {
		if rec.data.fa.len < 0 {
			return none
		}
		return ast_literal(code_ast, .integer, '${rec.data.fa.len}'@(code_ast.allocator), idx.pos)
	}
	if rec.kind == .array || rec.kind == .string_type {
		return ast_member(code_ast, idx.data.index.left, w.c_array_len_field, scope_id, idx.pos)
	}
	return none
}

// rewrite_index_or_expr rewrites index expression `id` as a bounds checked `if` expression.
fn (c &Cat) rewrite_index_or_expr(code_ast &ast.Ast, id ast.ExprId, idx ast.Expr, len_expr ast.ExprId, scope_id string) {
	c.facts.stats.desugar.index_or_expr--
	pos := idx.pos
	index_id := idx.data.index.right
	cond := ast.c_nothing
	lit := c.integer_literal_string(code_ast, code_ast.expr(index_id)) or { '' }
	if lit.starts_with('-') {
		cond = ast_literal(code_ast, .bool, 'false', pos)
	} else {
		ge := code_ast.make_expr(ast.Expr{
			kind: .infix
			pos:  pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     index_id
					operator: token.make(.ge, '>=', pos)
					right:    ast_literal(code_ast, .integer, '0', pos)
				}
			}
		})
		lt := code_ast.make_expr(ast.Expr{
			kind: .infix
			pos:  pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     index_id
					operator: token.make(.lt, '<', pos)
					right:    len_expr
				}
			}
		})
		cond = code_ast.make_expr(ast.Expr{
			kind: .infix
			pos:  pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     ge
					operator: token.make(.and, '&&', pos)
					right:    lt
				}
			}
		})
	}
	get := ast_index(code_ast, idx.data.index.left, index_id, pos)
	body_stmts := []ast.StmtId{cap: 1, @allocator: code_ast.allocator}
	body_stmts << ast_expr_stmt(code_ast, get, pos)
	body := code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: false
				scope_id:  scope_id
				body:      body_stmts
			}
		}
	})
	code_ast.set_expr(id, ast.Expr{
		kind: .if_expr
		pos:  pos
		data: ast.ExprData{
			if_: ast.IfExprData{
				is_expr: true
				cond:    cond
				body:    body
				else_id: idx.data.index.or_block
			}
		}
	})
}
