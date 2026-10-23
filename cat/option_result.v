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

// call_option_result returns the `Option`/`Result` return type of `call`'s callee, `none` otherwise.
fn (c &Cat) call_option_result(code_ast &ast.AST, call ast.CallExpr) ?types.Type {
	if call.scope_id == '' {
		return none
	}
	ft := c.resolve_call_fn_type(code_ast, call) or { return none }
	rt := ft.return_type.get() or { return none }
	if rt is types.OptionType || rt is types.ResultType {
		return rt
	}
	return none
}

fn (c &Cat) call_fn_type_unresolved(code_ast &ast.AST, call ast.CallExpr) bool {
	return call.scope_id != '' && c.resolve_call_fn_type(code_ast, call) == none
}

// get_call_return_type returns the return type of `call`.
// TODO: this should have a `ignore_opt_and_res: bool` if needed for other return_type checks.
fn (c &Cat) get_call_return_type(code_ast &ast.AST, call ast.CallExpr) ?types.Type {
	if call.scope_id == '' {
		return none
	}
	ft := c.resolve_call_fn_type(code_ast, call) or { return none }
	rt := ft.return_type.get() or { return types.c_type_void }
	if rt is types.OptionType || rt is types.ResultType {
		return none
	}
	return rt
}

// call_callee_name returns the name of the fn `call` calls, like `f`, `mod.f` or `s.method`.
fn call_callee_name(code_ast &ast.AST, call ast.CallExpr) string {
	callee := code_ast.expr(call.callee)
	if callee is ast.IdentExpr {
		return callee.value
	}
	if callee is ast.MemberExpr {
		left := code_ast.expr(callee.left)
		if left is ast.IdentExpr {
			return '${left.value}.${callee.ident}'
		}
		return callee.ident
	}
	return '<fn>'
}

fn (mut c Cat) setup_option_result_scopes(mut code_ast ast.AST) {
	total := code_ast.exprs.len
	for i := 1; i < total; i++ {
		expr := code_ast.exprs[i]
		match expr {
			ast.CallExpr {
				if expr.or_block != ast.c_nothing {
					c.bind_or_block_err(mut code_ast, expr.or_block)
				}
			}
			ast.IfExpr {
				if expr.unwrap_ident != '' {
					c.bind_if_unwrap(mut code_ast, expr)
				}
			}
			else {}
		}
	}
}

fn (mut c Cat) bind_or_block_err(mut code_ast ast.AST, or_block_id ast.StmtId) {
	block := code_ast.stmt(or_block_id)
	if block !is ast.BlockStmt {
		return
	}
	bs := block as ast.BlockStmt
	if bs.scope_id == '' {
		panic('${@FILE_LINE} or block scope_id is empty')
	}
	scope_key := ScopeKey.from_id(bs.scope_id)

	err_type_opt, def_scope := c.facts.find_type(w.c_builtin_ierror_ident, ScopeKey.from_id(w.c_global_ident))
	if err_type_opt == none {
		return
	}
	err_ref := types.TRef{
		scope_id: def_scope.name
		ident:    w.c_builtin_ierror_ident
	}
	mut scope := c.facts.scope(scope_key)
	if existing := scope.find(w.c_or_err_ident) {
		if existing is types.Var {
			et := existing.type
			if et is types.TRef && et.ident == w.c_builtin_ierror_ident {
				// bind done by earlier pass
				return
			}
		}
	}
	scope.insert_var(w.c_or_err_ident, err_ref) or {
		code_ast.errors << w.make_error(.cat, 'could not bind the implicit `${w.c_or_err_ident}` value of this `or { }` block: ${err.msg()}',
			pos:     bs.pos
			details: w.Details{
				text: '`${w.c_or_err_ident}` is reserved inside an `or { }` block. Use another name for the declaration'
			}
		)
	}
}

