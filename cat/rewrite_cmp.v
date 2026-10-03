// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.facts as _ { ScopeKey }
import w.types

const c_tmp_cmp_prefix = '__cmp_opnd_'

// cmp_rewrite_allowed returns `true` if comparisons in `code_ast` is "allowed" to be rewritten to `cmp` calls.
fn (c &Cat) cmp_rewrite_allowed(code_ast &ast.AST) bool {
	if c.rewrite.is_comptime_compile {
		return false
	}
	return !(code_ast.type == .module
		&& code_ast.scope_id == '${w.c_global_ident}.${w.c_cmp_module}')
}

// type_field_signature returns the fqi of `t`, otherwise `none`.
fn type_field_signature(t types.Type) ?string {
	fields := match t {
		types.Struct, types.Union { t.fields }
		else { return none }
	}
	if fields.len == 0 {
		return none
	}
	mut parts := []string{cap: fields.len}
	for field in fields {
		parts << '${field.ident} ${field.type.ident(ptr: true)}'
	}
	return parts.join(', ')
}

// rewrite_cmp_exprs rewrites comparisons in the program AST into `cmp.eq(&a, &b)` calls or the user "overwrite".
fn (mut c Cat) rewrite_cmp_exprs(mut code_ast ast.AST) {
	if !c.cmp_rewrite_allowed(code_ast) {
		return
	}
	mut body := code_ast.body.clone()
	c.rewrite_cmp_stmts(mut code_ast, mut body, code_ast.scope_id)
	code_ast.body = body
	if c.rewrite.cmp_rewritten && w.c_cmp_module !in c.facts.modules {
		c.inject_import(mut code_ast, w.c_cmp_module)
	}
}

fn (mut c Cat) rewrite_cmp_stmts(mut code_ast ast.AST, mut body []ast.StmtId, scope_id string) {
	mut new_body := []ast.StmtId{cap: body.len}
	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		mut prefix := []ast.StmtId{}
		match stmt {
			ast.DeclStmt {
				expr := code_ast.expr(stmt.value)
				if expr is ast.FnExpr {
					c.rewrite_cmp_fn(mut code_ast, expr)
				} else {
					c.rewrite_cmp_expr(mut code_ast, stmt.value, stmt.scope_id, mut prefix)
				}
			}
			ast.ExprStmt, ast.PrintStmt {
				c.rewrite_cmp_expr(mut code_ast, stmt.expr, scope_id, mut prefix)
			}
			ast.AssertStmt {
				c.rewrite_cmp_expr(mut code_ast, stmt.expr, scope_id, mut prefix)
				c.rewrite_cmp_expr(mut code_ast, stmt.message, scope_id, mut prefix)
			}
			ast.ReturnStmt {
				c.rewrite_cmp_expr(mut code_ast, stmt.expr, scope_id, mut prefix)
			}
			ast.ForStmt {
				mut prelude := stmt.prelude.clone()
				c.rewrite_cmp_expr(mut code_ast, stmt.cond, scope_id, mut prelude)
				if prelude.len != stmt.prelude.len {
					code_ast.set_stmt(stmt_id, ast.ForStmt{
						...stmt
						prelude: prelude
					})
				}
				c.rewrite_cmp_block(mut code_ast, stmt.init, scope_id)
				body_stmt := code_ast.stmt(stmt.body)
				body_scope := if body_stmt is ast.BlockStmt && body_stmt.scope_id != '' {
					body_stmt.scope_id
				} else {
					scope_id
				}
				c.rewrite_cmp_block(mut code_ast, stmt.body, body_scope)
			}
			ast.BlockStmt {
				mut inner := stmt.body.clone()
				inner_scope := if stmt.is_scoped { stmt.scope_id } else { scope_id }
				c.rewrite_cmp_stmts(mut code_ast, mut inner, inner_scope)
				code_ast.set_stmt(stmt_id, ast.BlockStmt{
					...stmt
					body: inner
				})
			}
			ast.DeferStmt, ast.ContextPushStmt {
				c.rewrite_cmp_block(mut code_ast, stmt.body, scope_id)
			}
			else {}
		}
		new_body << prefix
		new_body << stmt_id
	}
	body.clear()
	body << new_body
}

fn (mut c Cat) rewrite_cmp_fn(mut code_ast ast.AST, fn_expr ast.FnExpr) {
	if fn_expr.attributes.has(w.c_attr_w_allocator_bootstrap) {
		return
	}
	c.rewrite_cmp_block(mut code_ast, fn_expr.body, fn_expr.scope_id())
}

