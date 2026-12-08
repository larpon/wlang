// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w
$import w.ast
$import w.facts
$import w.types

struct Callee {
	fn_tid       types.TypeId
	is_print     bool
	has_receiver bool // receiver is, or will be, `exprs[0]`
	is_method    bool
	name         string
}

// check_call checks call `e` and its arguments and returns its result type.
fn (c &Cat) check_call(id ast.ExprId, e ast.Expr, expected_type types.TypeId) types.TypeId {
	is_discarded :: id == c.fn_ctx.discarded_expr
	unit :: c.fn_ctx.unit
	a := unit.code_ast
	call :: e.data.call
	if a.expr_kind(call.left) == .group {
		group_pos := a.expr(call.left).pos
		c.error('calling a group is not allowed'@error, group_pos.with_len(e.pos.index - group_pos.index))
		return 0
	}
	if a.expr_kind(call.left) == .member && c.is_comptime_for_attributes(a.expr(call.left).data.ident.left) {
		c.error('cannot modify `attributes` in `\$for`, it is read-only'@error, e.pos)
		return 0
	}
	callee := c.find_callee(id, e) or {
		if a.expr_kind(id) == .cast_expr {
			return c.type_of(id)
		}
		return 0
	}
	if callee.fn_tid <= 0 {
		for arg in call.exprs {
			c.check_expr(arg, 0)
		}
		return 0
	}
	fn_data := c.type_fn_data(callee.fn_tid) or {
		left_expr := a.expr(call.left)
		if left_expr.kind == .member {
			left_type := c.type_of(left_expr.data.ident.left)
			if c.is_string(left_type) && left_expr.data.ident.value == w.c_str_method {
				c.error_details('`string` has no `str()` method, a `string` needs no string conversion'@error, left_expr.pos, 'use `.clone(<allocator>)` if you need a copy of the string')
				return 0
			}
			struct_type :: c.type_of_struct(left_type)
			if struct_type > 0 && !c.is_string(left_type) {
				c.error_details('`${left_expr.data.ident.value}` is a field of `${c.type_source_name(c.ts.with_refs(c.type_of_unaliased(left_type), 0))}`, not a method'@error, left_expr.pos, 'remove the `()` to access the field')
				return 0
			}
		}
		c.error('cannot call `${c.expr_source_snippet(call.left)}`, it is a `${c.type_source_name(callee.fn_tid)}` value, not a function'@error, left_expr.pos)
		return 0
	}
	c.check_call_args(id, fn_data, callee)
	return_type := fn_data.return_type
	if call.is_spawn {
		return c.type_of_spawn(id, return_type, e.pos)
	}
	if return_type > 0 && c.ts.is_void(return_type) {
		return_type = 0
	}
	if call.or_block != ast.c_nothing {
		if !c.is_option_or_result(return_type) {
			c.error('`or { }` can only be used on a call returning an option (`?`) or result (`!`)'@error, e.pos)
			return return_type
		}
		inner := c.type_of_option_value(return_type)
		has_err := c.ts.kind_of(return_type) == .result
		c.check_or_block(call.or_block, if c.is_void(inner) || is_discarded { types.TypeId(0) } else { inner }, has_err)
		return if c.is_void(inner) { types.TypeId(0) } else { inner }
	}
	if call.propagate != .none {
		if !c.is_option_or_result(return_type) {
			c.error('`!` is used for calls that returns a result (`!T`). `${c.expr_source_snippet(call.left)}` returns `${if return_type == 0 { 'void' } else { c.type_source_name(return_type) }}`'@error, e.pos)
			return return_type
		}
		fn_return_type := c.fn_ctx.return_tid
		is_result :: c.ts.kind_of(return_type) == .result
		if is_result == (call.propagate == .option) {
			// `!` propagates a result, `?` an option
			used :: if is_result { '?' } else { '!' }
			want :: if is_result { '!' } else { '?' }
			c.error_details('`${used}` can not propagate `${c.expr_source_snippet(call.left)}`, it returns `${c.type_source_name(return_type)}`'@error, e.pos, 'propagate it with `${want}`'@(c.allocator))
		}
		can_return :: fn_return_type > 0 && c.ts.kind_of(fn_return_type) == c.ts.kind_of(return_type)
		if !can_return {
			if c.fn_ctx.fn_name == w.c_main_fn_ident || c.fn_ctx.is_test {
				c.propagate_to_failure(id, is_result, e.pos)
			} else if is_result {
				c.error_details('cannot propagate this result (`!`) with `!`: the enclosing function does not return a result (`!T`)'@error, e.pos, 'handle the call with `or { }`, or declare the enclosing function to return `!T`')
			} else {
				c.error_details('cannot propagate this option (`?`) with `?`: the enclosing function does not return an option (`?T`)'@error, e.pos, 'handle the call with `or { }`, or declare the enclosing function to return `?T`')
			}
		}
		inner := c.type_of_option_value(return_type)
		return if c.is_void(inner) { types.TypeId(0) } else { inner }
	}
	return return_type
}

// propagate_to_failure rewrites `call!` in `main` or a `test_` fn because they have no one to propagate failure/none to, into:
// `call or { <panic> }` for `main` and `call or { <fail the test> return }` for `test_` fn.
fn (c &Cat) propagate_to_failure(call_id ast.ExprId, is_result bool, pos w.Pos) {
	a := c.fn_ctx.unit.code_ast
	or_scope := c.make_or_scope(c.cur_scope())
	ierror_type :: c.type_of_builtin(w.c_builtin_ierror_ident)
	body := []ast.StmtId{cap: 2, @allocator: a.allocator}
	if c.fn_ctx.is_test {
		msg := c.make_string('none', pos)
		if is_result {
			err_ident :: c.make_ident(w.c_or_err_ident, or_scope, ierror_type, pos)
			msg = c.make_call(c.make_member(err_ident, 'msg', or_scope, 0, pos), []ast.ExprId{}, 0, pos)
		}
		args := []ast.ExprId{cap: 2, @allocator: a.allocator}
		args << c.make_int(i64(pos.line), .int, pos)
		args << msg
		test_ident :: c.make_ident(c_test_module_alias, c.cur_scope(), 0, pos)
		fail := c.make_call(c.make_member(test_ident, 'fn_error', c.cur_scope(), 0, pos), args, 0, pos)
		body << c.make_expr_stmt(fail, pos)
		body << c.make_stmt(ast.Stmt{
			kind: .return_stmt
			pos:  pos
		})
	} else {
		args := []ast.ExprId{cap: 1, @allocator: a.allocator}
		if is_result {
			args << c.make_ident(w.c_or_err_ident, or_scope, ierror_type, pos)
		}
		body << c.make_expr_stmt(c.make_builtin_call(if is_result { '__panic_result_not_set' } else { '__panic_option_not_set' }, args, pos), pos)
	}
	or_block :: c.make_block(body, or_scope, true, pos)
	call_ref := a.expr_ref(call_id)
	call_ref.data.call.propagate = .none
	call_ref.data.call.or_block = or_block
	if c.fn_ctx.is_test {
		c.check_or_block(or_block, 0, is_result)
	}
}

// check_or_block checks `or { }` block `sid` of a call or index. If `value_type` is set, the block ends with a correct construc.
fn (c &Cat) check_or_block(sid ast.StmtId, value_type types.TypeId, has_err bool) {
	a := c.fn_ctx.unit.code_ast
	st :: a.stmt(sid)
	mark := c.fn_ctx.locals.len
	if has_err {
		// `err` may shadow an outer `err`
		c.declare_local(w.c_or_err_ident, c.type_of_builtin(w.c_builtin_ierror_ident), st.data.block.scope_id, st.pos, false, .variable)
	}
	body :: st.data.block.body
	has_value := false
	for i, body_sid in body {
		if i == int(body.len) - 1 && value_type > 0 && a.stmt_kind(body_sid) == .expr_stmt {
			value_id := a.stmt(body_sid).data.es.expr
			if a.is_error_call(a.expr(value_id)) {
				c.error_details('a bare `error(...)` does not handle the failure of this `or { }`'@error, a.expr(a.expr(value_id).data.call.left).pos, 'use `return error(...)` to propagate it, or end the `or { }` block with a value of type `${c.type_source_name(value_type)}` or `panic(...)` / `exit(...)`'@(c.allocator))
				c.fn_ctx.locals.trim(int(mark))
				return
			}
			value_expr :: a.expr(value_id)
			if value_expr.kind == .call && c.is_noreturn_call(value_id) {
				c.check_expr(value_id, 0)
				has_value = true
				continue
			}
			last_type := c.check_expr(value_id, value_type)
			if last_type > 0 && !c.is_void(last_type) {
				has_value = true
				if !c.can_assign(last_type, value_type) && !(c.is_integer(last_type) && c.is_integer(value_type)) {
					c.error_details('expected the last statement of `or { }` block to be `${c.type_source_name(value_type)}`, but got `${c.type_source_name(last_type)}`'@error, value_expr.pos, 'end the block with a value of type `${c.type_source_name(value_type)}`, a `return`, or `panic(...)`'@(c.allocator))
				}
				c.convert_type(value_id, last_type, value_type)
			}
			continue
		}
		c.check_stmt(body_sid)
	}
	c.fn_ctx.locals.trim(int(mark))
	if value_type > 0 && !has_value {
		last_sid :: if body.len > 0 { body[body.len - 1] } else { ast.c_nothing }
		if last_sid != ast.c_nothing
			&& (a.stmt_kind(last_sid) in [.break_stmt, .continue_stmt] || c.is_guaranteed_to_return(last_sid)) {
			return
		}
		c.error_details('missing value at the end of `or { }` block'@error, if last_sid != ast.c_nothing { a.stmt(last_sid).pos } else { st.pos }, 'end the `or { }` block with a value of type `${c.type_source_name(value_type)}`, `return`, `break`, `continue` or `panic(...)` / `exit(...)`'@(c.allocator))
	}
}

// is_noreturn_call returns `true` if `id` calls a `@[noreturn]` fn like `panic` or `exit`.
fn (c &Cat) is_noreturn_call(id ast.ExprId) bool {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	callee :: a.expr(e.data.call.left)
	if callee.kind != .ident {
		return false
	}
	if sym := c.lookup_top(c.unit_of_scope(callee.data.ident.scope_id), callee.data.ident.value) {
		if sym.kind == .function && sym.tid > 0 {
			return c.ts.get(sym.tid).data.fnt.is_noreturn
		}
	}
	return false
}

