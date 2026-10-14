// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.facts as _ { ScopeKey }
import w.types

// is_chan_type returns `true` if `t` is a `chan T` (`sync.Chan.<T>`).
fn (c &Cat) is_chan_type(t types.Type) bool {
	if t.is_ref() {
		return false
	}
	if t is types.Deferred {
		return t.scope_id == w.c_sync_scope_id && t.ident == w.c_sync_chan_ident
	}
	inst := c.decls.poly_instances[t.ident()] or { return false }
	return inst.template_ident == w.c_sync_chan_ident && inst.scope_id == w.c_sync_scope_id
}

// rewrite_chan_member_at rewrites `ch.len`, `ch.closed` and `ch.cap` of a `chan T` at `id` to their method call.
// rewrite_chan_member_at returns `true` if `id` is rewritten
fn (mut c Cat) rewrite_chan_member_at(mut code_ast ast.AST, id ast.ExprId, member ast.MemberExpr) bool {
	method := match member.ident {
		w.c_chan_len_field { w.c_chan_len_method }
		w.c_chan_closed_field { w.c_chan_closed_method }
		w.c_chan_cap_field { w.c_chan_cap_method }
		else { '' }
	}
	if method == '' || member.scope_id == '' {
		return false
	}
	key := ScopeKey.from_id(member.scope_id)
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(member.left)) or { return false }
	if !c.is_chan_type(c.bake_concrete(t, key)) {
		return false
	}
	callee := code_ast.make_expr(ast.MemberExpr{
		...member
		ident: method
	})
	code_ast.set_expr(id, ast.CallExpr{
		pos:      member.pos
		callee:   callee
		scope_id: member.scope_id
	})
	return true
}
