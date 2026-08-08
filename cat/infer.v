// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.facts as _ { ScopeKey }
import w.types

fn error_msg_ref_depth(t types.Type) string {
	return '`${t.with_refs(0).ident()}` is already at the maximum reference depth of ${types.c_max_refs} `&`, it is likely instantiating itself. For example via `fn x(a \$T) { x(&a) }`'
}

// combine_arithmetic_types returns the type of an infix (arithmetic / bitwise) expression.
pub fn combine_arithmetic_types(lt types.Type, rt types.Type) types.Type {
	l_float := lt is types.Primitive && w.is_float_kind(lt.type)
	r_float := rt is types.Primitive && w.is_float_kind(rt.type)
	l_int := lt is types.Primitive && w.is_integer_kind(lt.type)
	r_int := rt is types.Primitive && w.is_integer_kind(rt.type)
	if l_float && r_int {
		return lt
	}
	if r_float && l_int {
		return rt
	}
	lk := lt.untyped_kind() or { return lt }
	rk := rt.untyped_kind() or { return rt }
	if lk == .untyped_float || rk == .untyped_float {
		return types.Type(types.primitive(.untyped_float))
	}
	return lt
}

// infer_type_from_expr returns the type of an expression if it can be:
// 1. inferred from a literal.
// 2. if the type system already has it recorded.
// TODO: make all the wraps over this function more uniform/predictable
pub fn (c &Cat) infer_type_from_expr(code_ast &ast.AST, key ScopeKey, expr ast.Expr) !types.Type {
	return match expr {
		ast.ErrorExpr {
			types.Err{
				value: expr.value
			}
		}
		ast.NilExpr {
			types.c_type_nil
		}
		ast.BasicLitExpr {
			// Literals *always* start untyped, they get a final type when used in context.
			// For example: `x :: 10` <- `x` could be any type of integer.
			match expr.kind {
				.bool { types.Type(types.primitive(.untyped_bool)) }
				.integer { types.Type(types.primitive(.untyped_int)) }
				.float { types.Type(types.primitive(.untyped_float)) }
				.string, .cstring { types.c_type_string }
				.rune { types.Type(types.primitive(.untyped_rune)) }
			}
		}
		ast.StringInterLitExpr {
			types.c_type_string
		}
		ast.UnionOrStructInitExpr {
			// NOTE: Don't go to facts here let CAT resolve it fully later
			types.Deferred{
				scope_id: expr.origin_scope_id
				ident:    expr.type_ident
			}
		}
		ast.ArrayInitExpr {
			if expr.is_fixed {
				expr.type
			} else {
				// Array element type is inferred from the first element.
				mut elem_type := expr.type
				if expr.exprs.len > 0 {
					elem_type = c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.exprs[0]))!
				}
				types.Array{
					value_type: elem_type
				}
			}
		}
		ast.MapInitExpr {
			mut key_type := expr.key_type
			mut value_type := expr.value_type
			if expr.kv_exprs.len > 0 {
				kv := expr.kv_exprs[0]
				key_type = c.infer_type_from_expr(code_ast, key, code_ast.expr(kv.key))!
				value_type = c.infer_type_from_expr(code_ast, key, code_ast.expr(kv.value))!
			}
			return types.Type(types.Map{
				key_type:   key_type
				value_type: value_type
			})
		}
		ast.IdentExpr {
			ident_key := ScopeKey.from_id(expr.scope_id)
			var_opt, _ := c.facts.find_var(expr.value, ident_key)
			if v := var_opt {
				v.type
			} else {
				type_opt, _ := c.facts.find_type(expr.value, ident_key)
				if t := type_opt {
					t
				} else {
					types.Deferred{
						scope_id: ident_key.id()
						ident:    expr.value
					}
				}
			}
		}
		ast.InfixExpr {
			// <left> +/-/>/< <right>
			if expr.operator.kind in [.and, .or, .not, .boolean_or_assign, .boolean_and_assign,
				.key_in, .not_in] {
				types.Type(types.primitive(.untyped_bool))
			} else if expr.operator.kind in [.eq, .ne, .gt, .lt, .ge, .le]! {
				// Comparisons of two untyped operands yield an untyped bool. Oherwise typed bool.
				lt := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.left))!
				rt := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.right))!
				if lt.is_untyped() && rt.is_untyped() {
					types.Type(types.primitive(.untyped_bool))
				} else {
					types.Type(types.primitive(.bool))
				}
			} else {
				lt := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.left))!
				rt := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.right))!
				combine_arithmetic_types(lt, rt)
			}
		}
		ast.PrefixExpr {
			match expr.operator.kind {
				.dash, .plus, .bit_not {
					// Handle: +/-/~<right>
					inner := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.right))!
					return inner
				}
				.not {
					// `!<expr>` boolean negation
					return types.Type(types.primitive(.untyped_bool))
				}
				.star {
					// `*ptr` dereference / pointee type (one less reference)
					inner := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.right))!
					if inner.refs() > 0 {
						return inner.with_refs(inner.refs() - 1)
					}
					return error('(${@FILE_LINE}) cannot dereference non-pointer type "${inner.type_name()}"')
				}
				.amp {
					// `&Struct{}` / `&Union{}` / `&Enum{}` heap allocates and return a pointer to the type
					right := code_ast.expr(expr.right)
					if right is ast.UnionOrStructInitExpr {
						if right.poly_args.len > 0 {
							return types.Type(types.Deferred{
								scope_id:  right.origin_scope_id
								ident:     right.type_ident
								refs:      1
								poly_args: right.poly_args
							})
						}
						mut init_key := key
						if right.origin_scope_id != '' {
							init_key = ScopeKey.from_id(right.origin_scope_id)
						}
						type_opt, scope_def := c.facts.find_type_or_error(right.type_ident,
							init_key) or {
							return error('(${@FILE_LINE}) `&${right.type_ident}{}`: ${err.msg()}')
						}
						if type_opt is types.Struct || type_opt is types.Union
							|| type_opt is types.Enum {
							return types.Type(types.TRef{
								scope_id: scope_def.name
								ident:    right.type_ident
								refs:     1
							})
						}
						if type_opt is types.Primitive {
							return type_opt.as_type().with_refs(1)
						}
						return error('expected struct, union, enum or primitive type for "${right.type_ident}" got "${type_opt.type_name().all_after_last('.')}" instead')
					}
					if right is ast.IdentExpr {
						var_opt, _ := c.facts.find_var(right.value, key)
						if v := var_opt {
							return v.type.ref_to() or { return error(error_msg_ref_depth(v.type)) }
						}
					}
					if right is ast.ArrayInitExpr && right.is_fixed {
						return right.type.ref_to() or {
							return error(error_msg_ref_depth(right.type))
						}
					}
					return error('(${@FILE_LINE}) `&` prefix on ${right.type_name()} not supported here')
				}
				else {
					return error('(${@FILE_LINE}) type inference for PrefixExpr operator `${expr.operator.kind}` is not implemented')
				}
			}
		}
		ast.CastExpr {
			expr.type
		}
		ast.MemberExpr {
			// `Enum.field` / `module.Enum.field`: make a TRef to the enum type.
			if access := c.resolve_enum_member_access(code_ast, expr, key) {
				return types.Type(types.TRef{
					scope_id: access.defined_scope_id
					ident:    access.enum_type.ident
				})
			}
			// `module.const` / `module.var`
			left := code_ast.expr(expr.left)
			// TODO: we have a lot of these similar look ups spread all over the code base make a function or method for these...
			if left is ast.IdentExpr {
				if module_ast := c.facts.modules[left.value] {
					mod_key := ScopeKey.from_id(module_ast.scope_id)
					var_opt, _ := c.facts.find_var(expr.ident, mod_key)
					if v := var_opt {
						return c.resolve_type(v.type, mod_key)
					}
				}
			}
			left_type := c.infer_type_from_expr(code_ast, key, left) or {
				return error('(${@FILE_LINE}) MemberExpr: could not infer type of left side: ${err.msg()}')
			}
			resolved := c.facts.resolve_type(left_type, key, alias: true)
			match resolved {
				types.Struct {
					if resolved.has_field(expr.ident) {
						return resolved.get_field_type(expr.ident)
					}
				}
				types.Union {
					if resolved.has_field(expr.ident) {
						return resolved.get_field_type(expr.ident)
					}
				}
				types.Array, types.FixedArray {
					// Builtin array struct fields (`len`, `cap`, `data`, `allocator`, etc.)
					if t := c.builtin_field_type(w.c_builtin_array_ident, expr.ident,
						key)
					{
						return t
					}
				}
				types.String {
					// Builtin string struct fields (`str`, `len`).
					if t := c.builtin_field_type(w.c_builtin_string_ident, expr.ident,
						key)
					{
						return t
					}
				}
				types.Map {
					// Builtin map struct fields.
					if t := c.builtin_field_type(w.c_builtin_map_ident, expr.ident, key) {
						return t
					}
				}
				else {
					return error('(${@FILE_LINE}) cannot infer field `.${expr.ident}` on `${resolved.type_name()}`')
				}
			}
			return error('(${@FILE_LINE}) type `${resolved.type_name()}` has no field `${expr.ident}`')
		}
		ast.CallExpr {
			if expr.is_spawn {
				// `spawn <call>` is a `thread` and not the call return type
				if tt := expr.thread_type {
					return c.resolve_type(tt, key)
				}
				// panic('(${@FILE_LINE}) the `thread` type of this `spawn` is not resolved yet')
				return error('(${@FILE_LINE}) the `thread` type of `spawn` is not resolved yet...')
			}
			callee := code_ast.expr(expr.callee)
			if callee is ast.IdentExpr {
				type_opt, _ := c.facts.find_type(callee.value, key, var_refs: false)
				if t := type_opt {
					match t {
						types.FnType {
							if rt := t.return_type {
								// A call to a `?`/`!` function should be its *unwrapped* value type
								return c.resolve_type(rt, key).unwrap_option_result()
							}
						}
						else {
							return t
						}
					}
				}
				// `callee.value` could be a *variable*...
				var_opt, _ := c.facts.find_var(callee.value, key)
				if v := var_opt {
					// unwrap (possible) `alias X = fn(...)`
					vt := c.facts.resolve_type(c.resolve_type(v.type, key), key, alias: true)
					if vt is types.FnType {
						if rt := vt.return_type {
							return c.resolve_type(rt, key).unwrap_option_result()
						}
					}
				}
				return error('(${@FILE_LINE}) cannot infer return type of call to "${callee.value}"')
			}
			if callee is ast.MemberExpr {
				left_expr := code_ast.expr(callee.left)
				if left_expr is ast.IdentExpr {
					if module_ast := c.facts.modules[left_expr.value] {
						mod_key := ScopeKey.from_id(module_ast.scope_id)
						type_opt, _ := c.facts.find_type(callee.ident, mod_key, var_refs: false)
						if t := type_opt {
							if t is types.FnType {
								if rt := t.return_type {
									// A call to a `?`/`!` function should be its *unwrapped* value type
									return c.resolve_type(rt, mod_key).unwrap_option_result()
								}
							} else {
								// `<mod>.<Type>(<expr>)` cast
								return t
							}
						}
						return error('(${@FILE_LINE}) cannot infer return type of module call ${left_expr.value}.${callee.ident}')
					}
					// Method call on a variable `obj.method()`. Resolve via the receiver's type scope.
					var_opt, _ := c.facts.find_var(left_expr.value, key)
					if v := var_opt {
						recv_type := c.resolve_type(v.type, key)
						if recv_type is types.FixedArray || recv_type is types.Array {
							if mid := c.facts.scope_id_of_user_array_method(key, c.concrete_container_ident(recv_type,
								key), callee.ident)
							{
								mid_key := ScopeKey.from_id(mid.all_before_last('.'))
								mt_opt, _ := c.facts.find_type(callee.ident, mid_key,
									var_refs: false
								)
								if mt := mt_opt {
									if mt is types.FnType {
										if rt := mt.return_type {
											return c.resolve_type(rt, key).unwrap_option_result()
										}
									}
								}
							}
							if t := array_method_returns_receiver(callee.ident, recv_type) {
								return t
							}
						}
						if recv_type is types.Map {
							if mid := c.facts.scope_id_of_user_map_method(key, c.concrete_container_ident(recv_type,
								key), callee.ident)
							{
								mid_key := ScopeKey.from_id(mid.all_before_last('.'))
								mt_opt, _ := c.facts.find_type(callee.ident, mid_key,
									var_refs: false
								)
								if mt := mt_opt {
									if mt is types.FnType {
										if rt := mt.return_type {
											return c.resolve_type(rt, key).unwrap_option_result()
										}
									}
								}
							}
						}
					}
				}
				// Infer left hand side of method call `<expr>.method()` and look up `method`
				recv_type_raw := c.infer_type_from_expr(code_ast, key, left_expr) or {
					return error('(${@FILE_LINE}) cannot infer receiver type for method ".${callee.ident}": ${err.msg()}')
				}
				recv_type := c.resolve_type(recv_type_raw, key)
				if t := array_method_returns_receiver(callee.ident, recv_type) {
					return t
				}
				if recv_scope_id := c.facts.scope_id_of(recv_type, key) {
					recv_key := ScopeKey.from_id(recv_scope_id)
					mt_opt, _ := c.facts.find_type(callee.ident, recv_key, var_refs: false)
					if mt := mt_opt {
						if mt is types.FnType {
							if rt := mt.return_type {
								return c.resolve_type(rt, key).unwrap_option_result()
							}
						}
					}
				}
				// method declared *outside* the scope of its receiver type...
				if mt := c.resolve_method_fn_type(code_ast, key.id(), callee) {
					if rt := mt.return_type {
						return c.resolve_type(rt, key).unwrap_option_result()
					}
				}
			}
			callee_type := c.infer_type_from_expr(code_ast, key, callee) or { types.c_type_unknown }
			// unwrap (possible) `alias X = fn(...)`
			resolved_callee := c.facts.resolve_type(c.resolve_type(callee_type, key),
				key, alias: true)
			if resolved_callee is types.FnType {
				if rt := resolved_callee.return_type {
					return c.resolve_type(rt, key).unwrap_option_result()
				}
			}
			return error('(${@FILE_LINE}) type inference for CallExpr (unhandled callee shape) is not implemented')
		}
		ast.CompTimeExpr {
			match expr.ident {
				.if {
					inner := code_ast.expr(expr.expr)
					if inner is ast.IfExpr {
						mut t := c.infer_branch_result_type(code_ast, key, inner.body) or {
							types.c_type_unknown
						}
						if t.is_unknown() || t is types.Deferred {
							for ei in inner.elseif {
								if et := c.infer_branch_result_type(code_ast, key, ei.body) {
									if !et.is_unknown() && et !is types.Deferred {
										t = et
										break
									}
								}
							}
						}
						if (t.is_unknown() || t is types.Deferred) && inner.else != ast.c_nothing {
							if et := c.infer_branch_result_type(code_ast, key, inner.else) {
								if !et.is_unknown() && et !is types.Deferred {
									t = et
								}
							}
						}
						if t.is_unknown() || t is types.Deferred {
							return error('(${@FILE_LINE}) cannot infer `\$if` branch result type')
						}
						return t
					}
					return error('(${@FILE_LINE}) `\$if` inference: inner is not IfExpr')
				}
				else {
					return error('(${@FILE_LINE}) type inference for CompTimeExpr "${expr.ident}" is not implemented')
				}
			}
		}
		ast.AssignExpr {
			return error('(${@FILE_LINE}) type inference for AssignExpr is not implemented')
		}
		ast.IndexExpr {
			c.infer_index_expr(code_ast, key, expr)!
		}
		ast.GroupExpr {
			c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.expr))!
		}
		ast.FnExpr {
			return error('(${@FILE_LINE}) type inference for FnExpr is not implemented')
		}
		ast.ContextExpr {
			ctx_opt, _ := c.facts.find_type(w.c_builtin_context_ident, ScopeKey.from_id(w.c_global_ident))
			if t := ctx_opt {
				return t
			}
			return error('(${@FILE_LINE}) ContextExpr: builtin "${w.c_builtin_context_ident}" type not found in global scope')
		}
		ast.EnumValueExpr {
			return error('(${@FILE_LINE}) type inference for EnumValueExpr is not implemented')
		}
		ast.CompTimeConstExpr {
			return error('(${@FILE_LINE}) type inference for CompTimeConstExpr is not implemented')
		}
		ast.IfExpr {
			if t := c.infer_branch_result_type(code_ast, key, expr.body) {
				return t
			}
			for ei in expr.elseif {
				if t := c.infer_branch_result_type(code_ast, key, ei.body) {
					return t
				}
			}
			if expr.else != ast.c_nothing {
				if t := c.infer_branch_result_type(code_ast, key, expr.else) {
					return t
				}
			}
			return error('(${@FILE_LINE}) could not infer type from any `if` expression branch')
		}
		ast.MarkExpr {
			return error('(${@FILE_LINE}) cannot infer type of MarkExpr{.${expr.kind}}: a deleted slot is still being referenced')
		}
	}
}

