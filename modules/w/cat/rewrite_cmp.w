// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.types

c_tmp_cmp_prefix :: '__cmp_opnd_'

// cmp_rewrite_allowed returns `true` if comparisons in `code_ast` is "allowed" to be rewritten to `cmp` calls.
fn (c &Cat) cmp_rewrite_allowed(code_ast &ast.Ast) bool {
	if c.rewrite_state.is_comptime_compile {
		return false
	}
	return !(code_ast.kind == .module && code_ast.scope_id == '${w.c_global_ident}.${w.c_cmp_module}')
}

// type_field_signature returns the fqi of `t`, otherwise `none`.
fn type_field_signature(types_reg &types.Types, t types.TypeId) ?string {
	rec := types_reg.get(t)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return none
	}
	fields := rec.data.st.fields
	if fields.len == 0 {
		return none
	}
	parts := []string{cap: fields.len, @allocator: context.@allocator}
	for _, field in fields {
		parts << '${field.ident} ${types_reg.ident(field.tid)}'
	}
	sig := parts.join(', ', context.@allocator)
	for _, part in parts {
		context.@allocator.free(part.str)
	}
	parts.free()
	return sig
}

// rewrite_cmp_exprs rewrites comparisons in the program AST into `cmp.eq(&a, &b)` calls or the user "overwrite".
pub fn (c &Cat) rewrite_cmp_exprs(code_ast &ast.Ast) {
	if !c.cmp_rewrite_allowed(code_ast) {
		return
	}
	body := code_ast.body.clone(c.allocator)
	c.rewrite_cmp_stmts(code_ast, body, code_ast.scope_id)
	code_ast.body.free()
	code_ast.body = body
	if c.rewrite_state.cmp_rewritten && !c.is_merged(w.c_cmp_module) {
		c.inject_import(code_ast, w.c_cmp_module)
	}
}

fn (c &Cat) rewrite_cmp_stmts(code_ast &ast.Ast, body []ast.StmtId, scope_id string) {
	new_body := []ast.StmtId{cap: body.len, @allocator: code_ast.allocator}
	for _, stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		prefix := []ast.StmtId{@allocator: code_ast.allocator}
		match stmt.kind {
			.decl {
				expr := code_ast.expr(stmt.data.decl.value)
				if expr.kind == .fn_expr {
					c.rewrite_cmp_fn(code_ast, expr)
				} else {
					c.rewrite_cmp_expr(code_ast, stmt.data.decl.value, stmt.data.decl.scope_id, prefix)
				}
			}
			.expr_stmt {
				c.rewrite_cmp_expr(code_ast, stmt.data.es.expr, scope_id, prefix)
			}
			.assert_stmt {
				c.rewrite_cmp_expr(code_ast, stmt.data.es.expr, scope_id, prefix)
				c.rewrite_cmp_expr(code_ast, stmt.data.es.message, scope_id, prefix)
			}
			.print_stmt {
				c.rewrite_cmp_expr(code_ast, stmt.data.print.expr, scope_id, prefix)
			}
			.return_stmt {
				c.rewrite_cmp_expr(code_ast, stmt.data.es.expr, scope_id, prefix)
			}
			.for_stmt {
				prelude := []ast.StmtId{@allocator: code_ast.allocator}
				c.rewrite_cmp_expr(code_ast, stmt.data.for.cond, scope_id, prelude)
				if prelude.len > 0 {
					code_ast.set_stmt(stmt_id, ast.Stmt{
						kind: stmt.kind
						pos:  stmt.pos
						data: ast.StmtData{
							for: ast.ForData{
								init:      stmt.data.for.init
								cond:      stmt.data.for.cond
								incr:      stmt.data.for.incr
								stmt_body: stmt.data.for.stmt_body
								style:     stmt.data.for.style
								ident:     stmt.data.for.ident
								key_ident: stmt.data.for.key_ident
								label:     stmt.data.for.label
								prelude:   prelude
							}
						}
					})
				}
				c.rewrite_cmp_block(code_ast, stmt.data.for.init, scope_id)
				body_stmt := code_ast.stmt(stmt.data.for.stmt_body)
				body_scope := if body_stmt.kind == .block && body_stmt.data.block.scope_id != '' {
					body_stmt.data.block.scope_id
				} else {
					scope_id
				}
				c.rewrite_cmp_block(code_ast, stmt.data.for.stmt_body, body_scope)
			}
			.block {
				inner := stmt.data.block.body.clone(code_ast.allocator)
				inner_scope := if stmt.data.block.is_scoped { stmt.data.block.scope_id } else { scope_id }
				c.rewrite_cmp_stmts(code_ast, inner, inner_scope)
				code_ast.set_stmt(stmt_id, ast.Stmt{
					kind: stmt.kind
					pos:  stmt.pos
					data: ast.StmtData{
						block: ast.BlockData{
							is_scoped: stmt.data.block.is_scoped
							scope_id:  stmt.data.block.scope_id
							body:      inner
						}
					}
				})
			}
			.defer_stmt, .context_push {
				c.rewrite_cmp_block(code_ast, stmt.data.defer.stmt_body, scope_id)
			}
			else {}
		}
		for _, p in prefix {
			new_body << p
		}
		prefix.free()
		new_body << stmt_id
	}
	body.clear()
	for _, sid in new_body {
		body << sid
	}
	new_body.free()
}