// type_of_spawn returns `thread` type of spawned call `id` returning `return_type`, or `0`.
fn (c &Cat) type_of_spawn(id ast.ExprId, return_type types.TypeId, pos w.Pos) types.TypeId {
	if c.is_option_or_result(return_type) {
		c.error('cannot `spawn` a call that returns an option or a result, a thread has no caller to propagate to'@error, pos)
		return 0
	}
	return c.type_of_thread(id, return_type, pos)
}

// find_callee returns callee of call `e`, or `none`, and injects receiver of a method call.
fn (c &Cat) find_callee(id ast.ExprId, e ast.Expr) ?Callee {
	unit := c.fn_ctx.unit
	a := unit.code_ast
	call := e.data.call
	callee_expr := a.expr(call.left)
	if callee_expr.kind == .ident {
		name := callee_expr.data.ident.value
		if c.find_local(name) < 0 && call.exprs.len == 1 {
			if poly_type := c.poly_binding(name) {
				// `T(x)` is a cast to type parameter `T`
				a.set_expr(id, ast.Expr{
					kind: .cast_expr
					pos:  e.pos
					data: ast.ExprData{group: ast.GroupData{left: call.exprs[0], tid: poly_type}}
				})
				c.set_type(call.left, poly_type)
				expr_type := c.check_cast(id, a.expr(id))
				c.set_type(id, expr_type)
				return none
			}
		}
		if c.find_local(name) < 0 {
			if sym := c.lookup_top(c.unit_of_scope(callee_expr.data.ident.scope_id), name) {
				if sym.kind == .type_decl {
					// `Enum(x)` or `MyInt(x)` is a cast written as a call
					if call.exprs.len == 1 {
						a.set_expr(id, ast.Expr{
							kind: .cast_expr
							pos:  e.pos
							data: ast.ExprData{group: ast.GroupData{left: call.exprs[0], tid: sym.tid}}
						})
						c.set_type(call.left, sym.tid)
						expr_type := c.check_cast(id, a.expr(id))
						c.set_type(id, expr_type)
					}
					return none
				}
				if sym.kind == .function {
					if sym.is_poly {
						return Callee{
							fn_tid: c.poly_call(id, sym)
							name:   name
						}
					}
					c.use_decl(sym)
					c.set_type(call.left, sym.tid)
					return Callee{
						fn_tid:   sym.tid
						name:     name
						is_print: w.is_print_ident(name) && sym.decl_scope_id == w.c_global_ident
					}
				}
			}
		}
		expr_type := c.check_expr(call.left, 0)
		return Callee{
			fn_tid: expr_type
			name:   name
		}
	}
	if callee_expr.kind == .member {
		name := c.resolve_member_name(call.left, callee_expr)
		left := callee_expr.data.ident.left
		left_expr :: a.expr(left)
		if left_expr.kind == .ident && c.find_local(left_expr.data.ident.value) < 0
			&& !c.is_top_var(c.unit_of_scope(left_expr.data.ident.scope_id), left_expr.data.ident.value) {
			if key := c.facts.module_key_of(left_expr.data.ident.value, left_expr.data.ident.scope_id) {
				return c.find_module_callee(id, call.left, key, left_expr.data.ident.value, name, callee_expr.pos)
			}
		}
		left_type := c.to_concrete_type(left, c.check_expr(left, 0))
		if left_type <= 0 {
			return none
		}
		if left_expr.kind == .ident && c.is_type_expr(left) {
			c.error('`${left_expr.data.ident.value}.${name}(...)` is reserved for static methods, W has no static methods'@error, callee_expr.pos)
			return none
		}
		if method := c.find_method(left_type, name) {
			c.check_method_is_visible(method, callee_expr.pos)
			if method.is_poly {
				method_type := c.poly_method_call(id, method, left_type)
				if method_type <= 0 {
					return none
				}
				instance :: c.fn_instance_by_tid(method_type) or { method }
				c.set_member_access(call.left, facts.Access{
					kind:            .method
					method_scope_id: instance.key
					type_scope_id:   facts.parent_scope_id(instance.key)
					target_scope_id: instance.key
				})
				c.inject_receiver(id, left, left_type, method_type)
				return Callee{
					fn_tid:       method_type
					has_receiver: true
					is_method:    true
					name:         name
				}
			}
			c.use_decl(method)
			c.set_member_access(call.left, facts.Access{
				kind:            .method
				method_scope_id: method.key
				type_scope_id:   facts.parent_scope_id(method.key)
				target_scope_id: method.key
			})
			c.set_type(call.left, method.tid)
			c.inject_receiver(id, left, left_type, method.tid)
			method_type := method.tid
			if c.is_container_method(method) {
				method_type = c.container_method_type(method.tid, left_type)
				unit.container_calls.set(id)
				if name in c_container_modify_methods {
					c.check_modify(left, e.pos)
				}
			}
			return Callee{
				fn_tid:       method_type
				has_receiver: true
				is_method:    true
				name:         name
			}
		}
		if name == w.c_fn_free_method && call.exprs.len == 0 && c.ts.refs(left_type) == 0
			&& c.ts.kind_of(c.ts.unwrap_alias(left_type)) == .fn_type {
			// default magic `f.free()` method of a fn value (`__closure_free(f)`)
			a.set_expr(id, a.expr(c.make_builtin_call(w.c_builtin_closure_free_fn, c.make_args(left), e.pos)))
			freed := c.builtin.syms[w.c_builtin_closure_freed_fn] or {
				c.error('internal error: the builtin prelude has no `${w.c_builtin_closure_freed_fn}`'@error, e.pos)
				return none
			}
			c.use_decl(freed)
			return none
		}
		// a field of fn type
		struct_type := c.type_of_struct(left_type)
		if field_type := c.type_of_field(struct_type, name) {
			c.set_member_access(call.left, facts.Access{
				kind:          .field
				type_scope_id: c.type_scope(struct_type)
			})
			c.set_type(call.left, field_type)
			return Callee{
				fn_tid: field_type
				name:   name
			}
		}
		c.no_member_error(left_type, name, w.Pos{
			...callee_expr.pos
			index: callee_expr.pos.index + 1
			col:   callee_expr.pos.col + 1
		})
		return none
	}
	expr_type :: c.check_expr(call.left, 0)
	return Callee{
		fn_tid: expr_type
	}
}

// is_type_expr returns `true` if identifier `id` is a type
fn (c &Cat) is_type_expr(id ast.ExprId) bool {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	if e.kind != .ident || c.find_local(e.data.ident.value) >= 0 {
		return false
	}
	if sym := c.lookup_top(c.unit_of_scope(e.data.ident.scope_id), e.data.ident.value) {
		return sym.kind == .type_decl
	}
	return false
}

// find_module_callee returns callee of `mod.f(...)`, or `none`.
fn (c &Cat) find_module_callee(id ast.ExprId, callee_id ast.ExprId, key string, alias_name string, name string, pos w.Pos) ?Callee {
	module_unit := c.units[c.unit_index_by_key[key]]
	if name !in module_unit.syms {
		if instance := c.instance_by_name(module_unit, name, pos) {
			c.use_decl(instance)
			c.set_type(callee_id, instance.tid)
			return Callee{
				fn_tid: instance.tid
				name:   name
			}
		}
		c.error('`${name}` is not declared in module `${alias_name}`'@error, pos)
		return none
	}
	sym := module_unit.syms[name]
	if !sym.is_pub && module_unit != c.fn_ctx.unit {
		c.error_at('`${alias_name}.${name}` is private to module `${alias_name}`. Make it `pub` to export it'@error, pos)
	}
	if sym.kind == .type_decl {
		a := c.fn_ctx.unit.code_ast
		e :: a.expr(id)
		if e.data.call.exprs.len == 1 {
			a.set_expr(id, ast.Expr{
				kind: .cast_expr
				pos:  e.pos
				data: ast.ExprData{group: ast.GroupData{left: e.data.call.exprs[0], tid: sym.tid}}
			})
			expr_type := c.check_cast(id, a.expr(id))
			c.set_type(id, expr_type)
		}
		return none
	}
	if sym.kind == .variable {
		expr_type := c.sym_value_type(sym, pos)
		c.set_type(callee_id, expr_type)
		return Callee{
			fn_tid: expr_type
			name:   name
		}
	}
	if sym.is_poly {
		return Callee{
			fn_tid: c.poly_call(id, sym)
			name:   name
		}
	}
	c.use_decl(sym)
	c.set_type(callee_id, sym.tid)
	return Callee{
		fn_tid: sym.tid
		name:   name
	}
}

// inject_receiver inserts receiver `left` of type `left_type` as first argument of method call `id`.
fn (c &Cat) inject_receiver(id ast.ExprId, left ast.ExprId, left_type types.TypeId, method_type types.TypeId) {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	if e.data.call.is_receiver_injected {
		return
	}
	fn_data :: c.ts.get(method_type).data.fnt
	recv := left
	if fn_data.params.len > 0 {
		param_type := fn_data.params[0].tid
		recv = c.adapt_refs(left, left_type, c.type_ref_count(param_type))
	}
	args := []ast.ExprId{cap: int(e.data.call.exprs.len) + 1, @allocator: a.allocator}
	args << recv
	for arg in e.data.call.exprs {
		args << arg
	}
	call_expr := a.expr_ref(id)
	call_expr.data.call.exprs = args
	call_expr.data.call.is_receiver_injected = true
}

