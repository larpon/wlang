// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

// call_option_result returns the option/result type `call`'s callee returns, or `none`.
fn (c &Cat) call_option_result(code_ast &ast.Ast, call ast.Expr) ?types.TypeId {
	if call.data.call.scope_id == '' {
		return none
	}
	ft := c.resolve_call_fn_type(code_ast, call) or { return none }
	rt := c.types_reg.get(ft).data.fnt.return_type
	if rt <= 0 {
		return none
	}
	kind := c.types_reg.kind_of(rt)
	if kind == .option || kind == .result {
		return rt
	}
	return none
}

// get_call_return_type returns the return type of `call`.
// TODO: this should have a `ignore_opt_and_res: bool` if needed for other return_type checks.
fn (c &Cat) get_call_return_type(code_ast &ast.Ast, call ast.Expr) ?types.TypeId {
	if call.data.call.scope_id == '' {
		return none
	}
	ft := c.resolve_call_fn_type(code_ast, call) or { return none }
	rt := c.types_reg.get(ft).data.fnt.return_type
	if rt <= 0 {
		return c.types_reg.tid_void()
	}
	kind := c.types_reg.kind_of(rt)
	if kind == .option || kind == .result {
		return none
	}
	return rt
}

// call_callee_name returns the name of the fn `call` calls, like `f`, `mod.f` or `s.method`.
fn call_callee_name(code_ast &ast.Ast, call ast.Expr) string {
	callee := code_ast.expr(call.data.call.left)
	if callee.kind == .ident {
		return callee.data.ident.value
	}
	if callee.kind == .member {
		left := code_ast.expr(callee.data.ident.left)
		if left.kind == .ident {
			return '${left.data.ident.value}.${callee.data.ident.value}'@temp
		}
		return callee.data.ident.value
	}
	return '<fn>'
}

// setup_option_result_scopes binds the implicit `err` of every `or { }` block and the unwrap
// variable of every `if x := <call> { }`.
fn (c &Cat) setup_option_result_scopes(code_ast &ast.Ast) {
	total := code_ast.exprs.len
	for i := 1; i < total; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .call {
			if expr.data.call.or_block != ast.c_nothing {
				c.bind_or_block_err(code_ast, expr.data.call.or_block)
			}
			continue
		}
		if expr.kind == .index {
			// NOTE: the port's own - an `<arr>[<i>] or { }` block binds `err` too
			if expr.data.index.or_block != ast.c_nothing {
				c.bind_or_block_err(code_ast, expr.data.index.or_block)
			}
			continue
		}
		if expr.kind == .if_expr {
			if expr.data.if.unwrap_ident != '' {
				c.bind_if_unwrap(code_ast, expr)
			}
		}
	}
}

fn (c &Cat) bind_or_block_err(code_ast &ast.Ast, or_block_id ast.StmtId) {
	block := code_ast.stmt(or_block_id)
	if block.kind != .block {
		return
	}
	if block.data.block.scope_id == '' {
		panic('(${@code.file}:${@code.line}) or block scope_id is empty')
	}
	scope_id := block.data.block.scope_id
	err_scope := c.find_type_scope_name(w.c_builtin_ierror_ident, scope_id) or { return }
	err_ref := c.types_reg.add_tref(err_scope, w.c_builtin_ierror_ident, 0)
	r := c.facts.find_in_scope(w.c_or_err_ident, scope_id)
	if r.found() {
		existing := c.facts.object_at(r.si, r.oi)
		if existing.kind == .var_obj && c.types_reg.bare_ident(existing.tid) == w.c_builtin_ierror_ident {
			// bind done by earlier pass
			return
		}
	}
	c.upsert_var(scope_id, w.c_or_err_ident, err_ref) or {
		code_ast.errors << w.make_error(.cat, 'could not bind the implicit `${w.c_or_err_ident}` value of this `or { }` block: ${err.msg()}',
			pos:     block.pos
			details: w.Details{
				text: '`${w.c_or_err_ident}` is reserved inside an `or { }` block. Use another name for the declaration'
			}
		)
	}
}