fn (c &Cat) rewrite_cmp_fn(code_ast &ast.Ast, fn_expr ast.Expr) {
	if code_ast.fn_data(fn_expr).attributes.has(w.c_attr_w_allocator_bootstrap) {
		return
	}
	c.rewrite_cmp_block(code_ast, code_ast.fn_data(fn_expr).body, ast.fn_scope_id(c.types_reg, code_ast.fn_data(fn_expr)))
}

fn (c &Cat) rewrite_cmp_block(code_ast &ast.Ast, stmt_id ast.StmtId, scope_id string) {
	if stmt_id == ast.c_nothing {
		return
	}
	ids := []ast.StmtId{cap: 1, @allocator: code_ast.allocator}
	ids << stmt_id
	c.rewrite_cmp_stmts(code_ast, ids, scope_id)
	assert ids.len == 1 // block rewrite must not add stmts around a block
	ids.free()
}

fn (c &Cat) rewrite_cmp_expr(code_ast &ast.Ast, expr_id ast.ExprId, scope_id string, prefix []ast.StmtId) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr.kind {
		.infix {
			c.rewrite_cmp_expr(code_ast, expr.data.infix.left, scope_id, prefix)
			c.rewrite_cmp_expr(code_ast, expr.data.infix.right, scope_id, prefix)
			if expr.data.infix.operator.kind.is_cmp_operator() {
				c.rewrite_cmp_infix(code_ast, expr_id, expr, scope_id, prefix)
			}
			if expr.data.infix.operator.kind == .key_in || expr.data.infix.operator.kind == .not_in {
				c.rewrite_cmp_in_array(code_ast, expr_id, expr, scope_id, prefix)
			}
		}
		.prefix {
			c.rewrite_cmp_expr(code_ast, expr.data.prefix.right, scope_id, prefix)
		}
		.group, .cast_expr {
			c.rewrite_cmp_expr(code_ast, expr.data.group.left, scope_id, prefix)
		}
		.assign {
			c.rewrite_cmp_expr(code_ast, expr.data.infix.left, scope_id, prefix)
			c.rewrite_cmp_expr(code_ast, expr.data.infix.right, scope_id, prefix)
		}
		.call {
			for _, arg in expr.data.call.exprs {
				c.rewrite_cmp_expr(code_ast, arg, scope_id, prefix)
			}
			c.rewrite_cmp_block(code_ast, expr.data.call.or_block, scope_id)
		}
		.index {
			c.rewrite_cmp_expr(code_ast, expr.data.index.left, scope_id, prefix)
			c.rewrite_cmp_expr(code_ast, expr.data.index.right, scope_id, prefix)
			c.rewrite_cmp_block(code_ast, expr.data.index.or_block, scope_id)
		}
		.member {
			c.rewrite_cmp_expr(code_ast, expr.data.ident.left, scope_id, prefix)
		}
		.array_init {
			for _, child in expr.data.array_ini.exprs {
				c.rewrite_cmp_expr(code_ast, child, scope_id, prefix)
			}
			c.rewrite_cmp_expr(code_ast, expr.data.array_ini.init_id, scope_id, prefix)
			c.rewrite_cmp_expr(code_ast, expr.data.array_ini.cap_id, scope_id, prefix)
			c.rewrite_cmp_expr(code_ast, expr.data.array_ini.len_id, scope_id, prefix)
		}
		.map_init {
			for _, kv in expr.data.map_ini.kvs {
				c.rewrite_cmp_expr(code_ast, kv.key, scope_id, prefix)
				c.rewrite_cmp_expr(code_ast, kv.value, scope_id, prefix)
			}
		}
		.struct_init {
			for _, kv in expr.data.struct_ini.kvs {
				c.rewrite_cmp_expr(code_ast, kv.value, scope_id, prefix)
			}
		}
		.string_inter {
			for _, child in code_ast.sinter_data(expr).exprs {
				c.rewrite_cmp_expr(code_ast, child, scope_id, prefix)
			}
		}
		.if_expr {
			c.rewrite_cmp_expr(code_ast, expr.data.if.cond, scope_id, prefix)
			c.rewrite_cmp_block(code_ast, expr.data.if.body, scope_id)
			elseif := expr.data.if.elseif
			for i, ei in elseif {
				prelude := []ast.StmtId{@allocator: code_ast.allocator}
				c.rewrite_cmp_expr(code_ast, ei.cond, scope_id, prelude)
				if prelude.len > 0 {
					elseif[i] = ast.ElseIf{
						pos:     ei.pos
						cond:    ei.cond
						body:    ei.body
						prelude: prelude
					}
				}
				c.rewrite_cmp_block(code_ast, ei.body, scope_id)
			}
			c.rewrite_cmp_block(code_ast, expr.data.if.else_id, scope_id)
		}
		.fn_expr {
			c.rewrite_cmp_fn(code_ast, expr)
		}
		else {}
	}
}