// adapt_refs returns `id` of type `expr_type` with `&` or `*` added until it has `expected_refs` references.
fn (c &Cat) adapt_refs(id ast.ExprId, expr_type types.TypeId, expected_refs int) ast.ExprId {
	a := c.fn_ctx.unit.code_ast
	refs := c.unaliased_ref_count(expr_type)
	// an alias of a reference like `alias PtRef = &Pt` has references of its aliased type
	ref_type :: if refs != c.type_ref_count(expr_type) { c.type_of_unaliased(expr_type) } else { expr_type }
	if refs == expected_refs {
		return id
	}
	cur := id
	cur_type := ref_type
	pos := a.expr(id).pos
	for refs < expected_refs {
		cur_type = c.ts.with_refs(cur_type, c.type_ref_count(cur_type) + 1)
		cur_expr := a.expr(cur)
		if cur_expr.kind == .prefix && cur_expr.data.prefix.operator.kind == .star {
			// `&*p` is `p`
			cur = cur_expr.data.prefix.right
			refs++
			continue
		}
		c.note_addr_taken(cur)
		cur = c.make_expr(ast.Expr{
			kind: .prefix
			pos:  pos
			data: ast.ExprData{prefix: ast.PrefixData{operator: amp_token(pos), right: cur}}
		}, cur_type)
		refs++
	}
	for refs > expected_refs {
		cur_type = c.ts.with_refs(cur_type, c.type_ref_count(cur_type) - 1)
		cur = c.make_expr(ast.Expr{
			kind: .prefix
			pos:  pos
			data: ast.ExprData{prefix: ast.PrefixData{operator: star_token(pos), right: cur}}
		}, cur_type)
		refs--
	}
	return cur
}

// check_call_args checks arguments of call `id` against `fn_data`.
fn (c &Cat) check_call_args(id ast.ExprId, fn_data types.FnData, callee Callee) {
	a := c.fn_ctx.unit.code_ast
	e := a.expr(id)
	args := e.data.call.exprs
	params :: fn_data.params
	first := 0
	if callee.has_receiver && e.data.call.is_receiver_injected {
		first = 1
	}
	// `key: value` arguments fill trailing struct parameter
	if args.len > first {
		last := args[int(args.len) - 1]
		last_expr := a.expr(last)
		if last_expr.kind == .struct_init && last_expr.data.struct_ini.value == w.c_deferred_struct_type_ident {
			param_type := if params.len > 0 { params[int(params.len) - 1].tid } else { types.TypeId(0) }
			if c.type_of_struct(param_type) <= 0 || c.type_ref_count(param_type) > 0 {
				c.error('named arguments are not allowed here: the last parameter must be a `struct` (got `${c.type_source_name(param_type)}`)'@error, last_expr.pos)
				return
			}
			has_variadic := false
			for param in params {
				if param.is_variadic {
					has_variadic = true
				}
			}
			if args.len < params.len - (if has_variadic { 1 } else { 0 }) {
				c.error('named argument(s) fill the trailing `struct`, but positional argument(s) before it are missing'@error, last_expr.pos)
				return
			}
		}
	}
	variadic_idx := -1
	for i, param in params {
		if param.is_variadic {
			variadic_idx = i
		}
	}
	arg_count := int(args.len)

	checked_last_arg := ast.c_nothing
	checked_last_tid := types.TypeId(0)
	if variadic_idx >= 0 && variadic_idx < int(params.len) - 1 {
		// trailing struct parameters after a variadic one may be omitted
		all_struct := true
		for j := variadic_idx + 1; j < int(params.len); j++ {
			if c.type_of_struct(params[j].tid) <= 0 || c.type_ref_count(params[j].tid) > 0 {
				all_struct = false
			}
		}
		omitted := all_struct
		if all_struct && arg_count - 1 >= variadic_idx {
			last := args[arg_count - 1]
			last_param_type := params[int(params.len) - 1].tid
			if a.expr_kind(last) == .struct_init && a.expr(last).data.struct_ini.value == w.c_deferred_struct_type_ident {
				omitted = false
			} else {
				last_type := c.check_expr(last, last_param_type)
				checked_last_arg = last
				checked_last_tid = last_type
				if c.type_of_struct(last_type) > 0 && c.can_assign(last_type, last_param_type) {
					omitted = false
				}
			}
		}
		if omitted {
			new_args := []ast.ExprId{cap: int(params.len) + arg_count, @allocator: a.allocator}
			for arg in args {
				new_args << arg
			}
			for j := variadic_idx + 1; j < int(params.len); j++ {
				new_args << c.default_struct_init(params[j].tid, e.pos)
			}
			a.expr_ref(id).data.call.exprs = new_args
			args = new_args
			arg_count = int(args.len)
		}
	}
	if variadic_idx < 0 && arg_count < int(params.len) {
		// omitted trailing `@[params]` struct and allocator arguments get their defaults
		missing_ok := true
		for i := arg_count; i < int(params.len); i++ {
			if c.type_of_struct(params[i].tid) <= 0 || c.type_ref_count(params[i].tid) > 0
				|| c.type_kind(params[i].tid) == .array || c.type_kind(params[i].tid) == .map_type || c.is_string(params[i].tid) {
				missing_ok = false
			} else if !c.has_struct_attr(params[i].tid, w.c_attr_params)
				&& !c.is_same_type(c.type_of_unaliased(params[i].tid), c.allocator_type()) {
				c.error_details('expected ${params.len - first} argument, but got ${arg_count - first}'@error, e.pos, 'Adding a `@[params]` attribute to `${c.type_source_name(params[i].tid)}` will allow the struct to be omitted (default struct values are then passed)'@(c.allocator))
				return
			}
		}
		if missing_ok {
			new_args := []ast.ExprId{cap: int(params.len), @allocator: a.allocator}
			for arg in args {
				new_args << arg
			}
			for i := arg_count; i < int(params.len); i++ {
				new_args << c.default_struct_init(params[i].tid, e.pos)
			}
			a.expr_ref(id).data.call.exprs = new_args
			args = new_args
			arg_count = int(args.len)
		}
	}
	if (variadic_idx < 0 && arg_count != int(params.len)) || (variadic_idx >= 0 && arg_count < int(params.len) - 1) {
		got :: arg_count - first
		expected_count :: int(params.len) - first
		c.error('`${callee.name}` expects ${expected_count} argument(s), got ${got}'@error, e.pos)
		for i := first; i < arg_count; i++ {
			c.check_expr(args[i], 0)
		}
		return
	}
	for i := first; i < arg_count; i++ {
		param_idx := i
		if variadic_idx >= 0 {
			after :: int(params.len) - 1 - variadic_idx
			if i >= variadic_idx && i < arg_count - after {
				param_idx = variadic_idx
			} else if i >= arg_count - after {
				param_idx = int(params.len) - (arg_count - i)
			}
		}
		param :: params[param_idx]
		param_type := param.tid
		if param.is_variadic {
			param_type = c.type_of_elem(param_type)
		}
		arg := args[i]
		arg_expr := a.expr(arg)
		if arg_expr.kind == .struct_init && arg_expr.data.struct_ini.value == w.c_deferred_struct_type_ident {
			c.check_struct_args(arg, param_type)
			continue
		}
		if c.is_heap_literal(arg) && !callee.is_method {
			c.amp_on_literal_error(arg_expr.pos)
		}
		arg_type := if arg == checked_last_arg { checked_last_tid } else { c.check_expr(arg, param_type) }
		if callee.is_print && c.is_string(param_type) && !c.is_string(arg_type) && arg_type > 0 {
			c.to_concrete_type(arg, arg_type)
			if c.is_void(arg_type) {
				c.error('`${c.expr_source_snippet(arg)}` returns no value and can not be used as a value'@error, arg_expr.pos)
			}
			c.fn_ctx.unit.print_args.set(arg)
			continue
		}
		c.check_param_value(arg, arg_type, param_type, param.ident)
	}
}

// is_container_method returns `true` if `method` is a method of builtin `array` or `map`.
fn (c &Cat) is_container_method(method Sym) bool {
	return method.key.starts_with('global.array.') || method.key.starts_with('global.map.')
}

// container_method_type returns fn type of builtin container method `method_type` for receiver `recv`, with
// `&void` replaced by element or map key type and container results by receiver type.
fn (c &Cat) container_method_type(method_type types.TypeId, recv types.TypeId) types.TypeId {
	fn_data :: c.ts.get(method_type).data.fnt
	recv_unaliased := c.type_of_unaliased(c.ts.with_refs(recv, 0))
	recv_kind := c.ts.kind_of(recv_unaliased)
	elem :: if recv_kind == .map_type { c.ts.get(recv_unaliased).data.mp.key_type } else { c.type_of_elem(recv_unaliased) }
	params := []types.ParamRec{cap: int(fn_data.params.len), @allocator: c.ts.allocator}
	for i, param in fn_data.params {
		param_type := param.tid
		if i > 0 && c.ts.is_voidptr(param_type) {
			param_type = elem
		}
		params << types.ParamRec{
			ident:       param.ident
			tid:         param_type
			is_variadic: param.is_variadic
		}
	}
	return_type := fn_data.return_type
	if return_type > 0 && c.ts.is_voidptr(return_type) && recv_kind == .array {
		return_type = elem
	} else if return_type > 0 && c.type_of_struct(return_type) == c.type_of_struct(recv_unaliased)
		&& c.type_ref_count(return_type) == 0 {
		return_type = c.ts.with_refs(recv, 0)
	}
	return c.ts.add_fn(params, return_type, 0)
}

// check_struct_args checks `key: value` arguments `args_id`, a `<deferred>` struct literal, as struct `param_type`.
fn (c &Cat) check_struct_args(args_id ast.ExprId, param_type types.TypeId) {
	a := c.fn_ctx.unit.code_ast
	struct_type := c.ts.with_refs(c.type_of_unaliased(param_type), 0)
	rec :: c.ts.get(struct_type)
	args_expr := a.expr_ref(args_id)
	args_expr.data.struct_ini.value = rec.data.st.ident
	args_expr.data.struct_ini.origin_scope_id = rec.data.st.scope_id
	c.check_struct_init(args_id, a.expr(args_id), param_type)
	c.set_type(args_id, param_type)
}

// default_struct_init returns a `T{}` expression for struct type `tid`.
fn (c &Cat) default_struct_init(tid types.TypeId, pos w.Pos) ast.ExprId {
	a :: c.fn_ctx.unit.code_ast
	struct_type := c.ts.with_refs(c.type_of_unaliased(tid), 0)
	rec :: c.ts.get(struct_type)
	return c.make_expr(ast.Expr{
		kind: .struct_init
		pos:  pos
		data: ast.ExprData{
			struct_ini: ast.StructInitData{
				value:           rec.data.st.ident
				origin_scope_id: rec.data.st.scope_id
				kvs:             []ast.KeyValue{@allocator: a.allocator}
			}
		}
	}, tid)
}