fn (mut c Cat) bind_if_unwrap(mut code_ast ast.AST, if_expr ast.IfExpr) {
	if if_expr.unwrap_ident == '' || if_expr.unwrap_ident == w.c_ignore_ident {
		return
	}
	body := code_ast.stmt(if_expr.body)
	if body !is ast.BlockStmt {
		return
	}
	cond := code_ast.expr(if_expr.cond)
	if cond !is ast.CallExpr {
		return
	}
	body_scope_id := (body as ast.BlockStmt).scope_id
	if body_scope_id == '' {
		return
	}
	ort := c.call_option_result(code_ast, cond as ast.CallExpr) or { return }
	value_type := ort.unwrap_option_result()
	mut body_scope := c.facts.scope(ScopeKey.from_id(body_scope_id))

	if existing := body_scope.find(if_expr.unwrap_ident) {
		if existing.type().ident() == value_type.ident() {
			return
		}
	}
	body_scope.insert_var(if_expr.unwrap_ident, value_type) or {
		code_ast.errors << w.make_error(.cat, 'could not bind unwrap variable `${if_expr.unwrap_ident}`: ${err.msg()}',
			pos:     if_expr.pos
			details: w.Details{
				text: '`${if_expr.unwrap_ident}` is already declared in this `if` block'
			}
		)
	}
}

fn (mut c Cat) rewrite_option_result_returns(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
	}
	total := code_ast.exprs.len
	for i := 1; i < total; i++ {
		expr := code_ast.exprs[i]
		if expr !is ast.FnExpr {
			continue
		}
		fn_expr := expr as ast.FnExpr
		rt := fn_expr.return_type.get() or { continue }
		if rt !is types.OptionType && rt !is types.ResultType {
			continue
		}
		c.mark_passthrough_return_stmt(mut code_ast, fn_expr.body, rt)
	}
}

fn (mut c Cat) mark_passthrough_return_stmt(mut code_ast ast.AST, sid ast.StmtId, ret_type types.Type) {
	if sid == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(sid)
	match stmt {
		ast.ReturnStmt {
			if c.move_return_into_if_else_branches(mut code_ast, sid, stmt) {
				c.mark_passthrough_return_stmt(mut code_ast, sid, ret_type)
				return
			}
			c.mark_passthrough_return(mut code_ast, stmt.expr, ret_type)
		}
		ast.BlockStmt {
			for body_sid in stmt.body {
				c.mark_passthrough_return_stmt(mut code_ast, body_sid, ret_type)
			}
		}
		ast.ForStmt {
			c.mark_passthrough_return_stmt(mut code_ast, stmt.init, ret_type)
			c.mark_passthrough_return_stmt(mut code_ast, stmt.body, ret_type)
			c.mark_passthrough_return_expr(mut code_ast, stmt.cond, ret_type)
			c.mark_passthrough_return_expr(mut code_ast, stmt.incr, ret_type)
		}
		ast.DeferStmt {
			c.mark_passthrough_return_stmt(mut code_ast, stmt.body, ret_type)
		}
		ast.ContextPushStmt {
			c.mark_passthrough_return_stmt(mut code_ast, stmt.body, ret_type)
		}
		ast.ExprStmt {
			c.mark_passthrough_return_expr(mut code_ast, stmt.expr, ret_type)
		}
		ast.DeclStmt {
			c.mark_passthrough_return_expr(mut code_ast, stmt.value, ret_type)
		}
		else {}
	}
}

fn (mut c Cat) mark_passthrough_return_expr(mut code_ast ast.AST, eid ast.ExprId, ret_type types.Type) {
	if eid == ast.c_nothing {
		return
	}
	expr := code_ast.expr(eid)
	match expr {
		ast.IfExpr {
			c.mark_passthrough_return_stmt(mut code_ast, expr.body, ret_type)
			for el in expr.elseif {
				c.mark_passthrough_return_stmt(mut code_ast, el.body, ret_type)
			}
			c.mark_passthrough_return_stmt(mut code_ast, expr.else, ret_type)
		}
		ast.AssignExpr {
			c.mark_passthrough_return_expr(mut code_ast, expr.right, ret_type)
		}
		else {}
	}
}

