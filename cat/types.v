// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

module cat

import w
import w.ast
import w.dag
import w.facts as _ { ScopeKey }
import w.target
import w.types

$if time_cat ? || time_all ? {
	import time
}

struct FnBodyScope {
	body_stmt ast.StmtId
	scope_id  string
}

// infer_type returns type of `expr`, or `none` if inference fails.
fn (c &Cat) infer_type(code_ast &ast.AST, expr ast.Expr) ?types.Type {
	return c.infer_type_from_expr(code_ast, ScopeKey.from_id(code_ast.scope_id), expr) or {
		return none
	}
}

// resolve_types resolve and register types of AST in `code_ast`.
pub fn (mut c Cat) resolve_types(mut code_ast ast.AST) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")')
		}
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	c.resolve_types_in(mut code_ast, code_ast.body, ScopeKey.from_id(code_ast.scope_id))!
	if code_ast.has_errors() {
		return
	}
	c.resolve_builtin_types(mut code_ast)
}

fn (mut c Cat) resolve_builtin_types(mut code_ast ast.AST) {
	c.setup_option_result_scopes(mut code_ast)
	c.inject_method_receivers(mut code_ast, code_ast.body)
	c.fill_union_or_struct_init_defaults(mut code_ast)
}

fn pos_calc_type_decl_keyword(stmt ast.Stmt) w.Pos {
	kw_len := match stmt {
		ast.UnionOrStructDeclStmt {
			if stmt.is_union { w.c_keyword_union_ident.len } else { w.c_keyword_struct_ident.len }
		}
		ast.EnumDeclStmt {
			w.c_keyword_enum_ident.len
		}
		ast.AliasDeclStmt {
			w.c_keyword_alias_ident.len
		}
		else {
			stmt.pos.len
		}
	}
	return stmt.pos.with_len(kw_len)
}

// register_c_layout registers a manual C layout declared via `@[foreign: <lib>; size: <bytes>; align: <bytes>]`.
// These are used to hint W's VM about a type's "real" size, since currently W's VM can not get that size from C reliably.
fn (mut c Cat) register_c_layout(mut code_ast ast.AST, stmt ast.UnionOrStructDeclStmt, fields []types.Field) {
	pos := pos_calc_type_decl_keyword(stmt)
	size_attr := stmt.attributes.get(w.c_attr_size) or {
		if stmt.attributes.has(w.c_attr_align) {
			c.error_type(mut code_ast, '`@[${w.c_attr_align}]` needs `@[${w.c_attr_size}]`, a C size can not be derived from alignment alone',
				pos: pos
			)
		}
		return
	}
	if !stmt.attributes.has(w.c_attr_foreign) {
		c.error_type(mut code_ast, '`@[${w.c_attr_size}]` is only valid on a `@[${w.c_attr_foreign}]` struct or union',
			pos: pos
		)
		return
	}
	size := c.attribute_byte_count(mut code_ast, size_attr, pos) or { return }
	mut align := 0
	if align_attr := stmt.attributes.get(w.c_attr_align) {
		align = c.attribute_byte_count(mut code_ast, align_attr, pos) or { return }
		if align & (align - 1) != 0 {
			c.error_type(mut code_ast, '`@[${w.c_attr_align}: ${align}]` is not a power of two',
				pos: pos
			)
			return
		}
		if size % align != 0 {
			c.error_type(mut code_ast, '`@[${w.c_attr_size}: ${size}]` is not a multiple of `@[${w.c_attr_align}: ${align}]`',
				pos: pos
			)
			return
		}
	}
	if mirror := c.declared_fields_size(fields, stmt.is_union, ScopeKey.from_id(stmt.scope_id)) {
		if mirror > size {
			kind := if stmt.is_union { 'union' } else { 'struct' }
			c.error_type(mut code_ast, 'the declared fields of `${stmt.ident}` need ${mirror} bytes, more than the `@[${w.c_attr_size}: ${size}]` of the C ${kind}',
				pos: pos
			)
			return
		}
	}
	layout := target.CLayout{
		size:  size
		align: align
	}
	key := '${stmt.scope_id}.${stmt.ident}'
	c.facts.foreign_layouts[key] = layout
	c.layout.foreign[key] = layout
}

// attribute_byte_count returns the positive integer literal value of `attribute`, or `none` if it is not one.
fn (mut c Cat) attribute_byte_count(mut code_ast ast.AST, attribute ast.Attribute, pos w.Pos) ?int {
	value := code_ast.expr(attribute.value)
	if value is ast.BasicLitExpr && value.kind == .integer {
		n := value.value.replace('_', '').int()
		if n > 0 {
			return n
		}
	}
	c.error_type(mut code_ast, '`@[${attribute.ident}]` takes a positive integer byte count, e.g. `@[${attribute.ident}: 24]`',
		pos: pos
	)
	return none
}

// declared_fields_size returns the bytes the *declared* fields of a `@[foreign; size: X; align: Y]`, or `none`.
fn (c &Cat) declared_fields_size(fields []types.Field, is_union bool, key ScopeKey) ?int {
	mut concrete := []types.Type{cap: fields.len}
	for f in fields {
		rt := c.facts.resolve_type(f.type, key, nested: true, alias: true, ptr: false)
		if rt.is_unknown() || rt.has_deferred() {
			return none
		}
		ct := c.c_concrete_field_type(rt)
		if ct.is_unknown() || ct.has_deferred() {
			return none
		}
		concrete << ct
	}
	if is_union {
		mut max := 0
		for t in concrete {
			s := c.layout.size_of(t)
			if s > max {
				max = s
			}
		}
		return max
	}
	return c.layout.struct_size(concrete)
}

@[params]
struct ResolveTypesInConfig {
	type_names_only bool // TODO: find out if call sites enabling this could do without - but then save passes/calls to `resolve_types_in` done later in the call graph.
}