fn (c &Cat) bind_if_unwrap(code_ast &ast.Ast, if_expr ast.Expr) {
	if if_expr.data.if.unwrap_ident == '' || if_expr.data.if.unwrap_ident == w.c_ignore_ident {
		return
	}
	body := code_ast.stmt(if_expr.data.if.body)
	if body.kind != .block {
		return
	}
	cond := code_ast.expr(if_expr.data.if.cond)
	if cond.kind != .call {
		return
	}
	body_scope_id := body.data.block.scope_id
	if body_scope_id == '' {
		return
	}
	ort := c.call_option_result(code_ast, cond) or { return }
	value_type := c.types_reg.unwrap_option_result(ort)
	r := c.facts.find_in_scope(if_expr.data.if.unwrap_ident, body_scope_id)
	if r.found() {
		existing := c.facts.object_at(r.si, r.oi)
		if existing.tid > 0 && c.types_reg.ident(existing.tid) == c.types_reg.ident(value_type) {
			return
		}
	}
	c.upsert_var(body_scope_id, if_expr.data.if.unwrap_ident, value_type) or {
		code_ast.errors << w.make_error(.cat, 'could not bind unwrap variable `${if_expr.data.if.unwrap_ident}`: ${err.msg()}',
			pos:     if_expr.pos
			details: w.Details{
				text: '`${if_expr.data.if.unwrap_ident}` is already declared in this `if` block'
			}
		)
	}
}

// rewrite_option_result_returns marks every `return <call>` of an option/result returning fn
// whose call returns the same as propagating.
fn (c &Cat) rewrite_option_result_returns(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_option_result_returns took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}
	total := code_ast.exprs.len
	for i := 1; i < total; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .fn_expr {
			continue
		}
		rt := code_ast.fn_data(expr).return_tid
		if rt <= 0 {
			continue
		}
		kind := c.types_reg.kind_of(rt)
		if kind != .option && kind != .result {
			continue
		}
		c.mark_passthrough_return_stmt(code_ast, code_ast.fn_data(expr).body, rt)
	}
}

fn (c &Cat) mark_passthrough_return_stmt(code_ast &ast.Ast, sid ast.StmtId, ret_type types.TypeId) {
	if sid == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(sid)
	if stmt.kind == .return_stmt {
		if move_return_into_if_else_branches(code_ast, sid, stmt) {
			c.mark_passthrough_return_stmt(code_ast, sid, ret_type)
			return
		}
		c.mark_passthrough_return(code_ast, stmt.data.es.expr, ret_type)
		return
	}
	if stmt.kind == .block {
		for _, body_sid in stmt.data.block.body {
			c.mark_passthrough_return_stmt(code_ast, body_sid, ret_type)
		}
		return
	}
	if stmt.kind == .for_stmt {
		c.mark_passthrough_return_stmt(code_ast, stmt.data.for.init, ret_type)
		c.mark_passthrough_return_stmt(code_ast, stmt.data.for.stmt_body, ret_type)
		c.mark_passthrough_return_expr(code_ast, stmt.data.for.cond, ret_type)
		c.mark_passthrough_return_expr(code_ast, stmt.data.for.incr, ret_type)
		return
	}
	if stmt.kind == .defer_stmt || stmt.kind == .context_push {
		c.mark_passthrough_return_stmt(code_ast, stmt.data.defer.stmt_body, ret_type)
		return
	}
	if stmt.kind == .expr_stmt {
		c.mark_passthrough_return_expr(code_ast, stmt.data.es.expr, ret_type)
		return
	}
	if stmt.kind == .decl {
		c.mark_passthrough_return_expr(code_ast, stmt.data.decl.value, ret_type)
	}
}

fn (c &Cat) mark_passthrough_return_expr(code_ast &ast.Ast, eid ast.ExprId, ret_type types.TypeId) {
	if eid == ast.c_nothing {
		return
	}
	expr := code_ast.expr(eid)
	if expr.kind == .if_expr {
		c.mark_passthrough_return_stmt(code_ast, expr.data.if.body, ret_type)
		for _, el in expr.data.if.elseif {
			c.mark_passthrough_return_stmt(code_ast, el.body, ret_type)
		}
		c.mark_passthrough_return_stmt(code_ast, expr.data.if.else_id, ret_type)
		return
	}
	if expr.kind == .assign {
		c.mark_passthrough_return_expr(code_ast, expr.data.infix.right, ret_type)
	}
}