// move_return_into_if_else_branches turns `return if c { a } else { b }` at `sid` into `if c { return a } else { return b }`
fn (mut c Cat) move_return_into_if_else_branches(mut code_ast ast.AST, sid ast.StmtId, stmt ast.ReturnStmt) bool {
	if stmt.expr == ast.c_nothing {
		return false
	}
	expr := code_ast.expr(stmt.expr)
	if expr !is ast.IfExpr {
		return false
	}
	mut if_expr := expr as ast.IfExpr
	if_expr.is_expr = false
	code_ast.set_expr(stmt.expr, if_expr)
	return_branch_value(mut code_ast, if_expr.body)
	for el in if_expr.elseif {
		return_branch_value(mut code_ast, el.body)
	}
	return_branch_value(mut code_ast, if_expr.else)
	code_ast.set_stmt(sid, ast.ExprStmt{
		pos:  stmt.pos
		expr: stmt.expr
	})
	return true
}

fn return_branch_value(mut code_ast ast.AST, body_id ast.StmtId) {
	if body_id == ast.c_nothing {
		return
	}
	body := code_ast.stmt(body_id)
	if body !is ast.BlockStmt {
		return
	}
	block := body as ast.BlockStmt
	if block.body.len == 0 {
		return
	}
	last_id := block.body.last()
	last := code_ast.stmt(last_id)
	if last is ast.ExprStmt {
		code_ast.set_stmt(last_id, ast.ReturnStmt{
			pos:  last.pos
			expr: last.expr
		})
	}
}

// mark_passthrough_return marks the call of `return <call>` as propagating if it returns the
// same option (`?`) / result (`!`) as the enclosing function.
fn (mut c Cat) mark_passthrough_return(mut code_ast ast.AST, eid ast.ExprId, ret_type types.Type) {
	if eid == ast.c_nothing {
		return
	}
	expr := code_ast.expr(eid)
	if expr !is ast.CallExpr {
		return
	}
	call := expr as ast.CallExpr
	if call.propagate || call.or_block != ast.c_nothing {
		return
	}
	if !c.call_passes_option_result(code_ast, call, ret_type) {
		return
	}
	mut new_call := call
	new_call.propagate = true
	code_ast.set_expr(eid, new_call)
}

@[params]
struct CheckOptionResultConfig {
	defer_unresolved bool
}

// check_option_result checks that every option/result return value is handled.
fn (mut c Cat) check_option_result(mut code_ast ast.AST, config CheckOptionResultConfig) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	mut handled := map[u32]bool{}
	total := code_ast.exprs.len

	for i := 1; i < total; i++ {
		expr := code_ast.exprs[i]
		match expr {
			ast.CallExpr {
				if expr.propagate {
					handled[u32(i)] = true
				} else if expr.or_block != ast.c_nothing {
					if c.call_option_result(code_ast, expr) != none {
						handled[u32(i)] = true
					} else if !(config.defer_unresolved && c.call_fn_type_unresolved(code_ast, expr)) {
						code_ast.errors << w.make_error(.cat, '`or { }` can only be used on a call returning an option (`?`) or result (`!`)',
							pos: expr.pos
						)
					}
				}
			}
			ast.IfExpr {
				if expr.unwrap_ident != '' {
					cond := code_ast.expr(expr.cond)
					mut needs_option_error := true
					if cond is ast.CallExpr {
						if ort := c.call_option_result(code_ast, cond) {
							handled[u32(expr.cond)] = true
							needs_option_error = false
							// `if x := <call> { }` unwraps an option (`?`) only, results/errors must always be handled explicitly in W
							if ort !is types.OptionType {
								code_ast.errors << w.make_error(.cat, '`if ${expr.unwrap_ident} := <call> { }` can only be used with an option (`?`)',
									pos:     expr.pos
									details: w.Details{
										text: 'a result (`!`) must be handled with `or { }` or propagated with `!`'
									}
								)
							}
						}
					}
					if cond is ast.IndexExpr {
						// `if v := m[k] { }`
						if c.map_type_of(code_ast, cond.left) != none {
							needs_option_error = false
						}
					}
					if needs_option_error && config.defer_unresolved && cond is ast.CallExpr {
						needs_option_error = !c.call_fn_type_unresolved(code_ast, cond)
					}
					if needs_option_error {
						code_ast.errors << w.make_error(.cat, '`if ${expr.unwrap_ident} := <expr> { }` requires a call returning an option (`?`)',
							pos: expr.pos
						)
					}
				}
			}
			else {}
		}
	}

	c.check_option_result_bodies(mut code_ast, code_ast.body, none, mut handled)

	// Any remaining option/result valued call is unhandled that is an error
	for i := 1; i < total; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.CallExpr {
			if handled[u32(i)] {
				continue
			}
			if ort := c.call_option_result(code_ast, expr) {
				if ort is types.OptionType {
					code_ast.errors << w.make_error(.cat, 'the option (`?`) returned by this call must be handled',
						pos:     expr.pos
						details: w.Details{
							text: 'handle it with `or { }`, unwrap it with `if x := <call> { }`, or propagate it with `!`'
						}
					)
				} else {
					code_ast.errors << w.make_error(.cat, 'the result (`!`) returned by this call must be handled',
						pos:     expr.pos
						details: w.Details{
							text: 'handle it with `or { }` or propagate it with `!`'
						}
					)
				}
			}
		}
	}
}