fn (mut c Cat) resolve_types_in(mut code_ast ast.AST, body []ast.StmtId, scope_key ScopeKey, config ResolveTypesInConfig) ! {
	// Iterate on top-level to start out with, so these types are known first thing
	mut local_var_idents := map[string]bool{}
	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.UnionOrStructDeclStmt {
				if config.type_names_only && stmt.is_polymorphic() {
					// a `$load`ed `struct Box.<$T>` is a template (`collect_poly_templates`), not the type `Box`
					continue
				}
				c.upsert_type(stmt.scope_id, stmt.ident, if stmt.is_union {
					types.Type(types.Union{
						ident:      stmt.ident
						scope_id:   stmt.scope_id
						is_foreign: stmt.attributes.has(w.c_attr_foreign)
					})
				} else {
					types.Type(types.Struct{
						ident:      stmt.ident
						scope_id:   stmt.scope_id
						is_foreign: stmt.attributes.has(w.c_attr_foreign)
					})
				}) or {
					c.error_type(mut code_ast, err.msg(), pos: pos_calc_type_decl_keyword(stmt))
					continue
				}
			}
			ast.EnumDeclStmt {
				if config.type_names_only && stmt.is_polymorphic() {
					continue
				}
				c.upsert_type(stmt.scope_id, stmt.ident, types.Type(types.Enum{
					ident:    stmt.ident
					scope_id: stmt.scope_id
					as_type:  stmt.as_type
				})) or {
					c.error_type(mut code_ast, err.msg(), pos: pos_calc_type_decl_keyword(stmt))
					continue
				}
			}
			ast.AliasDeclStmt {
				c.upsert_type(stmt.scope_id, stmt.ident, types.Type(types.Alias{
					ident:       stmt.ident
					target_type: types.c_type_unknown
				})) or {
					c.error_type(mut code_ast, err.msg(), pos: pos_calc_type_decl_keyword(stmt))
					continue
				}
			}
			ast.DeclStmt {
				value := code_ast.expr(stmt.value)
				if value is ast.CompTimeExpr {
					match value.ident {
						.system_library {
							c.register_ffi_lib_decl(code_ast, stmt, value, .system)!
						}
						.library {
							c.register_ffi_lib_decl(code_ast, stmt, value, .user)!
						}
						else {}
					}
				}
				if value !is ast.FnExpr {
					local_var_idents[stmt.ident] = true
				}
			}
			else {}
		}
	}

	if config.type_names_only {
		return
	}

	// Top-level is done, recurse into the rest of the AST
	mut local_solver := dag.Solver{}
	mut by_ident := map[string]ast.StmtId{}

	mut fn_bodies := []FnBodyScope{}
	defer {
		unsafe { fn_bodies.free() }
	}
	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.UnionOrStructDeclStmt {
				mut fields := []types.Field{cap: stmt.fields.len}
				for f in stmt.fields {
					orig := f.type()
					fields << types.Field{
						ident:        orig.ident
						type:         c.resolve_type(orig.type, scope_key)
						default_expr: orig.default_expr
					}
				}
				built := if stmt.is_union {
					types.Type(types.Union{
						ident:      stmt.ident
						scope_id:   stmt.scope_id
						is_foreign: stmt.attributes.has(w.c_attr_foreign)
						fields:     fields
					})
				} else {
					types.Type(types.Struct{
						ident:      stmt.ident
						scope_id:   stmt.scope_id
						is_foreign: stmt.attributes.has(w.c_attr_foreign)
						fields:     fields
					})
				}
				c.upsert_type(stmt.scope_id, stmt.ident, built) or {
					c.error_type(mut code_ast, err.msg(), pos: pos_calc_type_decl_keyword(stmt))
					continue
				}
				c.register_c_layout(mut code_ast, stmt, fields)
			}
			ast.EnumDeclStmt {
				mut fields := []types.EnumField{cap: stmt.fields.len}
				mut running := i64(0)
				mut field_values := map[string]i64{}
				for f in stmt.fields {
					if f.value != ast.c_nothing {
						if rv := c.eval_enum_field_int(code_ast, body, scope_key, field_values,
							f.value)
						{
							running = rv
						}
					}
					field_values[f.ident] = running
					fields << types.EnumField{
						ident: f.ident
						value: running
					}
					running++
				}
				c.upsert_type(stmt.scope_id, stmt.ident, types.Type(types.Enum{
					ident:    stmt.ident
					scope_id: stmt.scope_id
					as_type:  stmt.as_type
					fields:   fields
				})) or {
					c.error_type(mut code_ast, err.msg(), pos: pos_calc_type_decl_keyword(stmt))
					continue
				}
			}
			ast.AliasDeclStmt {
				resolved_target := c.resolve_type(stmt.target_type, scope_key)
				// Error on `alias B = A` where `A` is itself an alias. Not allowed in W
				peeked := c.facts.resolve_type(resolved_target, scope_key,
					ptr: false
				)
				if peeked is types.Alias {
					c.error_type(mut code_ast, 'alias `${stmt.ident}` is an alias for `${peeked.ident}`. Aliases of aliases is not allowed',
						pos:     pos_calc_type_decl_keyword(stmt)
						details: w.Details{
							text: 'aliases are max one level in W. Use the aliased type `${peeked.ident}` directly instead'
						}
					)
					continue
				}
				if resolved_target is types.Array && resolved_target.refs > 0 {
					c.error_type(mut code_ast, 'alias `${stmt.ident}` cannot be `&[]Type`. Arrays are always references, use `[]Type` instead',
						pos: pos_calc_type_decl_keyword(stmt)
					)
					continue
				}
				c.upsert_type(stmt.scope_id, stmt.ident, types.Type(types.Alias{
					ident:       stmt.ident
					target_type: resolved_target
				})) or {
					c.error_type(mut code_ast, err.msg(), pos: pos_calc_type_decl_keyword(stmt))
					continue
				}
			}
			ast.DeclStmt {
				value := code_ast.expr(stmt.value)
				if value is ast.FnExpr {
					c.register_fn_expr(mut code_ast, stmt, value)!
					if code_ast.stmt(value.body) is ast.BlockStmt {
						fn_bodies << FnBodyScope{
							body_stmt: value.body
							scope_id:  value.scope_id()
						}
					}
				} else {
					by_ident[stmt.ident] = stmt_id
					mut deps := []string{}
					if local_var_idents.len > 0 {
						c.collect_local_var_deps(code_ast, stmt.value, local_var_idents, mut
							deps)
					}
					local_solver.add_once(stmt.ident, deps)
				}
			}
			ast.BlockStmt {
				c.resolve_types_in(mut code_ast, stmt.body, scope_key)!
			}
			ast.ForStmt, ast.ContextPushStmt, ast.DeferStmt, ast.ExprStmt {
				// Defer recursion into bodies until after this scope's own local vars have been registered
			}
			else {}
		}
	}

	for fb in fn_bodies {
		inner := code_ast.stmt(fb.body_stmt)
		if inner is ast.BlockStmt {
			c.resolve_types_in(mut code_ast, inner.body, ScopeKey.from_id(fb.scope_id))!
		}
	}

	// Struct/union infinite cycles (e.g. `struct A { b B }; struct B { a A }`)
	mut struct_dag := dag.Solver{}
	mut struct_decl_by_fqi := map[string]ast.StmtId{}
	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		if stmt is ast.UnionOrStructDeclStmt {
			mut deps := []string{}
			type_opt, scope_def := c.facts.find_type(stmt.ident, scope_key)
			node := '${scope_def.name}.${stmt.ident}'
			if t := type_opt {
				value_fields := match t {
					types.Struct { t.fields }
					types.Union { t.fields }
					else { []types.Field{} }
				}
				for field in value_fields {
					ft := field.type.unwrap_alias()
					if ft.is_ref() {
						continue
					}
					nested := match ft {
						types.Struct, types.Union { types.Type(ft).fqi() or { '' } }
						types.TRef { '${ft.scope_id}.${ft.ident}' }
						else { '' }
					}
					if nested != '' && nested !in deps {
						deps << nested
					}
				}
			}
			struct_dag.add_once(node, deps)
			struct_decl_by_fqi[node] = stmt_id
		}
	}
	struct_dag.resolve() or {
		node_fqi := err.msg().all_after_last(': ')
		if dup_id := struct_decl_by_fqi[node_fqi] {
			dup := code_ast.stmt(dup_id)
			if dup is ast.UnionOrStructDeclStmt {
				node := dup.ident
				keyword := if dup.is_union {
					w.c_keyword_union_ident
				} else {
					w.c_keyword_struct_ident
				}
				c.error_type(mut code_ast, 'invalid recursive struct `${node}`',
					pos:     dup.pos.with_len(keyword.len)
					details: w.Details{
						text: 'Use `&${node}` as an alternative'
					}
				)
			}
		}
	}

	if by_ident.len > 0 {
		ordered := local_solver.resolve() or {
			node := err.msg().all_after_last(': ')
			mut pos := w.Pos{}
			if stmt_id := by_ident[node] {
				stmt := code_ast.stmt(stmt_id)
				if stmt is ast.DeclStmt {
					pos = stmt.pos
				}
			}
			code_ast.errors << w.make_error(.cat, '(${@FILE_LINE}) circular dependency in "${scope_key.id()}" is not allowed',
				pos: pos
			)
			return
		}
		for ident in ordered {
			stmt_id := by_ident[ident] or { continue }
			stmt := code_ast.stmt(stmt_id)
			if stmt is ast.DeclStmt {
				value := code_ast.expr(stmt.value)
				// `x :: $if ... { ... } $else { ... }`
				if value is ast.CompTimeExpr && value.ident == .if {
					if_inner := code_ast.expr(value.expr)
					if if_inner is ast.IfExpr {
						c.resolve_types_in_if_expr(mut code_ast, if_inner, scope_key)!
					}
				}
				// `x :: if ... { ... } else { ... }`
				if value is ast.IfExpr {
					c.resolve_types_in_if_expr(mut code_ast, value, scope_key)!
				}
				c.refresh_deferred_var(stmt)!
				c.register_decl_var(mut code_ast, stmt) or {
					c.error_type(mut code_ast, err.msg(), pos: stmt.pos)
				}
			}
		}
	}

	// Types outside the body should be resolved at this point, do bodies next
	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.ForStmt {
				// Register for-in loop vars for the body scope
				if stmt.style == .for_in_array || stmt.style == .for_in_range {
					body_inner := code_ast.stmt(stmt.body)
					if body_inner is ast.BlockStmt {
						body_scope_id := body_inner.scope_id
						if stmt.style == .for_in_array {
							iter_expr := code_ast.expr(stmt.cond)
							if iter_type := c.infer_type_from_expr(code_ast, scope_key,
								iter_expr)
							{
								resolved := c.resolve_type(iter_type, scope_key)
								if resolved is types.Array {
									c.register_for_in_array_vars(body_scope_id, stmt,
										resolved.value_type)
								} else if resolved is types.FixedArray {
									c.register_for_in_array_vars(body_scope_id, stmt,
										resolved.value_type)
								} else if resolved is types.String {
									// `for i, b in s` iterate bytes of `s`
									c.register_for_in_array_vars(body_scope_id, stmt,
										types.primitive(.u8).as_type())
								} else if resolved is types.Map {
									// `for k, v in m`
									if stmt.ident != w.c_ignore_ident {
										c.upsert_var(body_scope_id, stmt.ident, c.map_concrete(resolved.value_type,
											scope_key)) or { panic('(${@FILE_LINE}) ${err.msg()}') }
									}
									if stmt.key_ident != '' && stmt.key_ident != w.c_ignore_ident {
										c.upsert_var(body_scope_id, stmt.key_ident, c.map_concrete(resolved.key_type,
											scope_key)) or { panic('(${@FILE_LINE}) ${err.msg()}') }
									}
								}
							}
						} else {
							// .for_in_range: loop var is always int.
							if stmt.ident != w.c_ignore_ident {
								c.upsert_var(body_scope_id, stmt.ident, types.primitive(.int).as_type()) or {
									panic('(${@FILE_LINE}) ${err.msg()}')
								}
							}
						}
					}
				} else if stmt.init != ast.c_nothing {
					// C-style `for <init>; <cond>; <incr>` loop vars for the body scope
					body_inner := code_ast.stmt(stmt.body)
					init_stmt := code_ast.stmt(stmt.init)
					if body_inner is ast.BlockStmt && init_stmt is ast.DeclStmt {
						body_key := ScopeKey.from_id(body_inner.scope_id)
						if vt := c.infer_type_from_expr(code_ast, body_key, code_ast.expr(init_stmt.value)) {
							c.upsert_var(body_inner.scope_id, init_stmt.ident, c.resolve_type(vt,
								body_key).default_type()) or {
								panic('(${@FILE_LINE}) ${err.msg()}')
							}
						}
					}
				}
				c.resolve_types_in_or_blocks(mut code_ast, stmt.cond, scope_key)!
				c.resolve_types_in_or_blocks(mut code_ast, stmt.incr, scope_key)!
				inner := code_ast.stmt(stmt.body)
				if inner is ast.BlockStmt {
					c.resolve_types_in(mut code_ast, inner.body, scope_key)!
				}
			}
			ast.ContextPushStmt {
				inner := code_ast.stmt(stmt.body)
				if inner is ast.BlockStmt {
					c.resolve_types_in(mut code_ast, inner.body, scope_key)!
				}
			}
			ast.DeferStmt {
				inner := code_ast.stmt(stmt.body)
				if inner is ast.BlockStmt {
					c.resolve_types_in(mut code_ast, inner.body, scope_key)!
				}
			}
			ast.ExprStmt {
				c.register_anon_fns_in_expr(mut code_ast, stmt.expr, scope_key)!
				c.resolve_types_in_or_blocks(mut code_ast, stmt.expr, scope_key)!
			}
			ast.DeclStmt {
				// `r := f(fn (a int) { ... })`
				if code_ast.expr(stmt.value) is ast.CallExpr {
					c.register_anon_fns_in_expr(mut code_ast, stmt.value, scope_key)!
				}
				c.resolve_types_in_or_blocks(mut code_ast, stmt.value, scope_key)!
			}
			ast.ReturnStmt, ast.PrintStmt {
				if code_ast.expr(stmt.expr) is ast.CallExpr {
					c.register_anon_fns_in_expr(mut code_ast, stmt.expr, scope_key)!
				}
				c.resolve_types_in_or_blocks(mut code_ast, stmt.expr, scope_key)!
			}
			ast.AssertStmt {
				c.resolve_types_in_or_blocks(mut code_ast, stmt.expr, scope_key)!
				c.resolve_types_in_or_blocks(mut code_ast, stmt.message, scope_key)!
			}
			else {}
		}
	}
}

// resolve_types_in_or_blocks resolves types in `or { ... }` blocks in `expr_id`.
fn (mut c Cat) resolve_types_in_or_blocks(mut code_ast ast.AST, expr_id ast.ExprId, scope_key ScopeKey) ! {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.CallExpr {
			c.resolve_types_in_or_blocks(mut code_ast, expr.callee, scope_key)!
			for arg_id in expr.args {
				c.resolve_types_in_or_blocks(mut code_ast, arg_id, scope_key)!
			}
			if expr.or_block != ast.c_nothing {
				or_body := code_ast.stmt(expr.or_block)
				if or_body is ast.BlockStmt {
					c.resolve_types_in(mut code_ast, or_body.body, scope_key)!
				}
			}
		}
		ast.PrefixExpr {
			c.resolve_types_in_or_blocks(mut code_ast, expr.right, scope_key)!
		}
		ast.InfixExpr {
			mut rights := [expr.right]
			mut leaf_id := expr.left
			for {
				leaf := code_ast.expr(leaf_id)
				if leaf !is ast.InfixExpr {
					break
				}
				inner := leaf as ast.InfixExpr
				rights << inner.right
				leaf_id = inner.left
			}
			c.resolve_types_in_or_blocks(mut code_ast, leaf_id, scope_key)!
			for i := rights.len - 1; i >= 0; i-- {
				c.resolve_types_in_or_blocks(mut code_ast, rights[i], scope_key)!
			}
		}
		ast.AssignExpr {
			c.resolve_types_in_or_blocks(mut code_ast, expr.left, scope_key)!
			c.resolve_types_in_or_blocks(mut code_ast, expr.right, scope_key)!
		}
		ast.GroupExpr, ast.CastExpr {
			c.resolve_types_in_or_blocks(mut code_ast, expr.expr, scope_key)!
		}
		ast.MemberExpr {
			c.resolve_types_in_or_blocks(mut code_ast, expr.left, scope_key)!
		}
		ast.IndexExpr {
			c.resolve_types_in_or_blocks(mut code_ast, expr.left, scope_key)!
			c.resolve_types_in_or_blocks(mut code_ast, expr.index, scope_key)!
			if expr.or_block != ast.c_nothing {
				or_body := code_ast.stmt(expr.or_block)
				if or_body is ast.BlockStmt {
					c.resolve_types_in(mut code_ast, or_body.body, scope_key)!
				}
			}
		}
		ast.StringInterLitExpr {
			for e in expr.expr_ids {
				c.resolve_types_in_or_blocks(mut code_ast, e, scope_key)!
			}
		}
		ast.ArrayInitExpr {
			for e in expr.exprs {
				c.resolve_types_in_or_blocks(mut code_ast, e, scope_key)!
			}
		}
		ast.UnionOrStructInitExpr {
			for kv in expr.fields {
				c.resolve_types_in_or_blocks(mut code_ast, kv.value, scope_key)!
			}
		}
		ast.IfExpr {
			c.resolve_types_in_or_blocks(mut code_ast, expr.cond, scope_key)!

			c.resolve_types_in_if_expr(mut code_ast, expr, scope_key)! // for locals declared in branch bodies. e.g. `return if ... { x := 1  x }`
		}
		else {}
	}
}

