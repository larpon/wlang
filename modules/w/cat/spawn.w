// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The `spawn` resolution (id-threaded port of `cat/spawn.v`): where V carries the thread type
// as a `?types.Type` on `ast.CallExpr` the port carries its TypeId on `ast.CallData`.
$import w
$import w.ast
$import w.parser
$import w.types

// inject_async_import injects `$import async` if `code_ast` uses `spawn` or `thread`, and
// `$import async.sync` if it uses `chan`, `<-` or `select` (like V, only channels need `sync`).
fn (c &Cat) inject_async_import(code_ast &ast.Ast) {
	if code_ast.scope_id == w.c_async_scope_id || code_ast.scope_id == w.c_sync_scope_id {
		return
	}
	if c.facts.code.has_spawn && !c.is_merged(w.c_async_module) {
		c.inject_import(code_ast, w.c_async_module)
	}
	if c.facts.code.has_chan && !c.is_merged(w.c_sync_module) {
		c.inject_import(code_ast, w.c_sync_import)
	}
}

// inject_test_import injects `$import w.test` into the program of a `_test.w` file parsed in `.test` mode.
fn (c &Cat) inject_test_import(code_ast &ast.Ast) {
	if c.facts.code.is_test && code_ast.kind != .module && !c.is_merged(parser.c_test_module) {
		c.inject_import(code_ast, parser.c_test_import)
	}
}

// thread_type_of returns the type of `spawn <call returning value_tid>`.
// NOTE: `value_tid <= 0` means `async.VoidThread`, anything else *unbaked* `async.Thread.<T>`
fn (c &Cat) thread_type_of(value_tid types.TypeId) types.TypeId {
	if value_tid > 0 {
		poly_args := []types.TypeId{cap: 1, @allocator: c.types_reg.allocator}
		poly_args << value_tid
		return c.types_reg.add(types.TypeRec{
			kind: .deferred
			data: types.TypeData{
				named: types.NamedData{
					scope_id:  w.c_async_scope_id
					ident:     w.c_async_thread_ident
					poly_args: poly_args
				}
			}
		})
	}
	return c.types_reg.add_deferred(w.c_async_scope_id, w.c_async_void_thread_ident, 0)
}

// resolve_spawn_type_at assigns `thread` to call `id` if it is a `spawn` without one already.
// resolve_spawn_type_at returns `true` if `thread` is assigned
fn (c &Cat) resolve_spawn_type_at(code_ast &ast.Ast, id ast.ExprId, call ast.Expr) !bool {
	if !call.data.call.is_spawn || call.data.call.thread_tid > 0 {
		return false
	}
	c.resolve_spawn_type(code_ast, id, call)!
	return true
}

fn (c &Cat) resolve_spawn_type(code_ast &ast.Ast, id ast.ExprId, call ast.Expr) ! {
	scope_id := if call.data.call.scope_id != '' {
		call.data.call.scope_id
	} else {
		w.c_global_ident
	}
	plain := call
	plain.data.call.is_spawn = false

	if fn_tid := c.resolve_call_fn_type(code_ast, plain) {
		rt := c.types_reg.get(fn_tid).data.fnt.return_type
		if rt > 0 {
			rk := c.types_reg.kind_of(rt)
			if rk == .option || rk == .result {
				return error('cannot `spawn` a call that returns an option or a result, a thread has no caller to propagate to'@error)
			}
		}
	}
	value_type := c.infer.infer_type_of_expr(code_ast, scope_id, plain) or {
		c.types_reg.tid_void()
	}
	resolved := c.infer.resolve_type(value_type, scope_id)
	raw := if c.types_reg.kind_of(resolved) == .void_type || c.types_reg.is_unknown(resolved) {
		c.thread_type_of(0)
	} else {
		c.thread_type_of(c.bake_concrete(resolved, scope_id))
	}
	baked := c.bake_type_instance(code_ast, raw, call.pos, scope_id) or {
		return error('could not build the `thread` type for this `spawn`: ${err.msg()}'@error)
	}
	new_call := code_ast.expr(id)
	new_call.data.call.thread_tid = baked
	code_ast.set_expr(id, new_call)
}

fn (c &Cat) resolve_spawn_types(code_ast &ast.Ast) {
	for i := ast.ExprId(1); i < code_ast.exprs.len; i = i + 1 {
		expr := code_ast.expr(i)
		if expr.kind == .call {
			c.resolve_spawn_type_at(code_ast, i, expr) or {
				c.cat_error(code_ast, err.msg(), expr.pos)
				return
			}
		}
	}
}
