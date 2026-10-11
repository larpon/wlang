// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

module cat

import w
import w.ast
import w.facts as _ { ScopeKey }
import w.types

$if time_cat ? || time_all ? {
	import time
}

const c_defer_flag_prefix = '__w_defer_'
const c_defer_ret_prefix = '__w_defer_ret_'

struct DeferEntry {
mut:
	flag string
	body ast.StmtId
}

// NOTE: currently used for both `defer {}`, some `or {}` and some `!` handling, so name is sligtly misleading
struct DeferWalker {
mut:
	cat         &Cat
	fn_scope_id string
	return_type ?types.Type

	frames            [][]DeferEntry
	fn_preamble       []ast.StmtId
	returned_declared bool // `true` if `$returned` variable is declared
	emitted_defers    map[ast.StmtId]bool
}

// rewrite_defer_stmts rewrites (desugars) `defer { ... }` / `defer(fn) { ... }` statements.
fn (mut c Cat) rewrite_defer_stmts(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
	}
	if c.facts.stats.defer.defer_stmt == 0 {
		return
	}

	mut top_walker := DeferWalker{
		cat:         unsafe { &c }
		fn_scope_id: code_ast.scope_id
	}
	top_walker.push_frame()
	mut top_body := top_walker.rewrite_body(mut code_ast, code_ast.body)
	top_walker.close_function_frame(mut code_ast, mut &top_body, w.Pos{})
	code_ast.body = top_walker.prepend_preamble(top_body)

	for i := 1; i < code_ast.stmts.len; i++ {
		stmt := code_ast.stmts[i]
		if stmt is ast.DeclStmt {
			value := code_ast.expr(stmt.value)
			if value is ast.FnExpr && value.foreign == none && value.body != ast.c_nothing {
				c.rewrite_fn_body(mut code_ast, value.body, value.return_type)
			}
		}
	}
}

fn (mut c Cat) rewrite_fn_body(mut code_ast ast.AST, body_stmt_id ast.StmtId, return_type ?types.Type) {
	body_stmt := code_ast.stmt(body_stmt_id)
	if body_stmt !is ast.BlockStmt {
		return
	}
	block := body_stmt as ast.BlockStmt

	mut walker := DeferWalker{
		cat:         unsafe { &c }
		fn_scope_id: block.scope_id
		return_type: return_type
	}
	walker.push_frame()
	mut new_body := walker.rewrite_body(mut code_ast, block.body)
	walker.close_function_frame(mut code_ast, mut &new_body, block.pos)
	new_body = walker.prepend_preamble(new_body)

	code_ast.set_stmt(body_stmt_id, ast.BlockStmt{
		pos:       block.pos
		body:      new_body
		is_scoped: block.is_scoped
		scope_id:  block.scope_id
	})
}

fn (mut dw DeferWalker) push_frame() {
	dw.frames << []DeferEntry{}
}

fn (mut dw DeferWalker) pop_frame() []DeferEntry {
	return dw.frames.pop()
}

fn (mut dw DeferWalker) rewrite_body(mut code_ast ast.AST, body []ast.StmtId) []ast.StmtId {
	mut out := []ast.StmtId{cap: body.len}
	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		if stmt !is ast.DeferStmt {
			dw.walk_stmt_exprs(mut code_ast, stmt_id)
		}
		match stmt {
			ast.DeferStmt {
				dw.register_defer(mut code_ast, stmt, mut out)
			}
			ast.ReturnStmt {
				out << dw.expand_return(mut code_ast, stmt)
			}
			ast.BlockStmt {
				dw.rewrite_scoped_block(mut code_ast, stmt_id, stmt)
				out << stmt_id
			}
			ast.ForStmt {
				dw.rewrite_branch(mut code_ast, stmt.body)
				out << stmt_id
			}
			ast.ContextPushStmt {
				dw.rewrite_branch(mut code_ast, stmt.body)
				out << stmt_id
			}
			else {
				out << stmt_id
			}
		}
	}
	return out
}

