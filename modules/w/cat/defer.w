// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.facts
$import w.types

struct DeferScope {
	defers        []ast.StmtId
	is_loop_body  bool
	loop_label    string
	declared_vars #[string]types.TypeId
}

fn (c &Cat) rewrite_defers(body ast.StmtId) {
	a := c.fn_ctx.unit.code_ast
	if !c.has_defer_stmt(a, body) {
		return
	}
	saved_scopes :: c.defer_scopes
	saved_fn :: c.fn_defers
	c.defer_scopes = []DeferScope{cap: 8, @allocator: c.allocator}
	c.fn_defers = []ast.StmtId{@allocator: c.allocator}
	saved_decls :: c.defer_fn_decls
	c.defer_fn_decls = []ast.StmtId{@allocator: c.allocator}
	c.defer_block(body, true, false)
	if c.defer_fn_decls.len > 0 {
		old_body :: a.stmt(body).data.block.body
		new_body := []ast.StmtId{cap: int(old_body.len + c.defer_fn_decls.len), @allocator: a.allocator}
		for sid in c.defer_fn_decls {
			new_body << sid
		}
		for sid in old_body {
			new_body << sid
		}
		a.stmt_ref(body).data.block.body = new_body
	}
	c.defer_fn_decls = saved_decls
	c.defer_scopes = saved_scopes
	c.fn_defers = saved_fn
}

// has_defer_stmt returns `true` if statement `sid` contains a `defer`.
fn (c &Cat) has_defer_stmt(a &ast.Ast, sid ast.StmtId) bool {
	if sid == ast.c_nothing {
		return false
	}
	st := a.stmt(sid)
	match st.kind {
		.defer_stmt {
			return true
		}
		.block {
			for child_sid in st.data.block.body {
				if c.has_defer_stmt(a, child_sid) {
					return true
				}
			}
		}
		.for_stmt {
			return c.has_defer_stmt(a, st.data.for.stmt_body)
		}
		.context_push {
			return c.has_defer_stmt(a, st.data.defer.stmt_body)
		}
		.expr_stmt, .decl {
			expr_id := st.value_expr()
			if expr_id == ast.c_nothing {
				return false
			}
			expr := a.expr(expr_id)
			if expr.kind == .if_expr {
				if_data :: expr.data.if
				if c.has_defer_stmt(a, if_data.body) || c.has_defer_stmt(a, if_data.else_id) {
					return true
				}
				for branch in if_data.elseif {
					if c.has_defer_stmt(a, branch.body) {
						return true
					}
				}
				return false
			}
			return c.has_defer_stmt(a, a.or_block_of(expr))
		}
		.assert_stmt, .print_stmt, .break_stmt, .continue_stmt, .return_stmt, .semicolon {}
		.struct_decl, .enum_decl, .alias_decl, .c_block, .import_stmt, .mark {}
		else {
			panic('(${@code.file}:${@code.line}) unexpected statement `${st.kind}`')
		}
	}
	return false
}

fn (c &Cat) defer_block(sid ast.StmtId, is_fn_body bool, is_loop_body bool) {
	c.defer_block_label(sid, is_fn_body, is_loop_body, '', false)
}

fn (c &Cat) defer_value_block(sid ast.StmtId) {
	c.defer_block_label(sid, false, false, '', true)
}