// set_member_access sets `access` of member expression `id`.
fn (c &Cat) set_member_access(id ast.ExprId, access facts.Access) {
	unit :: c.fn_ctx.unit
	access.parent_scope_id = unit.code_ast.scope_id
	// keys and scope ids are interned, names come from ASTs
	c.facts.set_access_once_owned(unit.code_ast.scope_id, id, access, c.facts.allocator)
}

// type_scope returns method scope of `tid`, like `global.main.Point`.
fn (c &Cat) type_scope(tid types.TypeId) string {
	base_type := c.ts.with_refs(tid, 0)
	if base_type > 0 && int(base_type) < int(c.type_scope_cache.len) && c.type_scope_cache[int(base_type)] != '' {
		return c.type_scope_cache[int(base_type)]
	}
	scope := c.type_scope_uncached(base_type)
	if base_type > 0 && scope != '' {
		for int(c.type_scope_cache.len) <= int(base_type) {
			c.type_scope_cache << ''
		}
		c.type_scope_cache[int(base_type)] = scope
	}
	return scope
}

fn (c &Cat) type_scope_uncached(base_type types.TypeId) string {
	rec := c.ts.get(base_type)
	allocator := c.facts.allocator
	match rec.kind {
		.struct_type, .union_type {
			return c.facts.intern('${rec.data.st.scope_id}.${rec.data.st.ident}'@(allocator))
		}
		.enum_type {
			return c.facts.intern('${rec.data.en.scope_id}.${rec.data.en.ident}'@(allocator))
		}
		.alias_type {
			return c.facts.intern('${c.alias_decl_scope(base_type)}.${rec.data.al.ident}'@(allocator))
		}
		.string_type {
			return 'global.string'
		}
		.rune_type {
			return 'global.rune'
		}
		.array {
			return 'global.array'
		}
		.map_type {
			return 'global.map'
		}
		.primitive {
			return c.facts.intern('global.${rec.data.prim.prim.name()}'@(allocator))
		}
		else {}
	}
	return ''
}

fn (c &Cat) is_method_visible(method Sym) bool {
	return method.is_pub || method.unit == nil || method.unit.is_program || method.unit == c.fn_ctx.unit || is_operator_ident(facts.last_scope_segment(method.key)) || method.key in c.gen_str_keys
}

fn (c &Cat) check_method_is_visible(method Sym, pos w.Pos) {
	if c.is_method_visible(method) {
		return
	}
	module_name :: method.unit.key
	type_name :: facts.last_scope_segment(facts.parent_scope_id(method.key))
	method_name :: facts.last_scope_segment(method.key)
	c.error_at('`${module_name}.${type_name}.${method_name}` is private to module `${module_name}`. Make it `pub` to export it'@error, pos)
}

// find_method returns method `name` of receiver type `recv` seen from the unit being checked, or `none`.
fn (c &Cat) find_method(recv types.TypeId, name string) ?Sym {
	name_id := c.name_id(name)
	// NOTE: a container method of the unit being checked comes first, so the unit is part of the key
	unit_id := c.name_id(c.fn_ctx.unit.scope_id)
	memo_key :: (u64(unit_id) << 48) | (u64(recv) << 24) | u64(name_id)
	if memo_key in c.method_cache {
		return c.method_cache[memo_key]
	}
	if memo_key in c.method_misses {
		return none
	}
	method :: c.find_method_uncached(recv, name) or {
		// all methods are declared before checking starts, generated ones are made by lookup
		c.method_misses[memo_key] = true
		return none
	}
	c.method_cache[memo_key] = method
	return method
}

// name_id returns a small number for identifier `name`.
fn (c &Cat) name_id(name string) int {
	if name in c.name_ids {
		return c.name_ids[name]
	}
	id :: c.name_ids.len + 1
	c.name_ids[name] = id
	return id
}

fn (c &Cat) find_method_uncached(recv types.TypeId, name string) ?Sym {
	base_type := c.ts.with_refs(recv, 0)
	rec := c.ts.get(base_type)
	allocator := c.facts.allocator

	if c.type_ref_count(recv) > 0 && (rec.kind == .primitive || rec.kind == .void_type) {
		method_key := c.facts.intern('global.${c.ts.ident(c.ts.with_refs(base_type, 1))}.${name}'@(allocator))
		if method_key in c.methods {
			return c.methods[method_key]
		}
	}
	match rec.kind {
		.array, .map_type, .fixed_array {
			if name == w.c_str_method {
				// containers of types with same name in different modules should have own generated `str()`
				str_key :: c.gen_str_key(c.type_of_declaration(base_type))
				if str_key in c.gen_strs {
					return c.gen_strs[str_key]
				}
			}
			ident :: ast.instance_key_ident(c.ts, base_type)
			for scope in [2]string{c.fn_ctx.unit.scope_id, w.c_global_ident} {
				method_key := c.facts.intern('${scope}.${ident}.${name}'@(allocator))
				if method_key in c.methods && !(name == w.c_str_method && c.methods[method_key].key in c.gen_str_keys) {
					return c.methods[method_key]
				}
			}
			for unit in c.units {
				method_key := c.facts.intern('${unit.scope_id}.${ident}.${name}'@(allocator))
				if method_key in c.methods && !(name == w.c_str_method && c.methods[method_key].key in c.gen_str_keys) {
					return c.methods[method_key]
				}
			}
		}
		else {}
	}
	ts_scope :: c.type_scope(base_type)
	if ts_scope != '' {
		method_key := c.facts.intern('${ts_scope}.${name}'@(allocator))
		if method_key in c.methods {
			return c.methods[method_key]
		}
		if (rec.kind == .struct_type || rec.kind == .union_type) && rec.data.st.scope_id == w.c_global_ident {
			// method of builtin type declared in module or program
			for unit in c.units {
				unit_method_key :: c.facts.intern('${unit.scope_id}.${rec.data.st.ident}.${name}'@(allocator))
				if unit_method_key in c.methods {
					return c.methods[unit_method_key]
				}
			}
		}
	}
	if rec.kind == .alias_type {
		return c.find_method(rec.data.al.value_type, name)
	}
	if rec.kind == .string_type {
		string_method_key :: 'global.string.${name}'@(c.allocator)
		if string_method_key in c.methods {
			return c.methods[string_method_key]
		}
	}
	if c.is_integer(base_type) {
		// integers share methods, so `55.is_digit()` calls `(c u8) is_digit()`
		for int_type in [9]string{'u8', 'int', 'i64', 'u64', 'u32', 'i32', 'u16', 'i16', 'i8'} {
			method_key :: c.facts.intern('global.${int_type}.${name}'@(allocator))
			if method_key in c.methods {
				return c.methods[method_key]
			}
		}
	}
	if poly_method := c.poly_method_for(recv, name) {
		return poly_method
	}
	if name == w.c_str_method {
		return c.gen_str_method(recv)
	}
	return none
}

// fn_instance_by_tid returns the fn instance symbol for `tid`, or `none`.
fn (c &Cat) fn_instance_by_tid(tid types.TypeId) ?Sym {
	for _, instance in c.fn_instances {
		if instance.tid == tid {
			return instance
		}
	}
	return none
}

// no_member_error errors on missing field or method `name` of type `tid`.
fn (c &Cat) no_member_error(tid types.TypeId, name string, pos w.Pos) {
	rec :: c.ts.get(c.ts.with_refs(tid, 0))
	if rec.kind == .alias_type {
		c.error('type `${c.type_source_name(c.ts.with_refs(tid, 0))}` (alias of `${c.type_source_name(rec.data.al.value_type)}`) has no field or method `${name}`'@error, pos)
		return
	}
	c.error_at('type `${c.type_source_name(c.ts.with_refs(tid, 0))}` has no field or method `${name}`'@error, pos)
}

