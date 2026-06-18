// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.facts as _ { Access, ScopeKey, Usage }
import w.types

pub fn (mut c Cat) resolve_access(mut code_ast ast.AST) {
	// Locate every `$run <CallExpr>` to avoid doing `-1` rt_calls later
	mut comptime_call_ids := map[ast.ExprId]bool{}
	for _, expr in code_ast.exprs {
		if expr is ast.CompTimeExpr {
			if expr.ident == .run {
				inner := code_ast.expr(expr.expr)
				if inner is ast.CallExpr {
					comptime_call_ids[expr.expr] = true
				}
			}
		}
	}

	// Do `MemberExpr`s first so the Call/Ref pass can read each MemberExpr's `method_scope_id`.
	// Should make it possible to detect stuff like method name typo's...
	for i, expr in code_ast.exprs {
		if expr is ast.MemberExpr {
			c.resolve_one_member(mut code_ast, ast.ExprId(u32(i)), expr)
		}
	}

	for i, expr in code_ast.exprs {
		id := ast.ExprId(u32(i))
		match expr {
			ast.CallExpr {
				contrib := if id in comptime_call_ids {
					Usage{
						ct_calls: 1
					}
				} else {
					Usage{
						rt_calls: 1
					}
				}
				c.record_call(mut code_ast, id, expr, contrib)
			}
			ast.IdentExpr {
				c.record_ref_ident(code_ast.scope_id, id, expr)
			}
			else {}
		}
	}
}

fn (mut c Cat) resolve_one_member(mut code_ast ast.AST, id ast.ExprId, expr ast.MemberExpr) {
	if expr.scope_id == '' {
		panic('(${@FILE_LINE}) MemberExpr ExprId=${id} ident=`${expr.ident}` has blank scope_id')
	}
	key := ScopeKey.from_id(expr.scope_id)
	left_expr := code_ast.expr(expr.left)

	// Skip single level module access `<mod>.<ident>`
	if left_expr is ast.IdentExpr {
		if _ := c.facts.modules[left_expr.value] {
			return
		}
	}

	if access := c.resolve_enum_member_access(code_ast, expr, key) {
		c.facts.access_table.set_access(code_ast.scope_id, id, Access{
			kind:       .enum_value
			enum_ident: access.enum_type.ident
			enum_field: expr.ident
			enum_value: access.enum_type.get_field(expr.ident) or { return }.value
		})
		return
	}

	left_type := c.infer_type_from_expr(code_ast, key, left_expr) or { return }
	left_type_resolved := c.resolve_type(left_type, key)
	mut resolved := c.facts.resolve_type(left_type_resolved, key)
	ref_kept := c.facts.resolve_type(left_type, key, ptr: false)
	if ref_kept.is_ref() {
		base := ref_kept.with_refs(0)
		if base is types.Primitive || base is types.Void {
			resolved = ref_kept
		}
	}
	if resolved is types.Alias {
		if c.record_alias_method(code_ast.scope_id, id, resolved, expr.ident, expr.scope_id,
			key)
		{
			return
		}
	}

	mut member_type := resolved.unwrap_alias().default_type()

	if member_type is types.String {
		if string_type, _ := c.facts.find_type_or_error(w.c_builtin_string_ident, key) {
			member_type = string_type
		}
	}
	c.classify_member(mut code_ast, id, expr, member_type, key)
}

// record_alias_method records a `.method` access on an `alias`
fn (mut c Cat) record_alias_method(ast_scope_id string, id ast.ExprId, alias_type types.Type, ident string, parent_scope_id string, key ScopeKey) bool {
	alias_scope_id := c.facts.scope_id_of(alias_type, key) or { return false }
	alias_scope := c.facts.find_scope(ScopeKey.from_id(alias_scope_id)) or { return false }
	obj := alias_scope.find(ident) or { return false }
	if obj.type() !is types.FnType {
		return false
	}
	method_scope_id := '${alias_scope_id}.${ident}'
	c.facts.access_table.set_access(ast_scope_id, id, Access{
		kind:            .method
		parent_scope_id: parent_scope_id
		target_scope_id: method_scope_id
		contrib:         Usage{
			references: 1
		}
		type_scope_id:   alias_scope_id
		method_scope_id: method_scope_id
	})
	return true
}