fn (c &Cat) defer_block_label(sid ast.StmtId, is_fn_body bool, is_loop_body bool, label string, is_value_block bool) {
	a := c.fn_ctx.unit.code_ast
	st :: a.stmt(sid)
	if st.kind != .block {
		return
	}
	c.defer_scopes << DeferScope{
		defers:        []ast.StmtId{@allocator: c.allocator}
		is_loop_body:  is_loop_body
		loop_label:    label
		declared_vars: c.loop_vars.clone(c.allocator)
	}
	c.loop_vars.clear()
	out := []ast.StmtId{cap: int(st.data.block.body.len) + 4, @allocator: a.allocator}
	terminated := false
	for child_sid in st.data.block.body {
		child := a.stmt(child_sid)
		match child.kind {
			.defer_stmt {
				if child.data.defer.defer_fn_mode && c.defer_scopes.len > 1 {
					// `defer(fn)` inside block
					c.fn_defers << c.defer_fn_capture(child.data.defer.stmt_body, child.pos)
				} else if child.data.defer.defer_fn_mode {
					c.fn_defers << child.data.defer.stmt_body
				} else {
					c.defer_scopes[int(c.defer_scopes.len) - 1].defers << child.data.defer.stmt_body
				}
				a.set_stmt(child_sid, ast.Stmt{kind: .semicolon, pos: child.pos}) // body runs at scope exit
				continue
			}
			.return_stmt {
				c.defer_return(child_sid, child, &out)
				terminated = true
				continue
			}
			.break_stmt, .continue_stmt {
				c.emit_loop_defers(&out, child.data.scoperef.label)
				out << child_sid
				terminated = true
				continue
			}
			.block {
				c.defer_block(child_sid, false, false)
			}
			.for_stmt {
				c.loop_vars.clear()
				if child.data.for.ident != '' && child.data.for.cond != ast.c_nothing {
					c.loop_vars[child.data.for.ident] = c.type_of(child.data.for.cond)
				}
				if child.data.for.init != ast.c_nothing && a.stmt_kind(child.data.for.init) == .decl {
					init_decl :: a.stmt(child.data.for.init).data.decl
					c.loop_vars[init_decl.ident] = init_decl.type_hint_tid
				}
				c.defer_in_expr_tree(child.data.for.cond)
				if c.has_active_defers() {
					c.defer_propagate_expr(child.data.for.cond)
				}
				c.defer_block_label(child.data.for.stmt_body, false, true, child.data.for.label, false)
			}
			.context_push {
				c.defer_block(child.data.defer.stmt_body, false, false)
			}
			.expr_stmt, .decl {
				c.defer_in_expr_blocks(child_sid)
				if c.has_active_defers() {
					c.defer_propagate(child_sid)
				}
				if child.kind == .decl {
					c.defer_scopes[int(c.defer_scopes.len) - 1].declared_vars[child.data.decl.ident] = child.data.decl.type_hint_tid
				}
			}
			.assert_stmt, .print_stmt, .semicolon {}
			.struct_decl, .enum_decl, .alias_decl, .c_block, .import_stmt, .mark {}
			else {
				panic('(${@code.file}:${@code.line}) unexpected statement `${child.kind}`')
			}
		}
		out << child_sid
	}
	top := c.defer_scopes.pop()
	if !terminated {
		value_sid := ast.c_nothing
		if is_value_block && top.defers.len > 0 {
			value_sid = c.keep_block_value(&out, a.stmt(sid).data.block.scope_id)
		}
		emit_reversed(top.defers, &out)
		if is_fn_body {
			emit_reversed(c.fn_defers, &out)
		}
		if value_sid != ast.c_nothing {
			out << value_sid
		}
	}
	a.stmt_ref(sid).data.block.body = out
}

// defer_in_expr_blocks walks `if` branches and `or { }` blocks of the expressions of statement `sid`.
fn (c &Cat) defer_in_expr_blocks(sid ast.StmtId) {
	c.defer_in_expr_tree(c.fn_ctx.unit.code_ast.stmt(sid).value_expr())
}

fn (c &Cat) defer_in_expr_tree(id ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	a := c.fn_ctx.unit.code_ast
	for child in a.child_exprs(id, c.allocator) {
		c.defer_in_expr_tree(child)
	}
	expr := a.expr(id)
	if expr.kind == .if_expr {
		if_data :: expr.data.if
		c.defer_block_label(if_data.body, false, false, '', if_data.is_expr)
		for branch in if_data.elseif {
			c.defer_block_label(branch.body, false, false, '', if_data.is_expr)
		}
		if if_data.else_id != ast.c_nothing {
			c.defer_block_label(if_data.else_id, false, false, '', if_data.is_expr)
		}
		return
	}
	or_block := a.or_block_of(expr)
	if or_block != ast.c_nothing {
		c.defer_value_block(or_block)
	}
}

