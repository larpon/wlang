// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import w
import w.ast
import w.facts { ScopeKey }
import w.infer as _ { Infer }
import w.token { Token }
import w.types
import w.bytecode as bc

// parse_integer_literal returns `s` as `bc.Value` of type `target`.
// NOTE: `s` may contain leading `-` for negative values...
fn parse_integer_literal(m &Memory, s string, target w.Type) bc.Value {
	_, u, negative := w.parse_integer_literal(s) or { return m.make_value(int(0)) }
	signed := if negative { -i64(u) } else { i64(u) }
	match target {
		.i8 { return m.make_value(i8(signed)) }
		.i16 { return m.make_value(i16(signed)) }
		.i32 { return m.make_value(i32(signed)) }
		.int { return m.make_value(int(signed)) }
		.i64 { return m.make_value(signed) }
		.isize { return m.make_value(isize(signed)) }
		.u8 { return m.make_value(u8(u)) }
		.u16 { return m.make_value(u16(u)) }
		.u32 { return m.make_value(u32(u)) }
		.u64 { return m.make_value(u) }
		.usize { return m.make_value(usize(u)) }
		else {}
	}
	if negative {
		if u <= u64(w.c_i32_max) + 1 {
			return m.make_value(int(-i64(u)))
		}
		return m.make_value(-i64(u))
	}
	if u <= u64(w.c_i32_max) {
		return m.make_value(int(u))
	}
	if u <= w.c_u32_max {
		return m.make_value(u32(u))
	}
	if u <= u64(w.c_i64_max) {
		return m.make_value(i64(u))
	}
	return m.make_value(u)
}

// parse_rune_literal parses a rune literal into a single Unicode codepoint (`rune` in V).
// TODO: collect supported escapes some also used in `parser/utils.v:parse_string_expr_value`, this has `\`` also.
fn parse_rune_literal(stripped string) rune {
	if stripped.len == 0 {
		return rune(0)
	}
	mut result := []u8{cap: stripped.len}
	mut i := 0
	for i < stripped.len {
		if stripped[i] == `\\` && i + 1 < stripped.len {
			next := stripped[i + 1]
			match next {
				`n` {
					result << `\n`
				}
				`t` {
					result << `\t`
				}
				`r` {
					result << `\r`
				}
				`\\` {
					result << `\\`
				}
				`0` {
					result << 0
				}
				`"` {
					result << `"`
				}
				`'` {
					result << `'`
				}
				`\`` {
					result << `\``
				}
				else {
					result << stripped[i]
					i += 1
					continue
				}
			}
			i += 2
		} else {
			result << stripped[i]
			i += 1
		}
	}
	decoded := result.bytestr()
	rs := decoded.runes()
	if rs.len == 0 {
		return rune(0)
	}
	return rs[0]
}