// check_member checks member `left.name`, a field, method value, enum value or module member and returns type.
fn (c &Cat) check_member(id ast.ExprId, e ast.Expr, expected_type types.TypeId) types.TypeId {
	unit := c.fn_ctx.unit
	a := unit.code_ast
	name := c.resolve_member_name(id, e)
	left := e.data.ident.left
	left_expr := a.expr(left)
	if left_expr.kind == .ident && c.find_local(left_expr.data.ident.value) < 0 {
		if poly_type := c.poly_binding(left_expr.data.ident.value) {
			// `T.name` of a type parameter
			c.set_type(left, poly_type)
			return c.check_type_member(id, poly_type, name, e.pos)
		}
	}
	if left_expr.kind == .index && c.unaliased_ref_count(c.check_expr(left_expr.data.index.left, 0)) > 0
		&& (c.type_prim(c.ts.with_refs(c.type_of_unaliased(c.type_of(left_expr.data.index.left)), 0)) != .unknown || c.is_void(c.ts.with_refs(c.type_of_unaliased(c.type_of(left_expr.data.index.left)), 0))) {
		c.error('member access on pointer index is not supported; `ptr[i]` returns a byte, not a struct'@error, e.pos)
		return 0
	}
	if c.unwrap_module_group(id) || (left_expr.kind == .member && c.unwrap_module_group(left)) {
		return c.check_member(id, a.expr(id), expected_type)
	}
	if left_expr.kind == .group {
		inner := a.expr(left_expr.data.group.left)
		if inner.kind == .prefix && inner.data.prefix.operator.kind == .amp
			&& a.expr_kind(inner.data.prefix.right) == .struct_init {
			c.error_details('Heap allocated types `&Type` requires an identifier operand'@error, inner.pos, 'Use an intermediate variable instead: `x :: &Type{w: 42}; x.w`')
			return 0
		}
	}
	if left_expr.kind == .ident && c.comptime_for_items.len > 0 {
		if item := c.comptime_for_item(left_expr.data.ident.value) {
			return c.rewrite_for_item_member(id, item, name, e.pos)
		}
	}
	if left_expr.kind == .member && c.comptime_for_items.len > 0 && a.expr_kind(left_expr.data.ident.left) == .ident {
		if _ := c.comptime_for_item(a.expr(left_expr.data.ident.left).data.ident.value) {
			value := c.make_comptime_value_member(unit, c.cur_scope(), a.expr(id)) or { ComptimeValue{} }
			if value.kind != .none {
				a.set_expr(id, a.expr(c.comptime_member_literal(value, name, e.pos)))
				return c.check_expr_kind(id, expected_type)
			}
		}
	}
	if left_expr.kind == .comptime_expr && left_expr.data.ct.ct_ident == .typeof {
		value := c.make_comptime_value_member(unit, c.cur_scope(), a.expr(id)) or {
			left_type := c.check_expr(left, 0)
			return c.type_of_field(c.type_of_struct(left_type), name) or { 0 }
		}
		a.set_expr(id, a.expr(c.comptime_member_literal(value, name, e.pos)))
		return c.check_expr_kind(id, expected_type)
	}
	if left_expr.kind == .ident && c.find_local(left_expr.data.ident.value) < 0 {
		left_unit := c.unit_of_scope(left_expr.data.ident.scope_id)
		if !c.is_top_var(left_unit, left_expr.data.ident.value) {
			if key := c.facts.module_key_of(left_expr.data.ident.value, left_expr.data.ident.scope_id) {
				return c.check_module_member(id, key, left_expr.data.ident.value, name, e.pos)
			}
		}
		if c.has_top(left_unit, left_expr.data.ident.value) {
			sym := c.lookup_top(left_unit, left_expr.data.ident.value) or { Sym{} }
			if sym.kind == .type_decl {
				c.set_type(left, sym.tid)
				is_rechecked := c.type_of(id) > 0
				return c.check_enum_value_is_short(id, c.check_type_member(id, sym.tid, name, e.pos), expected_type, is_rechecked, name, e.pos)
			}
		} else {
			if key := c.facts.module_key_of(left_expr.data.ident.value, left_expr.data.ident.scope_id) {
				return c.check_module_member(id, key, left_expr.data.ident.value, name, e.pos)
			}
		}
	}
	if left_expr.kind == .member {
		// `mod.Enum.field`
		module_expr :: a.expr(left_expr.data.ident.left)
		if module_expr.kind == .ident && c.find_local(module_expr.data.ident.value) < 0
			&& !c.has_top(c.unit_of_scope(module_expr.data.ident.scope_id), module_expr.data.ident.value) {
			if key := c.facts.module_key_of(module_expr.data.ident.value, module_expr.data.ident.scope_id) {
				module_unit :: c.units[c.unit_index_by_key[key]]
				if left_expr.data.ident.value in module_unit.syms {
					sym :: module_unit.syms[left_expr.data.ident.value]
					if sym.kind == .type_decl {
						c.set_type(left, sym.tid)
						is_rechecked := c.type_of(id) > 0
						return c.check_enum_value_is_short(id, c.check_type_member(id, sym.tid, name, e.pos), expected_type, is_rechecked, name, e.pos)
					}
				}
			}
		}
	}
	left_type := c.check_expr(left, 0)
	if (left_type <= 0 || c.is_void(left_type)) && c.is_fn_type_call(left) {
		callee_expr :: a.expr(a.expr(left).data.call.left)
		c.error('can not access `${name}` since `${callee_expr.data.ident.value}` does not return a value'@error, e.pos)
		return 0
	}
	if left_type <= 0 {
		return 0
	}
	if name == 'len' || name == 'cap' || name == 'closed' {
		if _ := c.type_of_chan_elem(left_type) {
			// `ch.len` is the channel method `ch.__len()`
			callee := c.make_member(left, '__${name}'@(c.allocator), e.data.ident.scope_id, 0, e.pos)
			a.set_expr(id, ast.Expr{
				kind: .call
				pos:  e.pos
				data: ast.ExprData{
					call: ast.CallData{left: callee, exprs: []ast.ExprId{@allocator: a.allocator}, scope_id: c.cur_scope()}
				}
			})
			return c.check_expr_kind(id, expected_type)
		}
	}
	base := c.ts.with_refs(c.type_of_unaliased(left_type), 0)
	if c.ts.kind_of(base) == .fixed_array && name == w.c_array_len_field {
		return c.ts.add_primitive(.int)
	}
	struct_type := c.type_of_struct(left_type)
	if field_type := c.type_of_field(struct_type, name) {
		access := facts.Access{
			kind:          .field
			type_scope_id: c.type_scope(struct_type)
		}
		if c.ts.kind_of(struct_type) == .union_type {
			access.reinterpret_type = c.type_prim(field_type)
		}
		c.set_member_access(id, access)
		return field_type
	}
	if method := c.find_method(left_type, name) {
		c.check_method_is_visible(method, e.pos)
		c.use_decl(method)
		c.set_member_access(id, facts.Access{
			kind:            .method
			method_scope_id: method.key
			type_scope_id:   facts.parent_scope_id(method.key)
			target_scope_id: method.key
		})
		return method.tid
	}
	c.no_member_error(left_type, name, e.pos)
	return 0
}

// check_enum_value_is_short checks that enum value `id` of type `tid` is not written `Enum.name` if `expected_type`
// already is its enum, and returns `tid`. An `is_rechecked` value or array element can lack that context at first.
fn (c &Cat) check_enum_value_is_short(id ast.ExprId, tid types.TypeId, expected_type types.TypeId, is_rechecked bool, name string, pos w.Pos) types.TypeId {
	if tid <= 0 || expected_type <= 0 || is_rechecked || c.array_literal_depth > 0
		|| c.ts.kind_of(c.type_of_unaliased(tid)) != .enum_type {
		return tid
	}
	if c.type_of_unaliased(c.ts.with_refs(expected_type, 0)) == c.type_of_unaliased(tid)
		&& !c.is_line_start_expr(pos, name) {
		c.error_details('enum value `${c.type_source_name(tid)}.${name}` has a type context'@error, pos, 'use the shorthand `.${name}`'@(c.allocator))
	}
	return tid
}

// is_line_start_expr returns `true` if the qualified name ending at member `pos` starts its line and is no `name:` key.
// A shorthand `.name` there would continue the expression of the line before.
fn (c &Cat) is_line_start_expr(pos w.Pos, name string) bool {
	input :: c.facts.get_input(pos.input_id) or { return false }
	source := if input.type == .file { os.read_file(input.source, c.allocator) or { return false } } else { input.source }
	line_start := 0
	line := 1
	for i := 0; i < source.len && line < pos.line; i++ {
		if source[i] == `\n` {
			line++
			line_start = i + 1
		}
	}
	start := line_start + pos.col - 1
	name_end :: start + 1 + int(name.len)
	if name_end < source.len && source[name_end] == `:` {
		return false
	}
	if start <= line_start || start >= source.len {
		return start == line_start
	}
	for start > line_start && (source[start - 1].is_letter() || source[start - 1].is_digit() || source[start - 1] == `_` || source[start - 1] == `.`) {
		start--
	}
	for start > line_start && (source[start - 1] == ` ` || source[start - 1] == `\t`) {
		start--
	}
	return start == line_start
}

// check_type_member checks `Type.name`, an enum value or method value, and returns its type.
fn (c &Cat) check_type_member(id ast.ExprId, tid types.TypeId, name string, pos w.Pos) types.TypeId {
	unaliased := c.type_of_unaliased(tid)
	rec :: c.ts.get(unaliased)
	if rec.kind == .enum_type {
		for field in rec.data.en.enum_fields {
			if field.ident == name {
				c.set_member_access(id, facts.Access{
					kind:          .enum_value
					enum_ident:    rec.data.en.ident
					enum_value:    field.value
					type_scope_id: rec.data.en.scope_id
				})

				// `Alias.field` is a value of the alias, with its methods
				return if c.type_ref_count(tid) == 0 { tid } else { unaliased }
			}
		}
		if method := c.find_method(tid, name) {
			return c.check_method_value(id, method, pos)
		}
		c.error('enum `${c.type_enum_name(unaliased)}` has no field `.${name}`'@error, w.Pos{
			...pos
			index: pos.index + 1
			col:   pos.col + 1
		})
		return 0
	}
	if method := c.find_method(tid, name) {
		return c.check_method_value(id, method, pos)
	}
	c.error('`${c.type_source_name(tid)}.${name}` is reserved for static methods, W has no static methods'@error, pos)
	return 0
}

// is_heap_literal returns `true` for `&T{...}`.
fn (c &Cat) is_heap_literal(id ast.ExprId) bool {
	a := c.fn_ctx.unit.code_ast
	e := a.expr(id)
	return e.kind == .prefix && e.data.prefix.operator.kind == .amp && a.expr_kind(e.data.prefix.right) == .struct_init && c.type_of(id) == 0
}

// amp_on_literal_error reports a `&T{...}` where only a variable may be referenced.
fn (c &Cat) amp_on_literal_error(pos w.Pos) {
	c.error_details('"&" only supported on identifiers'@error, pos, 'Use `instance := &Type{}; func(instance)` instead of `func(&Type{})`')
}

// unwrap_module_group rewrites `(mod).name` to `mod.name` and returns `true` if it did.
fn (c &Cat) unwrap_module_group(id ast.ExprId) bool {
	a := c.fn_ctx.unit.code_ast
	left_expr :: a.expr(a.expr(id).data.ident.left)
	if left_expr.kind != .group || a.expr_kind(left_expr.data.group.left) != .ident {
		return false
	}
	group_ident :: a.expr(left_expr.data.group.left).data.ident
	if c.find_local(group_ident.value) >= 0 || !c.facts.is_imported_module(group_ident.value, group_ident.scope_id) {
		return false
	}
	a.expr_ref(id).data.ident.left = left_expr.data.group.left
	return true
}

// check_method_value checks `Type.method` used as a fn value and returns its fn type.
fn (c &Cat) check_method_value(id ast.ExprId, method Sym, pos w.Pos) types.TypeId {
	c.check_method_is_visible(method, pos)
	c.use_decl(method)
	c.set_member_access(id, facts.Access{
		kind:            .method
		method_scope_id: method.key
		type_scope_id:   facts.parent_scope_id(method.key)
		target_scope_id: method.key
	})
	return method.tid
}