// move_return_into_if_else_branches turns `return if c { a } else { b }` at `sid` into `if c { return a } else { return b }`
fn move_return_into_if_else_branches(code_ast &ast.Ast, sid ast.StmtId, stmt ast.Stmt) bool {
	eid := stmt.data.es.expr
	if eid == ast.c_nothing {
		return false
	}
	expr := code_ast.expr(eid)
	if expr.kind != .if_expr {
		return false
	}
	expr.data.if.is_expr = false
	code_ast.set_expr(eid, expr)
	return_branch_value(code_ast, expr.data.if.body)
	for _, el in expr.data.if.elseif {
		return_branch_value(code_ast, el.body)
	}
	return_branch_value(code_ast, expr.data.if.else_id)
	code_ast.set_stmt(sid, ast.Stmt{
		kind: .expr_stmt
		pos:  stmt.pos
		data: ast.StmtData{
			es: ast.ExprStmtData{expr: eid}
		}
	})
	return true
}

fn return_branch_value(code_ast &ast.Ast, body_id ast.StmtId) {
	if body_id == ast.c_nothing {
		return
	}
	body := code_ast.stmt(body_id)
	if body.kind != .block || body.data.block.body.len == 0 {
		return
	}
	last_id := body.data.block.body[body.data.block.body.len - 1]
	last := code_ast.stmt(last_id)
	if last.kind == .expr_stmt {
		code_ast.set_stmt(last_id, ast.Stmt{
			kind: .return_stmt
			pos:  last.pos
			data: ast.StmtData{
				es: ast.ExprStmtData{expr: last.data.es.expr}
			}
		})
	}
}

// mark_passthrough_return marks the call of `return <call>` as propagating if it returns the
// same option (`?`) / result (`!`) as the enclosing function.
fn (c &Cat) mark_passthrough_return(code_ast &ast.Ast, eid ast.ExprId, ret_type types.TypeId) {
	if eid == ast.c_nothing {
		return
	}
	expr := code_ast.expr(eid)
	if expr.kind != .call {
		return
	}
	if expr.data.call.propagate || expr.data.call.or_block != ast.c_nothing {
		return
	}
	if !c.call_passes_option_result(code_ast, expr, ret_type) {
		return
	}
	code_ast.set_expr(eid, ast.Expr{
		kind: .call
		pos:  expr.pos
		data: ast.ExprData{
			call: ast.CallData{
				left:       expr.data.call.left
				scope_id:   expr.data.call.scope_id
				or_block:   expr.data.call.or_block
				propagate:  true
				is_spawn:   expr.data.call.is_spawn
				thread_tid: expr.data.call.thread_tid
				exprs:      expr.data.call.exprs
				poly_args:  expr.data.call.poly_args
			}
		}
	})
}

fn (c &Cat) call_passes_option_result(code_ast &ast.Ast, call ast.Expr, ret_type types.TypeId) bool {
	if ret_type <= 0 {
		return false
	}
	ort := c.call_option_result(code_ast, call) or { return false }
	return c.types_reg.kind_of(ret_type) == c.types_reg.kind_of(ort)
}

// is_no_return_call returns `true` if `e` calls a `@[noreturn]` fn, like `panic(...)` or `exit(...)`.
fn (c &Cat) is_no_return_call(code_ast &ast.Ast, e ast.Expr) bool {
	if e.kind != .call {
		return false
	}
	callee := code_ast.expr(e.data.call.left)
	if callee.kind != .ident {
		return false
	}
	r := c.facts.find_object(callee.data.ident.value, e.data.call.scope_id)
	if !r.found() {
		return false
	}
	obj := c.facts.object_at(r.si, r.oi)
	if obj.kind != .fn_obj {
		return false
	}
	return c.types_reg.get(obj.tid).data.fnt.is_noreturn
}