fn (c &Cat) keep_block_value(out &[]ast.StmtId, scope_id string) ast.StmtId {
	if out.len == 0 {
		return ast.c_nothing
	}
	a := c.fn_ctx.unit.code_ast
	last_index :: int(out.len) - 1
	last :: a.stmt(out[last_index])
	if last.kind != .expr_stmt {
		return ast.c_nothing
	}
	value_type := c.type_of(last.data.es.expr)
	if value_type <= 0 || c.is_void(value_type) {
		return ast.c_nothing
	}
	value_ident := c.tmp_name('defer_value_')
	out[last_index] = c.make_decl(value_ident, last.data.es.expr, value_type, scope_id, last.pos)
	return c.make_expr_stmt(c.make_ident(value_ident, scope_id, value_type, last.pos), last.pos)
}

// emit_reversed appends defer bodies `defers` to `out` in reverse order.
fn emit_reversed(defers []ast.StmtId, out &[]ast.StmtId) {
	for i := int(defers.len) - 1; i >= 0; i-- {
		out << defers[i]
	}
}

// emit_loop_defers appends defer bodies of all blocks a `break` or `continue` with `label` leaves to `out`.
fn (c &Cat) emit_loop_defers(out &[]ast.StmtId, label string) {
	for i := int(c.defer_scopes.len) - 1; i >= 0; i-- {
		emit_reversed(c.defer_scopes[i].defers, out)
		if c.defer_scopes[i].is_loop_body && (label == '' || c.defer_scopes[i].loop_label == label) {
			break
		}
	}
}

// has_active_defers returns `true` if a `return` at the current statement runs defer bodies.
fn (c &Cat) has_active_defers() bool {
	if c.fn_defers.len > 0 {
		return true
	}
	for scope in c.defer_scopes {
		if scope.defers.len > 0 {
			return true
		}
	}
	return false
}

// defer_return appends `return` statement `sid` to `out` after all defer bodies.
// returned value is computed into `$returned`.
fn (c &Cat) defer_return(sid ast.StmtId, st ast.Stmt, out &[]ast.StmtId) {
	a := c.fn_ctx.unit.code_ast
	if !c.has_active_defers() {
		out << sid
		return
	}
	value_id := st.data.es.expr
	pos := st.pos
	body := []ast.StmtId{cap: 8, @allocator: a.allocator}
	if value_id != ast.c_nothing && a.is_error_call(a.expr(value_id)) && c.ts.kind_of(c.fn_ctx.return_tid) == .result {
		ierror_type := c.type_of_builtin(w.c_builtin_ierror_ident)
		scope := c.make_return_scope()
		block_body := []ast.StmtId{cap: 8, @allocator: a.allocator}
		block_body << c.make_decl(w.c_defer_returned_err_ident, value_id, ierror_type, scope, pos)
		c.declare_zero_returned(&block_body, scope, pos)
		c.emit_all_defers(&block_body)
		returned_err :: c.make_ident(w.c_defer_returned_err_ident, scope, ierror_type, pos)
		a.stmt_ref(sid).data.es.expr = returned_err
		block_body << sid
		out << c.make_block(block_body, scope, true, pos)
		return
	}
	if value_id != ast.c_nothing && a.expr_kind(value_id) == .call && c.is_option_or_result(c.fn_ctx.return_tid) {
		value_expr := a.expr(value_id)
		value_type := c.type_of(value_id)
		if value_expr.data.call.or_block == ast.c_nothing && value_expr.data.call.propagate == .none
			&& c.is_option_or_result(value_type) {
			c.defer_return_call(sid, value_id, value_type, out)
			return
		}
	}
	return_type := c.type_of_option_value(c.fn_ctx.return_tid)
	keep_value := value_id != ast.c_nothing && return_type > 0 && !c.is_void(return_type)
	if keep_value {
		value_expr := a.expr(value_id)
		if (value_expr.kind == .nil_lit && value_expr.is_none) || a.is_error_call(value_expr)
			|| c.type_of_unaliased(c.type_of(value_id)) == c.type_of_builtin(w.c_builtin_ierror_ident) {
			keep_value = false
		}
		if value_expr.kind == .call && c.is_option_or_result(c.type_of(value_id)) {
			keep_value = false
		}
	}
	scope := c.make_return_scope()
	if keep_value {
		decl := c.make_decl(w.c_defer_returned_ident, value_id, return_type, scope, pos)
		// failing `return f()!` still run the defer
		c.defer_propagate(decl)
		body << decl
	} else {
		c.declare_zero_returned(&body, scope, pos)
	}
	for i := int(c.defer_scopes.len) - 1; i >= 0; i-- {
		emit_reversed(c.defer_scopes[i].defers, &body)
	}
	emit_reversed(c.fn_defers, &body)
	if keep_value {
		returned :: c.make_ident(w.c_defer_returned_ident, scope, return_type, pos)
		a.stmt_ref(sid).data.es.expr = returned
	}
	body << sid
	out << c.make_block(body, scope, true, pos)
}