// check_module_member checks `mod.name` used as a value and returns its type.
fn (c &Cat) check_module_member(id ast.ExprId, key string, alias_name string, name string, pos w.Pos) types.TypeId {
	module_unit := c.units[c.unit_index_by_key[key]]
	if name !in module_unit.syms {
		c.error('`${name}` is not declared in module `${alias_name}`'@error, pos)
		return 0
	}
	sym := module_unit.syms[name]
	if !sym.is_pub && module_unit != c.fn_ctx.unit {
		c.error_at('`${alias_name}.${name}` is private to module `${alias_name}`. Make it `pub` to export it'@error, pos)
	}
	return c.sym_value_type(sym, pos)
}

// check_index checks `left[i]` and returns its element type.
fn (c &Cat) check_index(id ast.ExprId, e ast.Expr) types.TypeId {
	is_discarded :: id == c.fn_ctx.discarded_expr
	a := c.fn_ctx.unit.code_ast
	index :: e.data.index
	left_type := c.check_expr(index.left, 0)
	if left_type <= 0 {
		return 0
	}
	int_type := c.ts.add_primitive(.int)
	unaliased := c.type_of_unaliased(left_type)
	rec :: c.ts.get(unaliased)
	result := types.TypeId(0)
	if rec.refs > 0 && !(rec.refs == 1 && (rec.kind == .array || rec.kind == .fixed_array || rec.kind == .map_type)) {
		index_type := c.to_concrete_type(index.right, c.check_expr(index.right, int_type))
		if index_type > 0 && !c.is_integer(index_type) {
			c.error('pointer index must be an integer, not `${c.type_source_name(index_type)}`'@error, a.expr(index.right).pos)
		}
		result = if c.ts.is_voidptr(unaliased) { c.ts.add_primitive(.u8) } else { c.ts.with_refs(unaliased, rec.refs - 1) }
	} else {
		base := c.ts.with_refs(unaliased, 0)
		match c.ts.kind_of(base) {
			.map_type {
				map_data :: c.ts.get(base).data.mp
				key_type := c.check_expr(index.right, map_data.key_type)
				c.check_value_type(index.right, key_type, map_data.key_type, 'index')
				result = map_data.value_type
			}
			.array, .fixed_array, .string_type {
				index_type := c.check_expr(index.right, int_type)
				if !c.is_integer(index_type) && c.type_kind(c.type_of_unaliased(index_type)) != .enum_type {
					// an enum indexes with its value
					c.error('array index must be an integer, not `${c.type_source_name(index_type)}`'@error, a.expr(index.right).pos)
				}
				c.to_concrete_type(index.right, index_type)
				result = c.type_of_elem(base)
				if c.ts.kind_of(base) == .fixed_array {
					c.check_fixed_index(index.right, base)
				}
			}
			else {
				if c.ts.is_builtin_string(base) {
					index_type := c.check_expr(index.right, int_type)
					c.to_concrete_type(index.right, index_type)
					result = c.ts.add_primitive(.u8)
				} else {
					c.error('cannot index a value of type `${c.type_source_name(left_type)}`'@error, e.pos)
					return 0
				}
			}
		}
	}
	if index.or_block != ast.c_nothing {
		c.check_or_block(index.or_block, if is_discarded { types.TypeId(0) } else { result }, false)
	}
	return result
}

// check_struct_init checks `T{...}` and returns its type.
fn (c &Cat) check_struct_init(id ast.ExprId, e ast.Expr, expected_type types.TypeId) types.TypeId {
	a := c.fn_ctx.unit.code_ast
	init := e.data.struct_ini
	init_type := types.TypeId(0)
	if init.value == w.c_deferred_struct_type_ident {
		init_type = c.ts.with_refs(c.type_of_unaliased(expected_type), 0)
	} else {
		prim := types.prim_from_ident(init.value)
		if prim != .unknown {
			return c.ts.add_primitive(prim)
		}
		name_data := types.TypeNameData{
			ident:     init.value
			scope_id:  init.origin_scope_id
			poly_args: init.poly_args
		}
		if dot_idx := init.value.index('.') {
			name_data = types.TypeNameData{
				ident:             w.str_view(init.value, dot_idx + 1, int(init.value.len))
				scope_id:          '${init.origin_scope_id}:${w.str_view(init.value, 0, dot_idx)}'@(c.allocator)
				poly_args:         init.poly_args
				has_module_prefix: true
			}
		}
		saved_suffix :: c.unknown_type_suffix
		c.unknown_type_suffix = ' in struct/union literal'
		init_type = c.find_type_by_name(name_data, init.origin_scope_id, e.pos)
		c.unknown_type_suffix = saved_suffix
	}
	if init_type <= 0 {
		return 0
	}
	struct_type := c.type_of_struct(init_type)
	init_kind :: c.type_kind(init_type)
	if c.type_ref_count(init_type) == 0 && init_kind == .map_type {
		// `Alias{...}` of a map type is a map literal, `@allocator:` included
		alloc_id := ast.c_nothing
		entries := []ast.KeyValue{cap: init.kvs.len, @allocator: a.allocator}
		for kv in init.kvs {
			key :: a.expr(kv.key)
			if key.kind == .ident && key.data.ident.value == w.c_at_allocator_key {
				alloc_id = kv.value
			} else {
				entries << kv
			}
		}
		unaliased := c.type_of_unaliased(init_type)
		map_data :: c.ts.get(unaliased).data.mp
		a.set_expr(id, ast.Expr{
			kind: .map_init
			pos:  e.pos
			data: ast.ExprData{
				map_ini: ast.MapInitData{
					key_tid:   map_data.key_type
					value_tid: map_data.value_type
					kvs:       entries
					alloc_id:  alloc_id
				}
			}
		})
		c.check_expr_kind(id, unaliased)
		return init_type
	}
	if c.type_ref_count(init_type) == 0 && (init_kind == .fixed_array || init_kind == .array) && init.kvs.len == 0 {
		// `Alias{}` of an array type
		unaliased := c.type_of_unaliased(init_type)
		if init_kind == .fixed_array {
			a.set_expr(id, ast.Expr{
				kind: .array_init
				pos:  e.pos
				data: ast.ExprData{array_ini: ast.ArrayInitData{tid: unaliased, is_fixed: true}}
			})
		} else {
			a.set_expr(id, ast.Expr{
				kind: .array_init
				pos:  e.pos
				data: ast.ExprData{array_ini: ast.ArrayInitData{tid: c.type_of_elem(unaliased)}}
			})
		}
		c.check_expr_kind(id, unaliased)
		return init_type
	}
	if struct_type <= 0 {
		if c.type_kind(init_type) == .enum_type || c.type_kind(init_type) == .primitive
			|| c.type_kind(init_type) == .rune_type {
			return init_type
		}
		c.error('unknown type `${init.value}` in struct/union literal'@error, e.pos)
		return 0
	}
	rec :: c.ts.get(struct_type)
	if init.value != rec.data.st.ident {
		init_expr := a.expr_ref(id)
		init_expr.data.struct_ini.value = rec.data.st.ident
		init_expr.data.struct_ini.origin_scope_id = rec.data.st.scope_id
		init_expr.data.struct_ini.poly_args = []types.TypeId{}
	}
	// read before checking field values, one of them can be a heap init of its own
	is_heap_init :: c.heap_init_literal == id
	for i, field_init in init.kvs {
		key_expr := a.expr(field_init.key)
		key := key_expr.data.ident.value
		for j := 0; j < i; j++ {
			if a.expr(init.kvs[j].key).data.ident.value == key {
				c.error('duplicate field `${key}` in struct literal of type `${rec.data.st.ident}`'@error, key_expr.pos)
				break
			}
		}
		if key == w.c_at_allocator_key {
			if !is_heap_init {
				c.error('`@allocator:` is only valid in a heap init `&${rec.data.st.ident}{...}`'@error, key_expr.pos.with_len(int(key.len) + 1))
			}
			c.check_expr(field_init.value, c.allocator_type())
			continue
		}
		if key == w.c_spread_init_key {
			value_kind := a.expr_kind(field_init.value)
			if rec.kind == .union_type {
				c.error('`...` spread is not supported in union inits'@error, a.expr(field_init.value).pos)
			} else if value_kind != .ident && value_kind != .member {
				c.error('`...` spread source must be a variable or a field'@error, a.expr(field_init.value).pos)
			}
			c.check_expr(field_init.value, init_type)
			continue
		}
		if key.starts_with('@') {
			c.error('unknown `${key}:` init field, only `${w.c_at_allocator_key}:` is supported'@error, key_expr.pos.with_len(int(key.len)))
			c.check_expr(field_init.value, 0)
			continue
		}
		field_type := c.type_of_field(struct_type, key) or {
			c.error('unknown field `${key}` in struct literal of type `${rec.data.st.ident}`'@error, key_expr.pos)
			c.check_expr(field_init.value, 0)
			continue
		}
		value_type := c.check_expr(field_init.value, field_type)
		c.check_field_value(field_init.value, value_type, field_type, key)
	}
	return init_type
}

// allocator_type returns `mem.Allocator`.
fn (c &Cat) allocator_type() types.TypeId {
	if w.c_mem_module in c.unit_index_by_key {
		mem_unit :: c.units[c.unit_index_by_key[w.c_mem_module]]
		if w.c_allocator_ident in mem_unit.syms {
			return mem_unit.syms[w.c_allocator_ident].tid
		}
	}
	return 0
}