// resolve_types_in_if_expr calls resolve_types_in on `if_expr` (the branch bodies of `if`, `else if` and `else`).
fn (mut c Cat) resolve_types_in_if_expr(mut code_ast ast.AST, if_expr ast.IfExpr, scope_key ScopeKey) ! {
	for branch_id in [if_expr.body, if_expr.else]! {
		if branch_id != ast.c_nothing {
			b := code_ast.stmt(branch_id)
			if b is ast.BlockStmt {
				c.resolve_types_in(mut code_ast, b.body, scope_key)!
			}
		}
	}
	for ei in if_expr.elseif {
		if ei.body != ast.c_nothing {
			b := code_ast.stmt(ei.body)
			if b is ast.BlockStmt {
				c.resolve_types_in(mut code_ast, b.body, scope_key)!
			}
		}
	}
}

// collect_local_var_deps collects dependencies (`deps`) of `IdentExpr`s found in `locals`.
// TODO: maybe move all of the collects for sort_top_level_orders here? So it is not done multiple times?
fn (c &Cat) collect_local_var_deps(code_ast &ast.AST, expr_id ast.ExprId, locals map[string]bool, mut deps []string) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.IdentExpr {
			if expr.value in locals && expr.value !in deps {
				deps << expr.value
			}
		}
		ast.CallExpr {
			c.collect_local_var_deps(code_ast, expr.callee, locals, mut deps)
			for arg in expr.args {
				c.collect_local_var_deps(code_ast, arg, locals, mut deps)
			}
		}
		ast.MemberExpr {
			c.collect_local_var_deps(code_ast, expr.left, locals, mut deps)
		}
		ast.InfixExpr {
			c.collect_local_var_deps(code_ast, expr.left, locals, mut deps)
			c.collect_local_var_deps(code_ast, expr.right, locals, mut deps)
		}
		ast.PrefixExpr {
			c.collect_local_var_deps(code_ast, expr.right, locals, mut deps)
		}
		ast.GroupExpr {
			c.collect_local_var_deps(code_ast, expr.expr, locals, mut deps)
		}
		ast.IndexExpr {
			c.collect_local_var_deps(code_ast, expr.left, locals, mut deps)
			c.collect_local_var_deps(code_ast, expr.index, locals, mut deps)
		}
		ast.CastExpr {
			c.collect_local_var_deps(code_ast, expr.expr, locals, mut deps)
		}
		ast.UnionOrStructInitExpr {
			for kv in expr.fields {
				c.collect_local_var_deps(code_ast, kv.value, locals, mut deps)
			}
		}
		ast.ArrayInitExpr {
			for e in expr.exprs {
				c.collect_local_var_deps(code_ast, e, locals, mut deps)
			}
		}
		ast.AssignExpr {
			c.collect_local_var_deps(code_ast, expr.left, locals, mut deps)
			c.collect_local_var_deps(code_ast, expr.right, locals, mut deps)
		}
		ast.CompTimeExpr {
			c.collect_local_var_deps(code_ast, expr.expr, locals, mut deps)
		}
		else {}
	}
}

fn (mut c Cat) error_type(mut code_ast ast.AST, msg string, error_config w.WErrorConfig) {
	if !code_ast.errors.any(it.text == msg) {
		code_ast.errors << w.make_error(.cat, msg, error_config)
	}
}

// TODO: this method is no doubt a bit stupid for what it is currently used for (20260519)
fn (c &Cat) builtin_array_member_kind(name string, from_key ScopeKey) ?w.MemberKind {
	array_type_opt, array_scope := c.facts.find_type(w.c_builtin_array_ident, ScopeKey.from_id(w.c_global_ident))
	if t := array_type_opt {
		if t is types.Struct {
			if t.has_field(name) {
				return .field
			}
		}
	}
	if array_scope != unsafe { nil } {
		method_scope_id := '${array_scope.name}.${w.c_builtin_array_ident}'
		if scope := c.facts.scopes[method_scope_id] {
			if scope.find(name) != none {
				return .method
			}
		}
	}
	return none
}

// builtin_map_member_kind returns `.field`/`.method` if `name` is a builtin `map` member, `none` otherwise
fn (c &Cat) builtin_map_member_kind(name string, from_key ScopeKey) ?w.MemberKind {
	map_type_opt, map_scope := c.facts.find_type(w.c_builtin_map_ident, ScopeKey.from_id(w.c_global_ident))
	if t := map_type_opt {
		if t is types.Struct {
			if t.has_field(name) {
				return .field
			}
		}
	}
	if map_scope != unsafe { nil } {
		method_scope_id := '${map_scope.name}.${w.c_builtin_map_ident}'
		if scope := c.facts.scopes[method_scope_id] {
			if scope.find(name) != none {
				return .method
			}
		}
	}
	return none
}

// eval_enum_field_int returns an `i64` for the enum-field value expression.
// eval_enum_field_int returns `none` if the expression can not be statically reduced.
fn (c &Cat) eval_enum_field_int(code_ast &ast.AST, body []ast.StmtId, scope_key ScopeKey, field_values map[string]i64, expr_id ast.ExprId) ?i64 {
	v := code_ast.expr(expr_id)
	match v {
		ast.BasicLitExpr {
			if v.kind == .integer {
				return v.value.i64()
			}
		}
		ast.IdentExpr {
			if rv := field_values[v.value] {
				return rv
			}
			for sid in body {
				s := code_ast.stmt(sid)
				if s is ast.DeclStmt && s.ident == v.value && s.value != ast.c_nothing {
					return c.eval_enum_field_int(code_ast, body, scope_key, field_values,
						s.value)
				}
			}
		}
		ast.MemberExpr {
			if access := c.resolve_enum_member_access(code_ast, v, scope_key) {
				of := access.enum_type.get_field(v.ident) or { return none }
				return of.value
			}
		}
		ast.EnumValueExpr {
			if rv := field_values[v.ident] {
				return rv
			}
		}
		ast.InfixExpr {
			l := c.eval_enum_field_int(code_ast, body, scope_key, field_values, v.left) or {
				return none
			}
			r := c.eval_enum_field_int(code_ast, body, scope_key, field_values, v.right) or {
				return none
			}
			match v.operator.kind {
				.plus { return l + r }
				.dash { return l - r }
				.star { return l * r }
				else {}
			}
		}
		ast.PrefixExpr {
			r := c.eval_enum_field_int(code_ast, body, scope_key, field_values, v.right) or {
				return none
			}
			match v.operator.kind {
				.dash { return -r }
				.bit_not { return ~r }
				else {}
			}
		}
		ast.GroupExpr {
			return c.eval_enum_field_int(code_ast, body, scope_key, field_values, v.expr)
		}
		else {}
	}
	return none
}

// upsert_type inserts or updates the registered type for `ident` in `scope_id`.
fn (mut c Cat) upsert_type(scope_id string, ident string, type types.Type) ! {
	mut scope := c.facts.scope(ScopeKey.from_id(scope_id))
	if existing := scope.find(ident) {
		if existing is types.Type {
			if existing.type_name() != type.type_name() {
				return error('cannot redefine "${ident}" in scope "${scope.name}" as ${type.type_name().all_after_last('.')}; already registered as ${existing.type_name().all_after_last('.')}')
			}
		} else {
			return error('cannot upsert "${ident}" in scope "${scope.name}": existing entry is a ${existing.type_name().all_after_last('.')}, not a Type')
		}
		scope.update(ident, type) or {
			return error('error updating type "${ident}" in scope "${scope.name}": ${err.msg()}')
		}
		return
	}
	scope.insert(ident, type) or {
		return error('error inserting type "${ident}" to scope "${scope.name}": ${err.msg()}')
	}
}

// register_for_in_array_vars registers variables of `for <key>, <value> in <array>` statement in loop's (body) scope.
fn (mut c Cat) register_for_in_array_vars(body_scope_id string, stmt ast.ForStmt, elem_type types.Type) {
	if stmt.ident != w.c_ignore_ident {
		c.upsert_var(body_scope_id, stmt.ident, elem_type) or {
			panic('(${@FILE_LINE}) ${err.msg()}')
		}
	}
	// `key_ident` is blank in the no-index form `for x in arr`.
	if stmt.key_ident != '' && stmt.key_ident != w.c_ignore_ident {
		c.upsert_var(body_scope_id, stmt.key_ident, types.primitive(.int).as_type()) or {
			panic('(${@FILE_LINE}) ${err.msg()}')
		}
	}
}

// upsert_var inserts or updates the registered variable `ident` (a `types.Var`) in `scope_id`.
fn (mut c Cat) upsert_var(scope_id string, ident string, type types.Type) ! {
	mut scope := c.facts.scope(ScopeKey.from_id(scope_id))
	if existing := scope.find(ident) {
		if existing !is types.Var {
			return error('cannot upsert var "${ident}" in scope "${scope.name}": existing entry is a ${existing.type_name().all_after_last('.')}, not a Var')
		}
		var := existing as types.Var
		scope.update(ident, types.Var{ ...var, type: type }) or {
			return error('error updating var "${ident}" in scope "${scope.name}": ${err.msg()}')
		}
		return
	}
	scope.insert_var(ident, type) or {
		return error('error inserting var "${ident}" to scope "${scope.name}": ${err.msg()}')
	}
}

// register_ffi_lib_decl inserts a `Var` of type `FFILib` for `x :: $system_library 'libc'` / `$library './path.so'` declarations.
fn (mut c Cat) register_ffi_lib_decl(code_ast ast.AST, stmt ast.DeclStmt, value_expr ast.CompTimeExpr, ffi_type w.FFILibType) ! {
	scope_key := ScopeKey.from_id(stmt.scope_id)
	mut scope := c.facts.scope(scope_key)
	if scope.find(stmt.ident) != none {
		return
	}
	inner_expr := code_ast.expr(value_expr.expr)
	if inner_expr !is ast.BasicLitExpr {
		return error('expected string literal for `\$${value_expr.ident}` library path')
	}
	str_expr := inner_expr as ast.BasicLitExpr
	scope.insert_var(stmt.ident, types.FFILib{
		lib:  str_expr.value
		type: ffi_type
	})!
}