fn (c &Cat) rewrite_cmp_infix(code_ast &ast.Ast, expr_id ast.ExprId, expr ast.Expr, scope_id string, prefix []ast.StmtId) {
	lt := c.infer.infer_type_from_expr(code_ast, scope_id, expr.data.infix.left) or { return }
	// `map_concrete` also resolves `Deferred` operand types (e.g. a struct init literal)
	resolved := c.types_reg.default_type(c.infer.map_concrete(lt, scope_id))
	if c.types_reg.is_ref(resolved) {
		// pointers compare by address
		return
	}
	if c.types_reg.is_builtin_string(resolved) {
		return
	}
	op := expr.data.infix.operator.lexeme
	pos := expr.pos
	rrec := c.types_reg.get(resolved)
	kind := rrec.kind
	// a `Box.<int>`-style instance reference may not be baked yet, and its values compare by
	// contents like any struct - unless the template is an enum, whose values compare primitively
	is_poly_inst := (kind == .deferred || kind == .tref) && rrec.data.named.poly_args.len > 0 && !c.bake_named_poly_is_enum(rrec, scope_id)
	if kind != .struct_type && kind != .union_type && kind != .array && kind != .fixed_array && kind != .map_type
		&& !is_poly_inst {
		return
	}
	rt := c.infer.infer_type_from_expr(code_ast, scope_id, expr.data.infix.right) or { 0 }
	if rt != ast.c_nothing {
		right := c.types_reg.default_type(c.infer.map_concrete(rt, scope_id))
		same_ident := c.types_reg.ident(right) == c.types_reg.ident(resolved)
		if same_ident {
			if l_sig := type_field_signature(c.types_reg, resolved) {
				if r_sig := type_field_signature(c.types_reg, right) {
					same_ident = l_sig == r_sig
					context.@allocator.free(r_sig.str)
				}
				context.@allocator.free(l_sig.str)
			}
		}
		if !same_ident {
			same_name := c.types_reg.ident(right) == c.types_reg.ident(resolved)
			details := if same_name {
				'both operands are named `${c.types_reg.ident(resolved)}` but are not the same type, they are declared in different modules'
			} else {
				'both operands of `${op}` must be of the same type'
			}
			c.error_type(code_ast, '`${c.types_reg.ident(resolved)}` does not compare to `${c.types_reg.ident(right)}`'@error,
				pos:     pos
				details: w.Details{
					text: details
				}
			)
			return
		}
	}
	type_ident := c.types_reg.bare_ident(resolved)
	if c.decls.user_op_idents[type_ident][op] {
		recv_ident := c.cmp_operand_ident(code_ast, expr.data.infix.left, resolved, scope_id, prefix)
		arg_ident := c.cmp_operand_ident(code_ast, expr.data.infix.right, resolved, scope_id, prefix)
		receiver := ast_ident(code_ast, recv_ident, scope_id, pos)
		callee := ast_member(code_ast, receiver, op, scope_id, pos)
		arg := ast_addr_of(code_ast, ast_ident(code_ast, arg_ident, scope_id, pos), pos)
		args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
		args << receiver
		args << arg
		code_ast.set_expr(expr_id, ast.Expr{
			kind: .call
			pos:  pos
			data: ast.ExprData{
				call: ast.CallData{
					left:                 callee
					scope_id:             scope_id
					or_block:             ast.c_nothing
					exprs:                args
					is_receiver_injected: true
				}
			}
		})
		return
	}
	if c.rewrite_state.cmp_user_ops_only {
		// inside the `cmp` module
		return
	}
	if kind == .union_type {
		c.error_type(code_ast, '`${op}` is not defined for unions, define `fn (a &${type_ident}) ${op} (b &${type_ident}) bool`'@error,
			pos: pos
		)
		return
	}
	if op != '==' && op != '!=' {
		c.error_type(code_ast, '`${op}` is not defined for `${type_ident}`, define `fn (a &${type_ident}) ${op} (b &${type_ident}) bool`'@error,
			pos: pos
		)
		return
	}
	mod_ident := ast_ident(code_ast, w.c_cmp_module, scope_id, pos)
	callee := ast_member(code_ast, mod_ident, w.c_cmp_eq_fn, scope_id, pos)
	args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
	args << expr.data.infix.left
	args << expr.data.infix.right
	call := ast.Expr{
		kind: .call
		pos:  pos
		data: ast.ExprData{
			call: ast.CallData{
				left:     callee
				scope_id: scope_id
				or_block: ast.c_nothing
				exprs:    args
			}
		}
	}
	if op == '==' {
		code_ast.set_expr(expr_id, call)
	} else {
		call_id := code_ast.make_expr(call)
		not_id := ast_not(code_ast, call_id, pos)
		code_ast.set_expr(expr_id, code_ast.expr(not_id))
		code_ast.set_expr(not_id, ast.Expr{
			kind: .mark
			pos:  pos
			data: ast.ExprData{
				mark: ast.MarkData{mark_kind: .deleted}
			}
		})
	}
	c.rewrite_state.cmp_rewritten = true
}