// check_or_block_values checks that the last statement in `or { }` fit the return type.
fn (mut c Cat) check_or_block_values(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	total := code_ast.exprs.len
	for i := 1; i < total; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.CallExpr && expr.or_block != ast.c_nothing {
			if ort := c.call_option_result(code_ast, expr) {
				c.check_or_block_value(mut code_ast, expr.or_block, ort.unwrap_option_result())
			}
		}
	}
}

// check_or_block_value checks that an `or { }` block end with one of:
//  - an expression of the call's value type `T`
//  - a `return` / `break` / `continue`
//  - a `panic(...)` / `exit(...)`
//  - an `error()` is returned and not just declared/called
fn (mut c Cat) check_or_block_value(mut code_ast ast.AST, or_block_id ast.StmtId, value_type types.Type) {
	block := code_ast.stmt(or_block_id)
	if block !is ast.BlockStmt {
		return
	}
	bs := block as ast.BlockStmt

	if value_type is types.Void {
		return
	}
	key := ScopeKey.from_id(bs.scope_id)
	expected := c.facts.resolve_type(value_type, key, ptr: false, alias: true)
	if bs.body.len == 0 {
		code_ast.errors << w.make_error(.cat, 'this `or { }` block must end with a value of type `${expected.ident()}`, a `return`, or `panic(...)`',
			pos: bs.pos
		)
		return
	}
	last := code_ast.stmt(bs.body.last())
	match last {
		ast.ReturnStmt, ast.BreakStmt, ast.ContinueStmt {
			// Control flow leaves the or block body
		}
		ast.BlockStmt {
			if !stmt_ends_with_return(code_ast, last) {
				code_ast.errors << w.make_error(.cat, 'this `or { }` block must end with a value of type `${expected.ident()}`, a `return`, or `panic(...)`',
					pos: bs.pos
				)
			}
		}
		ast.ExprStmt {
			expr := code_ast.expr(last.expr)
			if expr.is_no_return_call(code_ast) {
				return
			}
			if expr.is_error_call(code_ast) {
				code_ast.errors << w.make_error(.cat, 'a bare `error(...)` does not handle the failure of this `or { }`',
					pos:     last.pos
					details: w.Details{
						text: 'use `return error(...)` to propagate it, or end the `or { }` block with a value of type `${expected.ident()}` or `panic(...)` / `exit(...)`'
					}
				)
				return
			}
			actual := c.infer_type_from_expr(code_ast, key, expr) or { return }
			mut actual_r := c.facts.resolve_type(actual, key, ptr: false, alias: true)
			if actual_r is types.Deferred {
				d := actual_r as types.Deferred
				type_opt, _ := c.facts.find_type(d.ident, ScopeKey.from_id(d.scope_id))
				resolved := type_opt or {
					// Unresolvable
					return
				}

				actual_r = c.facts.resolve_type(resolved, key, ptr: false, alias: true)
			}
			if actual_r is types.TRef || actual_r is types.Err || actual_r.is_unknown() {
				return
			}
			if !actual_r.can_be_assigned_to(expected) {
				code_ast.errors << w.make_error(.cat, 'expected the last statement of this `or { }` block to be `${expected.ident()}`, but got `${actual_r.ident()}`',
					pos:     last.pos
					details: w.Details{
						text: 'end the block with a value of type `${expected.ident()}`, a `return`, or `panic(...)`'
					}
				)
			}
		}
		else {
			code_ast.errors << w.make_error(.cat, 'this `or { }` block must end with a value of type `${expected.ident()}`, a `return`, or `panic(...)`',
				pos: bs.pos
			)
		}
	}
}