// walk_stmt_exprs walks the expressions of `stmt_id` and rewrites any `or { }` block or `!`.
fn (mut dw DeferWalker) walk_stmt_exprs(mut code_ast ast.AST, stmt_id ast.StmtId) {
	if stmt_id == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	match stmt {
		ast.DeclStmt {
			dw.walk_expr(mut code_ast, stmt.value)
		}
		ast.ExprStmt {
			dw.walk_expr(mut code_ast, stmt.expr)
		}
		ast.ReturnStmt {
			dw.walk_expr(mut code_ast, stmt.expr)
		}
		ast.AssertStmt {
			dw.walk_expr(mut code_ast, stmt.expr)
			dw.walk_expr(mut code_ast, stmt.message)
		}
		ast.PrintStmt {
			dw.walk_expr(mut code_ast, stmt.expr)
		}
		ast.ForStmt {
			dw.walk_stmt_exprs(mut code_ast, stmt.init)
			dw.walk_expr(mut code_ast, stmt.cond)
			dw.walk_expr(mut code_ast, stmt.incr)
		}
		else {}
	}
}

// walk_expr walks `expr_id` recursively and rewrites any `or { }` block or `!`.
fn (mut dw DeferWalker) walk_expr(mut code_ast ast.AST, expr_id ast.ExprId) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.CallExpr {
			dw.walk_expr(mut code_ast, expr.callee)
			for arg in expr.args {
				dw.walk_expr(mut code_ast, arg)
			}
			if expr.or_block != ast.c_nothing {
				dw.rewrite_branch(mut code_ast, expr.or_block)
			} else if expr.propagate {
				dw.desugar_propagate_call(mut code_ast, expr_id, expr)
			}
		}
		ast.InfixExpr {
			dw.walk_expr(mut code_ast, expr.left)
			dw.walk_expr(mut code_ast, expr.right)
		}
		ast.PrefixExpr {
			dw.walk_expr(mut code_ast, expr.right)
		}
		ast.AssignExpr {
			dw.walk_expr(mut code_ast, expr.left)
			dw.walk_expr(mut code_ast, expr.right)
		}
		ast.IndexExpr {
			dw.walk_expr(mut code_ast, expr.left)
			dw.walk_expr(mut code_ast, expr.index)
		}
		ast.MemberExpr {
			dw.walk_expr(mut code_ast, expr.left)
		}
		ast.GroupExpr {
			dw.walk_expr(mut code_ast, expr.expr)
		}
		ast.CastExpr {
			dw.walk_expr(mut code_ast, expr.expr)
		}
		ast.ArrayInitExpr {
			for e in expr.exprs {
				dw.walk_expr(mut code_ast, e)
			}
			dw.walk_expr(mut code_ast, expr.init)
			dw.walk_expr(mut code_ast, expr.cap)
			dw.walk_expr(mut code_ast, expr.len)
			dw.walk_expr(mut code_ast, expr.allocator)
		}
		ast.MapInitExpr {
			for kv in expr.kv_exprs {
				dw.walk_expr(mut code_ast, kv.key)
				dw.walk_expr(mut code_ast, kv.value)
			}
			dw.walk_expr(mut code_ast, expr.allocator)
		}
		ast.UnionOrStructInitExpr {
			for f in expr.fields {
				dw.walk_expr(mut code_ast, f.value)
			}
		}
		ast.IfExpr {
			dw.walk_expr(mut code_ast, expr.match_expr)
			dw.walk_expr(mut code_ast, expr.cond)
			dw.rewrite_if_expr(mut code_ast, expr)
		}
		else {}
	}
}