fn (mut c Cat) classify_member(mut code_ast ast.AST, id ast.ExprId, expr ast.MemberExpr, resolved types.Type, key ScopeKey) {
	match resolved {
		types.Struct {
			if resolved.has_field(expr.ident) {
				c.record_field(mut code_ast, id, resolved, expr, key)
				return
			}
			c.record_method(mut code_ast, id, resolved, expr, key)
		}
		types.Union {
			if resolved.has_field(expr.ident) {
				c.record_field(mut code_ast, id, resolved, expr, key)
				return
			}
			c.record_method(mut code_ast, id, resolved, expr, key)
		}
		types.Enum {
			c.record_method(mut code_ast, id, resolved, expr, key)
		}
		types.Primitive {
			// primitives have no fields but member access could be a builtin method (e.g. `b.to_lower()`).
			c.try_record_method(mut code_ast, id, resolved, expr, key)
		}
		else {}
	}
}

// record_field records a `.field` access.
fn (mut c Cat) record_field(mut code_ast ast.AST, id ast.ExprId, resolved types.Type, expr ast.MemberExpr, key ScopeKey) {
	scope_id := c.facts.scope_id_of(resolved, key) or {
		panic('(${@FILE_LINE}) cannot locate defining scope of type `${resolved.ident()}` for field `${expr.ident}`')
	}
	c.facts.access_table.set_access(code_ast.scope_id, id, Access{
		kind:            .field
		parent_scope_id: expr.scope_id
		type_scope_id:   scope_id
	})
}

// record_method records a `.method` access for `expr.ident` on `resolved`.
fn (mut c Cat) record_method(mut code_ast ast.AST, id ast.ExprId, resolved types.Type, expr ast.MemberExpr, key ScopeKey) {
	if c.try_record_method(mut code_ast, id, resolved, expr, key) {
		return
	}
	code_ast.errors << w.make_error(.cat, 'type `${resolved.ident()}` has no field or method `${expr.ident}`',
		pos: expr.pos
	)
}

// try_record_method records a `.method` access and returns `true` on success, `false` otherwise.
fn (mut c Cat) try_record_method(mut code_ast ast.AST, id ast.ExprId, resolved types.Type, expr ast.MemberExpr, key ScopeKey) bool {
	scope_id := c.facts.scope_id_of(resolved, key) or { return false }
	if method_scope := c.facts.find_scope(ScopeKey.from_id(scope_id)) {
		if _ := method_scope.find(expr.ident) {
			method_scope_id := '${scope_id}.${expr.ident}'
			c.facts.access_table.set_access(code_ast.scope_id, id, Access{
				kind:            .method
				parent_scope_id: expr.scope_id
				target_scope_id: method_scope_id
				contrib:         Usage{
					references: 1
				}
				type_scope_id:   scope_id
				method_scope_id: method_scope_id
			})
			return true
		}
	}
	return false
}

// record_call records a `CallExpr`.
fn (mut c Cat) record_call(mut code_ast ast.AST, id ast.ExprId, expr ast.CallExpr, contrib Usage) {
	callee := code_ast.expr(expr.callee)
	key := ScopeKey.from_id(expr.scope_id)
	match callee {
		ast.IdentExpr {
			type_opt, scope := c.facts.find_type(callee.value, key)
			if t := type_opt {
				if t is types.FnType {
					target := '${scope.name}.${callee.value}'
					c.facts.access_table.set_access(code_ast.scope_id, id, Access{
						kind:            .fn_call
						parent_scope_id: expr.scope_id
						target_scope_id: target
						contrib:         contrib
					})
				}
			}
		}
		ast.MemberExpr {
			c.record_call_member(mut code_ast, id, expr, callee, key, contrib)
		}
		ast.FnExpr {
			type_opt, scope := c.facts.find_type(callee.ident, key)
			if t := type_opt {
				if t is types.FnType {
					target := '${scope.name}.${callee.ident}'
					c.facts.access_table.set_access(code_ast.scope_id, id, Access{
						kind:            .fn_call
						parent_scope_id: expr.scope_id
						target_scope_id: target
						contrib:         Usage{
							references: 1
						}
					})
				}
			}
		}
		ast.CallExpr, ast.GroupExpr {
			// TODO: handle these gracefully?
		}
		else {
			panic('${@FILE_LINE} unexpected callee ${callee.type_name()}')
		}
	}
}