// infer_branch_result_type infers (or `none`) the type produced by a `$if` expression branch.
pub fn (c &Cat) infer_branch_result_type(code_ast &ast.AST, key ScopeKey, branch_stmt_id ast.StmtId) ?types.Type {
	if branch_stmt_id == ast.c_nothing {
		return none
	}
	branch_stmt := code_ast.stmt(branch_stmt_id)
	if branch_stmt !is ast.BlockStmt {
		return none
	}
	block := branch_stmt as ast.BlockStmt
	if block.body.len == 0 {
		return none
	}
	last := code_ast.stmt(block.body.last())
	match last {
		ast.ExprStmt {
			return c.infer_type_from_expr(code_ast, key, code_ast.expr(last.expr)) or {
				return none
			}
		}
		ast.DeclStmt {
			value := code_ast.expr(last.value)
			if value is ast.FnExpr {
				return types.Type(value.type())
			}
		}
		ast.CompTimeStmt {
			if last.ident != .if {
				return none
			}
			inner_stmt := code_ast.stmt(last.stmt)
			if inner_stmt !is ast.ExprStmt {
				panic('(${@FILE_LINE}) malformed CompTimeStmt `\$if`')
			}
			inner_expr := code_ast.expr((inner_stmt as ast.ExprStmt).expr)
			if inner_expr !is ast.IfExpr {
				panic('(${@FILE_LINE}) malformed CompTimeStmt `\$if` inner')
			}
			ie := inner_expr as ast.IfExpr
			if t := c.infer_branch_result_type(code_ast, key, ie.body) {
				return t
			}
			for ei in ie.elseif {
				if t := c.infer_branch_result_type(code_ast, key, ei.body) {
					return t
				}
			}
			if ie.else != ast.c_nothing {
				if t := c.infer_branch_result_type(code_ast, key, ie.else) {
					return t
				}
			}
		}
		else {}
	}
	return none
}