// desugar_propagate_call desugars `f()!` into `f() or { <cleanups> return err }`.
fn (mut dw DeferWalker) desugar_propagate_call(mut code_ast ast.AST, expr_id ast.ExprId, call ast.CallExpr) {
	if dw.total_defers() == 0 {
		return
	}
	ort := dw.cat.call_option_result(code_ast, call) or { return }
	mut block_body := []ast.StmtId{cap: 4}
	dw.append_all_cleanups(mut code_ast, mut block_body, call.pos)
	reraise := if ort is types.OptionType {
		code_ast.make_expr(ast.NilExpr{
			pos:     call.pos
			is_none: true
		})
	} else {
		ast_ident(mut code_ast, w.c_or_err_ident, dw.fn_scope_id, call.pos)
	}
	block_body << code_ast.make_stmt(ast.ReturnStmt{
		pos:  call.pos
		expr: reraise
	})
	or_block := code_ast.make_stmt(ast.BlockStmt{
		pos:       call.pos
		body:      block_body
		is_scoped: false
		scope_id:  dw.fn_scope_id
	})
	mut new_call := call
	new_call.propagate = false
	new_call.or_block = or_block
	code_ast.set_expr(expr_id, new_call)
}

fn (dw &DeferWalker) total_defers() int {
	mut total := 0
	for f in dw.frames {
		total += f.len
	}
	return total
}

fn (mut dw DeferWalker) register_defer(mut code_ast ast.AST, stmt ast.DeferStmt, mut out []ast.StmtId) {
	flag_ident := '${c_defer_flag_prefix}${dw.cat.rewrite.defer_counter}'

	dw.cat.rewrite.defer_counter++
	dw.cat.facts.stats.defer.defer_stmt--
	dw.register_bool_var(flag_ident)

	if stmt.mode == .function {
		dw.frames[0] << DeferEntry{
			flag: flag_ident
			body: stmt.body
		}
		dw.fn_preamble << dw.make_flag_decl(mut code_ast, flag_ident, stmt.pos)
	} else {
		dw.frames[dw.frames.len - 1] << DeferEntry{
			flag: flag_ident
			body: stmt.body
		}
		out << dw.make_flag_decl(mut code_ast, flag_ident, stmt.pos)
	}
	out << dw.make_flag_set_true(mut code_ast, flag_ident, stmt.pos)
	if stmt.uses_returned {
		dw.declare_returned_var(mut code_ast, stmt.pos)
	}
}

// declare_returned_var declares the `$returned` variable in the function preamble.
fn (mut dw DeferWalker) declare_returned_var(mut code_ast ast.AST, pos w.Pos) {
	if dw.returned_declared {
		return
	}
	ret_type := dw.return_type or {
		code_ast.errors << w.make_error(.cat, '`\$returned` is only allowed in `defer` blocks of functions that return a value',
			pos: pos
		)
		return
	}

	dw.returned_declared = true
	default_expr := dw.cat.make_type_default_expr(mut code_ast, ret_type, dw.fn_scope_id)
	dw.fn_preamble << ast_decl(mut code_ast, w.c_defer_returned_ident, default_expr, dw.fn_scope_id,
		pos)
	mut scope := dw.cat.facts.scope(ScopeKey.from_id(dw.fn_scope_id))
	scope.insert_var(w.c_defer_returned_ident, ret_type) or {}
}