// rewrite_cmp_in_array rewrites `x in <array>` / `x !in <array>` with aggregate elements while the
// `cmp` rewrite runs, so the element compares go through `cmp.eq` (a raw byte compare is wrong for
// padded structs and nested arrays/maps). Other element types keep the late `in` desugars.
fn (c &Cat) rewrite_cmp_in_array(code_ast &ast.Ast, expr_id ast.ExprId, expr ast.Expr, scope_id string, prefix []ast.StmtId) {
	lt := c.infer.infer_type_from_expr(code_ast, scope_id, expr.data.infix.left) or { return }
	resolved := c.types_reg.default_type(c.infer.map_concrete(lt, scope_id))
	if c.types_reg.is_ref(resolved) {
		return
	}
	kind := c.types_reg.kind_of(resolved)
	if kind != .struct_type && kind != .union_type && kind != .array && kind != .fixed_array && kind != .map_type {
		return
	}
	pos := expr.pos
	if elems := c.in_array_elems(code_ast, expr.data.infix.right) {
		// array literal / fixed array: unroll to `==`/`||`, the recursion below turns
		// the generated compares into `cmp.eq` calls
		c.facts.stats.desugar.in_expr--
		right := code_ast.expr(expr.data.infix.right)
		if right.kind == .array_init && !right.data.array_ini.is_fixed {
			c.facts.stats.desugar.array_init_expr--
		}
		c.rewrite_in_array_infix(code_ast, expr_id, expr, elems)
		c.rewrite_cmp_expr(code_ast, expr_id, scope_id, prefix)
		return
	}
	rt := c.infer.infer_type_from_expr(code_ast, scope_id, expr.data.infix.right) or { return }
	rresolved := c.types_reg.default_type(c.infer.map_concrete(rt, scope_id))
	if c.types_reg.kind_of(rresolved) != .array {
		return
	}
	type_ident := c.types_reg.bare_ident(resolved)
	if kind == .union_type && !c.decls.user_op_idents[type_ident]['=='] {
		c.error_type(code_ast, '`${expr.data.infix.operator.lexeme}` on an array of unions needs `fn (a &${type_ident}) == (b &${type_ident}) bool`'@error,
			pos: pos
		)
		return
	}
	// dynamic array: `x in a` -> `cmp.exists(x, a)` (negated for `!in`)
	mod_ident := ast_ident(code_ast, w.c_cmp_module, scope_id, pos)
	callee := ast_member(code_ast, mod_ident, w.c_cmp_exists_fn, scope_id, pos)
	args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
	args << expr.data.infix.left
	args << expr.data.infix.right
	call := ast.Expr{
		kind: .call
		pos:  pos
		data: ast.ExprData{
			call: ast.CallData{
				left:     callee
				scope_id: scope_id
				or_block: ast.c_nothing
				exprs:    args
			}
		}
	}
	c.facts.stats.desugar.in_expr--
	if expr.data.infix.operator.kind == .not_in {
		call_id := code_ast.make_expr(call)
		not_id := ast_not(code_ast, call_id, pos)
		code_ast.set_expr(expr_id, code_ast.expr(not_id))
		code_ast.set_expr(not_id, ast.Expr{
			kind: .mark
			pos:  pos
			data: ast.ExprData{
				mark: ast.MarkData{mark_kind: .deleted}
			}
		})
	} else {
		code_ast.set_expr(expr_id, call)
	}
	c.rewrite_state.cmp_rewritten = true
}

fn (c &Cat) cmp_operand_ident(code_ast &ast.Ast, opnd ast.ExprId, t types.TypeId, scope_id string, prefix []ast.StmtId) string {
	o := code_ast.expr(opnd)
	if o.kind == .ident {
		return o.data.ident.value
	}
	pos := o.pos
	tmp := c.facts.intern('${c_tmp_cmp_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	prefix << ast_decl(code_ast, tmp, opnd, scope_id, pos)
	c.upsert_var(scope_id, tmp, t) or { c.error_type(code_ast, err.msg(), pos: pos) }
	return tmp
}