fn (mut c Cat) rewrite_cmp_block(mut code_ast ast.AST, stmt_id ast.StmtId, scope_id string) {
	if stmt_id == ast.c_nothing {
		return
	}
	mut ids := [stmt_id]
	c.rewrite_cmp_stmts(mut code_ast, mut ids, scope_id)
	assert ids.len == 1, '(${@FILE_LINE}) block rewrite must not add stmts around a block'
}

fn (mut c Cat) rewrite_cmp_expr(mut code_ast ast.AST, expr_id ast.ExprId, scope_id string, mut prefix []ast.StmtId) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.InfixExpr {
			c.rewrite_cmp_expr(mut code_ast, expr.left, scope_id, mut prefix)
			c.rewrite_cmp_expr(mut code_ast, expr.right, scope_id, mut prefix)
			if expr.operator.kind.is_cmp_operator() {
				c.rewrite_cmp_infix(mut code_ast, expr_id, expr, scope_id, mut prefix)
			} else if expr.operator.kind in [.key_in, .not_in]! {
				c.rewrite_cmp_in_array(mut code_ast, expr_id, expr, scope_id, mut prefix)
			}
		}
		ast.PrefixExpr {
			c.rewrite_cmp_expr(mut code_ast, expr.right, scope_id, mut prefix)
		}
		ast.GroupExpr, ast.CastExpr, ast.CompTimeExpr {
			c.rewrite_cmp_expr(mut code_ast, expr.expr, scope_id, mut prefix)
		}
		ast.AssignExpr {
			c.rewrite_cmp_expr(mut code_ast, expr.left, scope_id, mut prefix)
			c.rewrite_cmp_expr(mut code_ast, expr.right, scope_id, mut prefix)
		}
		ast.CallExpr {
			for arg in expr.args {
				c.rewrite_cmp_expr(mut code_ast, arg, scope_id, mut prefix)
			}
			c.rewrite_cmp_block(mut code_ast, expr.or_block, scope_id)
		}
		ast.IndexExpr {
			c.rewrite_cmp_expr(mut code_ast, expr.left, scope_id, mut prefix)
			c.rewrite_cmp_expr(mut code_ast, expr.index, scope_id, mut prefix)
			c.rewrite_cmp_block(mut code_ast, expr.or_block, scope_id)
		}
		ast.MemberExpr {
			c.rewrite_cmp_expr(mut code_ast, expr.left, scope_id, mut prefix)
		}
		ast.ArrayInitExpr {
			for child in expr.exprs {
				c.rewrite_cmp_expr(mut code_ast, child, scope_id, mut prefix)
			}
			c.rewrite_cmp_expr(mut code_ast, expr.init, scope_id, mut prefix)
			c.rewrite_cmp_expr(mut code_ast, expr.cap, scope_id, mut prefix)
			c.rewrite_cmp_expr(mut code_ast, expr.len, scope_id, mut prefix)
		}
		ast.MapInitExpr {
			for kv in expr.kv_exprs {
				c.rewrite_cmp_expr(mut code_ast, kv.key, scope_id, mut prefix)
				c.rewrite_cmp_expr(mut code_ast, kv.value, scope_id, mut prefix)
			}
		}
		ast.UnionOrStructInitExpr {
			for kv in expr.fields {
				c.rewrite_cmp_expr(mut code_ast, kv.value, scope_id, mut prefix)
			}
		}
		ast.StringInterLitExpr {
			for child in expr.expr_ids {
				c.rewrite_cmp_expr(mut code_ast, child, scope_id, mut prefix)
			}
		}
		ast.IfExpr {
			c.rewrite_cmp_expr(mut code_ast, expr.cond, scope_id, mut prefix)
			c.rewrite_cmp_block(mut code_ast, expr.body, scope_id)
			mut elseif := expr.elseif.clone()
			mut elseif_changed := false
			for i, ei in elseif {
				mut prelude := ei.prelude.clone()
				c.rewrite_cmp_expr(mut code_ast, ei.cond, scope_id, mut prelude)
				if prelude.len != ei.prelude.len {
					elseif[i].prelude = prelude
					elseif_changed = true
				}
				c.rewrite_cmp_block(mut code_ast, ei.body, scope_id)
			}
			if elseif_changed {
				code_ast.set_expr(expr_id, ast.IfExpr{
					...expr
					elseif: elseif
				})
			}
			c.rewrite_cmp_block(mut code_ast, expr.else, scope_id)
		}
		ast.FnExpr {
			c.rewrite_cmp_fn(mut code_ast, expr)
		}
		else {}
	}
}