// check_alias_method_shadow returns `true` (and emits an AST error) when registering a method on `receiver_ident` that
// already exists. `has_shadow_attr` is `true` if the method has an `@[shadow]` attribute, which explicitly permits shadowing.
// Examples:
//  - receiver is an `alias` and the wrapped type already has the method.
//  - receiver is a concrete type and some `alias` to it already has the method.
fn (mut c Cat) check_alias_method_shadow(mut code_ast ast.AST, stmt ast.DeclStmt, scope_key ScopeKey, receiver_ident string, has_shadow_attr bool) bool {
	type_opt, type_scope := c.facts.find_type(receiver_ident, scope_key)
	receiver_type := type_opt or { return false }
	if receiver_type is types.Alias {
		unwrapped := types.Type(receiver_type).unwrap_alias()
		wrapped_ident := unwrapped.ident()
		if wrapped_ident == '' {
			return false
		}
		wrapped_scope_id := c.facts.scope_id_of(unwrapped, scope_key) or { return false }
		wrapped_scope := c.facts.find_scope(ScopeKey.from_id(wrapped_scope_id)) or { return false }
		if _ := wrapped_scope.find(stmt.ident) {
			if has_shadow_attr {
				c.mi_add_shadow_method('${type_scope.name}.${receiver_ident}.${stmt.ident}')
				return false
			}
			code_ast.errors << w.make_error(.cat, 'method `${stmt.ident}` on alias `${receiver_ident}` shadows method `${wrapped_ident}.${stmt.ident}`. Shadowing is not allowed',
				pos:     stmt.pos
				details: w.Details{
					text: 'mark the method `@[${w.c_attr_shadow}]` if the shadowing is intended'
				}
			)
			return true
		}
		if has_shadow_attr {
			code_ast.errors << w.make_error(.cat, '`@[${w.c_attr_shadow}]` method `${stmt.ident}` on alias `${receiver_ident}` shadows no `${wrapped_ident}.${stmt.ident}` method',
				pos: stmt.pos
			)
			return true
		}
		return false
	}
	if has_shadow_attr {
		code_ast.errors << w.make_error(.cat, '`@[${w.c_attr_shadow}]` is only allowed on `alias` methods, `${receiver_ident}` is not an alias',
			pos: stmt.pos
		)
		return true
	}
	for _, scope in c.facts.scopes {
		for _, obj in scope.objects {
			if obj !is types.Type {
				continue
			}
			t := obj as types.Type
			if t !is types.Alias {
				continue
			}
			alias_t := t as types.Alias
			if types.Type(alias_t).unwrap_alias().ident() != receiver_ident {
				continue
			}
			alias_method_scope_id := '${scope.name}.${alias_t.ident}'
			if '${alias_method_scope_id}.${stmt.ident}' in c.decls.shadow_methods {
				continue
			}
			alias_method_scope := c.facts.find_scope(ScopeKey.from_id(alias_method_scope_id)) or {
				continue
			}
			if _ := alias_method_scope.find(stmt.ident) {
				code_ast.errors << w.make_error(.cat, 'method `${stmt.ident}` on alias `${alias_t.ident}` shadows method `${receiver_ident}.${stmt.ident}`. Shadowing is not allowed',
					pos:     stmt.pos
					details: w.Details{
						text: 'mark the `${alias_t.ident}.${stmt.ident}` method `@[${w.c_attr_shadow}]` if the shadowing is intended'
					}
				)
				return true
			}
		}
	}
	return false
}

// check_op_method checks signatures and duplicate operator ("overload") methods (for `==`, `!=`, `<`, `<=`, `>`, `>=`).
fn (mut c Cat) check_op_method(mut code_ast ast.AST, stmt ast.DeclStmt, fn_expr ast.FnExpr, target_scope_key ScopeKey, receiver_base_ident string) bool {
	op_key := '${target_scope_key.id()}.${stmt.ident}'
	if first_pos := c.decls.op_method_decls[op_key] {
		if first_pos != stmt.pos {
			c.error_type(mut code_ast, 'duplicate operator method `${stmt.ident}` for `${receiver_base_ident}`',
				pos:     stmt.pos
				details: w.Details{
					text: 'value and reference receivers share one method entry, declare only one `${stmt.ident}` per type'
				}
			)
			return false
		}
	} else {
		c.mi_add_op_method_decl(op_key, stmt.pos)
	}
	receiver_type := fn_expr.params[0].type
	mut sig_ok := fn_expr.params.len == 2 && receiver_type.refs() == 1
	if sig_ok {
		param_type := fn_expr.params[1].type
		sig_ok = param_type.refs() == 1 && param_type.ident(ptr: false) == receiver_type.ident(
			ptr: false
		)
	}
	if sig_ok {
		sig_ok = false
		if rt := fn_expr.return_type.get() {
			if rt is types.Primitive {
				sig_ok = rt.refs == 0 && rt.type == .bool
			}
		}
	}
	if !sig_ok {
		c.error_type(mut code_ast, 'operator method `${stmt.ident}` must be declared as `fn (a &${receiver_base_ident}) ${stmt.ident} (b &${receiver_base_ident}) bool`',
			pos: stmt.pos
		)
		return false
	}
	return true
}

// register_fn_expr registers a single `fn` (or method) declaration's signature.
fn (mut c Cat) register_fn_expr(mut code_ast ast.AST, stmt ast.DeclStmt, fn_expr ast.FnExpr) ! {
	scope_key := ScopeKey.from_id(stmt.scope_id)
	// NOTE: we defer registration if the signature contains an unresolved FixedArray size
	if fn_expr.signature_has_unresolved_fixed_array() {
		return
	}
	// Skip registration on successive calls.
	// the fn type was registered in either the receiver's nested scope (methods) or the parent scope
	receiver_base_ident := if fn_expr.is_method {
		fn_expr.params[0].type.method_receiver_ident()
	} else {
		''
	}
	// NOTE: User methods live at `<scope>.[]Type`. builtin `array` struct methods live at `<scope>.array`.
	if fn_expr.is_method && receiver_base_ident.starts_with('[]') {
		if member_kind := c.builtin_array_member_kind(stmt.ident, scope_key) {
			detail := match stmt.ident {
				w.c_builtin_array_method_push {
					'is used internally for the `arr << val` operator'
				}
				w.c_builtin_array_method_set {
					'is used internally for `arr[i] = val`'
				}
				w.c_builtin_array_method_pop {
					'is used for resolving return types for the array element type'
				}
				w.c_builtin_array_method_clone, w.c_builtin_array_method_slice_view,
				w.c_builtin_array_method_slice_clone {
					"returns receiver's *own* array type (needs CAT support)"
				}
				else {
					''
				}
			}
			c.error_type(mut code_ast, 'method "${stmt.ident}" on `${receiver_base_ident}` shadowing of builtin ${member_kind} `array.${stmt.ident}` is not allowed',
				pos:     stmt.pos
				details: w.Details{
					text: '`array.${stmt.ident}` ${detail}'
				}
			)
			return
		}
	}
	// NOTE: User methods live at `<scope>.#[K]V`. builtin `map` struct methods live at `<scope>.map`.
	if fn_expr.is_method && receiver_base_ident.starts_with('#[') {
		if member_kind := c.builtin_map_member_kind(stmt.ident, scope_key) {
			c.error_type(mut code_ast, 'method "${stmt.ident}" on `${receiver_base_ident}` shadowing of builtin ${member_kind} `map.${stmt.ident}` is not allowed',
				pos: stmt.pos
			)
			return
		}
	}
	target_scope_key := if fn_expr.is_method {
		if receiver_base_ident == '' {
			scope_key
		} else {
			ScopeKey.from_id('${scope_key.id()}.${receiver_base_ident}')
		}
	} else {
		scope_key
	}
	if fn_expr.is_method && stmt.ident in w.c_op_method_idents {
		if !c.check_op_method(mut code_ast, stmt, fn_expr, target_scope_key, receiver_base_ident) {
			return
		}
	}
	if c.facts.scope(target_scope_key).find(stmt.ident) != none {
		return
	}
	if fn_expr.is_method {
		if c.check_alias_method_shadow(mut code_ast, stmt, scope_key, receiver_base_ident,
			fn_expr.attributes.has(w.c_attr_shadow))
		{
			return
		}
	}

	mut ast_params := fn_expr.params.clone()
	for i, p in ast_params {
		ast_params[i].type = c.deferred_to_ref(c.resolve_type(p.type, scope_key), scope_key)
	}
	fn_params := ast_params.type()
	resolved_return := if rt := fn_expr.return_type.get() {
		?types.Type(c.resolve_type(rt, scope_key))
	} else {
		?types.Type(none)
	}

	if fn_params.any(it.type.has_deferred()) {
		return
	}
	if rt := resolved_return {
		if rt.has_deferred() {
			return
		}
	}
	if fn_expr.is_method && ast_params.len > 0 {
		receiver := ast_params[0]
		recv_type := c.facts.resolve_type(receiver.type, scope_key, ptr: false, alias: true)
		if recv_type.is_ref() {
			recv_base := c.facts.resolve_type(recv_type.with_refs(0), scope_key,
				ptr:   false
				alias: true
			)
			if recv_base is types.Enum {
				// TODO: dereference the receiver instead??
				c.error_type(mut code_ast, 'a method on `enum ${recv_base.ident}` can only be receiver by value',
					pos:     receiver.pos
					details: w.Details{
						text: 'use `${receiver.ident} ${recv_base.ident}` instead of `${receiver.ident} ${receiver.type.ident()}`'
					}
				)
			}
		}
	}
	for i, parameter in ast_params {
		if fn_expr.is_method && i == 0 {
			// Exception to a rule: allow struct with `@[params]` as a reference if a receiver
			continue
		}
		unwrapped := c.facts.resolve_type(parameter.type, scope_key, ptr: false, alias: true)
		if !unwrapped.is_ref() {
			continue
		}
		base := c.facts.resolve_type(unwrapped.with_refs(0), scope_key, ptr: false, alias: true)
		if base !is types.Struct {
			continue
		}
		struct_type := base as types.Struct
		decl := c.find_struct_decl(code_ast, struct_type, scope_key) or { continue }
		if decl.attributes.has(w.c_attr_params) {
			c.error_type(mut code_ast, '`@[params]` struct `${struct_type.ident}` must not be passed by reference',
				pos:     parameter.pos
				details: w.Details{
					text: 'use `${parameter.ident} ${struct_type.ident}` instead of `${parameter.ident} ${parameter.type.ident()}`'
				}
			)
		}
	}
	// Patch AST so c.infer_type / comptime_checker see resolved types directly.
	mut patched_fn := fn_expr
	patched_fn.params = ast_params
	patched_fn.return_type = types.opt_type(resolved_return)
	code_ast.set_expr(stmt.value, patched_fn)

	mut fn_foreign := ?types.Foreign(none)
	if foreign := fn_expr.foreign.get() {
		lib_var, _ := c.facts.find_var_or_error(foreign.lib, scope_key) or {
			return error('(${@FILE_LINE}) `\$foreign ${foreign.lib}` for "${stmt.ident}": library not declared via `\$system_library` / `\$library`: ${err.msg()}')
		}
		if lib_var.type !is types.FFILib {
			return error('(${@FILE_LINE}) `\$foreign ${foreign.lib}` for "${stmt.ident}": "${foreign.lib}" is not an FFI library')
		}
		fn_foreign = types.Foreign{
			type:      lib_var.type
			symbol:    foreign.symbol
			is_getter: foreign.is_getter
		}
	}

	fn_type := types.FnType{
		params:      fn_params
		return_type: types.opt_type(resolved_return)
		foreign:     types.opt_foreign(fn_foreign)
	}

	mut target_scope := c.facts.scope(target_scope_key)
	target_scope.insert(stmt.ident, types.Type(fn_type))!

	mut body_scope := c.facts.scope(ScopeKey.from_id(fn_expr.scope_id()))
	if fn_expr.is_method {
		receiver := ast_params[0]
		recv_base := receiver.type.with_refs(0)
		base_tref := if recv_base is types.TRef {
			recv_base
		} else if recv_base is types.Struct && recv_base.scope_id != '' {
			types.TRef{
				scope_id: recv_base.scope_id
				ident:    recv_base.ident
			}
		} else if recv_base is types.Union && recv_base.scope_id != '' {
			types.TRef{
				scope_id: recv_base.scope_id
				ident:    recv_base.ident
			}
		} else {
			types.TRef{
				scope_id: scope_key.id()
				ident:    receiver.type.ident(ptr: false)
			}
		}
		body_scope.insert_var(receiver.ident, if receiver.type is types.Array
			|| receiver.type is types.FixedArray || receiver.type is types.Map {
			types.Type(receiver.type)
		} else {
			types.Type(base_tref).with_refs(receiver.type.refs())
		})!
	}
	for i, parameter in ast_params {
		if fn_expr.is_method && i == 0 {
			continue
		}
		body_scope.insert_var(parameter.ident, parameter.type)!
	}
}