fn (c &Cat) make_return_scope() string {
	scope :: c.facts.intern('${c.cur_scope()}.#return${c.tmp_count}'@(c.facts.allocator))
	c.tmp_count++
	return scope
}

fn (c &Cat) make_or_scope(scope string) string {
	or_scope := c.facts.intern('${scope}.#or${c.tmp_count}'@(c.facts.allocator))
	c.tmp_count++
	err_obj := facts.ObjectRec{kind: .var_obj, ident: w.c_or_err_ident, tid: c.type_of_builtin(w.c_builtin_ierror_ident)}
	if !c.facts.insert(or_scope, err_obj) {
		panic('(${@code.file}:${@code.line}) `err` is already declared in `${or_scope}`')
	}
	return or_scope
}

fn (c &Cat) declare_zero_returned(out &[]ast.StmtId, scope string, pos w.Pos) {
	returned_type := c.type_of_returned()
	if returned_type > 0 {
		out << c.make_decl(w.c_defer_returned_ident, c.type_zero_value(returned_type, pos), returned_type, scope, pos)
	}
}

fn (c &Cat) type_of_returned() types.TypeId {
	tid := c.type_of_option_value(c.fn_ctx.return_tid)
	if tid <= 0 || c.is_void(tid) {
		return 0
	}
	return tid
}

fn (c &Cat) defer_return_call(sid ast.StmtId, call_id ast.ExprId, call_type types.TypeId, out &[]ast.StmtId) {
	a := c.fn_ctx.unit.code_ast
	pos := a.stmt(sid).pos
	scope := c.make_return_scope()
	inner := c.type_of_option_value(call_type)
	has_value :: inner > 0 && !c.is_void(inner)
	// `or { }` runs the defer bodies and returns the failure
	or_scope := c.make_or_scope(scope)
	or_body := []ast.StmtId{cap: 8, @allocator: a.allocator}
	c.emit_all_defers(&or_body)
	fail := ast.c_nothing
	if c.ts.kind_of(call_type) == .result && c.ts.kind_of(c.fn_ctx.return_tid) == .result {
		fail = c.make_ident(w.c_or_err_ident, or_scope, c.type_of_builtin(w.c_builtin_ierror_ident), pos)
	} else {
		fail = c.make_expr(ast.Expr{kind: .nil_lit, pos: pos, is_none: true}, c.ts.tid_nil())
	}
	or_body << c.make_stmt(ast.Stmt{
		kind: .return_stmt
		pos:  pos
		data: ast.StmtData{es: ast.ExprStmtData{expr: fail}}
	})
	or_block :: c.make_block(or_body, or_scope, true, pos)
	a.expr_ref(call_id).data.call.or_block = or_block
	c.set_type(call_id, inner)
	body := []ast.StmtId{cap: 8, @allocator: a.allocator}
	if has_value {
		body << c.make_decl(w.c_defer_returned_ident, call_id, inner, scope, pos)
	} else {
		body << c.make_expr_stmt(call_id, pos)
	}
	c.emit_all_defers(&body)
	value :: if has_value { c.make_ident(w.c_defer_returned_ident, scope, inner, pos) } else { ast.c_nothing }
	body << c.make_stmt(ast.Stmt{
		kind: .return_stmt
		pos:  pos
		data: ast.StmtData{es: ast.ExprStmtData{expr: value}}
	})
	out << c.make_block(body, scope, true, pos)
}

