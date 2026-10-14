// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.types

// is_chan_type returns `true` if `tid` is a `chan T` (`sync.Chan.<T>`).
fn (c &Cat) is_chan_type(tid types.TypeId) bool {
	if tid <= 0 || c.types_reg.refs(tid) > 0 {
		return false
	}
	rec := c.types_reg.get(tid)
	if rec.kind == .deferred && rec.data.named.scope_id == w.c_sync_scope_id
		&& rec.data.named.ident == w.c_sync_chan_ident {
		return true
	}
	ident := c.types_reg.bare_ident(tid)
	inst := c.decls.poly_instances[ident] or { return false }
	return inst.template_ident == w.c_sync_chan_ident && inst.scope_id == w.c_sync_scope_id
}

// rewrite_chan_member_at rewrites `ch.len`, `ch.closed` and `ch.cap` of a `chan T` at `id` to a method call.
// rewrite_chan_member_at returns `true` if `id` is rewritten
fn (c &Cat) rewrite_chan_member_at(code_ast &ast.Ast, id ast.ExprId, e ast.Expr) bool {
	field := e.data.ident.value
	method := if field == w.c_chan_len_field {
		w.c_chan_len_method
	} else if field == w.c_chan_closed_field {
		w.c_chan_closed_method
	} else if field == w.c_chan_cap_field {
		w.c_chan_cap_method
	} else {
		''
	}
	if method == '' || e.data.ident.scope_id == '' || e.data.ident.dyn_ident != ast.c_nothing {
		return false
	}
	t := c.infer.infer_type_from_expr(code_ast, e.data.ident.scope_id, e.data.ident.left) or { return false }
	if !c.is_chan_type(c.bake_concrete(t, e.data.ident.scope_id)) {
		return false
	}
	callee := code_ast.make_expr(ast.Expr{
		kind: .member
		pos:  e.pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    method
				scope_id: e.data.ident.scope_id
				left:     e.data.ident.left
			}
		}
	})
	code_ast.set_expr(id, ast.Expr{
		kind: .call
		pos:  e.pos
		data: ast.ExprData{
			call: ast.CallData{
				left:     callee
				exprs:    []ast.ExprId{@allocator: code_ast.allocator}
				scope_id: e.data.ident.scope_id
			}
		}
	})
	return true
}