// register_anon_fns_in_expr registers anonymous `fn` literals found in `expr_id` (e.g. `f(fn (a int) { ... })`).
fn (mut c Cat) register_anon_fns_in_expr(mut code_ast ast.AST, expr_id ast.ExprId, scope_key ScopeKey) ! {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.FnExpr {
			body_scope_key := ScopeKey.from_id(expr.scope_id())
			for parameter in expr.params {
				c.upsert_var(body_scope_key.id(), parameter.ident, c.resolve_type(parameter.type,
					scope_key))!
			}
			inner := code_ast.stmt(expr.body)
			if inner is ast.BlockStmt {
				c.resolve_types_in(mut code_ast, inner.body, body_scope_key)!
			}
		}
		ast.CallExpr {
			c.register_anon_fns_in_expr(mut code_ast, expr.callee, scope_key)!
			for arg in expr.args {
				c.register_anon_fns_in_expr(mut code_ast, arg, scope_key)!
			}
		}
		ast.AssignExpr {
			if code_ast.expr(expr.right) is ast.CallExpr {
				c.register_anon_fns_in_expr(mut code_ast, expr.right, scope_key)!
			}
		}
		else {}
	}
}

// refresh_deferred_var refreshes a `Var` that was previously registered as `Deferred`.
// NOTE: An earlier pass may have registered the var *before* an `$import`ed module's types existed
// (e.g. `x :mod.Alias: ...` registered before `mod` is compile time imported)
fn (mut c Cat) refresh_deferred_var(stmt ast.DeclStmt) ! {
	if stmt.type_hint.is_unknown() {
		return
	}
	scope_key := ScopeKey.from_id(stmt.scope_id)
	mut scope := c.facts.scope(scope_key)
	existing := scope.find(stmt.ident) or { return }
	if existing !is types.Var {
		return
	}
	existing_type := (existing as types.Var).type
	// `f :fn (chan int) int: ...` is `sync.Chan.<int>` until baked, `x :[2]mod.T: ...`
	if !existing_type.has_deferred(deferred_only: true) && !existing_type.has_poly_arg_ref() {
		return
	}
	var := c.make_var_from_type_hint(stmt)!
	if var.type.has_deferred(deferred_only: true) || var.type.has_poly_arg_ref() {
		return
	}
	scope.update(stmt.ident, var) or {
		return error('(${@FILE_LINE}) ${@FN} errored while updating type "${stmt.ident}" in scope "${scope.name}": ${err.msg()}')
	}
}

// check_fn_value_redeclaration checks if `stmt` redeclares a value with the same name as `existing`.
fn (mut c Cat) check_fn_value_redeclaration(mut code_ast ast.AST, stmt ast.DeclStmt, existing types.Object) {
	if stmt.value == ast.c_nothing {
		return
	}
	value_expr := code_ast.expr(stmt.value)
	// `x :: fn () {...}` and `x :: $if ... { <fn> }` register as functions themselves
	if value_expr is ast.FnExpr || value_expr is ast.CompTimeExpr {
		return
	}
	if existing !is types.Type {
		return
	}
	if (existing as types.Type) !is types.FnType {
		return
	}
	c.error_type(mut code_ast, 'shadowing of existing function `${stmt.ident}` is not allowed',
		pos:     stmt.pos
		details: w.Details{
			text: 'a function and a value can not share the same name `${stmt.ident}`, rename one of them'
		}
	)
}

// register_decl_var inserts a `Var` for a non-function `DeclStmt` based on inferring the AST.
// Any solvable `Deferred`s are/should be resolved during registering.
fn (mut c Cat) register_decl_var(mut code_ast ast.AST, stmt ast.DeclStmt) ! {
	if stmt.value == ast.c_nothing && !stmt.foreign.present {
		panic('(${@FILE_LINE}) unexpected: `register_decl_var` argument state')
	}
	scope_key := ScopeKey.from_id(stmt.scope_id)
	mut scope := c.facts.scope(scope_key)
	if existing := scope.find(stmt.ident) {
		c.check_fn_value_redeclaration(mut code_ast, stmt, existing)
		return
	}

	if stmt.type_hint is types.Err {
		code_ast.errors << stmt.type_hint.value
		return
	}

	if !stmt.type_hint.is_unknown() {
		var := c.make_var_from_type_hint(stmt)!
		// NOTE: we defer registration of [<const>]T because it resolves later (when the type of <const> is known)
		if var.type.has_deferred(fixed_array_only: true) {
			return
		}
		scope.insert(stmt.ident, var)!
		return
	}

	value_expr := code_ast.expr(stmt.value)
	if value_expr is ast.FnExpr {
		// fn / method declarations register via `register_fn_expr`
		return
	}

	// `x :: $if ... { ... }` of an FnExpr type registers as a Type, not a Var
	if value_expr is ast.CompTimeExpr && value_expr.ident == .if {
		if t := c.infer_type_from_expr(code_ast, scope_key, value_expr) {
			resolved := c.resolve_type(t, scope_key)
			if resolved is types.FnType {
				scope.insert(stmt.ident, types.Type(resolved))!
				return
			}
		}
	}

	inferred := c.infer_type_from_expr(code_ast, scope_key, value_expr) or {
		// error on `p := &Color{}` where `Color` is an enum
		if value_expr is ast.PrefixExpr && value_expr.operator.kind == .amp {
			right := code_ast.expr(value_expr.right)
			if right is ast.UnionOrStructInitExpr {
				msg := '(${@FILE_LINE}) ${err.msg()}'
				if !code_ast.errors.any(it.text == msg) {
					code_ast.errors << w.make_error(.cat, msg, pos: value_expr.pos)
				}
			}
		}
		return
	}

	if inferred.is_nil() {
		// NOTE: Skip "bare" `nil` values with no type hint
		// it is a checker 'declaring a variable `nil` without a type is not allowed' error.
		return
	}

	resolved_inferred := c.resolve_fixed_array_lens_in_type(code_ast, inferred, scope_key)
	final_type := c.deferred_to_ref(resolved_inferred, scope_key).default_type()
	if final_type.has_deferred() {
		// Still has unresolved types, so we skip it
		return
	}
	scope.insert(stmt.ident, types.Var{
		ident: stmt.ident
		type:  final_type
		hints: stmt.hints
	})!

	if value_expr is ast.IdentExpr {
		c.track_top_level_dep(stmt, value_expr)
	}
}

// deferred_to_ref converts `t`, if `t` is `Deferred` into a `TRef`.
fn (c &Cat) deferred_to_ref(t types.Type, from_key ScopeKey) types.Type {
	if t is types.Deferred {
		lookup_key := if t.scope_id != '' { ScopeKey.from_id(t.scope_id) } else { from_key }
		type_opt, scope_def := c.facts.find_type(t.ident, lookup_key,
			module_local:     t.has_module_prefix
			skip_type_scopes: true
			skip_fns:         true
		)
		if type_opt != none {
			return types.TRef{
				scope_id: scope_def.name
				ident:    t.ident
				refs:     t.refs
			}
		}
		return t
	}
	if t is types.Array {
		return types.Array{
			value_type: c.deferred_to_ref(t.value_type, from_key)
			refs:       t.refs
		}
	}
	if t is types.FixedArray {
		return types.FixedArray{
			...t
			value_type: c.deferred_to_ref(t.value_type, from_key)
		}
	}
	if t is types.Map {
		return types.Map{
			key_type:   c.deferred_to_ref(t.key_type, from_key)
			value_type: c.deferred_to_ref(t.value_type, from_key)
			refs:       t.refs
		}
	}
	return t
}

// make_var_from_type_hint returns `Var{ident, type, ?foreign}` for a `x :T: ...` declaration.
fn (c &Cat) make_var_from_type_hint(stmt ast.DeclStmt) !types.Var {
	scope_key := ScopeKey.from_id(stmt.scope_id)
	mut var := types.Var{
		ident: stmt.ident
		type:  c.resolve_type(stmt.type_hint, scope_key)
		hints: stmt.hints
	}
	if foreign := stmt.foreign.get() {
		lib_var, _ := c.facts.find_var_or_error(foreign.lib, scope_key) or {
			return error('(${@FILE_LINE}) `\$foreign ${foreign.lib}` for "${stmt.ident}": library not declared via `\$system_library` / `\$library`: ${err.msg()}')
		}
		if lib_var.type !is types.FFILib {
			return error('(${@FILE_LINE}) `\$foreign ${foreign.lib}` for "${stmt.ident}": "${foreign.lib}" is not an FFI library')
		}
		if foreign.is_getter {
			if var.type.is_ref() {
				return error('(${@FILE_LINE}) `\$foreign ${foreign.lib} fn \'${foreign.symbol}\'` for "${stmt.ident}": getter vars must be a non-reference primitive type, got "${var.type.ident()}"')
			}
			if var.type !is types.Primitive {
				return error('(${@FILE_LINE}) `\$foreign ${foreign.lib} fn \'${foreign.symbol}\'` for "${stmt.ident}": getter vars must be a primitive type (int, u32, f64, ...), got "${var.type.ident()}"')
			}
		}
		var.foreign = types.opt_foreign(types.Foreign{
			type:      lib_var.type
			symbol:    foreign.symbol
			is_getter: foreign.is_getter
		})
	}
	return var
}

// track_top_level_dep tracks top level ident dependencies.
// NOTE: Should only be used for top-level declarations
fn (mut c Cat) track_top_level_dep(stmt ast.DeclStmt, value_expr ast.IdentExpr) {
	_, obj_scope := c.facts.find_object(value_expr.value, ScopeKey.from_id(stmt.scope_id))
	if obj_scope == unsafe { nil } {
		return
	}
	c.facts.solver.add_once('${stmt.scope_id}.${stmt.ident}', [
		'${obj_scope.name}.${value_expr.value}',
	])
}

fn (mut c Cat) collect_decl_deps_stmt(code_ast &ast.AST, stmt_id ast.StmtId, caller_fqi string, decl_scope string) {
	if stmt_id == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	match stmt {
		ast.BlockStmt {
			for s in stmt.body {
				c.collect_decl_deps_stmt(code_ast, s, caller_fqi, decl_scope)
			}
		}
		ast.ExprStmt {
			c.collect_decl_deps_expr(code_ast, stmt.expr, caller_fqi, decl_scope)
		}
		ast.DeclStmt {
			c.collect_decl_deps_type(code_ast, stmt.type_hint, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, stmt.value, caller_fqi, decl_scope)
			c.dep_locals[stmt.ident] = true
		}
		ast.AssertStmt {
			c.collect_decl_deps_expr(code_ast, stmt.expr, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, stmt.message, caller_fqi, decl_scope)
		}
		ast.PrintStmt {
			c.collect_decl_deps_expr(code_ast, stmt.expr, caller_fqi, decl_scope)
		}
		ast.ForStmt {
			c.collect_decl_deps_stmt(code_ast, stmt.init, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, stmt.cond, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, stmt.incr, caller_fqi, decl_scope)
			c.collect_decl_deps_stmt(code_ast, stmt.body, caller_fqi, decl_scope)
		}
		ast.ReturnStmt {
			c.collect_decl_deps_expr(code_ast, stmt.expr, caller_fqi, decl_scope)
		}
		ast.ContextPushStmt {
			c.collect_decl_deps_stmt(code_ast, stmt.body, caller_fqi, decl_scope)
		}
		ast.DeferStmt {
			c.collect_decl_deps_stmt(code_ast, stmt.body, caller_fqi, decl_scope)
		}
		ast.CompTimeStmt {
			c.collect_decl_deps_stmt(code_ast, stmt.stmt, caller_fqi, decl_scope)
		}
		else {}
	}
}

// collect_decl_deps_type collects the type `t` of dependencies of `caller_fqi`.
fn (mut c Cat) collect_decl_deps_type(code_ast &ast.AST, t types.Type, caller_fqi string, decl_scope string) {
	mut refs := ReachRefs{}
	comptime_reach_type(code_ast, t, mut refs)
	for ident, _ in refs.idents {
		type_fqi := '${decl_scope}.${ident}'
		if type_fqi != caller_fqi {
			c.facts.solver.add_once(caller_fqi, [type_fqi])
		}
	}
}