// check_option_result_bodies checks `body` to make sure that option/result match the enclosing return type.
fn (mut c Cat) check_option_result_bodies(mut code_ast ast.AST, body []ast.StmtId, ret_type ?types.Type, mut handled map[u32]bool) {
	for sid in body {
		c.check_option_result_stmt(mut code_ast, sid, ret_type, mut handled)
	}
}

fn (mut c Cat) check_option_result_stmt(mut code_ast ast.AST, sid ast.StmtId, ret_type ?types.Type, mut handled map[u32]bool) {
	if sid == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(sid)
	match stmt {
		ast.ReturnStmt {
			c.check_return_expr(mut code_ast, stmt.expr, ret_type, mut handled)
		}
		ast.BlockStmt {
			c.check_option_result_bodies(mut code_ast, stmt.body, ret_type, mut handled)
		}
		ast.ForStmt {
			c.check_option_result_stmt(mut code_ast, stmt.init, ret_type, mut handled)
			c.check_option_result_stmt(mut code_ast, stmt.body, ret_type, mut handled)
			c.check_option_result_expr(mut code_ast, stmt.cond, ret_type, mut handled)
			c.check_option_result_expr(mut code_ast, stmt.incr, ret_type, mut handled)
		}
		ast.DeferStmt {
			c.check_option_result_stmt(mut code_ast, stmt.body, ret_type, mut handled)
		}
		ast.ContextPushStmt {
			c.check_option_result_stmt(mut code_ast, stmt.body, ret_type, mut handled)
		}
		ast.ExprStmt {
			c.check_option_result_expr(mut code_ast, stmt.expr, ret_type, mut handled)
		}
		ast.AssertStmt {
			c.check_option_result_expr(mut code_ast, stmt.expr, ret_type, mut handled)
			c.check_option_result_expr(mut code_ast, stmt.message, ret_type, mut handled)
		}
		ast.PrintStmt {
			c.check_option_result_expr(mut code_ast, stmt.expr, ret_type, mut handled)
		}
		ast.DeclStmt {
			c.check_option_result_expr(mut code_ast, stmt.value, ret_type, mut handled)
		}
		else {}
	}
}

fn (mut c Cat) check_option_result_expr(mut code_ast ast.AST, eid ast.ExprId, ret_type ?types.Type, mut handled map[u32]bool) {
	if eid == ast.c_nothing {
		return
	}
	expr := code_ast.expr(eid)
	match expr {
		ast.CallExpr {
			if expr.propagate {
				c.check_option_result_propagation(mut code_ast, expr, ret_type)
			}
			for arg in expr.args {
				c.check_option_result_expr(mut code_ast, arg, ret_type, mut handled)
			}
		}
		ast.FnExpr {
			c.check_option_result_stmt(mut code_ast, expr.body, expr.return_type.get(), mut
				handled)
		}
		ast.IfExpr {
			c.check_option_result_expr(mut code_ast, expr.cond, ret_type, mut handled)
			c.check_option_result_stmt(mut code_ast, expr.body, ret_type, mut handled)
			for el in expr.elseif {
				c.check_option_result_stmt(mut code_ast, el.body, ret_type, mut handled)
			}
			c.check_option_result_stmt(mut code_ast, expr.else, ret_type, mut handled)
		}
		ast.InfixExpr {
			c.check_option_result_expr(mut code_ast, expr.left, ret_type, mut handled)
			c.check_option_result_expr(mut code_ast, expr.right, ret_type, mut handled)
		}
		ast.PrefixExpr {
			c.check_option_result_expr(mut code_ast, expr.right, ret_type, mut handled)
		}
		else {}
	}
}