// check_array_init checks `[a, b]`, `[]T{...}` or `[N]T{...}` and returns its type.
fn (c &Cat) check_array_init(id ast.ExprId, e ast.Expr, expected_type types.TypeId) types.TypeId {
	unit :: c.fn_ctx.unit
	a := unit.code_ast
	init := e.data.array_ini
	int_type := c.ts.add_primitive(.int)
	expected_unaliased := c.type_of_unaliased(expected_type)
	if !init.is_fixed && init.tid <= 0 && expected_unaliased > 0 && c.type_ref_count(expected_unaliased) == 0
		&& c.ts.kind_of(expected_unaliased) == .fixed_array {
		fixed_init := a.expr(id)
		fixed_init.data.array_ini.is_fixed = true
		fixed_init.data.array_ini.tid = expected_unaliased
		a.set_expr(id, fixed_init)
		init = fixed_init.data.array_ini
	}
	if init.is_fixed {
		fixed_type := c.type_resolve_in(init.tid, unit.scope_id, e.pos, 'type', ' in fixed size array initializer')
		if fixed_type <= 0 {
			return 0
		}
		a.expr_ref(id).data.array_ini.tid = fixed_type
		elem_type := c.type_of_elem(fixed_type)
		fixed_len := c.ts.get(fixed_type).data.fa.len
		if int(init.exprs.len) > fixed_len && fixed_len >= 0 {
			c.error('fixed-size array initializer has ${init.exprs.len} values but type `${c.type_source_name(fixed_type)}` expects at most ${fixed_len}'@error, e.pos)
		}
		for value_id in init.exprs {
			value_type := c.check_expr(value_id, elem_type)
			c.check_unnecessary_cast(value_id, elem_type)
			c.check_value_type(value_id, value_type, elem_type, 'array element')
		}
		if init.init_id != ast.c_nothing {
			value_type := c.check_expr(init.init_id, elem_type)
			c.check_value_type(init.init_id, value_type, elem_type, 'array element')
		}
		return fixed_type
	}
	elem_type := types.TypeId(0)
	if init.tid > 0 {
		elem_type = c.type_resolve_in(init.tid, unit.scope_id, e.pos, 'array element type', '')
		a.expr_ref(id).data.array_ini.tid = elem_type
		if c.build_env.backend == .vm && c.is_foreign_unsized(elem_type) {
			// only C knows the size
			c.foreign_size_error('array element type', elem_type, e.pos)
			return 0
		}
	} else {
		expected_array := c.type_of_unaliased(expected_type)
		if expected_array > 0 && c.type_ref_count(expected_array) == 0
			&& (c.ts.kind_of(expected_array) == .array || c.ts.kind_of(expected_array) == .fixed_array) {
			elem_type = c.type_of_elem(expected_array)
		}
	}
	// with element type from context, a literal with a first element of another type keeps its own type
	is_elem_type_expected := init.tid == 0 && elem_type > 0
	for value_id in init.exprs {
		if c.is_heap_literal(value_id) {
			c.error('`&Type{}` is not allowed inside array literals; declare a variable first: `p := &Type{}`, then use `[p, ...]`'@error, a.expr(value_id).pos)
			return 0
		}
	}
	c.array_literal_depth++
	for i, value_id in init.exprs {
		value_type := c.check_expr(value_id, elem_type)
		if elem_type <= 0 && i == 0 {
			elem_type = c.to_concrete_type(value_id, value_type)
			continue
		}
		if i == 0 && is_elem_type_expected && !c.is_untyped(value_type) && !c.can_assign(value_type, elem_type) {
			elem_type = value_type
			continue
		}
		c.check_value_type(value_id, value_type, elem_type, 'array element')
	}
	c.array_literal_depth--
	if elem_type <= 0 {
		c.error('cannot infer the element type of an empty array literal, use `[]T{}`'@error, e.pos)
		return 0
	}
	for value_id in [init.len_id, init.cap_id] {
		if value_id != ast.c_nothing {
			value_type := c.check_expr(value_id, int_type)
			c.to_concrete_type(value_id, value_type)
		}
	}
	if init.init_id != ast.c_nothing {
		value_type := c.check_expr(init.init_id, elem_type)
		c.check_value_type(init.init_id, value_type, elem_type, 'array element')
	}
	if init.alloc_id != ast.c_nothing {
		c.check_expr(init.alloc_id, c.allocator_type())
	} else {
		c.mark_context_used()
	}
	if expected_type > 0 && c.ts.kind_of(c.type_of_unaliased(expected_type)) == .array
		&& c.is_same_type(c.type_of_elem(c.type_of_unaliased(expected_type)), elem_type) {
		return expected_type
	}
	return c.ts.add_array(elem_type)
}

// check_map_init checks `#{k: v}` or `#[K]V{...}` and returns its type.
fn (c &Cat) check_map_init(id ast.ExprId, e ast.Expr, expected_type types.TypeId) types.TypeId {
	unit :: c.fn_ctx.unit
	a := unit.code_ast
	init :: e.data.map_ini
	key_type := types.TypeId(0)
	value_type := types.TypeId(0)
	if init.key_tid > 0 {
		key_type = c.type_resolve(init.key_tid, unit.scope_id, e.pos)
		value_type = c.type_resolve_in(init.value_tid, unit.scope_id, e.pos, 'map value type', '')
		init_expr := a.expr_ref(id)
		init_expr.data.map_ini.key_tid = key_type
		init_expr.data.map_ini.value_tid = value_type
	} else {
		expected_map := c.type_of_unaliased(expected_type)
		if expected_map > 0 && c.ts.kind_of(expected_map) == .map_type {
			key_type = c.ts.get(expected_map).data.mp.key_type
			value_type = c.ts.get(expected_map).data.mp.value_type
		}
	}
	for i, pair in init.kvs {
		key_expr :: a.expr(pair.key)
		if key_expr.kind == .basic_lit {
			for j := 0; j < i; j++ {
				earlier := a.expr(init.kvs[j].key)
				if earlier.kind == .basic_lit && earlier.data.lit.lit_kind == key_expr.data.lit.lit_kind
					&& earlier.data.lit.value == key_expr.data.lit.value {
					c.error('duplicate key `${key_expr.data.lit.value}` in map literal'@error, key_expr.pos)
					break
				}
			}
		}
		pair_key_type := c.check_expr(pair.key, key_type)
		pair_value_type := c.check_expr(pair.value, value_type)
		if i == 0 && key_type <= 0 {
			key_type = c.to_concrete_type(pair.key, pair_key_type)
			value_type = c.to_concrete_type(pair.value, pair_value_type)
			continue
		}
		c.check_value_type(pair.key, pair_key_type, key_type, 'map key')
		c.check_value_type(pair.value, pair_value_type, value_type, 'map value')
	}
	if key_type <= 0 {
		c.error('cannot infer the type of an empty map literal, use `#[K]V{}`'@error, e.pos)
		return 0
	}
	if c.type_ref_count(key_type) > 0 {
		c.error('(${@code.file}:${@code.line}) map keys of reference type ("${c.type_source_name(key_type)}") are not supported'@error, e.pos)
		return 0
	}
	if init.alloc_id != ast.c_nothing {
		c.check_expr(init.alloc_id, c.allocator_type())
	} else {
		c.mark_context_used()
	}
	map_type := c.ts.add_map(key_type, value_type)
	if expected_type > 0 && c.ts.kind_of(c.type_of_unaliased(expected_type)) == .map_type
		&& (init.key_tid == 0 || c.is_same_type(map_type, c.type_of_unaliased(expected_type))) {
		return expected_type
	}
	return map_type
}

// resolve_comptime_expr checks `$sizeof`, `$offsetof`, `$typeof`, `$run` or `$if` expression `e`.
fn (c &Cat) resolve_comptime_expr(id ast.ExprId, e ast.Expr, expected_type types.TypeId) types.TypeId {
	unit := c.fn_ctx.unit
	a := unit.code_ast
	comptime := e.data.ct
	match comptime.ct_ident {
		.offsetof {
			if comptime.poly_args.len > 0 {
				return c.comptime_int_type(expected_type)
			}
			field :: c.offsetof_field(id) or {
				c.error(err.msg(), e.pos)
				return 0
			}
			if c.build_env.backend == .vm {
				a.set_expr(id, a.expr(c.make_offsetof_expr(field.struct_tid, field.index, e.pos)))
				return c.comptime_int_type(expected_type)
			}
			offset :: c.type_field_offset(field.struct_tid, field.index)
			a.set_expr(id, c.comptime_literal(ComptimeValue{kind: .int, int_value: offset}, e.pos))
			return c.check_expr_kind(id, expected_type)
		}
		.sizeof {
			if comptime.left != ast.c_nothing && comptime.poly_args.len == 0 {
				expr_type := c.type_of_operand(id) or {
					c.error(c_sizeof_value_msg, e.pos)
					return 0
				}
				c.comptime_type_operand(id, expr_type)
			}
			sizeof_type := c.type_of_typeof_operand(id)
			if c.is_foreign_unsized(sizeof_type) {
				c.sizeof_unsized_error(sizeof_type, e.pos)
				return 0
			}
			return c.comptime_int_type(expected_type)
		}
		.typeof {
			return c.check_typeof_expr(id, e)
		}
		.run {
			run_key := c.facts.intern('<run>#${c.run_key_count}'@(c.facts.allocator))
			c.run_key_count++
			saved_key :: c.fn_ctx.key
			c.fn_ctx.key = run_key
			saved_in_run :: c.is_in_run_call
			c.is_in_run_call = true
			expr_type := c.check_expr(comptime.left, expected_type)
			c.is_in_run_call = saved_in_run
			c.fn_ctx.key = saved_key
			c.add_use_edge(run_key)
			c.comptime_runs << Run{
				unit:     unit
				expr:     id
				key:      run_key
				decl_key: saved_key
			}
			return c.to_concrete_type(comptime.left, expr_type)
		}
		.if {
			taken := c.comptime_if_branch(unit, unit.scope_id, comptime.left) or { return 0 }
			body := c.comptime_taken_block(unit, taken)
			body_stmt := a.stmt(body)
			if body_stmt.kind == .block && body_stmt.data.block.body.len == 1
				&& a.stmt_kind(body_stmt.data.block.body[0]) == .expr_stmt {
				value_id := a.stmt(body_stmt.data.block.body[0]).data.es.expr
				a.move_comptime_if_value(value_id, id)
				return c.check_expr_kind(id, expected_type)
			}
			if body_stmt.kind == .block && body_stmt.data.block.body.len == 1 {
				// anonymous fn literal as the value
				only := a.stmt(body_stmt.data.block.body[0])
				if only.kind == .decl && only.data.decl.value != ast.c_nothing && a.expr_kind(only.data.decl.value) == .fn_expr
					&& a.fn_data(a.expr(only.data.decl.value)).is_anonymous {
					a.move_comptime_if_value(only.data.decl.value, id)
					return c.check_expr_kind(id, expected_type)
				}
			}
			stmts := body_stmt.data.block.body
			if body_stmt.kind == .block && stmts.len > 0 {
				last := a.stmt(stmts[stmts.len - 1])
				if last.kind == .decl && last.data.decl.value != ast.c_nothing && a.expr_kind(last.data.decl.value) == .fn_expr
					&& !a.fn_data(a.expr(last.data.decl.value)).is_anonymous {
					c.error_details('`\$if` expression branches should end with *anonymous* fn expressions'@error, last.pos, 'Use `fn(...) ... { ... }` instead of the named declaration `fn ${last.data.decl.ident}(...) ... { ... }` as the last expression'@(c.allocator))
					return 0
				}
			}
			// a branch with statements becomes a plain `if true { ... }` value
			a.delete_comptime_if(comptime.left, taken)
			a.set_expr(id, ast.Expr{
				kind: .if_expr
				pos:  e.pos
				data: ast.ExprData{
					if: ast.IfExprData{
						is_expr: true
						cond:    c.make_expr(c.comptime_literal(make_comptime_value_bool(true), e.pos), c.ts.add_primitive(.bool))
						body:    body
						else_id: body
					}
				}
			})
			expr_type := c.check_expr_kind(id, expected_type)
			if expr_type > 0 && c.type_prim(expr_type) == .unknown && stmts.len > 1 {
				last :: a.stmt(stmts[stmts.len - 1])
				if last.kind == .expr_stmt {
					c.error('`\$if` expression branches with intermediate statements must produce a primitive value (got `${c.type_source_name(expr_type)}`). Use `\$run` for complex comptime evaluations. Transferring heap allocated objects and pointers is not supported, though'@error, a.expr(last.data.es.expr).pos)
				}
			}
			return expr_type
		}
		.system_library, .library {
			return c.ts.add(types.TypeRec{
				kind: .ffi_lib
				data: types.TypeData{ffi: types.FFIData{ffi_user: comptime.ct_ident == .library}}
			})
		}
		.type_arg {
			c.error('a type is a value only in `T = <type>` of a `\$modify` block'@error, e.pos)
			return 0
		}
		else {
			c.error('unsupported compile time expression `\$${ast.ct_ident_name(comptime.ct_ident)}`'@error, e.pos)
			return 0
		}
	}
}