fn (mut c Cat) collect_decl_deps_expr(code_ast &ast.AST, expr_id ast.ExprId, caller_fqi string, decl_scope string) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.IdentExpr {
			if expr.value in c.dep_locals {
				return
			}
			callee_fqi := '${decl_scope}.${expr.value}'
			if callee_fqi != caller_fqi {
				c.facts.solver.add_once(caller_fqi, [callee_fqi])
			}
		}
		ast.CallExpr {
			callee := code_ast.expr(expr.callee)
			if callee is ast.IdentExpr {
				if callee.value !in c.dep_locals {
					callee_fqi := '${decl_scope}.${callee.value}'
					if callee_fqi != caller_fqi {
						c.facts.solver.add_once(caller_fqi, [callee_fqi])
					}
				}
			} else {
				c.collect_decl_deps_expr(code_ast, expr.callee, caller_fqi, decl_scope)
			}
			for arg in expr.args {
				c.collect_decl_deps_expr(code_ast, arg, caller_fqi, decl_scope)
			}
		}
		ast.InfixExpr {
			c.collect_decl_deps_expr(code_ast, expr.left, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, expr.right, caller_fqi, decl_scope)
		}
		ast.PrefixExpr {
			c.collect_decl_deps_expr(code_ast, expr.right, caller_fqi, decl_scope)
		}
		ast.AssignExpr {
			c.collect_decl_deps_expr(code_ast, expr.left, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, expr.right, caller_fqi, decl_scope)
		}
		ast.GroupExpr {
			c.collect_decl_deps_expr(code_ast, expr.expr, caller_fqi, decl_scope)
		}
		ast.IndexExpr {
			c.collect_decl_deps_expr(code_ast, expr.left, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, expr.index, caller_fqi, decl_scope)
		}
		ast.MemberExpr {
			c.collect_decl_deps_expr(code_ast, expr.left, caller_fqi, decl_scope)
		}
		ast.CastExpr {
			c.collect_decl_deps_expr(code_ast, expr.expr, caller_fqi, decl_scope)
		}
		ast.UnionOrStructInitExpr {
			type_fqi := '${decl_scope}.${expr.type_ident}'
			if type_fqi != caller_fqi {
				c.facts.solver.add_once(caller_fqi, [type_fqi])
			}
			for kv in expr.fields {
				c.collect_decl_deps_expr(code_ast, kv.value, caller_fqi, decl_scope)
			}
		}
		ast.ArrayInitExpr {
			c.collect_decl_deps_type(code_ast, expr.type, caller_fqi, decl_scope)
			for e in expr.exprs {
				c.collect_decl_deps_expr(code_ast, e, caller_fqi, decl_scope)
			}
			c.collect_decl_deps_expr(code_ast, expr.init, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, expr.cap, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, expr.len, caller_fqi, decl_scope)
			c.collect_decl_deps_expr(code_ast, expr.allocator, caller_fqi, decl_scope)
		}
		ast.MapInitExpr {
			c.collect_decl_deps_type(code_ast, expr.key_type, caller_fqi, decl_scope)
			c.collect_decl_deps_type(code_ast, expr.value_type, caller_fqi, decl_scope)
			for kv in expr.kv_exprs {
				c.collect_decl_deps_expr(code_ast, kv.key, caller_fqi, decl_scope)
				c.collect_decl_deps_expr(code_ast, kv.value, caller_fqi, decl_scope)
			}
			c.collect_decl_deps_expr(code_ast, expr.allocator, caller_fqi, decl_scope)
		}
		ast.IfExpr {
			c.collect_decl_deps_expr(code_ast, expr.cond, caller_fqi, decl_scope)
			c.collect_decl_deps_stmt(code_ast, expr.body, caller_fqi, decl_scope)
			for ei in expr.elseif {
				c.collect_decl_deps_expr(code_ast, ei.cond, caller_fqi, decl_scope)
				c.collect_decl_deps_stmt(code_ast, ei.body, caller_fqi, decl_scope)
			}
			c.collect_decl_deps_stmt(code_ast, expr.else, caller_fqi, decl_scope)
		}
		ast.CompTimeExpr {
			c.collect_decl_deps_expr(code_ast, expr.expr, caller_fqi, decl_scope)
		}
		ast.StringInterLitExpr {
			for e in expr.expr_ids {
				c.collect_decl_deps_expr(code_ast, e, caller_fqi, decl_scope)
			}
			c.collect_decl_deps_expr(code_ast, expr.at_expr, caller_fqi, decl_scope)
		}
		ast.FnExpr {
			for parameter in expr.params {
				c.dep_locals[parameter.ident] = true
			}
			c.collect_decl_deps_stmt(code_ast, expr.body, caller_fqi, decl_scope)
		}
		else {}
	}
}

// infer_array_elem_type returns the element type of an array literal `expr`.
// Empty arrays use `expr.type` (typically unknown).
fn (mut c Cat) infer_array_elem_type(mut code_ast ast.AST, expr ast.ArrayInitExpr, scope_key ScopeKey) types.Type {
	if expr.exprs.len == 0 || !expr.type.is_unknown() {
		elem := c.facts.resolve_type(c.resolve_type(expr.type, scope_key), scope_key, ptr: false)
		if d := elem.first_deferred(ignore_poly_args: true) {
			if !c.rewrite.is_comptime_compile {
				c.error_type(mut code_ast, 'unknown array element type `${d.ident}`',
					pos: expr.pos
				)
			}
			return types.c_type_unknown
		}
		return elem
	}
	first := code_ast.expr(expr.exprs[0])
	if first is ast.PrefixExpr && first.operator.kind == .amp {
		code_ast.errors << w.make_error(.cat, '`&Type{}` is not allowed inside array literals; declare a variable first: `p := &Type{}`, then use `[p, ...]`',
			pos: expr.pos
		)
		return types.c_type_unknown
	}
	inferred := c.infer_type_from_expr(code_ast, scope_key, first) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: expr.pos)
		return types.c_type_unknown
	}
	elem := c.resolve_type(inferred, scope_key).default_type()
	if d := elem.first_deferred(ignore_poly_args: true) {
		if !c.rewrite.is_comptime_compile {
			c.error_type(mut code_ast, 'unknown array element type `${d.ident}`', pos: expr.pos)
		}
		return types.c_type_unknown
	}
	return elem
}

// inject_method_receivers walks the AST and, for `obj.method(args)` calls, inserts `obj` as the first argument.
// Also normalizes `UnionOrStructInitExpr.is_union` from registered facts.
pub fn (mut c Cat) inject_method_receivers(mut code_ast ast.AST, body []ast.StmtId) {
	// OPTIMIZE: the faster this method can go the better... it is called in many places...
	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.DeclStmt {
				value := code_ast.expr(stmt.value)
				if value is ast.FnExpr {
					inner := code_ast.stmt(value.body)
					if inner is ast.BlockStmt {
						c.inject_method_receivers(mut code_ast, inner.body)
					}
				}
				c.inject_method_receivers_in_expr(mut code_ast, stmt.value)
			}
			ast.BlockStmt {
				c.inject_method_receivers(mut code_ast, stmt.body)
			}
			ast.ExprStmt {
				c.inject_method_receivers_in_expr(mut code_ast, stmt.expr)
			}
			ast.ReturnStmt {
				if stmt.expr != ast.c_nothing {
					c.inject_method_receivers_in_expr(mut code_ast, stmt.expr)
				}
			}
			ast.AssertStmt {
				c.inject_method_receivers_in_expr(mut code_ast, stmt.expr)
				c.inject_method_receivers_in_expr(mut code_ast, stmt.message)
			}
			ast.PrintStmt {
				c.inject_method_receivers_in_expr(mut code_ast, stmt.expr)
			}
			ast.ForStmt {
				if stmt.init != ast.c_nothing {
					c.inject_method_receivers(mut code_ast, [stmt.init])
				}
				c.inject_method_receivers(mut code_ast, stmt.prelude)
				if stmt.cond != ast.c_nothing {
					c.inject_method_receivers_in_expr(mut code_ast, stmt.cond)
				}
				if stmt.incr != ast.c_nothing {
					c.inject_method_receivers_in_expr(mut code_ast, stmt.incr)
				}
				inner := code_ast.stmt(stmt.body)
				if inner is ast.BlockStmt {
					c.inject_method_receivers(mut code_ast, inner.body)
				}
			}
			ast.ContextPushStmt {
				inner := code_ast.stmt(stmt.body)
				if inner is ast.BlockStmt {
					c.inject_method_receivers(mut code_ast, inner.body)
				}
			}
			ast.DeferStmt {
				inner := code_ast.stmt(stmt.body)
				if inner is ast.BlockStmt {
					c.inject_method_receivers(mut code_ast, inner.body)
				}
			}
			else {}
		}
	}
}

fn (mut c Cat) inject_method_receivers_in_expr(mut code_ast ast.AST, expr_id ast.ExprId) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.CallExpr {
			c.inject_method_receivers_in_expr(mut code_ast, expr.callee)
			for arg_id in expr.args {
				c.inject_method_receivers_in_expr(mut code_ast, arg_id)
			}
			if expr.or_block != ast.c_nothing {
				or_body := code_ast.stmt(expr.or_block)
				if or_body is ast.BlockStmt {
					c.inject_method_receivers(mut code_ast, or_body.body)
				}
			}
			callee := code_ast.expr(expr.callee)
			if callee is ast.MemberExpr {
				if expr.is_receiver_injected || (expr.args.len > 0 && expr.args[0] == callee.left) {
					// Idempotency. Skip if the receiver is already in args[0]
				} else if c.is_method_call(code_ast, expr.scope_id, callee) {
					mut new_args := []ast.ExprId{cap: expr.args.len + 1}
					new_args << callee.left
					new_args << expr.args
					code_ast.set_expr(expr_id, ast.CallExpr{
						...expr
						args:                 new_args
						is_receiver_injected: true
					})
				}
			}
			c.bind_variadic_call(mut code_ast, expr_id)
			c.desugar_trailing_struct_syntax(mut code_ast, expr_id)
		}
		ast.MemberExpr {
			c.inject_method_receivers_in_expr(mut code_ast, expr.left)
		}
		ast.FnExpr {
			body_stmt := code_ast.stmt(expr.body)
			if body_stmt is ast.BlockStmt {
				c.inject_method_receivers(mut code_ast, body_stmt.body)
			}
		}
		ast.IndexExpr {
			c.inject_method_receivers_in_expr(mut code_ast, expr.left)
			c.inject_method_receivers_in_expr(mut code_ast, expr.index)
			if expr.or_block != ast.c_nothing {
				or_body := code_ast.stmt(expr.or_block)
				if or_body is ast.BlockStmt {
					c.inject_method_receivers(mut code_ast, or_body.body)
				}
			}
		}
		ast.UnionOrStructInitExpr {
			if expr.type_ident == w.c_deferred_struct_type_ident {
				// Handle deferred trailing struct params (resolved by `desugar_trailing_struct_syntax`)
				for kv in expr.fields {
					c.inject_method_receivers_in_expr(mut code_ast, kv.value)
				}
				return
			}
			// Parser can't tell `Foo{...}` apart for struct vs union without facts.
			if !expr.is_union {
				key := ScopeKey.from_id(code_ast.scope_id)
				type_opt, _ := c.facts.find_type(expr.type_ident, key)
				if t := type_opt {
					if t is types.Union {
						mut patched := expr
						patched.is_union = true
						code_ast.set_expr(expr_id, patched)
					}
				}
			}
			for kv in expr.fields {
				c.inject_method_receivers_in_expr(mut code_ast, kv.value)
			}
		}
		ast.InfixExpr {
			c.inject_method_receivers_in_expr(mut code_ast, expr.left)
			c.inject_method_receivers_in_expr(mut code_ast, expr.right)
		}
		ast.PrefixExpr {
			c.inject_method_receivers_in_expr(mut code_ast, expr.right)
		}
		ast.AssignExpr {
			c.inject_method_receivers_in_expr(mut code_ast, expr.left)
			c.inject_method_receivers_in_expr(mut code_ast, expr.right)
		}
		ast.GroupExpr {
			c.inject_method_receivers_in_expr(mut code_ast, expr.expr)
		}
		ast.CastExpr {
			c.inject_method_receivers_in_expr(mut code_ast, expr.expr)
		}
		ast.StringInterLitExpr {
			for e in expr.expr_ids {
				c.inject_method_receivers_in_expr(mut code_ast, e)
			}
			if expr.at_expr != ast.c_nothing {
				c.inject_method_receivers_in_expr(mut code_ast, expr.at_expr)
			}
		}
		ast.ArrayInitExpr {
			for e in expr.exprs {
				c.inject_method_receivers_in_expr(mut code_ast, e)
			}
			if expr.init != ast.c_nothing {
				c.inject_method_receivers_in_expr(mut code_ast, expr.init)
			}
			if expr.cap != ast.c_nothing {
				c.inject_method_receivers_in_expr(mut code_ast, expr.cap)
			}
			if expr.len != ast.c_nothing {
				c.inject_method_receivers_in_expr(mut code_ast, expr.len)
			}
			if expr.allocator != ast.c_nothing {
				c.inject_method_receivers_in_expr(mut code_ast, expr.allocator)
			}
		}
		ast.MapInitExpr {
			for kv in expr.kv_exprs {
				c.inject_method_receivers_in_expr(mut code_ast, kv.key)
				c.inject_method_receivers_in_expr(mut code_ast, kv.value)
			}
			if expr.allocator != ast.c_nothing {
				c.inject_method_receivers_in_expr(mut code_ast, expr.allocator)
			}
		}
		ast.IfExpr {
			if expr.match_expr != ast.c_nothing {
				c.inject_method_receivers_in_expr(mut code_ast, expr.match_expr)
			}
			c.inject_method_receivers_in_expr(mut code_ast, expr.cond)
			body_stmt := code_ast.stmt(expr.body)
			if body_stmt is ast.BlockStmt {
				c.inject_method_receivers(mut code_ast, body_stmt.body)
			}
			for ei in expr.elseif {
				c.inject_method_receivers_in_expr(mut code_ast, ei.cond)
				ei_body := code_ast.stmt(ei.body)
				if ei_body is ast.BlockStmt {
					c.inject_method_receivers(mut code_ast, ei_body.body)
				}
			}
			if expr.else != ast.c_nothing {
				else_body := code_ast.stmt(expr.else)
				if else_body is ast.BlockStmt {
					c.inject_method_receivers(mut code_ast, else_body.body)
				}
			}
		}
		else {}
	}
}