pub fn (mut c Compiler) expr(id ast.ExprId) {
	expr := c.ast.expr(id)
	match expr {
		ast.ContextExpr {
			c.emit_op(.get_context)
		}
		ast.EnumValueExpr {
			// Should have been rewritten to MemberExpr by the CAT rewrite step
			panic('(${@FILE_LINE}) EnumValueExpr ".${expr.ident}" should have been rewritten to MemberExpr by the CAT')
		}
		ast.CompTimeConstExpr {
			// Should have been resolved to a literal by the CAT comptime step
			panic('(${@FILE_LINE}) CompTimeConstExpr "@${expr.namespace}.${expr.ident}" should have been resolved by the CAT')
		}
		ast.NilExpr {
			c.emit_op(.nil)
		}
		ast.PrefixExpr {
			if expr.operator.kind == .amp {
				// Count the chain of & prefixes and extract the innermost expression.
				// &ident (depth 1): addr_of
				// &&ident (depth 2): load + deref
				// &&&&ident (depth 4): load + 2 derefs
				// Odd depth >= 3: error (addr_of on a stack value is not supported)
				mut depth := 1
				mut cur := c.ast.expr(expr.right)
				for {
					if mut cur is ast.PrefixExpr {
						if cur.operator.kind == .amp {
							depth += 1
							cur = c.ast.expr(cur.right)
							continue
						}
					}
					break
				}
				if mut cur is ast.IdentExpr {
					ident := cur.value
					if depth == 1 {
						// &ident = address of the variable placement/storage in memory
						symbol := c.resolve_var(ident) or {
							c.error('resolving "${ident}" for address-of failed: ${err.msg()}',
								pos: expr.operator.pos()
							)
							return
						}
						c.emit_addr_of_symbol(symbol, expr.operator.pos())
					} else if depth % 2 == 0 {
						// &&ident, &&&&ident, ... - load + N-1 loads through the pointer
						symbol := c.resolve_var(ident) or {
							c.error('resolving "${ident}" for dereference failed: ${err.msg()}',
								pos: expr.operator.pos()
							)
							return
						}
						c.load_symbol(symbol)
						for _ in 0 .. depth / 2 {
							c.emit_load_pointee(cur, cur.scope_id)
						}
					} else {
						// &&&ident, &&&&&ident, ... - cannot take address of a dereferenced value
						c.error('cannot take address of a dereferenced value (odd & depth ${depth})',
							pos: expr.operator.pos()
						)
					}
				} else if depth == 1 && (cur is ast.MemberExpr || cur is ast.IndexExpr) {
					// `&s.field` / `&a[i]`
					c.expr(expr.right)
					mut op_code := unsafe { bc.OpCode(c.fun.chunk.code[c.i_last_op]) }
					if op_code == .reinterpret {
						c.remove_last_op()
						c.i_last_op = c.i_prev_op
						op_code = unsafe { bc.OpCode(c.fun.chunk.code[c.i_last_op]) }
					}
					if op_code == .load {
						c.remove_last_op()
					} else {
						c.error('(${@FILE_LINE}) cannot take the address of this expression (no load to drop, got ${op_code})',
							pos: expr.operator.pos()
						)
					}
				} else {
					c.error('"&" only supported on identifiers, fields and elements',
						pos:     expr.operator.pos()
						details: w.Details{
							text: 'Use `instance := &Type{}; func(instance)` instead of `func(&Type{})`'
						}
					)
				}
			} else {
				c.expr(expr.right)
				if expr.operator.kind == .dash {
					c.emit_op(.negate)
				} else if expr.operator.kind == .not {
					c.emit_op(.not)
				} else if expr.operator.kind == .bit_not {
					c.emit_op(.bit_not)
				} else if expr.operator.kind == .star {
					c.emit_load_pointee(c.ast.expr(expr.right), c.ast.scope_id)
				} else {
					c.error('only "-", "!", "~", "&" and "*" allowed in front of expressions',
						pos: expr.operator.pos()
					)
				}
			}
		}
		ast.GroupExpr {
			c.expr(expr.expr)
		}
		ast.InfixExpr {
			mut chain := []ast.InfixExpr{}
			defer { unsafe { chain.free() } }
			mut node := expr
			mut leaf_id := expr.left
			for {
				chain << node
				left := c.ast.expr(node.left)
				if left is ast.InfixExpr {
					node = left
				} else {
					leaf_id = node.left
					break
				}
			}
			c.expr(leaf_id)
			for i := chain.len - 1; i >= 0; i-- {
				n := chain[i]
				if n.operator.kind in [.and, .or]! {
					// Logical expressions &&, ||
					after_left_jump_pos := if n.operator.kind == .and {
						c.emit_jump(.jump_if_false)
					} else {
						c.emit_jump(.jump_if_true)
					}
					c.emit_op(.pop)
					c.expr(n.right)
					c.patch_jump(after_left_jump_pos, c.code_end())
				} else {
					c.expr(n.right)
					c.operator(n.operator)
				}
			}
		}
		ast.BasicLitExpr {
			match expr.kind {
				.integer {
					c.emit_constant(parse_integer_literal(c.memory(), expr.value, expr.type))
				}
				.float {
					raw := expr.value.replace('_', '') // like cgen's gen_basic_lit
					if expr.type == .f32 {
						c.emit_constant(f32(raw.f64()))
					} else {
						// `.unknown` ... default to `f64`
						c.emit_constant(raw.f64())
					}
				}
				.string {
					c.emit_constant(c.memory().string_value(expr.value))
				}
				.cstring {
					ptr := c.memory().alloc_cstring(expr.value)
					c.emit_constant(ptr)
				}
				.bool {
					if expr.value == 'true' {
						c.emit_op(.true)
					} else {
						c.emit_op(.false)
					}
				}
				.rune {
					c.emit_constant(parse_rune_literal(expr.value))
				}
			}
		}
		ast.IdentExpr {
			var_ident := expr.value
			mut mfacts := c.facts()
			if var, _ := mfacts.find_var_or_error(var_ident, ScopeKey.from_id(expr.scope_id)) {
				if foreign := var.foreign.get() {
					c.emit_ffi_var(.read_ffi_var, bc.FFISymbol.make_var(var_ident, var.type,
						foreign))
					return
				}
			}
			symbol := c.resolve_module_var(var_ident) or {
				for stmt_id in c.ast.body {
					stmt := c.ast.stmt(stmt_id)
					if stmt is ast.DeclStmt {
						if stmt.ident == var_ident {
							value_expr := c.ast.expr(stmt.value)
							if value_expr is ast.FnExpr {
								if value_expr.is_method {
									continue
								}
								if !value_expr.foreign.present {
									// The ident refers to a top level fn decl in the AST - compile it...
									c.compile_top_level_fn(c.ast, stmt.value)
									return
								}
							}
							break
						}
					}
				}
				// TODO: is this optimal?
				// A module function may reference a builtin free function (e.g. `eprint`) and builtin fns are injected into the
				// program AST, not the module's ...
				if c.compile_module_fn_ref(var_ident) {
					return
				}
				c.error('resolving of "${var_ident}" failed: ${err.msg()}',
					pos:     expr.pos
					details: c.make_declare_help_details()
				)
				return
			}
			c.load_symbol(symbol)
		}
		ast.AssignExpr {
			if expr.operator.kind != .assign {
				c.error('only "=" allowed in assignment expressions, got "${expr.operator.kind}"',
					pos: expr.operator.pos()
				)
				return
			}
			// `_ = <right expr>` eval and discard
			left := c.ast.expr(expr.left)
			if left is ast.IdentExpr && left.value == w.c_ignore_ident {
				c.expr(expr.right)
				c.emit_op(.pop)
				return
			}
			// emit operations for the ident / accessor
			c.expr(expr.left)

			// TODO: (/start) these lookups and checks for const / declared is very slow, they should be done in a
			// CAT check step beforehand somehow or alternatively by using a ".get_global_const" (so we know it is a const)
			// - also track declarations?!

			// Check that c.i_last_op is a valid access also (for undefined/first variables)
			if u32(c.i_last_op) >= c.code_end() {
				c.error('can not assign to undeclared variable',
					pos:     expr.operator.pos()
					details: c.make_declare_help_details()
				)
				return
			}

			mut op_code := unsafe { bc.OpCode(c.fun.chunk.code[c.i_last_op]) }

			mut union_field_type := w.Type.unknown
			if op_code == .reinterpret {
				union_field_type = unsafe { w.Type(c.fun.chunk.code[c.i_last_op + 1]) }
				c.remove_last_op()
				c.i_last_op = c.i_prev_op
				op_code = unsafe { bc.OpCode(c.fun.chunk.code[c.i_last_op]) }
			}

			if op_code == .load {
				type_id := c.fun.chunk.read_u16_from(c.i_last_op + 1)
				c.remove_last_op()
				c.expr(expr.right)
				if union_field_type != .unknown {
					c.emit_op_byte(.cast, u8(union_field_type))
					c.emit_byte(0)
				}
				c.emit_op_short(.store, type_id)
				return
			}

			// handles `context = <expr>` (full context replacement)
			if op_code == .get_context {
				// TODO: should only be allowed for internals - probably needs a checker check
				c.expr(expr.right)
				c.emit_op_short(.store, c.context_type_id())
				return
			}

			// handles assign of FFI variables `<$foreign ident> = <expr>`
			if op_code == .read_ffi_var {
				b0 := u32(c.fun.chunk.code[c.i_last_op + 1])
				b1 := u32(c.fun.chunk.code[c.i_last_op + 2])
				b2 := u32(c.fun.chunk.code[c.i_last_op + 3])
				b3 := u32(c.fun.chunk.code[c.i_last_op + 4])
				const_idx := (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
				c.remove_last_op()
				c.expr(expr.right)
				c.emit_op_u32(.write_ffi_var, const_idx)
				return
			}

			if op_code !in [bc.OpCode.get_global, .get_local]! {
				c.error('Unexpected OpCode (op_code == ${op_code})',
					pos:     expr.operator.pos()
					details: c.make_declare_help_details()
				)
				return
			}
			assert bc.Chunk.instruction_operands(op_code) == 2

			// Retrieve the global index sat by the emitted `get_global/get_local` OpCode
			global_index := c.fun.chunk.read_u16_from(c.i_last_op + 1)
			// ident := c.fun.chunk.constants[global_index] as string
			// if sym := c.lookup_var(ident) {
			//      if sym.is_const {
			// 			c.error('variable "${ident}" is already defined as constant', pos: expr.operator.pos())
			// 			return
			//      }
			// }
			// dump(ident)

			// for _, sym in c.symbols {
			// 	if sym.index == global_index && sym.is_const == true {
			// 		c.error('can not assign to const value "${ident}". Use `:=` to declare a variable mutable',
			// 			pos: expr.operator.pos()
			// 		)
			// 		return
			// 	}
			// }
			// TODO: (/end)

			if op_code == .get_local {
				if type_id := c.ref_params[global_index] {
					c.expr(expr.right)
					c.emit_op_short(.store, type_id)
					return
				}
			}

			// Remove the get_global/get_local emitted by c.expr(expr.left) above it is only needed
			// to determine the variable index, not to push a runtime value.
			c.remove_last_op()

			// emit operations for the value
			c.expr(expr.right)
			//
			if op_code == .get_global {
				c.emit_op_short(.set_global, global_index)
			} else if op_code == .get_local {
				c.emit_op_short(.set_local, global_index)
			} else {
				panic('unsupported OpCode ${op_code}')
			}
		}
		ast.UnionOrStructInitExpr {
			// TODO: this should ideally be statically checked in a CAT check step
			assert expr.fields.len <= w.c_max_struct_fields
			ident := expr.type_ident
			// TODO: this should ideally be statically checked in a CAT check step
			kind_str := if expr.is_union { 'union' } else { 'struct' }
			mut mfacts := c.facts()
			init_type, _ := mfacts.find_type_or_error(ident, ScopeKey.from_id(expr.origin_scope_id),
				skip_fns: true
			) or {
				c.error('(${@FILE_LINE}) resolving of ${kind_str} "${ident}" in scope "${expr.origin_scope_id}" failed: ${err.msg()}',
					pos:     expr.pos
					details: c.make_declare_help_details()
				)
				return
			}
			resolved_init := mfacts.resolve_type(init_type, ScopeKey.from_id(expr.origin_scope_id),
				nested: true
				alias:  true
				ptr:    false
			)
			type_id := c.rt_type_id(resolved_init, expr.origin_scope_id)
			if type_id == bc.c_rt_none {
				c.error('(${@FILE_LINE}) could not describe ${kind_str} "${ident}" at runtime',
					pos: expr.pos
				)
				return
			}

			c.emit_aggregate_storage(type_id)
			for kv_pair in expr.fields {
				key_ident := kv_pair.key_as_string(c.ast)
				c.emit_op(.dup)
				field_tid := c.emit_field_addr(type_id, key_ident, expr.pos)
				c.expr(kv_pair.value)
				if expr.is_union {
					ft := c.rt_types().get(field_tid)
					if ft.kind == .prim && ft.prim != .bool {
						c.emit_op_byte(.cast, u8(ft.prim))
						c.emit_byte(0)
					}
				}
				c.emit_op_short(.store, field_tid)
			}
			// NOTE: see `Compiler` `decl_stmt` for handling of `expr.methods`
			c.emit_op_short(.load, type_id)
		}
		ast.MemberExpr {
			ident := expr.ident
			if access := c.facts().access_table.access_of(c.ast.scope_id, id) {
				$if trace_access_table ? {
					eprintln('${@FN} fast id=${id} ident=${ident} kind=${access.kind} method_scope_id="${access.method_scope_id}"')
				}
				match access.kind {
					.field {
						c.expr(expr.left)
						base_tid := c.base_type_id(expr.left, expr.scope_id)
						if !c.emit_field_read(base_tid, ident, expr.pos) {
							c.error('(${@FILE_LINE}) "${c.rt_types().get(base_tid).ident}" has no field "${ident}" (left is a ${c.ast.expr(expr.left).type_name()})',
								pos: expr.pos
							)
							return
						}
						if access.reinterpret_type != .unknown {
							c.emit_op_byte(.reinterpret, u8(access.reinterpret_type))
						}
						return
					}
					.method {
						c.emit_method_global(access.method_scope_id, expr.pos)
						return
					}
					.enum_value {
						c.emit_enum_constant(access.enum_ident, access.type_scope_id,
							access.enum_value)
						return
					}
					else {
						panic('(${@FILE_LINE}) unexpected access.kind ${access.kind} at "${ident}"')
					}
				}
			}
			mut ungrouped_left := expr.left
			for {
				ungrouped_expr := c.ast.expr(ungrouped_left)
				if ungrouped_expr is ast.GroupExpr {
					ungrouped_left = ungrouped_expr.expr
				} else {
					break
				}
			}
			left_expr := c.ast.expr(ungrouped_left)
			if left_expr is ast.ContextExpr {
				// Look up the Context struct type to distinguish fields from methods
				mut mfacts := c.facts()
				type_opt, type_scope := mfacts.find_type_or_error(w.c_builtin_context_ident,
					ScopeKey.from_id(w.c_global_ident)) or {
					// Fallback. Assume field access ...
					c.emit_context_field(ident, expr.pos)
					return
				}
				if type_opt is types.Struct {
					if type_opt.has_field(ident) {
						c.emit_context_field(ident, expr.pos)
					} else {
						method_scope_id := '${type_scope.name}.${w.c_builtin_context_ident}.${ident}'
						c.emit_method_global(method_scope_id, expr.pos)
					}
				} else {
					c.emit_context_field(ident, expr.pos)
				}
			} else if left_expr is ast.IdentExpr {
				ident_left := left_expr.value
				key := ScopeKey.from_id(expr.scope_id)
				obj_opt, _ := c.facts().find_object(ident_left, key, skip_type_scopes: true)
				if obj_opt != none {
					obj_type := obj_opt.type()
					if obj_type.is_ref() && obj_type.with_refs(0) is types.FixedArray {
						c.emit_fixed_array_member(obj_type.with_refs(0) as types.FixedArray,
							true, expr, ident)
					} else if obj_type.is_ref() && obj_type.with_refs(0) is types.Alias {
						c.emit_alias_member(obj_type.with_refs(0) as types.Alias, expr,
							ident)
					} else if obj_type.is_ref() && obj_type.with_refs(0) is types.Array {
						c.emit_array_member(obj_type.with_refs(0) as types.Array, expr,
							ident)
					} else if obj_type.is_ref() {
						mut mfacts := c.facts()
						inner_resolved, resolved_scope := mfacts.find_type_or_error(obj_type.ident(
							ptr: false
						), ScopeKey.from_id(expr.scope_id)) or {
							panic('(${@FILE_LINE}) could not resolve referenced inner type "${obj_type.ident(
								ptr: false
							)}": ${err.msg()}')
						}
						match inner_resolved {
							types.Struct {
								if inner_resolved.has_field(ident) {
									c.emit_member_field_access(expr, ident)
								} else {
									method_scope_id := '${resolved_scope.name}.${inner_resolved.ident}.${ident}'
									c.emit_method_global(method_scope_id, expr.pos)
								}
							}
							types.Union {
								if inner_resolved.has_field(ident) {
									c.emit_member_field_access(expr, ident)
								} else {
									method_scope_id := '${resolved_scope.name}.${inner_resolved.ident}.${ident}'
									c.emit_method_global(method_scope_id, expr.pos)
								}
							}
							types.Enum {
								if inner_resolved.has_field(ident) {
									field := inner_resolved.get_field(ident) or {
										panic('unreachable')
									}
									c.emit_enum_value(inner_resolved, field.value)
								} else {
									method_scope_id := '${resolved_scope.name}.${inner_resolved.ident}.${ident}'
									c.emit_method_global(method_scope_id, expr.pos)
								}
							}
							types.Alias {
								c.emit_alias_member(inner_resolved, expr, ident)
							}
							else {
								method_scope_id := '${w.c_global_ident}.${obj_type.method_receiver_ident()}.${ident}'
								if !c.try_emit_method_global(method_scope_id, expr.pos) {
									pointee := obj_type.ident(ptr: false)
									c.error('member access `.${ident}` on a pointer to `${pointee}` is not supported',
										pos: expr.pos
									)
								}
							}
						}
					} else if obj_type is types.Struct || obj_type is types.Union {
						obj_type_ident := obj_type.ident()
						has_field := if obj_type is types.Struct {
							obj_type.has_field(ident)
						} else if obj_type is types.Union {
							obj_type.has_field(ident)
						} else {
							false
						}
						if has_field {
							// Field: load the struct/union instance, push member name, get field
							c.emit_member_field_access(expr, ident)
						} else {
							// Method: emit get_global with the stored global index directly
							struct_key := ScopeKey.from_id(expr.scope_id)
							mut mfacts := c.facts()
							_, struct_scope := mfacts.find_type_or_error(obj_type_ident,
								struct_key, module_scopes: true) or {
								c.error('(${@FILE_LINE}) could not find type "${obj_type_ident}": ${err.msg()}',
									pos: expr.pos
								)
								return
							}
							method_scope_id := '${struct_scope.name}.${obj_type_ident}.${ident}'
							c.emit_method_global(method_scope_id, expr.pos)
						}
					} else if obj_type is types.Enum {
						if obj_type.has_field(ident) {
							// Enum field: emit Enum constant
							field := obj_type.get_field(ident) or {
								c.error('enum "${obj_type.ident}" has no field "${ident}"',
									pos: expr.pos
								)
								return
							}
							c.emit_enum_value(obj_type, field.value)
						} else {
							// Method: same pattern as struct methods
							enum_key := ScopeKey.from_id(expr.scope_id)
							mut mfacts := c.facts()
							_, enum_scope := mfacts.find_type_or_error(obj_type.ident,
								enum_key, module_scopes: true) or {
								c.error('(${@FILE_LINE}) could not find enum type "${obj_type.ident}": ${err.msg()}',
									pos: expr.pos
								)
								return
							}
							method_scope_id := '${enum_scope.name}.${obj_type.ident}.${ident}'
							c.emit_method_global(method_scope_id, expr.pos)
						}
					} else if obj_type is types.TRef {
						// Variable whose type is a TRef - resolve to actual type
						mut mfacts := c.facts()
						resolved_type, resolved_scope := mfacts.find_type_or_error(obj_type.ident,
							ScopeKey.from_id(expr.scope_id)) or {
							panic('(${@FILE_LINE}) could not resolve TRef "${obj_type.ident}": ${err.msg()}')
						}
						if resolved_type is types.Alias {
							c.emit_alias_member(resolved_type, expr, ident)
							return
						}
						if resolved_type is types.Struct || resolved_type is types.Union {
							resolved_ident := resolved_type.ident()
							has_field := if resolved_type is types.Struct {
								resolved_type.has_field(ident)
							} else if resolved_type is types.Union {
								resolved_type.has_field(ident)
							} else {
								false
							}
							if has_field {
								c.emit_member_field_access(expr, ident)
							} else {
								method_scope_id := '${resolved_scope.name}.${resolved_ident}.${ident}'
								c.emit_method_global(method_scope_id, expr.pos)
							}
						} else if resolved_type is types.Enum {
							if resolved_type.has_field(ident) {
								field := resolved_type.get_field(ident) or { panic('unreachable') }
								c.emit_enum_value(resolved_type, field.value)
							} else {
								method_scope_id := '${resolved_scope.name}.${resolved_type.ident}.${ident}'
								c.emit_method_global(method_scope_id, expr.pos)
							}
						} else {
							panic('(${@FILE_LINE}) expected struct, union or enum type for TRef "${obj_type.ident}" but got "${resolved_type.type_name()}"')
						}
					} else if obj_type is types.FixedArray {
						c.emit_fixed_array_member(obj_type, false, expr, ident)
					} else if obj_type is types.Array {
						c.emit_array_member(obj_type, expr, ident)
					} else if obj_type is types.Map {
						// Look up user methods on `#[K]V` first (registered at `<scope>.#[K]V.<m>`),
						// then fall back to the builtin `map` struct's fields/methods.
						mut mfacts := c.facts()
						if !c.try_emit_user_map_method(ScopeKey.from_id(expr.scope_id),
							obj_type.ident(), ident, expr.pos) {
							map_type_opt, map_scope := mfacts.find_type_or_error(w.c_builtin_map_ident,
								ScopeKey.from_id(w.c_global_ident)) or {
								panic('(${@FILE_LINE}) could not find builtin "map" type: ${err.msg()}')
							}
							if map_type_opt is types.Struct {
								if map_type_opt.has_field(ident) {
									c.emit_member_field_access(expr, ident)
								} else {
									method_scope_id := '${map_scope.name}.${w.c_builtin_map_ident}.${ident}'
									c.emit_method_global(method_scope_id, expr.pos)
								}
							} else {
								panic('(${@FILE_LINE}) builtin "map" should be a struct type')
							}
						}
					} else if obj_type is types.Alias {
						c.emit_alias_member(obj_type, expr, ident)
					} else if obj_type is types.String {
						// String type: resolve fields/methods against the builtin `string` struct
						mut mfacts := c.facts()
						string_type_opt, string_scope := mfacts.find_type_or_error(w.c_builtin_string_ident,
							ScopeKey.from_id(w.c_global_ident)) or {
							c.error('(${@FILE_LINE}) could not find builtin "${w.c_builtin_string_ident}" type: ${err.msg()}',
								pos: expr.pos
							)
							return
						}
						if string_type_opt is types.Struct {
							if string_type_opt.has_field(ident) {
								c.emit_member_field_access(expr, ident)
							} else {
								method_scope_id := '${string_scope.name}.${w.c_builtin_string_ident}.${ident}'
								c.emit_method_global(method_scope_id, expr.pos)
							}
						} else {
							c.error('(${@FILE_LINE}) builtin "${w.c_builtin_string_ident}" should be a struct type',
								pos: expr.pos
							)
						}
					} else if obj_type is types.Rune {
						mut mfacts := c.facts()
						_, rune_scope := mfacts.find_type_or_error(w.c_builtin_rune_ident,
							ScopeKey.from_id(w.c_global_ident)) or {
							c.error('(${@FILE_LINE}) could not find builtin "${w.c_builtin_rune_ident}" type: ${err.msg()}',
								pos: expr.pos
							)
							return
						}
						method_scope_id := '${rune_scope.name}.${w.c_builtin_rune_ident}.${ident}'
						c.emit_method_global(method_scope_id, expr.pos)
					} else if obj_type is types.Primitive {
						method_scope_id := '${w.c_global_ident}.${obj_type.ident()}.${ident}'
						c.emit_method_global(method_scope_id, expr.pos)
					} else {
						panic('(${@FILE_LINE}) expected struct, union, enum, array or string type for ("${ident_left}" left hand side) of member ${ident} but got "${obj_type.type_name()}"')
					}
				} else {
					if module_ast := c.facts().module_ast_of(ident_left, ScopeKey.from_id(expr.scope_id)) {
						module_id := module_ast.scope_id
						module_scope_key := ScopeKey.from_id(module_id)
						m_obj_opt, _ := c.facts().find_object(ident, module_scope_key)
						if m_obj_opt != none {
							mut found := false
							for mod_stmt_id in module_ast.body {
								mod_stmt := module_ast.stmt(mod_stmt_id)
								if mod_stmt is ast.DeclStmt {
									if mod_stmt.ident == ident {
										mod_value := module_ast.expr(mod_stmt.value)
										if mod_value is ast.FnExpr && !mod_value.is_method
											&& !mod_value.foreign.present {
											if c.try_emit_method_global(mod_value.scope_id(),
												expr.pos)
											{
												return
											}
										} else if mod_value !is ast.FnExpr {
											if sym := c.resolve_var('${module_id}.${ident}',
												globals_only: true
											)
											{
												c.load_symbol(sym)
												return
											}
										}
										c.compile_top_level_fn(&module_ast, mod_stmt.value)
										found = true
										return
									}
								}
							}
							if !found {
								panic('(${@FILE_LINE}) looking up "${ident}" expression in module ${ident_left} failed (scope ${expr.scope_id}, line ${expr.pos.line}). Nothing found. This should not happen')
							}
						}
					}
					panic('(${@FILE_LINE}) could not find type of "${ident_left}.${ident}" ("${ident_left}" left hand side) of member ${ident} at ${expr.scope_id}.
This can happen if "${ident_left}" is a module, figure out how far we can do comptime replacements in the CAT comptime step
or how much can be done at run time...')
				}
			} else if left_expr is ast.MemberExpr {
				// Check for mod.Enum.field pattern (also `alias` to `enum` `mod.AliasToEnum.field`)
				leftmost := c.ast.left_most(expr.left)
				if leftmost is ast.IdentExpr {
					module_alias := leftmost.value
					enum_type_name := left_expr.ident
					if module_ast := c.facts().module_ast_of(module_alias, ScopeKey.from_id(leftmost.scope_id)) {
						module_scope_key := ScopeKey.from_id(module_ast.scope_id)
						type_opt, _ := c.facts().find_type(enum_type_name, module_scope_key)
						if type_obj := type_opt {
							resolved := c.facts().resolve_type(type_obj, module_scope_key,
								alias: true
							)
							if resolved is types.Enum {
								if resolved.has_field(ident) {
									field := resolved.get_field(ident) or { panic('unreachable') }
									c.emit_enum_value(resolved, field.value)
									return
								}
							}
						}
					}
				}
				if expr.left == c.cur_callee_receiver {
					c.emit_injected_receiver_method(expr, ident)
					return
				}
				// Fallback of nested struct member access (e.g. `o.inner.value`)
				c.emit_member_field_access(expr, ident)
			} else if left_expr is ast.CallExpr {
				callee_expr := c.ast.expr(left_expr.callee)
				if callee_expr is ast.IdentExpr {
					key := ScopeKey.from_id(expr.scope_id)
					mut mfacts := c.facts()
					fn_type_opt, _ := mfacts.find_type(callee_expr.value, key)
					if fn_type := fn_type_opt {
						if fn_type is types.FnType {
							c.emit_call_result_member(fn_type, callee_expr.value, expr,
								ident)
							return
						}
					}
				} else if callee_expr is ast.MemberExpr {
					if fn_type := c.module_fn_type(callee_expr) {
						// `mod.fn(...).<ident>`
						c.emit_call_result_member(fn_type, callee_expr.ident, expr, ident)
						return
					}
					// `recv.method(...).<ident>`
					inf := Infer{
						facts: c.facts()
					}
					if fn_type := inf.resolve_method_fn_type(c.ast, expr.scope_id, callee_expr) {
						c.emit_call_result_member(fn_type, callee_expr.ident, expr, ident)
						return
					}
				}
				fn_name := c.facts().call_expr_fn_name(c.ast, left_expr)
				if fn_type := c.callee_fn_value_type(callee_expr, expr.scope_id) {
					// variable or struct field containing a function. For example: `x` in `fn f() {}; x := f`
					c.emit_call_result_member(fn_type, fn_name, expr, ident)
					return
				}
				c.error('(${@FILE_LINE}) could not resolve return type of call "${fn_name}(...)" for member access on "${ident}"',
					pos: expr.pos
				)
			} else if left_expr is ast.BasicLitExpr {
				prim_ident := match left_expr.kind {
					.rune { w.c_builtin_rune_ident }
					.string { w.c_builtin_string_ident }
					.bool { w.c_builtin_bool_ident }
					.integer { w.c_builtin_int_ident }
					.float { w.c_builtin_f64_ident }
					else { '' }
				}
				if prim_ident == '' {
					c.error('(${@FILE_LINE}) member access on literal of kind ${left_expr.kind} is not supported',
						pos: expr.pos
					)
					return
				}
				mut mfacts := c.facts()
				method_scope_id := if left_expr.kind == .rune || left_expr.kind == .string {
					_, scope := mfacts.find_type_or_error(prim_ident, ScopeKey.from_id(expr.scope_id)) or {
						c.error('(${@FILE_LINE}) could not find builtin "${prim_ident}" type: ${err.msg()}',
							pos: expr.pos
						)
						return
					}
					'${scope.name}.${prim_ident}.${ident}'
				} else {
					'${w.c_global_ident}.${prim_ident}.${ident}'
				}
				c.emit_method_global(method_scope_id, expr.pos)
			} else if left_expr is ast.IndexExpr {
				// `arr[i].field`
				c.emit_member_field_access(expr, ident)
			} else if left_expr is ast.UnionOrStructInitExpr {
				// `Struct{...}.field` / `Struct{...}.method`
				key := ScopeKey.from_id(expr.scope_id)
				mut mfacts := c.facts()
				type_opt, type_scope := mfacts.find_type_or_error(left_expr.type_ident,
					key, module_scopes: true) or {
					c.error('(${@FILE_LINE}) could not find type "${left_expr.type_ident}": ${err.msg()}',
						pos: expr.pos
					)
					return
				}
				has_field := match type_opt {
					types.Struct { type_opt.has_field(ident) }
					types.Union { type_opt.has_field(ident) }
					else { false }
				}
				if has_field {
					c.emit_member_field_access(expr, ident)
				} else {
					method_scope_id := '${type_scope.name}.${left_expr.type_ident}.${ident}'
					c.emit_method_global(method_scope_id, expr.pos)
				}
			} else if left_expr is ast.CastExpr {
				// `int(expr).method()`
				target := left_expr.type.unwrap_alias()
				if target is types.Primitive {
					method_scope_id := '${w.c_global_ident}.${target.ident()}.${ident}'
					c.emit_method_global(method_scope_id, expr.pos)
				} else {
					panic('(${@FILE_LINE}) member access on cast to "${left_expr.type.ident()}" is not supported')
				}
			} else {
				panic('(${@FILE_LINE}) unexpected type "${left_expr.type_name()}" of left hand side of `MemberExpr` of member ${ident}')
			}
		}
		ast.ArrayInitExpr {
			if expr.is_fixed {
				c.fixed_array_init_expr(expr, expr.type as types.FixedArray)
			} else {
				panic('(${@FILE_LINE}) ArrayInitExpr should have been desugared by the CAT rewrite step')
			}
		}
		ast.MapInitExpr {
			panic('(${@FILE_LINE}) MapInitExpr should have been desugared by `rewrite_map_exprs`')
		}
		ast.IndexExpr {
			c.index_expr(expr)
		}
		ast.FnExpr {
			c.fn_expr(expr)
		}
		ast.CallExpr {
			c.call_expr(expr)
		}
		ast.CompTimeExpr {
			c.comp_time_expr(expr)
		}
		ast.IfExpr {
			c.if_expr(expr)
		}
		ast.CastExpr {
			if enum_type, enum_value := c.const_enum_cast_value(expr) {
				c.emit_enum_value(enum_type, enum_value)
				return
			}
			if sig := c.c_callback_sig(expr) {
				c.expr(expr.expr)
				index := c.fun.chunk.add_constant(c.memory().string_value(sig))
				c.emit_op_u32(.c_callback, u32(index))
				return
			}
			c.expr(expr.expr)
			target := expr.type.unwrap_alias()
			if target.is_ref() {
				// `&Type(x)`
				pointee := target.with_refs(target.refs() - 1)
				if pointee is types.Primitive && !pointee.is_ref()
					&& pointee.type in w.c_typed_primitives {
					c.emit_op_byte(.cast, u8(pointee.type))
					c.emit_byte(1)
				} else if pointee is types.Void {
					// `&void(x)`
					c.emit_op_byte(.cast, u8(w.Type.void))
					c.emit_byte(1)
				}
			} else if target is types.Primitive {
				c.emit_op_byte(.cast, u8(target.type))
				c.emit_byte(0)
			} else {
				c.error('(${@FILE_LINE}) cast to type "${expr.type.ident()}" is not supported',
					pos: expr.pos
				)
			}
		}
		ast.ErrorExpr {
			c.error(expr.value.text, pos: expr.pos, details: expr.value.details)
		}
		ast.StringInterLitExpr {
			panic('(${@FILE_LINE}) Unexpected StringInterLitExpr reached. CAT should have desugared it')
		}
		ast.ChanExpr {
			panic('(${@FILE_LINE}) Unexpected ChanExpr{.${expr.kind}} reached at ${expr.pos}, it should have been desugared by the parser')
		}
		ast.MarkExpr {
			panic('(${@FILE_LINE}) Unexpected MarkExpr{.${expr.kind}} reached at ${expr.pos}')
		}
	}
}

pub fn (mut c Compiler) operator(tok Token) {
	match tok.kind {
		.plus {
			c.emit_op(.add)
		}
		.dash {
			c.emit_op(.subtract)
		}
		.star {
			c.emit_op(.multiply)
		}
		.slash {
			c.emit_op(.divide)
		}
		.eq {
			c.emit_op(.eq)
		}
		.ne {
			c.emit_op(.eq)
			c.emit_op(.not)
		}
		.lt {
			c.emit_op(.lt)
		}
		.le {
			c.emit_op(.le)
		}
		.gt {
			c.emit_op(.gt)
		}
		.ge {
			c.emit_op(.ge)
		}
		.not {
			c.emit_op(.not)
		}
		.amp {
			c.emit_op(.bit_and)
		}
		.pipe {
			c.emit_op(.bit_or)
		}
		.xor {
			c.emit_op(.bit_xor)
		}
		.mod {
			c.emit_op(.mod)
		}
		.left_shift {
			c.emit_op(.shl)
		}
		.right_shift {
			c.emit_op(.shr)
		}
		.unsigned_right_shift {
			c.emit_op(.ushr)
		}
		else {
			panic('Unexpected operator token kind: "${tok.kind}"')
		}
	}
}

// emit_injected_receiver_method emits the method `ident` of `expr`.
fn (mut c Compiler) emit_injected_receiver_method(expr ast.MemberExpr, ident string) {
	key := ScopeKey.from_id(expr.scope_id)
	inf := Infer{
		facts: c.facts()
	}
	left_expr := c.ast.expr(expr.left)
	recv_type := inf.infer_type_from_expr(c.ast, key, left_expr) or { return }
	resolved := c.facts().resolve_type(recv_type, key, ptr: false)
	info := c.facts().resolve_member(resolved, ident, key) or {
		c.error('`${resolved.ident(ptr: false)}` has no field or method `${ident}`', pos: expr.pos)
		return
	}
	if info.kind == .field {
		c.emit_member_field_access(expr, ident)
		return
	}
	c.emit_method_global(info.method_scope_id, expr.pos)
}

fn (mut c Compiler) callee_fn_value_type(callee ast.Expr, scope_id string) ?types.FnType {
	key := ScopeKey.from_id(scope_id)
	inf := Infer{
		facts: c.facts()
	}
	callee_type := inf.infer_type_from_expr(c.ast, key, callee) or { return none }
	mut mfacts := c.facts()
	resolved := mfacts.resolve_type(callee_type, key, alias: true)
	if resolved is types.FnType {
		return resolved
	}
	return none
}

// emit_call_result_member compiles `<call>.<ident>` where `fn_type` is the type of <call> (function or method).
fn (mut c Compiler) emit_call_result_member(fn_type types.FnType, fn_ident string, expr ast.MemberExpr, ident string) {
	key := ScopeKey.from_id(expr.scope_id)
	mut mfacts := c.facts()
	ret_type := fn_type.return_type.get() or {
		c.error('can not access `${ident}` since `${fn_ident}` does not return a value',
			pos: expr.pos
		)
		return
	}

	// `(f() or { ... }).<ident>` (access value of option/result)
	resolved := mfacts.resolve_type(ret_type.unwrap_option_result(), key)
	// TODO: use `match` instead of `if` here?
	if resolved is types.Struct || resolved is types.Union {
		has_field := if resolved is types.Struct {
			resolved.has_field(ident)
		} else if resolved is types.Union {
			resolved.has_field(ident)
		} else {
			false
		}
		if has_field {
			c.emit_member_field_access(expr, ident)
		} else {
			_, struct_scope := mfacts.find_type_or_error(resolved.ident(), key, module_scopes: true) or {
				c.error('(${@FILE_LINE}) could not find type "${resolved.ident()}": ${err.msg()}',
					pos: expr.pos
				)
				return
			}
			method_scope_id := '${struct_scope.name}.${resolved.ident()}.${ident}'
			c.emit_method_global(method_scope_id, expr.pos)
		}
		return
	}
	if resolved is types.String {
		c.emit_builtin_complex_member(w.c_builtin_string_ident, key, expr, ident)
		return
	}
	if resolved is types.Rune {
		_, rune_scope := mfacts.find_type_or_error(w.c_builtin_rune_ident, ScopeKey.from_id(w.c_global_ident)) or {
			c.error('(${@FILE_LINE}) could not find builtin "${w.c_builtin_rune_ident}" type: ${err.msg()}',
				pos: expr.pos
			)
			return
		}
		c.emit_method_global('${rune_scope.name}.${w.c_builtin_rune_ident}.${ident}',
			expr.pos)
		return
	}
	if resolved is types.Array {
		if !c.try_emit_user_array_method(key, resolved.ident(), ident, expr.pos) {
			c.emit_builtin_complex_member(w.c_builtin_array_ident, key, expr, ident)
		}
		return
	}
	if resolved is types.Map {
		if !c.try_emit_user_map_method(key, resolved.ident(), ident, expr.pos) {
			c.emit_builtin_complex_member(w.c_builtin_map_ident, key, expr, ident)
		}
		return
	}
	panic('(${@FILE_LINE}) unhandled member access "${ident}" on call to "${fn_ident}" returning "${resolved.type_name()}"')
}

// emit_builtin_complex_member compiles `<expr>.member` where <expr> is a builtin type struct (`array`, `map`, `string`).
fn (mut c Compiler) emit_builtin_complex_member(builtin_ident string, key ScopeKey, expr ast.MemberExpr, ident string) {
	mut mfacts := c.facts()
	builtin_type_opt, builtin_scope := mfacts.find_type_or_error(builtin_ident, key) or {
		c.error('(${@FILE_LINE}) could not find builtin "${builtin_ident}" type: ${err.msg()}',
			pos: expr.pos
		)
		return
	}
	if builtin_type_opt is types.Struct && builtin_type_opt.has_field(ident) {
		c.emit_member_field_access(expr, ident)
	} else {
		method_scope_id := '${builtin_scope.name}.${builtin_ident}.${ident}'
		c.emit_method_global(method_scope_id, expr.pos)
	}
}

// emit_alias_member compiles `<alias>.member`.
fn (mut c Compiler) emit_alias_member(alias_t types.Alias, expr ast.MemberExpr, ident string) {
	mut mfacts := c.facts()
	key := ScopeKey.from_id(expr.scope_id)
	unwrapped := mfacts.resolve_type(types.Type(alias_t), key, ptr: false, alias: true)
	if unwrapped is types.FixedArray {
		c.emit_fixed_array_member(unwrapped, false, expr, ident)
		return
	}
	if unwrapped is types.Enum {
		if unwrapped.has_field(ident) {
			field := unwrapped.get_field(ident) or { panic('unreachable') }
			c.emit_enum_value(unwrapped, field.value)
			return
		}
	}
	info := mfacts.resolve_member(types.Type(alias_t), ident, key) or {
		c.error('(${@FILE_LINE}) alias `${alias_t.ident}` has no field or method `${ident}`',
			pos: expr.pos
		)
		return
	}
	if info.kind == .field {
		c.emit_member_field_access(expr, ident)
		return
	}
	c.emit_method_global(info.method_scope_id, expr.pos)
}

fn (mut c Compiler) compile_module_fn_ref(ident string) bool {
	mut mfacts := c.facts()
	for _, module_ast in mfacts.modules {
		for stmt_id in module_ast.body {
			stmt := module_ast.stmt(stmt_id)
			if stmt is ast.DeclStmt && stmt.ident == ident {
				value_expr := module_ast.expr(stmt.value)
				if value_expr is ast.FnExpr && !value_expr.is_method && !value_expr.foreign.present {
					c.compile_top_level_fn(&module_ast, stmt.value)
					return true
				}
			}
		}
	}
	return false
}

// emit_fixed_array_member emits `.len` or resolves a method call for a `[<length expr>]<Type>` (or `&[<length expr>]<Type>`) receiver.
fn (mut c Compiler) emit_fixed_array_member(fa types.FixedArray, via_pointer bool, expr ast.MemberExpr, ident string) {
	if ident == w.c_array_len_field {
		// fixed array length is part the type
		c.emit_constant(int(fa.len))
		return
	}
	if !c.try_emit_user_array_method(ScopeKey.from_id(expr.scope_id), fa.ident(), ident,
		expr.pos) {
		recv_disp := if via_pointer { '`&${fa.ident()}`' } else { '`${fa.ident()}`' }
		c.error('(${@FILE_LINE}) no method "${ident}" on ${recv_disp}',
			pos: expr.pos
		)
	}
}

// emit_array_member resolves a field or method access for a `[]<Type>` (or `&[]<Type>`) receiver.
// NOTE: User methods on `[]Type` (registered at `<scope>.[]Type.<m>`) have precedence over builtin `array` fields/methods
fn (mut c Compiler) emit_array_member(arr types.Array, expr ast.MemberExpr, ident string) {
	if c.try_emit_user_array_method(ScopeKey.from_id(expr.scope_id), arr.ident(), ident,
		expr.pos)
	{
		return
	}
	mut mfacts := c.facts()
	array_type_opt, array_scope := mfacts.find_type_or_error(w.c_builtin_array_ident,
		ScopeKey.from_id(w.c_global_ident)) or {
		panic('(${@FILE_LINE}) could not find builtin "array" type: ${err.msg()}')
	}
	if array_type_opt is types.Struct {
		if array_type_opt.has_field(ident) {
			c.emit_member_field_access(expr, ident)
		} else {
			method_scope_id := '${array_scope.name}.${w.c_builtin_array_ident}.${ident}'
			c.emit_method_global(method_scope_id, expr.pos)
		}
	} else {
		panic('(${@FILE_LINE}) builtin "array" should be a struct type')
	}
}

// fixed_array_init_expr emits a `[<length expr>]<Type>{...}` literal
pub fn (mut c Compiler) fixed_array_init_expr(expr ast.ArrayInitExpr, fa types.FixedArray) {
	if fa.len < 0 {
		c.error('(${@FILE_LINE}) fixed-size array size "${fa.ident()}" could not be resolved at compile time',
			pos: expr.pos
		)
		return
	}
	assert fa.len <= int(max_u16), 'fixed-size array exceeds 65535 elements'
	type_id := c.rt_type_id(types.Type(fa), c.ast.scope_id)
	if type_id == bc.c_rt_none {
		c.error('(${@FILE_LINE}) could not describe "${fa.ident()}" at runtime', pos: expr.pos)
		return
	}
	elem_tid := c.rt_types().get(type_id).elem
	stride := c.elem_stride(elem_tid)
	c.emit_aggregate_storage(type_id)
	if expr.init != ast.c_nothing {
		fill_offset := c.alloc_frame_data_for(elem_tid)
		c.emit_op_u32(.frame_addr, fill_offset)
		c.expr(expr.init)
		c.emit_op_short(.store, elem_tid)
		for i in 0 .. fa.len {
			c.emit_op(.dup)
			c.emit_constant(int(i))
			c.emit_op_u32(.elem, stride)
			c.emit_op_u32(.frame_addr, fill_offset)
			c.emit_op_short(.load, elem_tid)
			c.emit_op_short(.store, elem_tid)
		}
		c.emit_op_short(.load, type_id)
		return
	}
	// NOTE: Cat pad (please keep comments in sync: `pad_fixed_array_init`): `pad_fixed_array_init` pads this.
	assert expr.exprs.len == fa.len, '(${@FILE_LINE}) fixed-size array initializer has ${expr.exprs.len} values but type `${fa.ident()}` expects ${fa.len}; CAT should have padded.'
	for i, elem_id in expr.exprs {
		c.emit_op(.dup)
		c.emit_constant(int(i))
		c.emit_op_u32(.elem, stride)
		c.expr(elem_id)
		c.emit_op_short(.store, elem_tid)
	}
	c.emit_op_short(.load, type_id)
}

// index_expr emits `<left>[<index>]`
fn (mut c Compiler) index_expr(expr ast.IndexExpr) {
	base_tid := c.base_type_id(expr.left, c.ast.scope_id)
	if c.rt_types().get(base_tid).kind == .string {
		// `s[i]` is the `i`th byte of the bytes the string points at
		u8_tid := c.rt_type_id(types.Type(types.primitive(.u8)), c.ast.scope_id)
		c.expr(expr.left)
		str_tid := c.emit_field_addr(base_tid, w.c_string_str_field, expr.pos)
		c.emit_op_short(.load, str_tid)
		c.expr(expr.index)
		c.emit_op_u32(.elem, 1)
		c.emit_op_short(.load, u8_tid)
		return
	}
	elem_tid, through_array := c.index_elem_type(base_tid) or {
		c.error('(${@FILE_LINE}) can not index a "${c.rt_types().get(base_tid).ident}" value',
			pos: expr.pos
		)
		return
	}
	// untyped `&void` indexes bytes, like C's `((char *)p)[i]`
	elem := if elem_tid == bc.c_rt_none {
		c.rt_type_id(types.Type(types.Primitive{ type: .u8 }), c.ast.scope_id)
	} else {
		elem_tid
	}
	c.expr(expr.left)
	base_rt := c.rt_types().get(base_tid)
	if through_array && base_rt.kind == .ptr {
		// `&[]T` through the pointer
		c.emit_op_short(.load, base_rt.elem)
	}
	checked := c.bounds_checking()
	if through_array && !checked {
		array_tid := if base_rt.kind == .ptr { base_rt.elem } else { base_tid }
		data_tid := c.emit_field_addr(array_tid, w.c_array_data_field, expr.pos)
		c.emit_op_short(.load, data_tid)
	}
	c.expr(expr.index)
	if through_array && checked {
		c.emit_op_short(.array_index, elem)
	} else {
		c.emit_op_u32(.elem, c.elem_stride(elem))
	}
	c.emit_op_short(.load, elem)
}

// bounds_checking returns `true` unless the build has `-no-bounds-checking`.
fn (mut c Compiler) bounds_checking() bool {
	return !c.facts().env.has_define(w.c_no_bounds_checking_define)
}

fn (mut c Compiler) compile_top_level_fn(code_ast &ast.AST, value ast.ExprId) {
	saved_ast := c.ast
	c.ast = unsafe { code_ast }
	c.is_top_level_fn = true
	c.expr(value)
	c.is_top_level_fn = false
	c.ast = saved_ast
}

fn (c &Compiler) root() &Compiler {
	mut r := unsafe { c }
	for r.enclosing != unsafe { nil } {
		r = r.enclosing
	}
	return r
}

pub fn (mut c Compiler) fn_expr(expr ast.FnExpr) {
	top_level := c.is_top_level_fn
	c.is_top_level_fn = false
	if foreign := expr.foreign.get() {
		foreign_lib := foreign.lib
		_, _ := c.facts().find_var_or_error(foreign_lib, ScopeKey.from_id(expr.scope_id)) or {
			c.error('(${@FILE_LINE}) type of "${foreign_lib}" (should be `\$foreign ${foreign_lib}`) should have a known var type at this point: ${err.msg()}',
				pos: expr.pos
			)
			return
		}
		_, _ := c.facts().find_type_or_error(expr.ident, ScopeKey.from_id(expr.scope_id)) or {
			c.error('(${@FILE_LINE}) type of "${expr.ident}" (marked as `\$foreign`) should have a known type at this point: ${err.msg()}',
				pos: expr.pos
			)
			return
		}
		// TODO: find out if some kind of pre-loading of the lib is worth it (vm -> .ffi_load { ffi.ensure_access(...) } ) ?
		return
	}

	mut nc := make_compiler(CompilerConfig{ ...c.config, wtrace: c.config.wtrace.bump_level() })
	// mut nc := new_compiler(c.config)
	nc.enclosing = if top_level { c.root() } else { unsafe { &c } }
	nc.ast = c.ast
	nc.init(.function)
	nc.cur_return_type = expr.return_type.get()
	nc.addr_taken = c.addr_taken.clone()
	if c.facts().code.has_context {
		// Every frame gets room for its own `context` copy, so a callee writing to it never leaks back to its caller.
		nc.context_offset = nc.alloc_frame_data_for(nc.context_type_id())
	}

	self_ident := if expr.is_method { expr.scope_id() } else { expr.ident }
	nc.define_var(self_ident, scope: .function, is_const: true)
	for param in expr.params {
		// eprintln('compiler (${ptr_str(c)}) transferring ${expr.captures.len} params')
		declared := nc.define_var(param.ident, is_const: true)
		param_type := variadic_param_type(types.Parameter{
			ident:       param.ident
			type:        param.type
			is_variadic: param.is_variadic
		})
		param_tid := nc.rt_type_id(param_type, expr.scope_id())
		param_symbol := nc.give_storage(declared, param_tid)
		if param_symbol.in_data {
			nc.param_copies << bc.ParamCopy{
				slot:    u16(param_symbol.index)
				offset:  param_symbol.data_offset
				type_id: param_tid
			}
		} else if !param.is_variadic && param_tid != bc.c_rt_none
			&& nc.rt_types().get(param_tid).kind in [.array, .map] {
			nc.ref_params[u16(param_symbol.index)] = param_tid
		}
	}
	arity := expr.params.len
	// eprintln('compiler (${ptr_str(nc)}) is compiling...')
	nc.compile(expr.body) or {
		panic('TODO: this needs fixing. Nested compiler errored with: ${err.msg()}')
	}

	mut capture_errors := []string{}
	// eprintln('compiler (${ptr_str(c)}) transferring ${expr.captures.len} captures')
	for capture in expr.captures {
		v := c.resolve_var(capture) or {
			c.error('(${@FILE_LINE}) resolving of "${capture}" failed: ${err.msg()}',
				pos: expr.pos
			)
			return
		}
		// eprintln('compiler (${ptr_str(c)}) transferred capture "${capture}" as "${v.scope}"')
		if v.scope == .global {
			capture_errors << '(${@FILE_LINE}) no need to capture variable "${capture}" from global scope'
		}
	}

	// TODO: should be a CAT check error...
	if capture_errors.len > 0 {
		for capture_error in capture_errors {
			c.error(capture_error, pos: expr.pos)
		}
		return
	}

	for symbol in nc.free_symbols {
		// eprintln('compiler (${ptr_str(c)}) loading free (captured) symbol "${symbol.ident}"')
		c.load_symbol(symbol)
	}

	num_locals := nc.get_peak_symbol_definitions()
	uses_context := nc.uses_context()

	chunk := nc.chunk()

	// transfer errors
	if nc.errors.len > 0 {
		for e in nc.errors {
			c.errors << e
		}
	}
	nc.shutdown()

	return_tid := if rt := expr.return_type.get() {
		nc.rt_type_id(rt, expr.scope_id())
	} else {
		bc.c_rt_none
	}
	fun := bc.Fn{
		arity:          arity
		chunk:          chunk
		name:           expr.ident
		num_locals:     num_locals
		uses_context:   uses_context
		data_size:      nc.data_size
		has_sret:       return_tid != bc.c_rt_none && nc.is_aggregate_type(return_tid)
		context_offset: nc.context_offset
		param_copies:   nc.param_copies.clone()
	}
	// NOTE: no need to restore "current": current = current->enclosing;
	// NOTE: not on heap currently
	// unsafe { free(nc) }

	c.emit_closure(fun, expr.captures.len)
}

pub fn (mut c Compiler) call_expr(expr ast.CallExpr) {
	arg_count := expr.args.len

	if arg_count > 255 {
		fn_name := c.facts().call_expr_fn_name(c.ast, expr)
		c.error('(${@FILE_LINE}) function "${fn_name}" argument list is > 255 (too many)',
			pos: expr.pos
		)
		return
	}

	if expr.is_spawn {
		c.spawn_expr(expr, arg_count)
		return
	}

	callee := c.ast.expr(expr.callee)
	if callee is ast.MemberExpr {
		callee_left := c.ast.expr(callee.left)
		if callee_left is ast.IdentExpr {
			ident_left := callee_left.value
			if module_ast := c.facts().module_ast_of(ident_left, ScopeKey.from_id(callee.scope_id)) {
				for stmt_id in module_ast.body {
					stmt := module_ast.stmt(stmt_id)
					if stmt is ast.DeclStmt {
						if stmt.ident == callee.ident {
							stmt_value := module_ast.expr(stmt.value)
							if stmt_value is ast.FnExpr {
								if stmt_value.is_method {
									continue
								}
								// mod.func(...)
								fn_expr_val := stmt_value
								if fn_expr_val.foreign.present {
									module_scope_key := ScopeKey.from_id(module_ast.scope_id)
									ident_type, _ := c.facts().find_type_or_error(fn_expr_val.ident,
										module_scope_key) or {
										saved_ast := c.ast
										c.ast = unsafe { &module_ast }
										c.expr(stmt.value)
										c.ast = saved_ast
										break
									}
									if ident_type is types.FnType {
										fn_type := ident_type as types.FnType
										if _ := fn_type.foreign.get() {
											resolved_fn := c.facts().resolve_type(types.Type(fn_type),
												ScopeKey.from_id(expr.scope_id),
												ptr:    false
												alias:  true
												nested: true
											) as types.FnType
											ffi_fn := bc.FFISymbol.make_fn(fn_expr_val.ident,
												resolved_fn)
											for arg_expr in expr.args {
												c.expr(arg_expr)
											}
											c.emit_call_ffi(ffi_fn, arg_count)
											return
										}
									}
								}
							}
							c.compile_top_level_fn(&module_ast, stmt.value)
							c.emit_args(expr)
							c.emit_call(expr, arg_count)
							c.emit_call_option_result_handling(expr)
							return
						}
					}
				}
			}
		}
	}

	if callee is ast.IdentExpr {
		ident := callee.value
		ident_type, _ := c.facts().find_type_or_error(ident, ScopeKey.from_id(callee.scope_id)) or {
			// TODO: figure out if this logic can stay or if types are too incomplete in some cases:
			// c.error('(${@FILE_LINE}) could not find type for "${ident}" call: ${err.msg()}',
			// 	pos: callee.pos
			// )
			unsafe {
				goto todo_goto
			}
			return
		}
		unwrapped_type := ident_type.unwrap_alias()
		if unwrapped_type !is types.FnType {
			c.error('(${@FILE_LINE}) expected "${ident}" to be of type "FnType", but got "${ident_type.type_name()}"',
				pos: callee.pos
			)
			return
		}
		fn_type := unwrapped_type as types.FnType
		if _ := fn_type.foreign.get() {
			resolved_fn := c.facts().resolve_type(types.Type(fn_type), ScopeKey.from_id(expr.scope_id),
				ptr:    false
				alias:  true
				nested: true
			) as types.FnType
			ffi_fn := bc.FFISymbol.make_fn(ident, resolved_fn)
			for arg_expr in expr.args {
				c.expr(arg_expr)
			}
			c.emit_call_ffi(ffi_fn, arg_count)
			return
		}
	}

	todo_goto:
	c.compile_callee(expr)
	c.emit_args(expr)
	c.emit_call(expr, arg_count)
	c.emit_call_option_result_handling(expr)
}

fn (mut c Compiler) compile_callee(expr ast.CallExpr) {
	prev_receiver := c.cur_callee_receiver
	callee := c.ast.expr(expr.callee)
	if callee is ast.MemberExpr && expr.args.len > 0 && callee.left == expr.args[0] {
		c.cur_callee_receiver = callee.left
	} else {
		c.cur_callee_receiver = ast.c_nothing
	}
	c.expr(expr.callee)
	c.cur_callee_receiver = prev_receiver
}

// spawn_expr compiles `spawn <call expr>`.
fn (mut c Compiler) spawn_expr(expr ast.CallExpr, arg_count int) {
	// NOTE: W's VM support the `spwan`/`thread` syntax but executes synchronously
	thread_type := expr.thread_type.get() or {
		c.error('(${@FILE_LINE}) `spawn` has no resolved `thread` type. This is a compiler bug',
			pos: expr.pos
		)
		return
	}

	c.compile_callee(expr)
	for arg_expr in expr.args {
		c.expr(arg_expr)
	}
	c.emit_spawn(thread_type.with_refs(0), expr.scope_id, arg_count)
}

// emit_set_var emits `.set_global` or `.set_local` (based on `symbol`'s scope) as a way to store the value on the top of the stack.
fn (mut c Compiler) emit_set_var(symbol Symbol) {
	if symbol.scope == .global {
		c.emit_op_short(.set_global, u16(symbol.index))
	} else if symbol.scope == .local {
		c.emit_op_short(.set_local, u16(symbol.index))
	} else {
		panic('(${@FILE_LINE}) unsupported scope ${symbol.scope} for variable assignment')
	}
}

// emit_call_option_result_handling emit byte code for option/result call's `or { }` or `!`/`?` propagation.
fn (mut c Compiler) emit_call_option_result_handling(expr ast.CallExpr) {
	if expr.propagate {
		no_opt_res := c.emit_jump(.jump_if_no_opt_res) // ok: skip the bubble, value stays on the stack
		c.emit_op(.return_propagate) // error/none: bubble the error up to the enclosing function
		c.patch_jump(no_opt_res, c.code_end())
		return
	}
	if expr.or_block == ast.c_nothing {
		return
	}
	no_opt_res := c.emit_jump(.jump_if_no_opt_res)
	c.emit_op(.clear_opt_res) // option/result "is handled here" so we clear the active flag
	// emit / create a local `IError`, or nil for `none`
	prev_num_defs := c.num_defs

	// TODO: can this be fixed in the CAT?
	// NOTE: shadow the `err` in nested `x() or { y() or {} return err }`
	err_sym, shadowed_err := c.shadow_var(w.c_or_err_ident)
	c.emit_set_var(err_sym)
	c.or_block_value(expr.or_block) // run the handler, leaving its result value on the stack
	c.unshadow_var(w.c_or_err_ident, shadowed_err)
	c.restore_num_defs(prev_num_defs)
	c.patch_jump(no_opt_res, c.code_end())
}

fn (mut c Compiler) or_block_value(block_id ast.StmtId) {
	block := c.ast.stmt(block_id)
	if block !is ast.BlockStmt {
		c.emit_op(.nil)
		return
	}
	c.block_stmt(block as ast.BlockStmt)
	if c.is_last_op(.pop) {
		// block ended in expression statement
		c.remove_last_op()
	} else {
		// block ended with void or similar
		c.emit_op(.nil)
	}
}

// if_unwrap_expr compiles option/result unwrap `if x := f() { body } [else { ... }]`, `as_value`
// leaves each branch's value on the stack.
fn (mut c Compiler) if_unwrap_expr(expr ast.IfExpr, as_value bool) {
	c.expr(expr.cond)
	prev_num_defs := c.num_defs
	declared, shadowed_x := c.shadow_var(expr.unwrap_ident)
	x_sym := c.give_storage(declared, c.base_type_id(expr.cond, c.ast.scope_id))
	c.emit_set_var(x_sym)
	c.emit_move_slot_to_storage(x_sym, expr.pos)
	to_body := c.emit_jump(.jump_if_no_opt_res)
	// none/error path
	c.emit_op(.clear_opt_res)
	if expr.else != ast.c_nothing {
		c.if_branch(expr.else, as_value)
	}
	to_end := c.emit_jump(.jump)
	c.patch_jump(to_body, c.code_end())
	c.if_branch(expr.body, as_value)
	c.patch_jump(to_end, c.code_end())
	c.unshadow_var(expr.unwrap_ident, shadowed_x)
	c.restore_num_defs(prev_num_defs)
}

pub fn (mut c Compiler) comp_time_expr(expr ast.CompTimeExpr) {
	$if trace_compiler ? {
		eprintln('${c.config.wtrace.indent('>')} (${ptr_str(c)}) ${@FN}')
		defer(fn) { eprintln('${c.config.wtrace.indent('<')} (${ptr_str(c)}) ${@FN}') }
	}
	// NOTE: Compile time expressions should have been resolved to AST literals etc. at this point
	c.error('(${@FILE_LINE}) unexpected compile time expression "${expr.ident}"',
		pos: expr.pos
	)
}

// if_branch compiles an `if` branch body.
// For `if` *statement* branch value is popped from the stack.
// For `if` *expression* (`var := if <expr> { x } else { y }`) branch value is left on the stack.
fn (mut c Compiler) if_branch(body_id ast.StmtId, as_value bool) {
	if !as_value {
		c.stmt(body_id)
		return
	}
	if nested := c.if_branch_trailing_if(body_id) {
		// branch ends in nested `if` that'll produce the branch value
		block := c.ast.stmt(body_id) as ast.BlockStmt
		prev_num_defs := c.num_defs
		for i in 0 .. block.body.len - 1 {
			c.stmt(block.body[i])
		}
		c.if_expr_as(nested, true)
		if block.is_scoped {
			c.delete_anon_local_symbols(prev_num_defs)
			c.restore_num_defs(prev_num_defs)
		}
		return
	}
	c.stmt(body_id)
	if c.is_last_op(.pop) {
		c.remove_last_op()
	}
}

// if_branch_trailing_if returns the "end" `if` expression of a branch.
fn (c &Compiler) if_branch_trailing_if(body_id ast.StmtId) ?ast.IfExpr {
	body := c.ast.stmt(body_id)
	if body is ast.BlockStmt {
		if body.body.len == 0 {
			return none
		}
		last := c.ast.stmt(body.body.last())
		if last is ast.ExprStmt {
			nested := c.ast.expr(last.expr)
			if nested is ast.IfExpr {
				if nested.is_expr || nested.unwrap_ident != '' {
					return none
				}
				return nested
			}
		}
	}
	return none
}

pub fn (mut c Compiler) if_expr(expr ast.IfExpr) {
	c.if_expr_as(expr, expr.is_expr)
}

// if_expr_as compiles an `if` expression, `as_value` leaves each branch's value on the stack.
fn (mut c Compiler) if_expr_as(expr ast.IfExpr, as_value bool) {
	if expr.unwrap_ident != '' {
		c.if_unwrap_expr(expr, as_value)
		return
	}
	exits_from := c.exits.len

	c.expr(expr.cond)

	if_false_jump_pos := c.emit_jump(.jump_if_false) // when `if` expr is `false` jump to this position
	c.emit_op(.pop) // eat condition left on the stack

	c.if_branch(expr.body, as_value) // "Consequence" -> if { <consequence> }

	has_elseif := expr.elseif.len > 0

	c.exits << c.emit_jump(.jump) // when `if` is done executing jump to this position
	mut elseif_false_jump_pos := -1
	if has_elseif {
		c.patch_jump(if_false_jump_pos, c.code_end()) // if top `if` expr is `false` it should go here
		c.emit_op(.pop) // eat if condition left on the stack
		for expr_elif in expr.elseif {
			if elseif_false_jump_pos > -1 {
				c.patch_jump(elseif_false_jump_pos, c.code_end()) // if prev `elseif` expr is `false` it should go here
				c.emit_op(.pop) // eat elseif condition left on the stack
			}
			for prelude_stmt in expr_elif.prelude {
				c.stmt(prelude_stmt)
			}
			c.expr(expr_elif.cond)

			elseif_false_jump_pos = c.emit_jump(.jump_if_false) // if this `elseif` is false it should go here
			c.emit_op(.pop) // eat elseif condition left on the stack

			c.if_branch(expr_elif.body, as_value) // "Consequence" -> else if { <consequence> }

			c.exits << c.emit_jump(.jump)
		}
	}

	if expr.else != ast.c_nothing {
		if has_elseif {
			if elseif_false_jump_pos > -1 {
				c.patch_jump(elseif_false_jump_pos, c.code_end()) // if last `else if` expr is `false` it should go here
				c.emit_op(.pop) // eat elseif condition left on the stack
			}
		} else {
			c.patch_jump(if_false_jump_pos, c.code_end()) // if top `if` expr is `false` it should go here
			c.emit_op(.pop) // eat if condition left on the stack
		}
		c.if_branch(expr.else, as_value) // "Alternative" -> else { <alternative> }
	} else {
		if elseif_false_jump_pos > -1 {
			c.patch_jump(elseif_false_jump_pos, c.code_end())
		} else if !has_elseif {
			c.patch_jump(if_false_jump_pos, c.code_end())
		}
		c.emit_op(.pop) // eat condition left on the stack
	}

	after_else_pos := c.code_end()
	c.patch_jumps_to(mut c.exits, exits_from, after_else_pos)
}

fn (mut c Compiler) const_enum_cast_value(expr ast.CastExpr) ?(types.Enum, i64) {
	target := expr.type.unwrap_alias()
	if target.is_ref() {
		return none
	}
	inner := c.ast.expr(expr.expr)
	if inner !is ast.BasicLitExpr {
		return none
	}
	lit := inner as ast.BasicLitExpr
	if lit.kind != .integer {
		return none
	}
	mut resolved := target
	if target is types.TRef {
		resolved = c.facts().resolve_type(target, ScopeKey.from_id(target.scope_id),
			ptr:   false
			alias: true
		)
	}
	if resolved !is types.Enum {
		return none
	}
	enum_type := resolved as types.Enum
	value := lit.value.i64()
	for field in enum_type.fields {
		if field.value == value {
			return enum_type, field.value
		}
	}
	return none
}

// c_callback_sig returns the C signature of a W fn cast to a pointer (a C callback), or `none`.
// See also `bc.c_callback_ptr`
fn (mut c Compiler) c_callback_sig(expr ast.CastExpr) ?string {
	if !expr.type.unwrap_alias().is_ref() {
		return none
	}
	inner := c.ast.expr(expr.expr)
	if inner !is ast.IdentExpr {
		return none
	}
	ident := inner as ast.IdentExpr
	ft := c.infer.infer_type_from_expr(c.ast, ScopeKey.from_id(ident.scope_id), inner) or {
		return none
	}
	if ft !is types.FnType {
		return none
	}
	fn_type := ft as types.FnType
	mut sig := []u8{cap: fn_type.params.len + 1}
	sig << if rt := fn_type.return_type.get() {
		c.c_callback_sig_byte(rt, ident) or { return none }
	} else {
		u8(w.Type.void)
	}
	for p in fn_type.params {
		sig << c.c_callback_sig_byte(p.type, ident) or { return none }
	}
	return sig.bytestr()
}

// c_callback_sig_byte returns the `c_callback` signature of `t`.
fn (mut c Compiler) c_callback_sig_byte(t types.Type, ident ast.IdentExpr) ?u8 {
	rt := resolve_type_ref(c.facts(), t, ident.scope_id).unwrap_alias()
	if rt.is_ref() {
		return bc.c_callback_ptr
	}
	if rt is types.Primitive && rt.type in w.c_typed_primitives {
		return u8(rt.type)
	}
	c.error('(${@FILE_LINE}) `${ident.value}` can not be a C callback, `${t.ident()}` is not a primitive or a reference',
		pos: ident.pos
	)
	return none
}