// comptime_taken_block returns block taken by `$if` branch `body`
fn (c &Cat) comptime_taken_block(unit &Unit, body ast.StmtId) ast.StmtId {
	a := unit.code_ast
	cur := body
	for {
		block_stmt := a.stmt(cur)
		if block_stmt.kind != .block || block_stmt.data.block.body.len != 1 {
			return cur
		}
		inner := a.stmt(block_stmt.data.block.body[0])
		if inner.kind == .comptime_stmt && inner.data.ct.ct_ident == .if {
			next := c.comptime_if_branch(unit, unit.scope_id, a.stmt(inner.data.ct.stmt_body).data.es.expr) or { return cur }
			cur = next
			continue
		}
		if inner.kind == .expr_stmt && a.expr_kind(inner.data.es.expr) == .comptime_expr
			&& a.expr(inner.data.es.expr).data.ct.ct_ident == .if {
			next := c.comptime_if_branch(unit, unit.scope_id, a.expr(inner.data.es.expr).data.ct.left) or { return cur }
			cur = next
			continue
		}
		return cur
	}
	return cur
}

// resolve_member_name returns member name of `id` and resolves dynamic member `.$(expr)` at compile time.
fn (c &Cat) resolve_member_name(id ast.ExprId, e ast.Expr) string {
	if e.data.ident.dyn_ident == ast.c_nothing {
		return e.data.ident.value
	}
	unit := c.fn_ctx.unit
	if c.comptime_for_items.len == 0 {
		c.error_details('dynamic member access `.\$(<expr>)` could not be resolved at compile time'@error, e.pos, '`.\$(<expr>)` is only supported inside `\$for`')
		return e.data.ident.value
	}
	value := c.make_comptime_value_eval(unit, c.cur_scope(), e.data.ident.dyn_ident, false) or {
		c.error_details('dynamic member access `.\$(<expr>)` could not be resolved at compile time'@error, e.pos, '`.\$(<expr>)` is only supported inside `\$for`')
		return e.data.ident.value
	}
	member_expr := unit.code_ast.expr_ref(id)
	member_expr.data.ident.value = value.string_value
	member_expr.data.ident.dyn_ident = ast.c_nothing
	return value.string_value
}

// type_of_thread returns `async.Thread.<T>` or `async.VoidThread` type of spawned call `id` returning `return_type`, or `0`.
fn (c &Cat) type_of_thread(id ast.ExprId, return_type types.TypeId, pos w.Pos) types.TypeId {
	if w.c_async_module !in c.unit_index_by_key {
		c.error('`spawn` needs the `async` module'@error, pos)
		return 0
	}
	async_unit :: c.units[c.unit_index_by_key[w.c_async_module]]
	thread_tid := types.TypeId(0)
	if return_type <= 0 || c.is_void(return_type) {
		if w.c_async_void_thread_ident in async_unit.syms {
			thread_tid = async_unit.syms[w.c_async_void_thread_ident].tid
		}
	} else if w.c_async_thread_ident in async_unit.syms {
		sym := async_unit.syms[w.c_async_thread_ident]
		args := []types.TypeId{cap: 1, @allocator: c.ts.allocator}
		args << return_type
		thread_tid = c.poly_type_instance(sym, types.TypeNameData{
			ident:     w.c_async_thread_ident
			scope_id:  async_unit.scope_id
			poly_args: args
		}, async_unit.scope_id, pos)
	}
	if thread_tid <= 0 {
		c.error('could not find the `async` thread type'@error, pos)
		return 0
	}
	c.fn_ctx.unit.code_ast.expr_ref(id).data.call.thread_tid = thread_tid
	// thread start fns
	for name in [3]string{w.c_async_thread_start_fn, w.c_async_thread_detach_fn, w.c_async_yield_fn} {
		if name in async_unit.syms {
			c.use_decl(async_unit.syms[name])
		}
	}
	if w.c_mem_module in c.unit_index_by_key {
		mem_unit :: c.units[c.unit_index_by_key[w.c_mem_module]]
		for name in [2]string{w.c_mem_thread_arena_fn, w.c_mem_thread_arena_end_fn} {
			if name in mem_unit.syms {
				c.use_decl(mem_unit.syms[name])
			}
		}
	}
	return thread_tid
}

c_sizeof_value_msg :: '`\$sizeof` expects a type, e.g. `\$sizeof(int)`; the size of a value is `\$typeof(x).size`'

// comptime_type_operand sets `operand_type` as operand of `$sizeof(T)` expression `id`.
fn (c &Cat) comptime_type_operand(id ast.ExprId, operand_type types.TypeId) {
	a := c.fn_ctx.unit.code_ast
	args := []types.TypeId{cap: 1, @allocator: c.ts.allocator}
	args << operand_type
	a.expr_ref(id).data.ct.poly_args = args
}

// comptime_int_type returns type of `$sizeof` or `$offsetof`.
fn (c &Cat) comptime_int_type(expected_type types.TypeId) types.TypeId {
	if c.is_number(expected_type) && c.type_ref_count(expected_type) == 0 {
		return expected_type
	}
	return c.ts.add_primitive(.int)
}

// comptime_member_literal returns literal of compile time member `name`, a `TypeInfoKind` cast for `kind`.
// NOTE: On the the W VM `$sizeof` or `$offsetof` is computed (allowing bytecode to run on both 64 and 32 bit hosts).
fn (c &Cat) comptime_member_literal(value ComptimeValue, name string, pos w.Pos) ast.ExprId {
	if c.build_env.backend == .vm && value.int_value_size_tid > 0 {
		return c.make_sizeof_expr(value.int_value_size_tid, pos)
	}
	if c.build_env.backend == .vm && value.int_value_offset_tid > 0 {
		return c.make_offsetof_expr(value.int_value_offset_tid, value.int_value_field_index, pos)
	}
	lit := c.make_expr(c.comptime_literal(value, pos), 0)
	if name == 'kind' && value.kind == .int {
		kind_type := c.type_of_builtin('TypeInfoKind')
		if kind_type > 0 {
			return c.make_expr(ast.Expr{
				kind: .cast_expr
				pos:  pos
				data: ast.ExprData{group: ast.GroupData{left: lit, tid: kind_type}}
			}, kind_type)
		}
	}
	return lit
}

// is_top_var returns `true` if `ident` is a top level variable visible in `unit`, which hides a module alias.
fn (c &Cat) is_top_var(unit &Unit, ident string) bool {
	if sym := c.lookup_top(unit, ident) {
		return sym.kind == .variable
	}
	return false
}

// instance_by_name returns instance of a `unit` template fn for mangled name `name`, instantiated if needed,
// like `value_of.<bool>` for `value_of_bool`, or `none`.
fn (c &Cat) instance_by_name(unit &Unit, name string, pos w.Pos) ?Sym {
	for sym_name, sym in unit.syms {
		if !sym.is_poly || sym.kind != .function || !name.starts_with('${sym_name}_'@(c.allocator)) {
			continue
		}
		sym_ast := sym.unit.code_ast
		fn_data := sym_ast.fn_data(sym_ast.expr(sym.expr))
		names :: c.poly_names(fn_data)
		if names.len != 1 {
			continue
		}
		arg_type_name := w.str_view(name, int(sym_name.len) + 1, int(name.len))
		arg_type := types.TypeId(0)
		prim := types.prim_from_ident(arg_type_name)
		if prim != .unknown {
			arg_type = c.ts.add_primitive(prim)
		} else if arg_type_name == w.c_builtin_string_ident {
			arg_type = c.ts.tid_string()
		} else {
			if type_sym := c.lookup_top(unit, arg_type_name) {
				if type_sym.kind == .type_decl {
					arg_type = type_sym.tid
				}
			}
		}
		if arg_type <= 0 {
			continue
		}
		env := c.new_poly_env()
		env.names << names[0]
		env.tids << arg_type
		env.values << 0
		env.is_value << false
		return c.instantiate_fn(sym, env, pos)
	}
	return none
}

// c_container_modify_methods are the builtin `array`/`map` methods that change their receiver.
c_container_modify_methods :: [13]string{
	'__push',
	'move',
	'__set',
	'insert',
	'delete',
	'delete_many',
	'pop',
	'free',
	'clear',
	'trim',
	'reverse_in_place',
	'ensure_cap',
	'try_ensure_cap',
}