fn (mut dw DeferWalker) expand_return(mut code_ast ast.AST, stmt ast.ReturnStmt) ast.StmtId {
	if dw.total_defers() == 0 {
		return code_ast.make_stmt(stmt)
	}

	mut block_body := []ast.StmtId{cap: 4}
	mut return_expr := stmt.expr
	mut is_kind_return := false
	if stmt.expr != ast.c_nothing {
		rexpr := code_ast.expr(stmt.expr)
		is_kind_return = rexpr.is_none() || rexpr.is_error_call(code_ast)
			|| (rexpr is ast.IdentExpr && rexpr.value == w.c_or_err_ident)
	}
	if stmt.expr != ast.c_nothing && !is_kind_return {
		if dw.returned_declared {
			// assigns return value to the `$returned` variable so defer bodies can get to it
			left := ast_ident(mut code_ast, w.c_defer_returned_ident, dw.fn_scope_id,
				stmt.pos)
			block_body << ast_expr_stmt(mut code_ast, ast_assign(mut code_ast, left, stmt.expr,
				stmt.pos), stmt.pos)
			return_expr = ast_ident(mut code_ast, w.c_defer_returned_ident, dw.fn_scope_id,
				stmt.pos)
		} else {
			tmp_ident := '${c_defer_ret_prefix}${dw.cat.rewrite.defer_counter}'
			dw.cat.rewrite.defer_counter++
			dw.register_unknown_var(tmp_ident)
			block_body << ast_decl(mut code_ast, tmp_ident, stmt.expr, dw.fn_scope_id,
				stmt.pos)
			return_expr = ast_ident(mut code_ast, tmp_ident, dw.fn_scope_id, stmt.pos)
		}
	}

	if stmt.expr != ast.c_nothing {
		rexpr := code_ast.expr(stmt.expr)
		if rexpr.is_error_call(code_ast) {
			// evaluate `msg` in `return error(msg)` before defer
			call := rexpr as ast.CallExpr
			if call.args.len > 0 {
				tmp_ident := '${c_defer_ret_prefix}${dw.cat.rewrite.defer_counter}'
				dw.cat.rewrite.defer_counter++
				mut scope := dw.cat.facts.scope(ScopeKey.from_id(dw.fn_scope_id))
				scope.insert_var(tmp_ident, types.c_type_string) or {
					panic('(${@FILE_LINE}) ${err.msg()}')
				}
				block_body << ast_decl_typed(mut code_ast, tmp_ident, call.args[0], types.c_type_string,
					dw.fn_scope_id, stmt.pos)
				mut args := call.args.clone()
				args[0] = ast_ident(mut code_ast, tmp_ident, dw.fn_scope_id, stmt.pos)
				code_ast.set_expr(stmt.expr, ast.CallExpr{
					...call
					args: args
				})
			}
		}
	}

	dw.append_all_cleanups(mut code_ast, mut block_body, stmt.pos)

	block_body << code_ast.make_stmt(ast.ReturnStmt{
		pos:  stmt.pos
		expr: return_expr
	})

	return code_ast.make_stmt(ast.BlockStmt{
		pos:       stmt.pos
		body:      block_body
		is_scoped: false
		scope_id:  dw.fn_scope_id
	})
}

fn (mut dw DeferWalker) rewrite_scoped_block(mut code_ast ast.AST, stmt_id ast.StmtId, block ast.BlockStmt) {
	dw.push_frame()
	mut inner := dw.rewrite_body(mut code_ast, block.body)
	entries := dw.pop_frame()
	dw.append_cleanups(mut code_ast, mut &inner, entries, block.pos)
	code_ast.set_stmt(stmt_id, ast.BlockStmt{
		pos:       block.pos
		body:      inner
		is_scoped: block.is_scoped
		scope_id:  block.scope_id
	})
}

fn (mut dw DeferWalker) rewrite_branch(mut code_ast ast.AST, branch_stmt_id ast.StmtId) {
	if branch_stmt_id == ast.c_nothing {
		return
	}
	branch_stmt := code_ast.stmt(branch_stmt_id)
	if branch_stmt !is ast.BlockStmt {
		return
	}
	dw.rewrite_scoped_block(mut code_ast, branch_stmt_id, branch_stmt as ast.BlockStmt)
}

fn (mut dw DeferWalker) rewrite_if_expr(mut code_ast ast.AST, expr ast.IfExpr) {
	dw.rewrite_branch(mut code_ast, expr.body)
	for elseif in expr.elseif {
		dw.rewrite_branch(mut code_ast, elseif.body)
	}
	if expr.else != ast.c_nothing {
		dw.rewrite_branch(mut code_ast, expr.else)
	}
}