fn (mut c Cat) record_call_member(mut code_ast ast.AST, id ast.ExprId, expr ast.CallExpr, callee ast.MemberExpr, key ScopeKey, contrib Usage) {
	if mem_access := c.facts.access_table.access_of(code_ast.scope_id, expr.callee) {
		if mem_access.kind == .method {
			c.facts.access_table.set_access(code_ast.scope_id, id, Access{
				kind:            .fn_call
				parent_scope_id: expr.scope_id
				target_scope_id: mem_access.method_scope_id
				contrib:         contrib
			})
		}
		// .field / .enum_value is currently skipped
		return
	}
	callee_left := code_ast.expr(callee.left)
	match callee_left {
		ast.IdentExpr {
			ident_left := callee_left.value
			if module_ := c.facts.modules[ident_left] {
				// Module call `mod.f(...)`
				module_id := module_.scope_id
				type_opt, _ := c.facts.find_type(callee.ident, ScopeKey.from_id(module_id))
				if t := type_opt {
					if t is types.FnType {
						target := '${module_id}.${callee.ident}'
						c.facts.access_table.set_access(code_ast.scope_id, id, Access{
							kind:            .fn_call
							parent_scope_id: expr.scope_id
							target_scope_id: target
							contrib:         contrib
						})
					}
				}
				return
			}
			var_opt, _ := c.facts.find_var(ident_left, key)
			if v := var_opt {
				resolved := c.facts.resolve_type(v.type, key)
				if resolved is types.Alias {
					if info := c.facts.resolve_member(resolved, callee.ident, key) {
						if info.kind == .method {
							c.facts.access_table.set_access(code_ast.scope_id, id, Access{
								kind:            .fn_call
								parent_scope_id: expr.scope_id
								target_scope_id: info.method_scope_id
								contrib:         contrib
							})
							return
						}
					}
					unwrapped := c.facts.resolve_type(resolved, key, alias: true)
					if unwrapped is types.FixedArray {
						c.record_call_builtin(code_ast.scope_id, id, expr.scope_id, unwrapped,
							key, callee.ident, contrib)
						return
					}
					panic('${@FILE_LINE} unexpected code path for alias')
				}
				c.record_call_builtin(code_ast.scope_id, id, expr.scope_id, resolved,
					key, callee.ident, contrib)
			}
		}
		ast.ContextExpr {
			// `context.method()`
			type_opt, type_scope := c.facts.find_type(w.c_builtin_context_ident, key)
			if type_opt != none {
				target := '${type_scope.name}.${w.c_builtin_context_ident}.${callee.ident}'
				c.facts.access_table.set_access(code_ast.scope_id, id, Access{
					kind:            .fn_call
					parent_scope_id: expr.scope_id
					target_scope_id: target
					contrib:         contrib
				})
			}
		}
		ast.BasicLitExpr {
			lit_type := c.infer_type(code_ast, callee_left) or { return }.default_type()
			c.record_call_builtin(code_ast.scope_id, id, expr.scope_id, lit_type, key,
				callee.ident, contrib)
		}
		ast.CallExpr {
			// Method on a fn return value `fn_ret_struct(...).method()`.
			inner_callee := code_ast.expr(callee_left.callee)
			if inner_callee is ast.IdentExpr {
				fn_type_opt, _ := c.facts.find_type(inner_callee.value, key)
				if fn_type := fn_type_opt {
					if fn_type is types.FnType {
						if ret_type := fn_type.return_type {
							resolved := c.facts.resolve_type(ret_type, key)
							if resolved is types.Struct || resolved is types.Union
								|| resolved is types.Enum {
								type_opt, type_scope := c.facts.find_type(resolved.ident(),
									key, module_scopes: true)
								if type_opt != none {
									target := '${type_scope.name}.${resolved.ident()}.${callee.ident}'
									c.facts.access_table.set_access(code_ast.scope_id,
										id, Access{
										kind:            .fn_call
										parent_scope_id: expr.scope_id
										target_scope_id: target
										contrib:         contrib
									})
								}
							}
						}
					}
				}
			}
		}
		ast.MemberExpr, ast.IndexExpr, ast.GroupExpr, ast.CastExpr {
			recv_type := c.infer_type_from_expr(code_ast, key, callee_left) or { return }
			resolved := c.facts.resolve_type(recv_type, key)
			if resolved is types.Struct || resolved is types.Union || resolved is types.Enum
				|| resolved is types.Alias {
				type_opt, type_scope := c.facts.find_type(resolved.ident(), key,
					module_scopes: true
				)
				if type_opt != none {
					target := '${type_scope.name}.${resolved.ident()}.${callee.ident}'
					c.facts.access_table.set_access(code_ast.scope_id, id, Access{
						kind:            .fn_call
						parent_scope_id: expr.scope_id
						target_scope_id: target
						contrib:         contrib
					})
				}
			} else {
				c.record_call_builtin(code_ast.scope_id, id, expr.scope_id, resolved,
					key, callee.ident, contrib)
			}
		}
		else {}
	}
}

