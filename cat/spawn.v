// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.parser
import w.facts as _ { ScopeKey }
import w.types

// inject_async_import injects `$import async` if `code_ast` uses `spawn` or `thread`, and
// `$import async.sync` if `chan`, `<-` or `select` is used.
fn (mut c Cat) inject_async_import(mut code_ast ast.AST) {
	is_async := code_ast.type == .module
		&& code_ast.scope_id in [w.c_async_scope_id, w.c_sync_scope_id]
	if is_async {
		return
	}
	if c.facts.code.has_spawn && w.c_async_module !in c.facts.modules {
		c.inject_import(mut code_ast, w.c_async_module)
	}
	if c.facts.code.has_chan && w.c_sync_module !in c.facts.modules {
		c.inject_import(mut code_ast, w.c_sync_import)
	}
}

// inject_test_import injects `$import w.test` into the program of a `_test.w` file parsed in `.test` mode.
fn (mut c Cat) inject_test_import(mut code_ast ast.AST) {
	if c.facts.code.is_test && code_ast.type != .module && parser.c_test_module !in c.facts.modules {
		c.inject_import(mut code_ast, parser.c_test_import)
	}
}

// thread_type_of returns the type of `spawn <call returning value_type>`.
// NOTE: `value_type` == `none` means `async.VoidThread`, anything else *unbaked* `async.Thread.<T>`
fn thread_type_of(value_type ?types.Type) types.Type {
	if vt := value_type {
		return types.Type(types.Deferred{
			scope_id:  w.c_async_scope_id
			ident:     w.c_async_thread_ident
			poly_args: [vt]
		})
	}
	return types.Type(types.Deferred{
		scope_id: w.c_async_scope_id
		ident:    w.c_async_void_thread_ident
	})
}

// resolve_spawn_type_at assigns `thread` to call `id` if it is a `spawn` without one already.
// resolve_spawn_type_at returns `true` if `thread` is assigned
fn (mut c Cat) resolve_spawn_type_at(mut code_ast ast.AST, id ast.ExprId, call ast.CallExpr) !bool {
	if !call.is_spawn || call.thread_type.present {
		return false
	}
	c.resolve_spawn_type(mut code_ast, id, call)!
	return true
}

fn (mut c Cat) resolve_spawn_type(mut code_ast ast.AST, id ast.ExprId, call ast.CallExpr) ! {
	key := ScopeKey.from_id(call.scope_id)
	mut plain := call
	plain.is_spawn = false

	if fn_type := c.resolve_call_fn_type(code_ast, plain) {
		if rt := fn_type.return_type.get() {
			if rt is types.OptionType || rt is types.ResultType {
				return error('cannot `spawn` a call that returns an option or a result, a thread has no caller to propagate to')
			}
		}
	}
	value_type := c.infer_type_from_expr(code_ast, key, ast.Expr(plain)) or { types.c_type_void }
	resolved := c.resolve_type(value_type, key)
	raw := if resolved is types.Void || resolved.is_unknown() {
		thread_type_of(none)
	} else {
		thread_type_of(c.bake_concrete(resolved, key))
	}
	baked := c.bake_type_instance(mut code_ast, raw, call.pos, key) or {
		return error('could not build the `thread` type for this `spawn`: ${err.msg()}')
	}
	mut new_call := code_ast.expr(id) as ast.CallExpr
	new_call.thread_type = types.opt_type(baked)
	code_ast.set_expr(id, new_call)
}

fn (mut c Cat) resolve_spawn_types(mut code_ast ast.AST) ! {
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.CallExpr {
			c.resolve_spawn_type_at(mut code_ast, ast.ExprId(u32(i)), expr) or {
				code_ast.errors << w.make_error(.cat, err.msg(), pos: expr.pos)
				return
			}
		}
	}
}