fn (mut dw DeferWalker) append_all_cleanups(mut code_ast ast.AST, mut body []ast.StmtId, pos w.Pos) {
	for fi := dw.frames.len - 1; fi >= 0; fi-- {
		for ei := dw.frames[fi].len - 1; ei >= 0; ei-- {
			entry := dw.frames[fi][ei]
			body << dw.make_cleanup_if(mut code_ast, entry.flag, entry.body, pos)
		}
	}
}

fn (mut dw DeferWalker) append_cleanups(mut code_ast ast.AST, mut body []ast.StmtId, entries []DeferEntry, pos w.Pos) {
	for i := entries.len - 1; i >= 0; i-- {
		entry := entries[i]
		body << dw.make_cleanup_if(mut code_ast, entry.flag, entry.body, pos)
	}
}

fn (mut dw DeferWalker) close_function_frame(mut code_ast ast.AST, mut body []ast.StmtId, pos w.Pos) {
	entries := dw.pop_frame()
	dw.append_cleanups(mut code_ast, mut body, entries, pos)
}

fn (mut dw DeferWalker) prepend_preamble(body []ast.StmtId) []ast.StmtId {
	if dw.fn_preamble.len == 0 {
		return body
	}
	mut combined := []ast.StmtId{cap: dw.fn_preamble.len + body.len}
	combined << dw.fn_preamble
	combined << body
	return combined
}

fn (mut dw DeferWalker) make_flag_decl(mut code_ast ast.AST, ident string, pos w.Pos) ast.StmtId {
	value := ast_literal(mut code_ast, .bool, 'false', pos)
	return ast_decl(mut code_ast, ident, value, dw.fn_scope_id, pos)
}

fn (mut dw DeferWalker) make_flag_set_true(mut code_ast ast.AST, ident string, pos w.Pos) ast.StmtId {
	left := ast_ident(mut code_ast, ident, dw.fn_scope_id, pos)
	right := ast_literal(mut code_ast, .bool, 'true', pos)
	return ast_expr_stmt(mut code_ast, ast_assign(mut code_ast, left, right, pos), pos)
}

fn (mut dw DeferWalker) make_cleanup_if(mut code_ast ast.AST, flag_ident string, body_stmt_id ast.StmtId, pos w.Pos) ast.StmtId {
	cond := ast_ident(mut code_ast, flag_ident, dw.fn_scope_id, pos)
	if_expr := code_ast.make_expr(ast.IfExpr{
		pos:        pos
		is_expr:    false
		match_expr: ast.c_nothing
		cond:       cond
		body:       dw.cleanup_body(mut code_ast, body_stmt_id)
		else:       ast.c_nothing
	})
	return code_ast.make_stmt(ast.ExprStmt{
		pos:  pos
		expr: if_expr
	})
}

fn (mut dw DeferWalker) cleanup_body(mut code_ast ast.AST, body_stmt_id ast.StmtId) ast.StmtId {
	if body_stmt_id !in dw.emitted_defers {
		dw.emitted_defers[body_stmt_id] = true
		return body_stmt_id
	}
	copy_id := code_ast.copy_stmt_from(&code_ast, body_stmt_id)
	// sugar nodes of the copy...
	dw.cat.facts.stats.add(stats_stmt(code_ast, code_ast.stmt(copy_id)))
	return copy_id
}

fn (mut dw DeferWalker) register_bool_var(ident string) {
	mut scope := dw.cat.facts.scope(ScopeKey.from_id(dw.fn_scope_id))
	scope.insert_var(ident, types.Type(types.primitive(.bool))) or {}
}

fn (mut dw DeferWalker) register_unknown_var(ident string) {
	mut scope := dw.cat.facts.scope(ScopeKey.from_id(dw.fn_scope_id))
	scope.insert_var(ident, types.c_type_unknown) or {}
}