// check_return_expr checks and marks `return <expr>` against the enclosing `ret_type`.
fn (mut c Cat) check_return_expr(mut code_ast ast.AST, eid ast.ExprId, ret_type ?types.Type, mut handled map[u32]bool) {
	if eid == ast.c_nothing {
		return
	}
	expr := code_ast.expr(eid)
	if expr.is_none() {
		is_option := if rt := ret_type { rt is types.OptionType } else { false }
		if !is_option {
			code_ast.errors << w.make_error(.cat, 'returning `none` requires the enclosing function to return an option (`?T`)',
				pos: expr.pos_bug()
			)
		}
		return
	}
	if expr.is_error_call(code_ast) {
		is_result := if rt := ret_type { rt is types.ResultType } else { false }
		if !is_result {
			code_ast.errors << w.make_error(.cat, 'returning `error(...)` requires the enclosing function to return a result (`!T`)',
				pos: expr.pos_bug()
			)
		}
		return
	}
	if expr is ast.CallExpr {
		if expr.propagate {
			c.check_option_result_propagation(mut code_ast, expr, ret_type)
			return
		}
		if expr.or_block == ast.c_nothing && c.call_passes_option_result(code_ast, expr, ret_type) {
			// `return f()` passes the option (`?`) / result (`!`) of `f` on unchanged
			handled[u32(eid)] = true
			return
		}
	}
	c.check_option_result_expr(mut code_ast, eid, ret_type, mut handled)
}

// call_passes_option_result returns `true` if `return <call>` hands the call's option (`?`) or
// result (`!`) on to the enclosing function's `ret_type` unchanged.
fn (c &Cat) call_passes_option_result(code_ast &ast.AST, call ast.CallExpr, ret_type ?types.Type) bool {
	rt := ret_type or { return false }
	ort := c.call_option_result(code_ast, call) or { return false }
	if rt is types.OptionType {
		return ort is types.OptionType
	}
	if rt is types.ResultType {
		return ort is types.ResultType
	}
	return false
}

fn (mut c Cat) check_option_result_propagation(mut code_ast ast.AST, call ast.CallExpr, ret_type ?types.Type) {
	if plain := c.get_call_return_type(code_ast, call) {
		name := call_callee_name(code_ast, call)
		code_ast.errors << w.make_error(.cat, '`!` is used for calls that returns a result (`!T`). `${name}` returns `${plain.ident()}`',
			pos: call.pos
		)
		return
	}
	is_opt_res := if rt := ret_type {
		rt is types.OptionType || rt is types.ResultType
	} else {
		false
	}
	if is_opt_res {
		return
	}
	if ort := c.call_option_result(code_ast, call) {
		if ort is types.OptionType {
			code_ast.errors << w.make_error(.cat, 'cannot propagate this option (`?`) with `!`: the enclosing function does not return an option (`?T`)',
				pos:     call.pos
				details: w.Details{
					text: 'handle the call with `or { }`, or declare the enclosing function to return `?T`'
				}
			)
		} else {
			code_ast.errors << w.make_error(.cat, 'cannot propagate this result (`!`) with `!`: the enclosing function does not return a result (`!T`)',
				pos:     call.pos
				details: w.Details{
					text: 'handle the call with `or { }`, or declare the enclosing function to return `!T`'
				}
			)
		}
		return
	}
	code_ast.errors << w.make_error(.cat, 'cannot propagate with `!`: the enclosing function does not return an option (`?T`) or result (`!T`)',
		pos:     call.pos
		details: w.Details{
			text: 'handle the call with `or { }`, or declare the enclosing function to return `?T`/`!T`'
		}
	)
}