// record_call_builtin handles method calls whose receiver is a builtin type.
fn (mut c Cat) record_call_builtin(ast_scope_id string, id ast.ExprId, parent_scope_id string, resolved types.Type, key ScopeKey, callee_ident string, contrib Usage) {
	if resolved is types.Primitive {
		if resolved.type !in w.c_typed_primitives {
			return
		}
		target := '${w.c_global_ident}.${resolved.ident()}.${callee_ident}'
		c.facts.access_table.set_access(ast_scope_id, id, Access{
			kind:            .fn_call
			parent_scope_id: parent_scope_id
			target_scope_id: target
			contrib:         contrib
		})
		return
	}
	if resolved.is_ref() {
		base := resolved.with_refs(0)
		if base is types.Primitive || base is types.Void {
			target := '${w.c_global_ident}.${resolved.method_receiver_ident()}.${callee_ident}'
			c.facts.access_table.set_access(ast_scope_id, id, Access{
				kind:            .fn_call
				parent_scope_id: parent_scope_id
				target_scope_id: target
				contrib:         contrib
			})
			return
		}
	}
	if resolved is types.Array || resolved is types.FixedArray {
		if method_scope_id := c.facts.scope_id_of_user_array_method(key, c.concrete_container_ident(resolved,
			key), callee_ident)
		{
			c.facts.access_table.set_access(ast_scope_id, id, Access{
				kind:            .fn_call
				parent_scope_id: parent_scope_id
				target_scope_id: method_scope_id
				contrib:         contrib
			})
			return
		}
		if resolved is types.FixedArray {
			return
		}
	}
	if resolved is types.Map {
		if method_scope_id := c.facts.scope_id_of_user_map_method(key, c.concrete_container_ident(resolved,
			key), callee_ident)
		{
			c.facts.access_table.set_access(ast_scope_id, id, Access{
				kind:            .fn_call
				parent_scope_id: parent_scope_id
				target_scope_id: method_scope_id
				contrib:         contrib
			})
			return
		}
	}
	builtin_ident := match resolved {
		types.Array { w.c_builtin_array_ident }
		types.String { w.c_builtin_string_ident }
		types.Rune { w.c_builtin_rune_ident }
		else { return }
	}
	type_opt, type_scope := c.facts.find_type(builtin_ident, key)
	if type_opt != none {
		target := '${type_scope.name}.${builtin_ident}.${callee_ident}'
		c.facts.access_table.set_access(ast_scope_id, id, Access{
			kind:            .fn_call
			parent_scope_id: parent_scope_id
			target_scope_id: target
			contrib:         contrib
		})
	}
}

// record_ref_ident records a `references: 1` any `IdentExpr` that is a `FnType`.
fn (mut c Cat) record_ref_ident(ast_scope_id string, id ast.ExprId, expr ast.IdentExpr) {
	type_opt, scope := c.facts.find_type(expr.value, ScopeKey.from_id(expr.scope_id()))
	if t := type_opt {
		if t is types.FnType {
			target := '${scope.name}.${expr.value}'
			c.facts.access_table.set_access(ast_scope_id, id, Access{
				kind:            .fn_ref
				parent_scope_id: expr.scope_id
				target_scope_id: target
				contrib:         Usage{
					references: 1
				}
			})
		}
	}
}