fn (mut c Cat) rewrite_cmp_infix(mut code_ast ast.AST, expr_id ast.ExprId, expr ast.InfixExpr, scope_id string, mut prefix []ast.StmtId) {
	key := ScopeKey.from_id(scope_id)
	lt := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.left)) or { return }
	// `map_concrete` also resolves `Deferred` operand types (e.g. a struct init literal)
	resolved := c.map_concrete(lt, key).default_type()
	if resolved.is_ref() {
		// pointers compare by address
		return
	}
	if resolved.is_builtin_string_type() {
		return
	}
	op := expr.operator.lexeme
	pos := expr.pos
	if resolved !is types.Struct && resolved !is types.Union && resolved !is types.Array
		&& resolved !is types.FixedArray && resolved !is types.Map {
		return
	}
	if rt := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.right)) {
		right := c.map_concrete(rt, key).default_type()
		mut same_ident := right.ident(ptr: true) == resolved.ident(ptr: true)
		if same_ident {
			if l_sig := type_field_signature(resolved) {
				if r_sig := type_field_signature(right) {
					same_ident = l_sig == r_sig
				}
			}
		}
		if !same_ident {
			same_name := right.ident(ptr: true) == resolved.ident(ptr: true)
			details := if same_name {
				'both operands are named `${resolved.ident(ptr: true)}` but are not the same type, they are declared in different modules'
			} else {
				'both operands of `${op}` must be of the same type'
			}
			c.error_type(mut code_ast, '`${resolved.ident(ptr: true)}` does not compare to `${right.ident(
				ptr: true
			)}`',
				pos:     pos
				details: w.Details{
					text: details
				}
			)
			return
		}
	}
	type_ident := resolved.ident(ptr: false)
	if c.user_op_idents[type_ident][op] {
		recv_ident := c.cmp_operand_ident(mut code_ast, expr.left, resolved, scope_id, mut
			prefix)
		arg_ident := c.cmp_operand_ident(mut code_ast, expr.right, resolved, scope_id, mut
			prefix)
		receiver := ast_ident(mut code_ast, recv_ident, scope_id, pos)
		callee := ast_member(mut code_ast, receiver, op, scope_id, pos)
		arg := ast_addr_of(mut code_ast, ast_ident(mut code_ast, arg_ident, scope_id,
			pos), pos)
		code_ast.set_expr(expr_id, ast.CallExpr{
			pos:                  pos
			callee:               callee
			args:                 [receiver, arg]
			scope_id:             scope_id
			is_receiver_injected: true
		})
		return
	}
	if c.rewrite.cmp_user_ops_only {
		// inside the `cmp` module
		return
	}
	if resolved is types.Union {
		c.error_type(mut code_ast, '`${op}` is not defined for unions, define `fn (a &${resolved.ident()}) ${op} (b &${resolved.ident()}) bool`',
			pos: pos
		)
		return
	}
	if op !in ['==', '!=']! {
		c.error_type(mut code_ast, '`${op}` is not defined for `${type_ident}`, define `fn (a &${type_ident}) ${op} (b &${type_ident}) bool`',
			pos: pos
		)
		return
	}
	callee := ast_member(mut code_ast, ast_ident(mut code_ast, w.c_cmp_module, scope_id,
		pos), w.c_cmp_eq_fn, scope_id, pos)
	call := ast.CallExpr{
		pos:      pos
		callee:   callee
		args:     [expr.left, expr.right]
		scope_id: scope_id
	}
	if op == '==' {
		code_ast.set_expr(expr_id, call)
	} else {
		call_id := code_ast.make_expr(call)
		not_id := ast_not(mut code_ast, call_id, pos)
		code_ast.set_expr(expr_id, code_ast.expr(not_id))
		code_ast.set_expr(not_id, ast.MarkExpr{ pos: pos, kind: .deleted })
	}
	c.rewrite.cmp_rewritten = true
}

fn (mut c Cat) cmp_operand_ident(mut code_ast ast.AST, opnd ast.ExprId, t types.Type, scope_id string, mut prefix []ast.StmtId) string {
	o := code_ast.expr(opnd)
	if o is ast.IdentExpr {
		return o.value
	}
	pos := o.pos_bug()
	tmp := '${c_tmp_cmp_prefix}${c.rewrite.desugar_counter}'
	c.rewrite.desugar_counter++
	prefix << ast_decl(mut code_ast, tmp, opnd, scope_id, pos)
	c.upsert_var(scope_id, tmp, t) or { c.error_type(mut code_ast, err.msg(), pos: pos) }
	return tmp
}