// emit_all_defers appends all defer bodies to `out`.
fn (c &Cat) emit_all_defers(out &[]ast.StmtId) {
	for i := int(c.defer_scopes.len) - 1; i >= 0; i-- {
		emit_reversed(c.defer_scopes[i].defers, out)
	}
	emit_reversed(c.fn_defers, out)
}

fn (c &Cat) defer_fn_capture(body ast.StmtId, pos w.Pos) ast.StmtId {
	a := c.fn_ctx.unit.code_ast
	fn_scope := c.fn_ctx.scope_id
	int_type := c.ts.add_primitive(.int)
	bool_type := c.ts.add_primitive(.bool)
	// inner block variables used by the body
	used := #[string]bool{@allocator: c.allocator}
	c.collect_body_idents(a, body, &used)
	var_idents := []string{@allocator: c.allocator}
	var_types := []types.TypeId{@allocator: c.allocator}
	var_scope_indexes := []int{@allocator: c.allocator}
	for i := int(c.defer_scopes.len) - 1; i >= 1; i-- {
		for var_ident, tid in c.defer_scopes[i].declared_vars {
			if var_ident in used && tid > 0 && var_ident !in var_idents {
				var_idents << var_ident
				var_types << tid
				var_scope_indexes << i
			}
		}
	}
	inner_scope_index :: int(c.defer_scopes.len) - 1
	capture_id :: c.tmp_count
	c.tmp_count++
	counter := c.facts.intern('__wd${capture_id}_n'@(c.facts.allocator))
	c.defer_fn_decls << c.make_decl(counter, c.make_int(0, .int, pos), int_type, fn_scope, pos)
	store_idents := []string{@allocator: c.allocator}
	index_idents := #[string]string{@allocator: c.allocator}
	saves := []ast.StmtId{cap: 8, @allocator: a.allocator}
	for i, var_ident in var_idents {
		arr_type := c.ts.add_array(var_types[i])
		store_ident := c.facts.intern('__wd${capture_id}_v_${var_ident}'@(c.facts.allocator))
		store_idents << store_ident
		init := c.make_expr(ast.Expr{
			kind: .array_init
			pos:  pos
			data: ast.ExprData{array_ini: ast.ArrayInitData{tid: var_types[i]}}
		}, arr_type)
		c.rewrite_expr(init)
		c.defer_fn_decls << c.make_decl(store_ident, init, arr_type, fn_scope, pos)
		if var_scope_indexes[i] != inner_scope_index {
			// NOTE: outer block variable is pushed at the end of block
			int_arr_type := c.ts.add_array(int_type)
			index_ident := c.facts.intern('__wd${capture_id}_i_${var_ident}'@(c.facts.allocator))
			index_idents[var_ident] = index_ident
			index_init := c.make_expr(ast.Expr{
				kind: .array_init
				pos:  pos
				data: ast.ExprData{array_ini: ast.ArrayInitData{tid: int_type}}
			}, int_arr_type)
			c.rewrite_expr(index_init)
			c.defer_fn_decls << c.make_decl(index_ident, index_init, int_arr_type, fn_scope, pos)
			store_len := c.make_member(c.make_ident(store_ident, fn_scope, arr_type, pos), 'len', fn_scope, int_type, pos)
			index_push := c.make_expr(ast.Expr{kind: .call, pos: pos}, 0)
			index_ref :: c.addr_of_tmp(store_len, int_type, 'wd_i_', pos)
			for pre_sid in c.fn_ctx.pre_stmts {
				saves << pre_sid
			}
			c.fn_ctx.pre_stmts.clear()
			c.call_method_in_place(index_push, c.make_ident(index_ident, fn_scope, int_arr_type, pos), int_arr_type, '__push', [1]ast.ExprId{index_ref}, pos)
			saves << c.make_expr_stmt(index_push, pos)
		}
		// push value at end of variable's block
		value_saves := []ast.StmtId{cap: 4, @allocator: a.allocator}
		push := c.make_expr(ast.Expr{kind: .call, pos: pos}, 0)
		value_ref :: c.addr_of_tmp(c.make_ident(var_ident, c.cur_scope(), var_types[i], pos), var_types[i], 'wd_v_', pos)
		for pre_sid in c.fn_ctx.pre_stmts {
			value_saves << pre_sid
		}
		c.fn_ctx.pre_stmts.clear()
		c.call_method_in_place(push, c.make_ident(store_ident, fn_scope, arr_type, pos), arr_type, '__push', [1]ast.ExprId{value_ref}, pos)
		value_saves << c.make_expr_stmt(push, pos)
		if var_scope_indexes[i] == inner_scope_index {
			for save_sid in value_saves {
				saves << save_sid
			}
		} else {
			c.defer_scopes[var_scope_indexes[i]].defers << c.make_block(value_saves, c.cur_scope(), true, pos)
		}
	}
	counter_expr := c.make_ident(counter, fn_scope, int_type, pos)
	saves << c.make_assign_stmt(counter_expr, c.make_infix(.plus, '+', c.make_ident(counter, fn_scope, int_type, pos), c.make_int(1, .int, pos), int_type, pos), pos)
	// values are saved at end of block, like a `defer { }` of block
	c.defer_scopes[int(c.defer_scopes.len) - 1].defers << c.make_block(saves, c.cur_scope(), true, pos)
	// `for i := n - 1; i >= 0; i-- { v := store[i]; body }` runs at fn return
	loop_index := c.facts.intern('__wd${capture_id}_idx'@(c.facts.allocator))
	loop_body := []ast.StmtId{@allocator: a.allocator}

	copies := #[string]string{@allocator: c.allocator}
	for i, var_ident in var_idents {
		arr_type := c.ts.add_array(var_types[i])
		copy := c.facts.intern('__wd${capture_id}_${var_ident}'@(c.facts.allocator))
		copies[var_ident] = copy
		elem_index := c.make_ident(loop_index, fn_scope, int_type, pos)
		if var_ident in index_idents {
			elem_index = c.make_index(c.make_ident(index_idents[var_ident], fn_scope, c.ts.add_array(int_type), pos), elem_index, int_type, pos)
		}
		elem := c.make_index(c.make_ident(store_idents[i], fn_scope, arr_type, pos), elem_index, var_types[i], pos)
		loop_body << c.make_decl(copy, elem, var_types[i], fn_scope, pos)
	}
	body_ids := []ast.ExprId{@allocator: c.allocator}
	a.collect_idents_in_stmt(body, &body_ids)
	for id in body_ids {
		ident :: a.expr(id).data.ident.value
		if ident in copies {
			a.expr_ref(id).data.ident.value = copies[ident]
		}
	}
	loop_body << body
	init :: c.make_decl(loop_index, c.make_infix(.dash, '-', c.make_ident(counter, fn_scope, int_type, pos), c.make_int(1, .int, pos), int_type, pos), int_type, fn_scope, pos)
	cond :: c.make_infix(.ge, '>=', c.make_ident(loop_index, fn_scope, int_type, pos), c.make_int(0, .int, pos), bool_type, pos)
	incr :: c.make_expr(ast.Expr{
		kind: .assign
		pos:  pos
		data: ast.ExprData{
			infix: ast.InfixData{
				left:     c.make_ident(loop_index, fn_scope, int_type, pos)
				operator: op_token(.assign, '=', pos)
				right:    c.make_infix(.dash, '-', c.make_ident(loop_index, fn_scope, int_type, pos), c.make_int(1, .int, pos), int_type, pos)
			}
		}
	}, 0)
	loop := c.make_stmt(ast.Stmt{
		kind: .for_stmt
		pos:  pos
		data: ast.StmtData{
			for: ast.ForData{
				init:      init
				cond:      cond
				incr:      incr
				stmt_body: c.make_block(loop_body, fn_scope, true, pos)
				style:     .for
			}
		}
	})
	runner := c.make_stmts(loop)
	for i, store_ident in store_idents {
		arr_type := c.ts.add_array(var_types[i])
		free_call := c.make_expr(ast.Expr{kind: .call, pos: pos}, 0)
		c.call_method_in_place(free_call, c.make_ident(store_ident, fn_scope, arr_type, pos), arr_type, 'free', [1]ast.ExprId{ast.c_nothing}, pos)
		runner << c.make_expr_stmt(free_call, pos)
	}
	for _, index_ident in index_idents {
		int_arr_type := c.ts.add_array(int_type)
		index_free_call := c.make_expr(ast.Expr{kind: .call, pos: pos}, 0)
		c.call_method_in_place(index_free_call, c.make_ident(index_ident, fn_scope, int_arr_type, pos), int_arr_type, 'free', [1]ast.ExprId{ast.c_nothing}, pos)
		runner << c.make_expr_stmt(index_free_call, pos)
	}
	return c.make_block(runner, fn_scope, true, pos)
}