// check_option_result checks that every option/result return value is handled.
fn (c &Cat) check_option_result(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat check_option_result took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	handled := #[int]bool{@allocator: c.allocator}
	defer {
		handled.free()
	}
	total := code_ast.exprs.len

	for i := 1; i < total; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .call {
			if expr.data.call.propagate {
				handled[i] = true
			} else if expr.data.call.or_block != ast.c_nothing {
				ort := c.call_option_result(code_ast, expr) or { 0 }
				if ort > 0 {
					handled[i] = true
				} else {
					// NOTE: the host types every callee, so a `none` there means "returns
					// neither"; the port's `resolve_call_fn_type` also answers `none` for a
					// callee it cannot resolve (a builtin method, a closure, a `$T` template),
					// which stays unchecked
					ft := c.resolve_call_fn_type(code_ast, expr) or { 0 }
					if ft > 0 {
						code_ast.errors << w.make_error(.cat, '`or { }` can only be used on a call returning an option (`?`) or result (`!`)',
							pos: expr.pos
						)
					}
				}
			}
			continue
		}
		if expr.kind != .if_expr || expr.data.if.unwrap_ident == '' {
			continue
		}
		cond := code_ast.expr(expr.data.if.cond)
		needs_option_error := true
		if cond.kind == .call {
			ort := c.call_option_result(code_ast, cond) or { 0 }
			if ort > 0 {
				handled[expr.data.if.cond] = true
				needs_option_error = false
				// `if x := <call> { }` unwraps an option (`?`) only, results/errors must always be handled explicitly in W
				if c.types_reg.kind_of(ort) != .option {
					code_ast.errors << w.make_error(.cat, '`if ${expr.data.if.unwrap_ident} := <call> { }` can only be used with an option (`?`)',
						pos:     expr.pos
						details: w.Details{
							text: 'a result (`!`) must be handled with `or { }` or propagated with `!`'
						}
					)
				}
			} else {
				ft := c.resolve_call_fn_type(code_ast, cond) or { 0 }
				if ft <= 0 {
					// an unresolvable callee stays unchecked (closures, fn-typed values)
					needs_option_error = false
				}
			}
		}
		if cond.kind == .index {
			// `if v := m[k] { }`
			mt := c.map_type_of(code_ast, cond.data.index.left) or { 0 }
			if mt > 0 {
				needs_option_error = false
			}
		}
		if needs_option_error {
			code_ast.errors << w.make_error(.cat, '`if ${expr.data.if.unwrap_ident} := <expr> { }` requires a call returning an option (`?`)',
				pos: expr.pos
			)
		}
	}

	c.check_option_result_bodies(code_ast, code_ast.body, 0, handled)

	// Any remaining option/result valued call is unhandled that is an error
	for i := 1; i < total; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .call {
			continue
		}
		if i in handled {
			continue
		}
		ort := c.call_option_result(code_ast, expr) or { continue }
		if c.types_reg.kind_of(ort) == .option {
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

fn (c &Cat) check_option_result_bodies(code_ast &ast.Ast, body []ast.StmtId, ret_type types.TypeId, handled #[int]bool) {
	for _, sid in body {
		c.check_option_result_stmt(code_ast, sid, ret_type, handled)
	}
}

fn (c &Cat) check_option_result_stmt(code_ast &ast.Ast, sid ast.StmtId, ret_type types.TypeId, handled #[int]bool) {
	if sid == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(sid)
	if stmt.kind == .return_stmt {
		c.check_return_expr(code_ast, stmt.data.es.expr, ret_type, handled)
		return
	}
	if stmt.kind == .block {
		c.check_option_result_bodies(code_ast, stmt.data.block.body, ret_type, handled)
		return
	}
	if stmt.kind == .for_stmt {
		c.check_option_result_stmt(code_ast, stmt.data.for.init, ret_type, handled)
		c.check_option_result_stmt(code_ast, stmt.data.for.stmt_body, ret_type, handled)
		c.check_option_result_expr(code_ast, stmt.data.for.cond, ret_type, handled)
		c.check_option_result_expr(code_ast, stmt.data.for.incr, ret_type, handled)
		return
	}
	if stmt.kind == .defer_stmt || stmt.kind == .context_push {
		c.check_option_result_stmt(code_ast, stmt.data.defer.stmt_body, ret_type, handled)
		return
	}
	if stmt.kind == .expr_stmt || stmt.kind == .print_stmt {
		c.check_option_result_expr(code_ast, stmt.data.es.expr, ret_type, handled)
		return
	}
	if stmt.kind == .assert_stmt {
		c.check_option_result_expr(code_ast, stmt.data.es.expr, ret_type, handled)
		c.check_option_result_expr(code_ast, stmt.data.es.message, ret_type, handled)
		return
	}
	if stmt.kind == .decl {
		c.check_option_result_expr(code_ast, stmt.data.decl.value, ret_type, handled)
	}
}

fn (c &Cat) check_option_result_expr(code_ast &ast.Ast, eid ast.ExprId, ret_type types.TypeId, handled #[int]bool) {
	if eid == ast.c_nothing {
		return
	}
	expr := code_ast.expr(eid)
	if expr.kind == .call {
		if expr.data.call.propagate {
			c.check_option_result_propagation(code_ast, expr, ret_type)
		}
		for _, arg in expr.data.call.exprs {
			c.check_option_result_expr(code_ast, arg, ret_type, handled)
		}
		return
	}
	if expr.kind == .fn_expr {
		c.check_option_result_stmt(code_ast, code_ast.fn_data(expr).body, code_ast.fn_data(expr).return_tid, handled)
		return
	}
	if expr.kind == .if_expr {
		c.check_option_result_expr(code_ast, expr.data.if.cond, ret_type, handled)
		c.check_option_result_stmt(code_ast, expr.data.if.body, ret_type, handled)
		for _, el in expr.data.if.elseif {
			c.check_option_result_stmt(code_ast, el.body, ret_type, handled)
		}
		c.check_option_result_stmt(code_ast, expr.data.if.else_id, ret_type, handled)
		return
	}
	if expr.kind == .infix || expr.kind == .assign {
		c.check_option_result_expr(code_ast, expr.data.infix.left, ret_type, handled)
		c.check_option_result_expr(code_ast, expr.data.infix.right, ret_type, handled)
		return
	}
	if expr.kind == .prefix {
		c.check_option_result_expr(code_ast, expr.data.prefix.right, ret_type, handled)
	}
}

// check_return_expr checks and marks `return <expr>` against the enclosing `ret_type`.
fn (c &Cat) check_return_expr(code_ast &ast.Ast, eid ast.ExprId, ret_type types.TypeId, handled #[int]bool) {
	if eid == ast.c_nothing {
		return
	}
	expr := code_ast.expr(eid)
	ret_kind := if ret_type > 0 { c.types_reg.kind_of(ret_type) } else { types.TypeKind.err }
	if expr.kind == .nil_lit && expr.is_none {
		if ret_kind != .option {
			code_ast.errors << w.make_error(.cat, 'returning `none` requires the enclosing function to return an option (`?T`)',
				pos: expr.pos
			)
		}
		return
	}
	if code_ast.is_error_call(expr) {
		if ret_kind != .result {
			code_ast.errors << w.make_error(.cat, 'returning `error(...)` requires the enclosing function to return a result (`!T`)',
				pos: expr.pos
			)
		}
		return
	}
	if expr.kind == .call {
		if expr.data.call.propagate {
			c.check_option_result_propagation(code_ast, expr, ret_type)
			return
		}
		if expr.data.call.or_block == ast.c_nothing && c.call_passes_option_result(code_ast, expr, ret_type) {
			// `return f()` passes the option (`?`) / result (`!`) of `f` on unchanged
			handled[eid] = true
			return
		}
	}
	c.check_option_result_expr(code_ast, eid, ret_type, handled)
}

// check_option_result_propagation checks that a `<call>!` has an enclosing option/result fn.
fn (c &Cat) check_option_result_propagation(code_ast &ast.Ast, call ast.Expr, ret_type types.TypeId) {
	if plain := c.get_call_return_type(code_ast, call) {
		name := call_callee_name(code_ast, call)
		code_ast.errors << w.make_error(.cat, '`!` is used for calls that returns a result (`!T`). `${name}` returns `${c.types_reg.ident(plain)}`'@(c.allocator),
			pos: call.pos
		)
		return
	}
	if ret_type > 0 {
		kind := c.types_reg.kind_of(ret_type)
		if kind == .option || kind == .result {
			return
		}
	}
	ort := c.call_option_result(code_ast, call) or { 0 }
	if ort > 0 {
		if c.types_reg.kind_of(ort) == .option {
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

// check_or_block_values checks that the last statement in `or { }` fit the return type.
fn (c &Cat) check_or_block_values(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat check_or_block_values took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	total := code_ast.exprs.len
	for i := 1; i < total; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .call || expr.data.call.or_block == ast.c_nothing {
			continue
		}
		ort := c.call_option_result(code_ast, expr) or { continue }
		c.check_or_block_value(code_ast, expr.data.call.or_block, c.types_reg.unwrap_option_result(ort))
	}
}

// check_or_block_value checks that an `or { }` block end with one of:
//  - an expression of the call's value type `T`
//  - a `return` / `break` / `continue`
//  - a `panic(...)` / `exit(...)`
//  - an `error()` is returned and not just declared/called
fn (c &Cat) check_or_block_value(code_ast &ast.Ast, or_block_id ast.StmtId, value_type types.TypeId) {
	block := code_ast.stmt(or_block_id)
	if block.kind != .block {
		return
	}
	if c.types_reg.kind_of(value_type) == .void_type {
		return
	}
	scope_id := block.data.block.scope_id
	expected := c.facts.resolve_type(value_type, scope_id, ptr: false, alias: true)
	if block.data.block.body.len == 0 {
		code_ast.errors << w.make_error(.cat, 'this `or { }` block must end with a value of type `${c.types_reg.ident(expected)}`, a `return`, or `panic(...)`',
			pos: block.pos
		)
		return
	}
	last := code_ast.stmt(block.data.block.body[block.data.block.body.len - 1])
	if last.kind == .return_stmt || last.kind == .break_stmt || last.kind == .continue_stmt {
		// Control flow leaves the or block body
		return
	}
	if last.kind == .block {
		if !stmt_is_terminating(code_ast, last) {
			code_ast.errors << w.make_error(.cat, 'this `or { }` block must end with a value of type `${c.types_reg.ident(expected)}`, a `return`, or `panic(...)`',
				pos: block.pos
			)
		}
		return
	}
	if last.kind != .expr_stmt {
		code_ast.errors << w.make_error(.cat, 'this `or { }` block must end with a value of type `${c.types_reg.ident(expected)}`, a `return`, or `panic(...)`',
			pos: block.pos
		)
		return
	}
	expr := code_ast.expr(last.data.es.expr)
	if c.is_no_return_call(code_ast, expr) {
		return
	}
	if code_ast.is_error_call(expr) {
		code_ast.errors << w.make_error(.cat, 'a bare `error(...)` does not handle the failure of this `or { }`',
			pos:     last.pos
			details: w.Details{
				text: 'use `return error(...)` to propagate it, or end the `or { }` block with a value of type `${c.types_reg.ident(expected)}` or `panic(...)` / `exit(...)`'
			}
		)
		return
	}
	actual := c.infer.infer_type_from_expr(code_ast, scope_id, last.data.es.expr) or { return }
	actual_r := c.facts.resolve_type(actual, scope_id, ptr: false, alias: true)
	arec := c.types_reg.get(actual_r)
	if arec.kind == .deferred || arec.kind == .tref || arec.kind == .err || c.types_reg.is_unknown(actual_r) {
		return
	}
	if c.types_reg.can_be_assigned_to(actual_r, expected) {
		return
	}
	code_ast.errors << w.make_error(.cat, 'expected the last statement of this `or { }` block to be `${c.types_reg.ident(expected)}`, but got `${c.types_reg.ident(actual_r)}`',
		pos:     last.pos
		details: w.Details{
			text: 'end the block with a value of type `${c.types_reg.ident(expected)}`, a `return`, or `panic(...)`'
		}
	)
}
