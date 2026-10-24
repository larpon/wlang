// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module infer

import w
import w.ast
import w.facts as _ { Facts, ScopeKey }
import w.types

pub struct Infer {
pub mut:
	facts &Facts = unsafe { nil } @[required]
}

fn error_msg_ref_depth(t types.Type) string {
	return '`${t.with_refs(0).ident()}` is already at the maximum reference depth of ${types.c_max_refs} `&`, it is likely instantiating itself. For example via `fn x(a \$T) { x(&a) }`'
}

// infer_type_from_expr returns the type of an expression if it can be:
// 1. inferred from a literal.
// 2. if the type system already has it recorded.
// TODO: make all the wraps over this function more uniform/predictable
pub fn (c &Infer) infer_type_from_expr(code_ast &ast.AST, key ScopeKey, expr ast.Expr) !types.Type {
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
			if expr.type_ident == w.c_builtin_string_ident {
				// `string{str: ..., len: ...}`. "Remap" to the builtin `string` *struct*
				types.c_type_string
			} else {
				// NOTE: Do not register here, let CAT resolve it later...
				types.Deferred{
					scope_id: expr.origin_scope_id
					ident:    expr.type_ident
				}
			}
		}
		ast.ArrayInitExpr {
			if expr.is_fixed {
				expr.type
			} else {
				// Array element type is inferred from the first element
				mut elem_type := expr.type
				if expr.exprs.len > 0 && elem_type.is_unknown() {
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
			if expr.kv_exprs.len > 0 && key_type.is_unknown() {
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
				types.combine_arithmetic_types(lt, rt)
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
						type_found, scope_def := c.facts.find_type(right.type_ident, init_key)
						// NOTE: module types is unknown until `$import` has been resolved. Resolve it later...
						type_opt := type_found or {
							return types.Type(types.Deferred{
								scope_id: right.origin_scope_id
								ident:    right.type_ident
								refs:     1
							})
						}

						if type_opt is types.Struct || type_opt is types.Union
							|| type_opt is types.Enum || type_opt is types.Alias {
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
					if right is ast.MemberExpr || right is ast.IndexExpr {
						inner := c.infer_type_from_expr(code_ast, key, right)!
						return inner.ref_to() or { return error(error_msg_ref_depth(inner)) }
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
				if module_ast := c.facts.module_ast_of(left.value, key) {
					mod_key := ScopeKey.from_id(module_ast.scope_id)
					var_opt, _ := c.facts.find_var(expr.ident, mod_key)
					if v := var_opt {
						return c.resolve_type(v.type, mod_key)
					}
					// `module.fn` as a value
					type_opt, scope := c.facts.find_type(expr.ident, mod_key, skip_type_scopes: true)
					if t := type_opt {
						if t is types.FnType && scope.name == module_ast.scope_id {
							return c.resolve_type(t, mod_key)
						}
					}
				}
				// `T.method` method value
				if ft := c.type_method_fn_type(left, expr.ident, key) {
					return ft
				}
			}
			left_type := c.infer_type_from_expr(code_ast, key, left) or {
				return error('(${@FILE_LINE}) MemberExpr: could not infer type of left side: ${err.msg()}')
			}
			mut resolved0 := c.facts.resolve_type(left_type, key, alias: true)
			if resolved0 is types.Deferred {
				resolved0 = c.facts.resolve_type(c.resolve_type(resolved0, key), key, alias: true)
			}
			resolved := resolved0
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
				if tt := expr.thread_type.get() {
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
							if rt := t.return_type.get() {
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
						if rt := vt.return_type.get() {
							return c.resolve_type(rt, key).unwrap_option_result()
						}
					}
				}
				return error('(${@FILE_LINE}) cannot infer return type of call to "${callee.value}"')
			}
			if callee is ast.MemberExpr {
				left_expr := code_ast.expr(callee.left)
				if left_expr is ast.IdentExpr {
					if module_ast := c.facts.module_ast_of(left_expr.value, key) {
						mod_key := ScopeKey.from_id(module_ast.scope_id)
						type_opt, _ := c.facts.find_type(callee.ident, mod_key, var_refs: false)
						if t := type_opt {
							if t is types.FnType {
								if rt := t.return_type.get() {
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
							if mid := c.array_method_scope_id(recv_type, key, callee.ident) {
								mid_key := ScopeKey.from_id(mid.all_before_last('.'))
								mt_opt, _ := c.facts.find_type(callee.ident, mid_key,
									var_refs: false
								)
								if mt := mt_opt {
									if mt is types.FnType {
										if rt := mt.return_type.get() {
											return c.resolve_type(rt, key).unwrap_option_result()
										}
									}
								}
							}
							if t := container_method_return_type(callee.ident, recv_type) {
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
										if rt := mt.return_type.get() {
											return c.resolve_type(rt, key).unwrap_option_result()
										}
									}
								}
							}
							if t := container_method_return_type(callee.ident, recv_type) {
								return t
							}
						}
					}
				}
				// Infer left hand side of method call `<expr>.method()` and look up `method`
				recv_type_raw := c.infer_type_from_expr(code_ast, key, left_expr) or {
					return error('(${@FILE_LINE}) cannot infer receiver type for method ".${callee.ident}": ${err.msg()}')
				}
				recv_type := c.resolve_type(recv_type_raw, key)
				if t := container_method_return_type(callee.ident, recv_type) {
					return t
				}
				if recv_scope_id := c.facts.scope_id_of(recv_type, key) {
					recv_key := ScopeKey.from_id(recv_scope_id)
					mt_opt, _ := c.facts.find_type(callee.ident, recv_key, var_refs: false)
					if mt := mt_opt {
						if mt is types.FnType {
							if rt := mt.return_type.get() {
								return c.resolve_type(rt, key).unwrap_option_result()
							}
						}
					}
				}
				// method declared *outside* the scope of its receiver type...
				if mt := c.resolve_method_fn_type(code_ast, key.id(), callee) {
					if rt := mt.return_type.get() {
						return c.resolve_type(rt, key).unwrap_option_result()
					}
				}
				// implicit `.str()` of all types except `string`
				if callee.ident == w.c_str_method && c.facts.resolve_type(recv_type, key,
					alias: true
				) !is types.String {
					return types.c_type_string
				}
			}
			callee_type := c.infer_type_from_expr(code_ast, key, callee) or { types.c_type_unknown }
			// unwrap (possible) `alias X = fn(...)`
			resolved_callee := c.facts.resolve_type(c.resolve_type(callee_type, key),
				key, alias: true)
			if resolved_callee is types.FnType {
				if rt := resolved_callee.return_type.get() {
					return c.resolve_type(rt, key).unwrap_option_result()
				}
			}
			return error('(${@FILE_LINE}) type inference for CallExpr (unhandled callee AST type) is not implemented')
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
				.sizeof {
					// HACK: TODO We leave a unresolved `$sizeof` expression for `cgen` to emit as `sizeof(<C type>)`... :( *urgh*
					return types.Type(types.primitive(.int))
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
			return types.Type(expr.type())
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
		ast.ChanExpr {
			return error('(${@FILE_LINE}) cannot infer type of ChanExpr{.${expr.kind}}: it should have been desugared by the parser')
		}
		ast.MarkExpr {
			return error('(${@FILE_LINE}) cannot infer type of MarkExpr{.${expr.kind}}: a deleted slot is still being referenced')
		}
	}
}

// infer_branch_result_type infers (or `none`) the type produced by a `$if` expression branch.
pub fn (c &Infer) infer_branch_result_type(code_ast &ast.AST, key ScopeKey, branch_stmt_id ast.StmtId) ?types.Type {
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

fn (c &Infer) builtin_field_type(type_ident string, ident string, key ScopeKey) ?types.Type {
	t, _ := c.facts.find_type(type_ident, key)
	if bt := t {
		if bt is types.Struct && bt.has_field(ident) {
			return bt.get_field_type(ident)
		}
	}
	return none
}

// container_method_return_type returns the return type of builtin `array`/`map` method `ident`.
fn container_method_return_type(ident string, recv types.Type) ?types.Type {
	if recv is types.Map {
		if ident == w.c_map_method_clone {
			return recv
		}
		return none
	}
	if recv !is types.Array {
		return none
	}
	if ident in [w.c_builtin_array_method_clone, w.c_builtin_array_method_slice_view,
		w.c_builtin_array_method_slice_clone] {
		return recv
	}
	if ident == w.c_builtin_array_method_pop {
		return (recv as types.Array).value_type
	}
	return none
}

// infer_index_expr returns the element type of an `<expr>[i]` expression.
fn (c &Infer) infer_index_expr(code_ast &ast.AST, key ScopeKey, expr ast.IndexExpr) !types.Type {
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
		pointee := resolved.with_refs(resolved.refs() - 1)
		unwrapped := pointee.unwrap_alias()
		if pointee.refs() == 0 {
			if unwrapped is types.FixedArray {
				return unwrapped.value_type
			}
			if unwrapped is types.Array {
				return unwrapped.value_type
			}
			if unwrapped is types.Void {
				return types.Type(types.primitive(.u8))
			}
			if unwrapped is types.Primitive && unwrapped.type !in w.c_typed_primitives {
				return types.Type(types.primitive(.u8))
			}
		}
		return pointee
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

// resolve_type recursively replaces `types.Deferred` types with their concrete types.
pub fn (c &Infer) resolve_type(t types.Type, from_key ScopeKey) types.Type {
	if !t.has_deferred() {
		return t
	}
	return match t {
		types.FixedArray {
			types.Type(types.FixedArray{
				value_type: c.resolve_type(t.value_type, from_key)
				len:        t.len
				len_expr:   t.len_expr
				refs:       t.refs
			})
		}
		types.Deferred {
			lookup_key := if t.scope_id != '' { ScopeKey.from_id(t.scope_id) } else { from_key }
			type_opt, scope_def := c.facts.find_type(t.ident, lookup_key,
				module_local:     t.has_module_prefix
				skip_type_scopes: true
				skip_fns:         true
			)
			if resolved := type_opt {
				match resolved {
					// NOTE: For types that can have fields and methods we use TRef (so they can be updated)
					types.Struct, types.Union, types.Enum, types.Alias {
						types.Type(types.TRef{
							scope_id: scope_def.name
							ident:    t.ident
							refs:     t.refs
						})
					}
					else {
						resolved.with_refs(resolved.refs() + t.refs)
					}
				}
			} else {
				var_opt, _ := c.facts.find_var(t.ident, lookup_key)
				if v := var_opt {
					v.type.with_refs(v.type.refs() + t.refs)
				} else {
					t
				}
			}
		}
		types.Array {
			types.Type(types.Array{
				value_type: c.resolve_type(t.value_type, from_key)
				refs:       t.refs
			})
		}
		types.Map {
			types.Type(types.Map{
				key_type:   c.resolve_type(t.key_type, from_key)
				value_type: c.resolve_type(t.value_type, from_key)
				refs:       t.refs
			})
		}
		types.Alias {
			types.Type(types.Alias{
				ident:       t.ident
				target_type: c.resolve_type(t.target_type, from_key)
				refs:        t.refs
			})
		}
		types.Struct {
			mut fields := []types.Field{cap: t.fields.len}
			for f in t.fields {
				fields << types.Field{
					...f
					type: c.resolve_type(f.type, from_key)
				}
			}
			types.Type(types.Struct{
				ident:      t.ident
				scope_id:   t.scope_id
				is_foreign: t.is_foreign
				fields:     fields
				refs:       t.refs
			})
		}
		types.Union {
			mut fields := []types.Field{cap: t.fields.len}
			for f in t.fields {
				fields << types.Field{
					...f
					type: c.resolve_type(f.type, from_key)
				}
			}
			types.Type(types.Union{
				ident:      t.ident
				scope_id:   t.scope_id
				is_foreign: t.is_foreign
				fields:     fields
				refs:       t.refs
			})
		}
		types.FnType {
			mut params := []types.Parameter{cap: t.params.len}
			for p in t.params {
				params << types.Parameter{
					...p
					type: c.resolve_type(p.type, from_key)
				}
			}
			rt := if rt_inner := t.return_type.get() {
				?types.Type(c.resolve_type(rt_inner, from_key))
			} else {
				?types.Type(none)
			}
			types.Type(types.FnType{
				params:      params
				return_type: types.opt_type(rt)
				foreign:     t.foreign
				refs:        t.refs
			})
		}
		types.OptionType {
			types.Type(types.OptionType{
				value_type: c.resolve_type(t.value_type, from_key)
				refs:       t.refs
			})
		}
		types.ResultType {
			types.Type(types.ResultType{
				value_type: c.resolve_type(t.value_type, from_key)
				refs:       t.refs
			})
		}
		else {
			t
		}
	}
}

// resolve_method_fn_type returns the `FnType` of the method referenced by `callee` or `none`.
// type_method_fn_type returns the fn type of method `method` if `left` is a type (not a variable).
fn (c &Infer) type_method_fn_type(left ast.IdentExpr, method string, key ScopeKey) ?types.FnType {
	ident_key := ScopeKey.from_id(left.scope_id)
	var_opt, _ := c.facts.find_var(left.value, ident_key)
	if _ := var_opt {
		return none
	}
	type_opt, _ := c.facts.find_type(left.value, ident_key)
	t := type_opt or { return none }
	resolved := c.facts.resolve_type(t, key)
	if resolved !is types.Struct && resolved !is types.Union {
		return none
	}
	msid := c.facts.scope_id_of(resolved, key) or { return none }
	ms := c.facts.scopes[msid] or { return none }
	obj := ms.find(method) or { return none }
	if obj is types.Type {
		ft := obj.unwrap_alias()
		if ft is types.FnType {
			return ft
		}
	}
	return none
}

pub fn (c &Infer) resolve_method_fn_type(code_ast &ast.AST, scope_id string, callee ast.MemberExpr) ?types.FnType {
	left_expr := code_ast.expr(callee.left)
	key := ScopeKey.from_id(scope_id)
	if left_expr is ast.IdentExpr {
		// Allow variable shadowing module of the same name if `$load`ed ...
		if v_opt, _ := c.facts.find_var_or_error(left_expr.value, key) {
			resolved := c.facts.resolve_type(v_opt.type, key)
			if resolved.is_fn_ptr_field(callee.ident) {
				return none
			}
		} else if left_expr.value in c.facts.all_imports {
			return none
		}
	}
	receiver_type := c.infer_type_from_expr(code_ast, key, left_expr) or { return none }
	ref_resolved := c.facts.resolve_type(receiver_type, key, ptr: false)
	if ref_resolved.is_ref() {
		base := ref_resolved.with_refs(0)
		if base is types.Primitive || base is types.Void {
			if msid := c.facts.scope_id_of(ref_resolved, key) {
				ms_key := ScopeKey.from_id(msid)
				if t_opt, _ := c.facts.find_type_or_error(callee.ident, ms_key, var_refs: false) {
					ft := t_opt.unwrap_alias()
					if ft is types.FnType {
						return ft
					}
				}
			}
			return none
		}
	}
	resolved := c.resolve_type(receiver_type.default_type(), key)
	if resolved is types.Array || resolved is types.FixedArray {
		if mid := c.array_method_scope_id(resolved, key, callee.ident) {
			ms_key := ScopeKey.from_id(mid.all_before_last('.'))
			found, _ := c.facts.find_type(callee.ident, ms_key, var_refs: false)
			if t_opt := found {
				ft := t_opt.unwrap_alias()
				if ft is types.FnType {
					return ft
				}
			}
		}
	}
	if resolved is types.Map {
		if mid := c.facts.scope_id_of_user_map_method(key, c.concrete_container_ident(resolved,
			key), callee.ident)
		{
			ms_key := ScopeKey.from_id(mid.all_before_last('.'))
			found, _ := c.facts.find_type(callee.ident, ms_key, var_refs: false)
			if t_opt := found {
				ft := t_opt.unwrap_alias()
				if ft is types.FnType {
					return ft
				}
			}
		}
	}
	if method_scope_id := c.facts.scope_id_of(resolved, key) {
		if ms := c.facts.scopes[method_scope_id] {
			if obj := ms.find(callee.ident) {
				if obj is types.Type {
					ft := obj.unwrap_alias()
					if ft is types.FnType {
						return ft
					}
				}
			}
		}
	}
	// method declared *outside* the scope of its receiver type...
	if resolved is types.Struct || resolved is types.Union || resolved is types.Enum {
		if outside := c.facts.scope_id_of_outside_method(key, resolved.ident(ptr: false),
			callee.ident)
		{
			found, _ := c.facts.find_type(callee.ident, ScopeKey.from_id(outside), var_refs: false)
			if t_opt := found {
				ft := t_opt.unwrap_alias()
				if ft is types.FnType {
					return ft
				}
			}
		}
	}
	// `resolved` may still be a `TRef` (e.g. a struct field of alias type)
	full_resolved := c.facts.resolve_type(resolved, key)
	if full_resolved is types.Alias {
		unwrapped := c.facts.resolve_type(full_resolved, key, alias: true)
		if method_scope_id := c.facts.scope_id_of(unwrapped, key) {
			ms_key := ScopeKey.from_id(method_scope_id)
			found, _ := c.facts.find_type(callee.ident, ms_key, var_refs: false)
			if t_opt := found {
				ft := t_opt.unwrap_alias()
				if ft is types.FnType {
					return ft
				}
			}
		}
	}
	return none
}

// ResolvedEnumAccess describes an enum type `<EnumName>.<field>` or `<module>.<EnumName>.<field>` MemberExpr access.
pub struct ResolvedEnumAccess {
pub:
	enum_type        types.Enum
	defined_scope_id string
	label            string // name of the enum, e.g. `Shape` or `mem.AllocatorMode`
}

// resolve_enum_member_access returns the enum type referenced by `expr` or `none` if the type is not an enum.
pub fn (c &Infer) resolve_enum_member_access(code_ast &ast.AST, expr ast.MemberExpr, scope_key ScopeKey) ?ResolvedEnumAccess {
	left := code_ast.expr(expr.left)
	if left is ast.IdentExpr {
		type_opt, type_scope := c.facts.find_type(left.value, scope_key)
		if t := type_opt {
			unwrapped := c.facts.resolve_type(t, ScopeKey.from_id(type_scope.name),
				alias: true
			)
			if unwrapped is types.Enum {
				enum_with_ident := types.Enum{
					ident:    left.value
					scope_id: unwrapped.scope_id
					as_type:  unwrapped.as_type
					fields:   unwrapped.fields
				}
				return ResolvedEnumAccess{
					enum_type:        enum_with_ident
					defined_scope_id: type_scope.name
					label:            left.value
				}
			}
		}
	} else if left is ast.MemberExpr {
		inner_left := code_ast.expr(left.left)
		if inner_left is ast.IdentExpr {
			if module_ast := c.facts.module_ast_of(inner_left.value, scope_key) {
				mod_key := ScopeKey.from_id(module_ast.scope_id)
				type_opt, type_scope := c.facts.find_type(left.ident, mod_key)
				if t := type_opt {
					unwrapped := c.facts.resolve_type(t, mod_key, alias: true)
					if unwrapped is types.Enum {
						enum_with_ident := types.Enum{
							ident:    left.ident
							scope_id: unwrapped.scope_id
							as_type:  unwrapped.as_type
							fields:   unwrapped.fields
						}
						return ResolvedEnumAccess{
							enum_type:        enum_with_ident
							defined_scope_id: type_scope.name
							label:            '${inner_left.value}.${left.ident}'
						}
					}
				}
			}
		}
	}
	return none
}

// map_concrete resolves `t` (aliases + Deferred) and resolves untyped primitives to their default type.
pub fn (c &Infer) map_concrete(t types.Type, key ScopeKey) types.Type {
	rt0 := c.facts.resolve_type(t, key, alias: true, ptr: false)
	rt := if rt0 is types.Deferred {
		type_opt, _ := c.facts.find_type(rt0.ident, ScopeKey.from_id(rt0.scope_id))
		if ft := type_opt {
			found := c.facts.resolve_type(ft, key, alias: true, ptr: false)
			found.with_refs(found.refs() + rt0.refs)
		} else {
			rt0
		}
	} else {
		rt0
	}
	if rt is types.Primitive {
		return match rt.type {
			.untyped_int { types.Type(types.primitive(.int)) }
			.untyped_float { types.Type(types.primitive(.f64)) }
			.untyped_bool { types.Type(types.primitive(.bool)) }
			.untyped_rune { types.Type(types.primitive(.u32)) }
			else { rt }
		}
	}
	if rt is types.Array {
		return types.Array{
			value_type: c.map_concrete(rt.value_type, key)
			refs:       rt.refs
		}
	}
	if rt is types.Map {
		return types.Map{
			key_type:   c.map_concrete(rt.key_type, key)
			value_type: c.map_concrete(rt.value_type, key)
			refs:       rt.refs
		}
	}
	return rt
}

// array_method_scope_id returns the scope id of user/generated method `method` of array `resolved` (`[]T`/`[N]T`).
pub fn (c &Infer) array_method_scope_id(resolved types.Type, key ScopeKey, method string) ?string {
	arr_ident := c.concrete_container_ident(resolved, key)
	elem := match resolved {
		types.Array { c.map_concrete(resolved.value_type, key) }
		types.FixedArray { c.map_concrete(resolved.value_type, key) }
		else { types.c_type_unknown }
	}
	elem_scope_id := match elem {
		types.Struct, types.Union, types.Enum { elem.scope_id }
		else { '' }
	}
	if elem_scope_id != '' {
		candidate := '${elem_scope_id}.${arr_ident}'
		if scope := c.facts.scopes[candidate] {
			if scope.find(method) != none {
				return '${candidate}.${method}'
			}
		}
	}
	return c.facts.scope_id_of_user_array_method(key, arr_ident, method)
}

// concrete_container_ident returns `resolved`'s `.ident()`.
// Untyped element/key/value primitives gets their concrete defaults:
// - `[]untyped int` -> `[]int`
// - `#[untyped int]untyped int` -> `#[int]int`
pub fn (c &Infer) concrete_container_ident(resolved types.Type, key ScopeKey) string {
	if resolved is types.Map {
		return types.Map{
			key_type:   c.map_concrete(resolved.key_type, key)
			value_type: c.map_concrete(resolved.value_type, key)
		}.ident()
	}
	if resolved is types.Array {
		return types.Array{
			value_type: c.map_concrete(resolved.value_type, key)
		}.ident()
	}
	return resolved.ident()
}