fn (c &Cat) collect_body_idents(a &ast.Ast, sid ast.StmtId, out &#[string]bool) {
	ids := []ast.ExprId{@allocator: c.allocator}
	a.collect_idents_in_stmt(sid, &ids)
	for id in ids {
		out[a.expr(id).data.ident.value] = true
	}
}

fn (c &Cat) defer_propagate(sid ast.StmtId) {
	st :: c.fn_ctx.unit.code_ast.stmt(sid)
	c.defer_propagate_expr(if st.kind == .decl { st.data.decl.value } else { st.data.es.expr })
}

fn (c &Cat) defer_propagate_expr(id ast.ExprId) {
	if id == ast.c_nothing || !c.is_option_or_result(c.fn_ctx.return_tid) {
		return
	}
	a := c.fn_ctx.unit.code_ast
	for child in a.child_exprs(id, c.allocator) {
		c.defer_propagate_expr(child)
	}
	call :: a.expr(id)
	if call.kind != .call || call.data.call.propagate == .none {
		return
	}
	pos := call.pos
	scope := c.cur_scope()
	or_scope := c.make_or_scope(scope)
	ierror_type := c.type_of_builtin(w.c_builtin_ierror_ident)
	body := []ast.StmtId{cap: 8, @allocator: a.allocator}
	c.emit_all_defers(&body)
	fail := ast.c_nothing
	if c.ts.kind_of(c.fn_ctx.return_tid) == .result {
		fail = c.make_ident(w.c_or_err_ident, or_scope, ierror_type, pos)
	} else {
		fail = c.make_expr(ast.Expr{kind: .nil_lit, pos: pos, is_none: true}, c.ts.tid_nil())
	}
	body << c.make_stmt(ast.Stmt{
		kind: .return_stmt
		pos:  pos
		data: ast.StmtData{es: ast.ExprStmtData{expr: fail}}
	})
	or_block :: c.make_block(body, or_scope, true, pos)
	call_ref := a.expr_ref(id)
	call_ref.data.call.propagate = .none
	call_ref.data.call.or_block = or_block
}