fn (c &Cat) builtin_field_type(type_ident string, ident string, key ScopeKey) ?types.Type {
	t, _ := c.facts.find_type(type_ident, key)
	if bt := t {
		if bt is types.Struct && bt.has_field(ident) {
			return bt.get_field_type(ident)
		}
	}
	return none
}

// array_method_returns_receiver returns `recv` if builtin `array` method `ident` give receiver's *own* array type.
// So `x := arr.clone()` is `[]T` and not e.g. the builtin `array` struct...
fn array_method_returns_receiver(ident string, recv types.Type) ?types.Type {
	if ident == w.c_builtin_array_method_clone && recv is types.Array {
		return recv
	}
	return none
}

// infer_index_expr returns the element type of an `<expr>[i]` expression.
fn (c &Cat) infer_index_expr(code_ast &ast.AST, key ScopeKey, expr ast.IndexExpr) !types.Type {
	left := code_ast.expr(expr.left)
	left_type := c.infer_type_from_expr(code_ast, key, left)!
	resolved := c.facts.resolve_type(left_type, key, ptr: false, alias: true)
	if resolved is types.Array {
		return resolved.value_type
	}
	if resolved is types.FixedArray {
		return resolved.value_type
	}
	if resolved is types.Map {
		return resolved.value_type
	}
	if resolved.is_ref() {
		inner := resolved.with_refs(0).unwrap_alias()
		if inner is types.FixedArray {
			return inner.value_type
		}
		if inner is types.Primitive && inner.type in w.c_typed_primitives {
			return types.Type(types.primitive(inner.type))
		}
		return types.Type(types.primitive(.u8))
	}
	if resolved is types.String {
		// `str[i]` reads a single byte.
		return types.Type(types.primitive(.u8))
	}
	if resolved is types.Deferred {
		// TODO: this should be fixed or handled for specific cases. Some `@d` seems to mess with this:
		// panic('(${@FILE_LINE}) IndexExpr left has unresolved (Deferred) type')
		return error('IndexExpr left has unresolved (Deferred) type')
	}
	panic('(${@FILE_LINE}) IndexExpr left has unsupported type `${resolved.type_name()}`')
}