// find_struct_decl returns the `UnionOrStructDeclStmt` declaring `s`.
fn (c &Cat) find_struct_decl(code_ast &ast.AST, s types.Struct, from_key ScopeKey) ?ast.UnionOrStructDeclStmt {
	defining := c.facts.scope_id_of(s, from_key) or { return none }
	scope_id := defining.all_before_last('.')
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		if stmt is ast.UnionOrStructDeclStmt && stmt.ident == s.ident && stmt.scope_id == scope_id {
			return stmt
		}
	}
	for _, mod_ast in c.facts.modules {
		if mod_ast.scope_id == code_ast.scope_id {
			// Skip self
			continue
		}
		for stmt_id in mod_ast.body {
			stmt := mod_ast.stmt(stmt_id)
			if stmt is ast.UnionOrStructDeclStmt && stmt.ident == s.ident
				&& stmt.scope_id == scope_id {
				return stmt
			}
		}
	}
	return none
}

// resolve_call_fn_type returns the resolved `FnType` of `call`'s callee or `none`.
fn (c &Cat) resolve_call_fn_type(code_ast &ast.AST, call ast.CallExpr) ?types.FnType {
	callee := code_ast.expr(call.callee)
	key := ScopeKey.from_id(call.scope_id)
	match callee {
		ast.IdentExpr {
			t_opt, _ := c.facts.find_type(callee.value, key, skip_type_scopes: true)
			if t := t_opt {
				ft := t.unwrap_alias()
				if ft is types.FnType {
					return ft
				}
			}
			return c.find_poly_template_fn_type(callee.value, key)
		}
		ast.MemberExpr {
			left := code_ast.expr(callee.left)
			if left is ast.IdentExpr && c.facts.is_module_ident(left.value, key) {
				mut mod_scope_id := '${w.c_global_ident}.${left.value}'
				if module_ast := c.facts.module_ast_of(left.value, key) {
					mod_scope_id = module_ast.scope_id
				}
				t_opt, _ := c.facts.find_type(callee.ident, ScopeKey.from_id(mod_scope_id))
				if t := t_opt {
					ft := t.unwrap_alias()
					if ft is types.FnType {
						return ft
					}
				}
				return c.find_poly_template_fn_type(callee.ident, ScopeKey.from_id(mod_scope_id))
			}
			// `resolve_access` may already have resolved the method (skip inferring again the receiver)
			if access := c.facts.access_table.access_of(code_ast.scope_id, call.callee) {
				if access.kind == .method && access.method_scope_id != '' {
					ms := access.method_scope_id
					dot := ms.last_index_u8(`.`)
					if dot > 0 {
						// NOTE: allocation free view...
						ms_scope := unsafe { ms.substr_unsafe(0, dot) }
						if scope := c.facts.scopes[ms_scope] {
							if obj := scope.find(callee.ident) {
								if obj is types.Type {
									ft := obj.unwrap_alias()
									if ft is types.FnType {
										return ft
									}
								}
							}
						}
					}
				}
			}
			if ft := c.resolve_method_fn_type(code_ast, call.scope_id, callee) {
				return ft
			}
			// fn pointer field (`s.f(...)`)
			field_type := c.infer_type_from_expr(code_ast, key, callee) or { return none }
			ft := c.facts.resolve_type(field_type, key, alias: true)
			if ft is types.FnType {
				return ft
			}
			return none
		}
		ast.FnExpr {
			// `fn (a int) { ... }(1)`
			return callee.type()
		}
		else {
			return none
		}
	}
}

// find_poly_template_fn_type returns `ident` signature as `FnType` of `$T` fn template.
fn (c &Cat) find_poly_template_fn_type(ident string, key ScopeKey) ?types.FnType {
	mut k := key
	for {
		probe := '${k.id()}.${ident}'
		if tmpl := c.decls.poly_templates[probe] {
			return c.poly_template_fn_type(tmpl)
		}
		if k.components() == 0 {
			break
		}
		k.pop()
	}
	return none
}

// poly_template_fn_type returns the `FnType` of `tmpl`'s fn declaration signature.
fn (c &Cat) poly_template_fn_type(tmpl PolyTemplate) ?types.FnType {
	decl_any := tmpl.src.stmt(tmpl.decl_id)
	if decl_any !is ast.DeclStmt {
		return none
	}
	decl := decl_any as ast.DeclStmt
	fn_any := tmpl.src.expr(decl.value)
	if fn_any !is ast.FnExpr {
		return none
	}
	fn_e := fn_any as ast.FnExpr
	mut params := fn_e.params.type()
	for i, p in params {
		pt := p.type
		if pt is types.Deferred && pt.poly_args.len == 0 && !pt.has_module_prefix {
			params[i] = types.Parameter{
				...p
				type: types.Type(types.TRef{
					scope_id: pt.scope_id
					ident:    pt.ident
					refs:     pt.refs
				})
			}
		}
	}
	return types.FnType{
		params:      params
		return_type: fn_e.return_type
	}
}

// check_variadic_readonly checks for mutation of any variadic parameter.
fn (mut c Cat) check_variadic_readonly(mut code_ast ast.AST) {
	mut scopes := []string{}
	mut names := []string{}
	for i in 1 .. code_ast.exprs.len {
		e := code_ast.exprs[i]
		if e is ast.FnExpr {
			for p in e.params {
				if p.is_variadic {
					scopes << e.scope_id()
					names << p.ident
				}
			}
		}
	}
	if names.len == 0 {
		return
	}
	for i in 1 .. code_ast.exprs.len {
		e := code_ast.exprs[i]
		match e {
			ast.InfixExpr {
				if e.operator.kind == .left_shift {
					left := code_ast.expr(e.left)
					if left is ast.IdentExpr && c.ident_is_variadic(left, scopes, names) {
						c.error_type(mut code_ast, 'cannot `<<` (push) to variadic parameter `${left.value}`, variadics are immutable',
							pos: e.pos
						)
					}
				}
			}
			ast.CallExpr {
				callee := code_ast.expr(e.callee)
				if callee is ast.MemberExpr && callee.ident in ['push', 'pop', 'insert', 'delete'] {
					recv := code_ast.expr(callee.left)
					if recv is ast.IdentExpr && c.ident_is_variadic(recv, scopes, names) {
						c.error_type(mut code_ast, 'cannot call `${callee.ident}()` on variadic parameter `${recv.value}`, variadics are immutable',
							pos: e.pos
						)
					}
				}
			}
			ast.AssignExpr {
				left := code_ast.expr(e.left)
				if left is ast.IndexExpr {
					base := code_ast.expr(left.left)
					if base is ast.IdentExpr && c.ident_is_variadic(base, scopes, names) {
						c.error_type(mut code_ast, 'cannot assign to an element of variadic parameter `${base.value}`, variadics are immutable',
							pos: e.pos
						)
					}
				}
			}
			else {}
		}
	}
}

// ident_is_variadic returns `true` when `id` is a variadic parameter (declared in enclosing scope).
fn (c &Cat) ident_is_variadic(id ast.IdentExpr, scopes []string, names []string) bool {
	for i in 0 .. names.len {
		if id.value == names[i]
			&& (id.scope_id == scopes[i] || id.scope_id.starts_with(scopes[i] + '.')) {
			return true
		}
	}
	return false
}

fn (mut c Cat) check_module_const_readonly(mod_ast &ast.AST, mod_alias string) {
	if mod_alias in c.const_checked_modules {
		return
	}
	c.const_checked_modules[mod_alias] = true
	c.check_const_readonly(mod_ast, mut c.const_errors)
}

// check_const_readonly checks that constants are not mutated.
fn (mut c Cat) check_const_readonly(code_ast &ast.AST, mut errors []w.WError) {
	for i in 1 .. code_ast.exprs.len {
		e := code_ast.exprs[i]
		mut modified := ast.c_nothing
		match e {
			ast.AssignExpr {
				left := code_ast.expr(e.left)
				if left is ast.IndexExpr || left is ast.MemberExpr {
					modified = e.left
				} else if left is ast.IdentExpr {
					if ident := c.const_root(code_ast, e.left) {
						errors << w.make_error(.cat, 'cannot assign to constant `${ident}` (declared with `::`)',
							pos: e.pos
						)
					}
				}
			}
			ast.InfixExpr {
				if e.operator.kind == .left_shift && c.is_array_or_map_expr(code_ast, e.left) {
					modified = e.left
				}
			}
			ast.CallExpr {
				callee := code_ast.expr(e.callee)
				if callee is ast.MemberExpr && callee.ident in w.c_const_mutating_methods
					&& c.is_array_or_map_expr(code_ast, callee.left) {
					modified = callee.left
				}
			}
			else {}
		}
		if modified == ast.c_nothing {
			continue
		}
		if ident := c.const_root(code_ast, modified) {
			if ident.starts_with(c_tmp_comptime_for_view_prefix) {
				errors << w.make_error(.cat, 'cannot modify `attributes` in `\$for`, it is read-only',
					pos: e.pos
				)
				continue
			}
			errors << w.make_error(.cat, 'cannot modify constant `${ident}` (declared with `::`)',
				pos: e.pos
			)
		}
	}
}

// is_array_or_map_expr returns `true` if `id` is an `array` or `map` value.
fn (c &Cat) is_array_or_map_expr(code_ast &ast.AST, id ast.ExprId) bool {
	scope_id := c.expr_scope_id(code_ast, id) or { return false }
	key := ScopeKey.from_id(scope_id)
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(id)) or { return false }
	r := c.facts.resolve_type(t, key, alias: true)
	return !r.is_ref() && (r is types.Array || r is types.Map)
}

// const_root returns the `string` name of the `::` "root" constant that `id` is part of, if in a chain.
fn (c &Cat) const_root(code_ast &ast.AST, id ast.ExprId) ?string {
	e := code_ast.expr(id)
	match e {
		ast.IdentExpr {
			var_opt, _ := c.facts.find_var(e.value, ScopeKey.from_id(e.scope_id))
			v := var_opt or { return none }
			if v.hints.has(.const) && !v.foreign.present {
				return e.value
			}
		}
		ast.IndexExpr {
			return c.const_root(code_ast, e.left)
		}
		ast.MemberExpr {
			left := code_ast.expr(e.left)
			if left is ast.IdentExpr {
				if module_ast := c.facts.module_ast_of(left.value, ScopeKey.from_id(e.scope_id)) {
					var_opt, scope := c.facts.find_var(e.ident, ScopeKey.from_id(module_ast.scope_id))
					v := var_opt or { return none }
					if scope.name == module_ast.scope_id && v.hints.has(.const)
						&& !v.foreign.present {
						return '${left.value}.${e.ident}'
					}
					return none
				}
			}
			return c.const_root(code_ast, e.left)
		}
		else {}
	}
	return none
}

// is_optional_trailing_param returns `true` if a trailing param is optional / handled later.
fn (c &Cat) is_optional_trailing_param(code_ast &ast.AST, ptype types.Type, key ScopeKey) bool {
	resolved := c.facts.resolve_type(ptype, key, ptr: false, alias: true).default_type()
	if resolved is types.Struct {
		if decl := c.find_struct_decl(code_ast, resolved, key) {
			return decl.attributes.has(w.c_attr_params)
		}
	}
	return false
}

// arg_fills_trailing_param returns `true` if `arg` is an argument to a trailing param `ptype`.
fn (c &Cat) arg_fills_trailing_param(code_ast &ast.AST, arg ast.ExprId, ptype types.Type, key ScopeKey) bool {
	if code_ast.expr(arg) is ast.UnionOrStructInitExpr {
		return true
	}
	at := c.infer_type_from_expr(code_ast, key, code_ast.expr(arg)) or { return false }
	return at.unwrap_alias().ident(ptr: false) == ptype.unwrap_alias().ident(ptr: false)
}

// bind_variadic_call collects the "middle" arguments of a call to a function with a variadic param into a fixed-size array
// So signature `fn f(rest ...int)` call `f(a, b, c)` becomes `f([3]int{a, b, c})`
fn (mut c Cat) bind_variadic_call(mut code_ast ast.AST, expr_id ast.ExprId) {
	call_expr := code_ast.expr(expr_id)
	if call_expr !is ast.CallExpr {
		return
	}
	call := call_expr as ast.CallExpr
	fn_type := c.resolve_call_fn_type(code_ast, call) or { return }
	mut vi := -1
	for i, p in fn_type.params {
		if p.is_variadic {
			vi = i
			break
		}
	}
	if vi < 0 {
		return
	}
	leading := vi
	if call.args.len > leading {
		// Idempotency
		slot := code_ast.expr(call.args[leading])
		if slot is ast.ArrayInitExpr && slot.is_fixed {
			return
		}
	}

	key := ScopeKey.from_id(call.scope_id)
	mut trailing := 0
	mut remaining := call.args.len - leading
	for pi := fn_type.params.len - 1; pi > vi; pi-- {
		if remaining <= 0 {
			break
		}
		ptype := fn_type.params[pi].type
		if c.is_optional_trailing_param(code_ast, ptype, key)
			&& !c.arg_fills_trailing_param(code_ast, call.args[leading + remaining - 1], ptype, key) {
			continue // omitted optional param
		}
		trailing++
		remaining--
	}
	if call.args.len < leading + trailing {
		// Too few arguments, let checker handle it
		return
	}
	vararg_count := call.args.len - leading - trailing
	elem_type := match fn_type.params[vi].type {
		types.Array { fn_type.params[vi].type.value_type }
		types.FixedArray { fn_type.params[vi].type.value_type }
		else { fn_type.params[vi].type }
	}
	mut middle := []ast.ExprId{cap: vararg_count}
	for i in leading .. leading + vararg_count {
		middle << call.args[i]
	}
	arr_id := code_ast.make_expr(ast.ArrayInitExpr{
		pos:      call.pos
		is_fixed: true
		exprs:    middle
		type:     types.FixedArray{
			value_type: elem_type
			len:        vararg_count
		}
	})
	mut new_args := []ast.ExprId{cap: leading + 1 + trailing}
	for i in 0 .. leading {
		new_args << call.args[i]
	}
	new_args << arr_id
	for i in leading + vararg_count .. call.args.len {
		new_args << call.args[i]
	}
	code_ast.set_expr(expr_id, ast.CallExpr{
		...call
		args: new_args
	})
}

// desugar_trailing_struct_syntax desugars `f(positional, key: v)` and `f()` when the *last* fn param is a `struct`.
fn (mut c Cat) desugar_trailing_struct_syntax(mut code_ast ast.AST, expr_id ast.ExprId) {
	call_expr := code_ast.expr(expr_id)
	if call_expr !is ast.CallExpr {
		return
	}
	call := call_expr as ast.CallExpr
	mut user_named := false
	if call.args.len > 0 {
		last := code_ast.expr(call.args.last())
		if last is ast.UnionOrStructInitExpr && last.type_ident == w.c_deferred_struct_type_ident {
			user_named = true
		}
	}
	fn_type := c.resolve_call_fn_type(code_ast, call) or {
		if user_named {
			c.make_named_args_error(mut code_ast, call.pos, 'callee is not a resolvable function')
		}
		return
	}
	if fn_type.params.len == 0 {
		if user_named {
			c.make_named_args_error(mut code_ast, call.pos, 'function takes no arguments')
		}
		return
	}
	call_key := ScopeKey.from_id(call.scope_id)
	last_param := c.deferred_to_ref(fn_type.params.last().type, call_key)
	last_param_resolved := c.facts.resolve_type(last_param, call_key,
		ptr:   false
		alias: true
	).default_type()
	if last_param_resolved !is types.Struct {
		if user_named && last_param_resolved !is types.TRef {
			c.make_named_args_error(mut code_ast, call.pos, 'the last parameter must be a `struct` (got `${last_param_resolved.ident()}`)')
		}
		return
	}
	struct_type := last_param_resolved as types.Struct
	type_scope_id := c.facts.scope_id_of(struct_type, call_key) or {
		if user_named {
			c.make_named_args_error(mut code_ast, call.pos, 'could not resolve struct `${struct_type.ident}`')
		}
		return
	}
	origin_scope_id := type_scope_id.all_before_last('.')
	if call.args.len + 1 == fn_type.params.len {
		if user_named {
			c.error_type(mut code_ast, 'named argument(s) fill the trailing `struct`, but positional argument(s) before it are missing',
				pos: call.pos
			)
			return
		}
		decl := c.find_struct_decl(code_ast, struct_type, call_key) or {
			c.error_type(mut code_ast, 'expected ${fn_type.params.len} argument, but got ${call.args.len}',
				pos: call.pos
			)
			return
		}
		if !decl.attributes.has(w.c_attr_params) {
			c.error_type(mut code_ast, 'expected ${fn_type.params.len} argument, but got ${call.args.len}',
				pos:     call.pos
				details: w.Details{
					text: 'Adding a `@[params]` attribute to `${struct_type.ident}` will allow the struct to be omitted (default struct values are then passed)'
				}
			)
			return
		}
		deferred := code_ast.make_expr(ast.UnionOrStructInitExpr{
			pos:             call.pos
			type_ident:      struct_type.ident
			origin_scope_id: origin_scope_id
		})
		mut new_args := call.args.clone()
		new_args << deferred
		code_ast.set_expr(expr_id, ast.CallExpr{
			...call
			args: new_args
		})
		return
	}
	if call.args.len == fn_type.params.len {
		last_arg := code_ast.expr(call.args.last())
		if last_arg is ast.UnionOrStructInitExpr {
			if last_arg.type_ident == w.c_deferred_struct_type_ident {
				mut patched := last_arg
				patched.type_ident = struct_type.ident
				patched.origin_scope_id = origin_scope_id
				code_ast.set_expr(call.args.last(), patched)
			}
		}
	}
}

fn (mut c Cat) make_named_args_error(mut code_ast ast.AST, pos w.Pos, reason string) {
	c.error_type(mut code_ast, 'named arguments are not allowed here: ${reason}',
		pos: pos
	)
}

// is_method_call returns `true` when `callee.ident` is a method on the type of `callee.left`.
fn (c &Cat) is_method_call(code_ast &ast.AST, scope_id string, callee ast.MemberExpr) bool {
	if code_ast.expr(callee.left) is ast.ContextExpr {
		return true
	}
	c.resolve_method_fn_type(code_ast, scope_id, callee) or { return false }
	return true
}

// unresolved_named_type returns the first undeclared `Deferred` type in `t`.
fn (c &Cat) unresolved_named_type(t types.Type, key ScopeKey) ?types.Deferred {
	d := t.first_deferred(ignore_poly_args: true)?
	lookup_key := if d.scope_id != '' { ScopeKey.from_id(d.scope_id) } else { key }
	type_opt, _ := c.facts.find_type(d.ident, lookup_key,
		module_local: d.has_module_prefix
		skip_fns:     true
	)
	if type_opt != none {
		return none
	}
	return d
}

// check_unresolved_types checks `code_ast` for used types that are never declared anywhere.
fn (mut c Cat) check_unresolved_types(mut code_ast ast.AST) {
	for i in 1 .. code_ast.stmts.len {
		stmt := code_ast.stmts[i]
		if stmt is ast.DeclStmt {
			if d := c.unresolved_named_type(stmt.type_hint, ScopeKey.from_id(stmt.scope_id)) {
				c.error_type(mut code_ast, 'unknown type `${d.ident}` for `${stmt.ident}`',
					pos: stmt.pos
				)
			}
		} else if stmt is ast.UnionOrStructDeclStmt {
			for field in stmt.fields {
				if d := c.unresolved_named_type(field.type, ScopeKey.from_id(stmt.scope_id)) {
					c.error_type(mut code_ast, 'unknown type `${d.ident}` for field `${field.ident}`',
						pos: field.pos
					)
				}
			}
		} else if stmt is ast.AliasDeclStmt {
			if d := c.unresolved_named_type(stmt.target_type, ScopeKey.from_id(stmt.scope_id)) {
				c.error_type(mut code_ast, 'unknown type `${d.ident}` for alias `${stmt.ident}`',
					pos: stmt.pos
				)
			}
		}
	}
	for i in 1 .. code_ast.exprs.len {
		expr := code_ast.exprs[i]
		if expr !is ast.FnExpr {
			continue
		}
		fn_expr := expr as ast.FnExpr
		fn_key := ScopeKey.from_id(fn_expr.scope_id)
		for param in fn_expr.params {
			if d := c.unresolved_named_type(param.type, fn_key) {
				c.error_type(mut code_ast, 'unknown type `${d.ident}` for parameter `${param.ident}`',
					pos: fn_expr.pos
				)
			}
		}
		if return_type := fn_expr.return_type.get() {
			if d := c.unresolved_named_type(return_type, fn_key) {
				c.error_type(mut code_ast, 'unknown return type `${d.ident}`', pos: fn_expr.pos)
			}
		}
	}
}
