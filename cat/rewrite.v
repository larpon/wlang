// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.bytecode as bc
import w.token
import w.facts as _ { AccessTable, ScopeKey, Usage }
import w.types

$if time_cat ? || time_all ? {
	import time
}

const c_tmp_arr_deref_prefix = '__arr_deref_'
const c_tmp_branch_value_prefix = '__branch_value_'
const c_tmp_assign_value_prefix = '__assign_value_'
const c_tmp_arr_expr_prefix = '__arr_expr_'
const c_tmp_arr_init_prefix = '__arr_init_'
const c_tmp_arr_insert_prefix = '__arr_insert_'
const c_tmp_arr_push_prefix = '__arr_push_'
const c_tmp_arr_recv_prefix = '__arr_recv_'
const c_tmp_arr_set_prefix = '__arr_set_'
const c_tmp_for_arr_prefix = '__for_arr_'
const c_tmp_for_idx_prefix = '__for_idx_'
const c_tmp_for_len_prefix = '__for_len_'
const c_tmp_heap_prefix = '__heap_'
const c_tmp_method_recv_prefix = '__method_recv_'

fn enum_scope_visible_from(decl_scope string, use_scope string) bool {
	return decl_scope == use_scope || use_scope.starts_with('${decl_scope}.')
}

// rewrite_enum_value_exprs rewrites EnumValueExpr (`.<ident>`, enum field shorthand, e.g. `.circle`) to MemberExpr.
fn (mut c Cat) rewrite_enum_value_exprs(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	has_array_inits := c.facts.stats.desugar.array_init_expr > 0
	has_map_inits := c.facts.stats.desugar.map_init_expr > 0
	if c.facts.stats.desugar.enum_value_expr == 0 && !has_array_inits && !has_map_inits {
		return
	}
	facts := c.facts
	mut hints := map[u32]types.Enum{}
	// TODO: this whole thing seems like a waste of CPU cycles - can we not collect these things earlier?
	c.collect_type_hints(mut code_ast, mut hints)
	if c.facts.stats.desugar.enum_value_expr == 0 {
		return
	}

	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.EnumValueExpr {
			c.facts.stats.desugar.enum_value_expr--
			mut found_enum_ident := ''
			mut found_scope_name := ''
			mut found_count := 0

			if hint_enum := hints[u32(i)] {
				hint_key := if hint_enum.scope_id != '' {
					ScopeKey.from_id(hint_enum.scope_id)
				} else {
					ScopeKey.from_id(expr.scope_id)
				}
				_, enum_scope := facts.find_type(hint_enum.ident, hint_key, module_scopes: true)
				if !isnil(enum_scope) {
					found_enum_ident = hint_enum.ident
					found_scope_name = enum_scope.name
					found_count = 1
				}
			}

			mut candidates := []string{}
			if found_count == 0 {
				mut visible_count := 0
				mut visible_depth := -1
				mut any_count := 0
				mut any_ident := ''
				mut any_scope := ''
				for _, scope in facts.scopes {
					for _, obj in scope.objects {
						if obj is types.Type {
							if obj is types.Enum {
								if obj.has_field(expr.ident) {
									candidates << '${scope.name}.${obj.ident}'
									any_count++
									any_ident = obj.ident
									any_scope = scope.name
									if !enum_scope_visible_from(scope.name, expr.scope_id) {
										continue
									}
									depth := scope.name.count('.')
									if depth > visible_depth {
										visible_depth = depth
										visible_count = 1
										found_enum_ident = obj.ident
										found_scope_name = scope.name
									} else if depth == visible_depth {
										visible_count++
									}
								}
							}
						}
					}
				}
				if visible_count > 0 {
					found_count = visible_count
				} else {
					found_count = any_count
					found_enum_ident = any_ident
					found_scope_name = any_scope
				}
			}

			if found_count == 1 {
				enum_ident_id := ast_scoped_ident(mut code_ast, found_enum_ident, found_scope_name,
					expr.scope_id, expr.pos)
				code_ast.set_expr(ast.ExprId(u32(i)), ast.MemberExpr{
					pos:      expr.pos
					left:     enum_ident_id
					ident:    expr.ident
					scope_id: expr.scope_id
				})
			} else {
				if found_count > 1 {
					code_ast.error('ambiguous enum field ".${expr.ident}" in scope "${expr.scope_id}": found in ${found_count} enum types (${candidates.join(', ')}); use explicit form',
						pos: expr.pos
					)
				} else {
					code_ast.error('no enum type with field ".${expr.ident}" found in scope',
						pos: expr.pos
					)
				}
			}
		}
	}
}

// collect_type_hints collects type hints from context into `hints`.
fn (mut c Cat) collect_type_hints(mut code_ast ast.AST, mut hints map[u32]types.Enum) {
	key := ScopeKey.from_id(code_ast.scope_id)
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		match expr {
			ast.AssignExpr {
				if expr.operator.kind == .assign {
					if target := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.left)) {
						c.hint_literal_elem_types(mut code_ast, expr.right, target, key)
					}
				}
			}
			ast.InfixExpr {
				if expr.operator.kind == .left_shift {
					// `arr << [1, 2]`
					if left_type := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.left)) {
						resolved := c.facts.resolve_type(c.resolve_type(left_type, key),
							key, alias: true)
						if resolved is types.Array && resolved.refs == 0 {
							c.hint_literal_elem_types(mut code_ast, expr.right, resolved.value_type,
								key)
						}
					}
					continue
				}
				left := code_ast.expr(expr.left)
				right := code_ast.expr(expr.right)
				if left is ast.EnumValueExpr && right is ast.EnumValueExpr {
					code_ast.error('enum field shorthand `.${left.ident}` requires type context. At least one operand must be a full enum value',
						pos: expr.pos
					)
				} else if left is ast.EnumValueExpr {
					if e := c.try_resolve_enum_type(code_ast, right, left.scope_id) {
						hints[u32(expr.left)] = e
					}
				} else if right is ast.EnumValueExpr {
					if e := c.try_resolve_enum_type(code_ast, left, right.scope_id) {
						hints[u32(expr.right)] = e
					}
				}
			}
			ast.CallExpr {
				c.collect_type_hints_call_args(mut code_ast, expr, mut hints)
			}
			ast.UnionOrStructInitExpr {
				c.collect_type_hints_init_fields(mut code_ast, expr, mut hints)
			}
			ast.ArrayInitExpr {
				c.collect_enum_value_hints_array_elems(code_ast, expr, mut hints)
			}
			ast.FnExpr {
				c.collect_type_hints_returns(mut code_ast, expr, mut hints)
			}
			else {
				// TODO: maybe be exhaustive?
				// panic('(${@FILE_LINE}) unexpected or unhandled enum value hint branch "${expr.type_name()}"')
			}
		}
	}
	for stmt in code_ast.stmts {
		if stmt is ast.DeclStmt {
			c.collect_type_hints_decl(mut code_ast, stmt, mut hints)
		} else if stmt is ast.UnionOrStructDeclStmt {
			c.collect_type_hints_field_defaults(code_ast, stmt, mut hints)
		}
	}
}

// collect_type_hints_field_defaults collects the enum types of fields with a default into `hints`.
fn (mut c Cat) collect_type_hints_field_defaults(code_ast &ast.AST, stmt ast.UnionOrStructDeclStmt, mut hints map[u32]types.Enum) {
	key := ScopeKey.from_id(stmt.scope_id)
	for field in stmt.fields {
		if field.default == ast.c_nothing {
			continue
		}
		resolved := c.facts.resolve_type(c.resolve_type(field.type, key), key)
		if resolved is types.Enum {
			c.hint_enum_result_expr(code_ast, field.default, resolved, mut hints)
		}
	}
}

// collect_type_hints_decl collects declared types into `hints`.
fn (mut c Cat) collect_type_hints_decl(mut code_ast ast.AST, stmt ast.DeclStmt, mut hints map[u32]types.Enum) {
	if stmt.value == ast.c_nothing || stmt.type_hint.is_unknown() {
		return
	}
	key := ScopeKey.from_id(stmt.scope_id)
	c.hint_literal_elem_types(mut code_ast, stmt.value, stmt.type_hint, key)
	c.check_container_decl_hint(mut code_ast, stmt, key)
	resolved := c.facts.resolve_type(c.resolve_type(stmt.type_hint, key), key)
	if resolved is types.Enum {
		c.hint_enum_result_expr(code_ast, stmt.value, resolved, mut hints)
	}
}

// collect_type_hints_call_args collects types from function/method parameter lists into `hints`.
fn (mut c Cat) collect_type_hints_call_args(mut code_ast ast.AST, expr ast.CallExpr, mut hints map[u32]types.Enum) {
	callee := code_ast.expr(expr.callee)
	mut fn_type_opt := ?types.Type(none)
	mut lookup_key := ScopeKey.from_id(expr.scope_id)
	match callee {
		ast.IdentExpr {
			lookup_key = ScopeKey.from_id(callee.scope_id)
			fn_type_opt, _ = c.facts.find_type(callee.value, lookup_key)
		}
		ast.MemberExpr {
			left := code_ast.expr(callee.left)
			if left is ast.IdentExpr {
				// NOTE: a variable shadows a module of the same name (`code.at(i)` on a local
				// `code`), `facts.modules` holds every module of the program, not just the imported ones
				recv_key := ScopeKey.from_id(left.scope_id)
				var_opt, _ := c.facts.find_var(left.value, recv_key)
				// `mod.fn(...)` look up `fn` in the module scope
				if var_opt == none && c.facts.is_module_ident(left.value, recv_key) {
					module_ast := c.facts.module_ast_of(left.value, recv_key) or {
						panic('(${@FILE_LINE}) module `${left.value}` has no AST')
					}
					lookup_key = ScopeKey.from_id(module_ast.scope_id)
					fn_type_opt, _ = c.facts.find_type(callee.ident, lookup_key)
				} else {
					// `obj.method(...)` look up `method` in the receiver type's scope
					if v := var_opt {
						recv_type := c.facts.resolve_type(v.type, recv_key)
						if recv_type is types.Struct || recv_type is types.Union {
							_, type_scope := c.facts.find_type(recv_type.ident(), recv_key,
								module_scopes: true
							)
							if !isnil(type_scope) {
								lookup_key = ScopeKey.from_id('${type_scope.name}.${recv_type.ident()}')
								fn_type_opt, _ = c.facts.find_type(callee.ident, lookup_key)
							}
						}
					}
				}
			} else {
				// `a.b.method(...)` infer receiver type in chain and look up method
				if raw_type := c.infer_type_from_expr(code_ast, lookup_key, left) {
					recv_type := c.facts.resolve_type(raw_type, lookup_key)
					if recv_type is types.Struct || recv_type is types.Union {
						_, type_scope := c.facts.find_type(recv_type.ident(), lookup_key,
							module_scopes: true
						)
						if !isnil(type_scope) {
							lookup_key = ScopeKey.from_id('${type_scope.name}.${recv_type.ident()}')
							fn_type_opt, _ = c.facts.find_type(callee.ident, lookup_key)
						}
					}
				}
			}
		}
		else {
			// TODO: maybe be exhaustive?
			// panic('(${@FILE_LINE}) unexpected or unhandled enum call argument value hint branch "${callee.type_name()}"')
		}
	}
	fn_type := fn_type_opt or { return }
	if fn_type !is types.FnType {
		return
	}
	fn_t := fn_type as types.FnType
	for arg_idx, arg_id in expr.args {
		if arg_idx >= fn_t.params.len {
			break
		}
		c.hint_literal_elem_types(mut code_ast, arg_id, fn_t.params[arg_idx].type, lookup_key)
		arg_expr := code_ast.expr(arg_id)
		if arg_expr is ast.EnumValueExpr {
			param_type := c.facts.resolve_type(fn_t.params[arg_idx].type, lookup_key)
			if param_type is types.Enum {
				hints[u32(arg_id)] = param_type
			} else {
				panic('(${@FILE_LINE}) unexpected type for EnumValueExpr: "${param_type.debug()}"')
			}
		}
	}
}

// collect_type_hints_init_fields collects types from struct/union init field types into `hints`.
fn (mut c Cat) collect_type_hints_init_fields(mut code_ast ast.AST, expr ast.UnionOrStructInitExpr, mut hints map[u32]types.Enum) {
	origin_key := ScopeKey.from_id(expr.origin_scope_id)
	type_opt, _ := c.facts.find_type(expr.type_ident, origin_key)
	type_type := type_opt or { return }
	for kv in expr.fields {
		value_expr := code_ast.expr(kv.value)
		if value_expr !is ast.EnumValueExpr && value_expr !is ast.ArrayInitExpr
			&& value_expr !is ast.MapInitExpr {
			continue
		}
		key_expr := code_ast.expr(kv.key)
		if key_expr !is ast.IdentExpr {
			continue
		}
		ident := (key_expr as ast.IdentExpr).value
		mut field_type := ?types.Type(none)
		match type_type {
			types.Struct {
				if type_type.has_field(ident) {
					field_type = type_type.get_field_type(ident)
				}
			}
			types.Union {
				if type_type.has_field(ident) {
					field_type = type_type.get_field_type(ident)
				}
			}
			else {}
		}
		ft := field_type or { continue }
		if value_expr !is ast.EnumValueExpr {
			c.hint_literal_elem_types(mut code_ast, kv.value, ft, origin_key)
			continue
		}
		key := ScopeKey.from_id((value_expr as ast.EnumValueExpr).scope_id)
		resolved := c.facts.resolve_type(ft, key)
		if resolved is types.Enum {
			hints[u32(kv.value)] = resolved
		}
	}
}

// collect_enum_value_hints_array_elems collects the element type of `[N]E{.a, .b}` and `[]E{init: .a}` inits in `hints`.
fn (c &Cat) collect_enum_value_hints_array_elems(code_ast &ast.AST, expr ast.ArrayInitExpr, mut hints map[u32]types.Enum) {
	t := expr.type
	elem_type := if t is types.FixedArray { t.value_type } else { t }
	if elem_type.is_unknown() {
		if expr.exprs.len < 2 {
			return
		}
		first := code_ast.expr(expr.exprs[0])
		if first is ast.MemberExpr {
			if access := c.resolve_enum_member_access(code_ast, first, ScopeKey.from_id(first.scope_id)) {
				for id in expr.exprs[1..] {
					value_expr := code_ast.expr(id)
					if value_expr is ast.EnumValueExpr {
						hints[u32(id)] = access.enum_type
					}
				}
			}
		}
		return
	}
	for id in expr.exprs {
		c.hint_enum_array_elem(code_ast, id, elem_type, mut hints)
	}
	if expr.init != ast.c_nothing {
		c.hint_enum_array_elem(code_ast, expr.init, elem_type, mut hints)
	}
}

fn (c &Cat) hint_enum_array_elem(code_ast &ast.AST, id ast.ExprId, elem_type types.Type, mut hints map[u32]types.Enum) {
	value_expr := code_ast.expr(id)
	if value_expr is ast.EnumValueExpr {
		key := ScopeKey.from_id(value_expr.scope_id)
		resolved := c.facts.resolve_type(elem_type, key)
		if resolved is types.Enum {
			hints[u32(id)] = resolved
		}
	}
}

// collect_type_hints_returns collects return types into `hints`.
fn (mut c Cat) collect_type_hints_returns(mut code_ast ast.AST, expr ast.FnExpr, mut hints map[u32]types.Enum) {
	rt := expr.return_type.get() or { return }
	key := ScopeKey.from_id(expr.scope_id)
	resolved := c.facts.resolve_type(rt, key)
	enum_type := if resolved is types.Enum { ?types.Enum(resolved) } else { none }
	// `?T`/`!T` (option/result) function returns a value of its inner type `T`
	fit_target := match rt {
		types.OptionType { rt.value_type }
		types.ResultType { rt.value_type }
		else { rt }
	}
	c.hint_return_stmts(mut code_ast, expr.body, enum_type, fit_target, key, mut hints)
}

// hint_return_stmts collects types from return statements into `hints`.
fn (mut c Cat) hint_return_stmts(mut code_ast ast.AST, stmt_id ast.StmtId, enum_type ?types.Enum, fit_target types.Type, key ScopeKey, mut hints map[u32]types.Enum) {
	if stmt_id == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	match stmt {
		ast.BlockStmt {
			for id in stmt.body {
				c.hint_return_stmts(mut code_ast, id, enum_type, fit_target, key, mut
					hints)
			}
		}
		ast.ExprStmt {
			inner := code_ast.expr(stmt.expr)
			if inner is ast.IfExpr {
				c.hint_return_stmts(mut code_ast, inner.body, enum_type, fit_target, key, mut
					hints)
				for ei in inner.elseif {
					c.hint_return_stmts(mut code_ast, ei.body, enum_type, fit_target,
						key, mut hints)
				}
				c.hint_return_stmts(mut code_ast, inner.else, enum_type, fit_target, key, mut
					hints)
			}
		}
		ast.ForStmt {
			c.hint_return_stmts(mut code_ast, stmt.body, enum_type, fit_target, key, mut
				hints)
		}
		ast.ReturnStmt {
			if stmt.expr != ast.c_nothing {
				c.hint_literal_elem_types(mut code_ast, stmt.expr, fit_target, key)
				if e := enum_type {
					c.hint_enum_result_expr(code_ast, stmt.expr, e, mut hints)
				}
			}
		}
		else {}
	}
}

fn (c &Cat) hint_enum_result_expr(code_ast &ast.AST, expr_id ast.ExprId, enum_type types.Enum, mut hints map[u32]types.Enum) {
	expr := code_ast.expr(expr_id)
	match expr {
		ast.EnumValueExpr {
			hints[u32(expr_id)] = enum_type
		}
		ast.IfExpr {
			c.hint_enum_block_result(code_ast, expr.body, enum_type, mut hints)
			for ei in expr.elseif {
				c.hint_enum_block_result(code_ast, ei.body, enum_type, mut hints)
			}
			c.hint_enum_block_result(code_ast, expr.else, enum_type, mut hints)
		}
		else {}
	}
}

fn (c &Cat) hint_enum_block_result(code_ast &ast.AST, stmt_id ast.StmtId, enum_type types.Enum, mut hints map[u32]types.Enum) {
	if stmt_id == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	if stmt is ast.BlockStmt {
		if stmt.body.len > 0 {
			last := code_ast.stmt(stmt.body.last())
			if last is ast.ExprStmt {
				c.hint_enum_result_expr(code_ast, last.expr, enum_type, mut hints)
			}
		}
	} else if stmt is ast.ExprStmt {
		c.hint_enum_result_expr(code_ast, stmt.expr, enum_type, mut hints)
	}
}

// try_resolve_enum_type returns the Enum type of `expr` if its type resolves to an enum.
fn (c &Cat) try_resolve_enum_type(code_ast &ast.AST, expr ast.Expr, scope_id string) ?types.Enum {
	key := ScopeKey.from_id(scope_id)
	t := c.infer_type_from_expr(code_ast, key, expr) or { return none }
	resolved := c.facts.resolve_type(t, key)
	if resolved is types.Enum {
		return resolved
	}
	return none
}

// rewrite_call_to_cast replaces the `CallExpr` at `id` with a `CastExpr` to type `t`.
fn rewrite_call_to_cast(mut code_ast ast.AST, id ast.ExprId, call ast.CallExpr, type_ident string, t types.Type) {
	if call.args.len != 1 {
		code_ast.errors << w.make_error(.cat, 'cast `${type_ident}(...)` must have exactly one argument',
			pos: call.pos
		)
		return
	}
	code_ast.set_expr(id, ast.CastExpr{
		pos:  call.pos
		type: t
		expr: call.args[0]
	})
}

// rewrite_enum_cast_call replaces the `<Enum>(<expr>)` `CallExpr` at `id` with the matching enum
// value for a constant integer literal, or with a `__enum_from_int_<Enum>` call for runtime values.
fn (mut c Cat) rewrite_enum_cast_call(mut code_ast ast.AST, id ast.ExprId, call ast.CallExpr, enum_type types.Enum, mod_alias string) {
	if call.args.len != 1 {
		code_ast.errors << w.make_error(.cat, 'cast `${enum_type.ident}(...)` must have exactly one argument',
			pos: call.pos
		)
		return
	}
	pos := call.pos
	scope_id := call.scope_id
	arg := code_ast.expr(call.args[0])
	lit_value := integer_literal_string(code_ast, arg) or { '' }
	if lit_value != '' {
		// constant integer literal: validate at compile time, rewrite to the enum value
		signed, _, _ := w.parse_integer_literal(lit_value) or {
			code_ast.errors << w.make_error(.cat, '`${lit_value}` is not a valid value for enum `${enum_type.ident}`',
				pos: pos
			)
			return
		}
		for f in enum_type.fields {
			if f.value == signed {
				mut left := ast_ident(mut code_ast, enum_type.ident, scope_id, pos)
				if mod_alias != '' {
					left = ast_member(mut code_ast, ast_ident(mut code_ast, mod_alias,
						scope_id, pos), enum_type.ident, scope_id, pos)
				}
				code_ast.set_expr(id, ast.MemberExpr{
					pos:      pos
					left:     left
					ident:    f.ident
					scope_id: scope_id
				})
				return
			}
		}
		code_ast.errors << w.make_error(.cat, '`${lit_value}` is not a valid value for enum `${enum_type.ident}`',
			pos: pos
		)
		return
	}
	// runtime value: call the generated `__enum_from_int_<Enum>` function
	arg_cast := ast_cast(mut code_ast, types.Type(types.primitive(.i64)), call.args[0],
		pos)
	mut callee := ast_ident(mut code_ast, enum_cast_fn_ident(enum_type.ident), scope_id,
		pos)
	if mod_alias != '' {
		callee = ast_member(mut code_ast, ast_ident(mut code_ast, mod_alias, scope_id,
			pos), enum_cast_fn_ident(enum_type.ident), scope_id, pos)
	}
	code_ast.set_expr(id, ast.CallExpr{
		pos:      pos
		callee:   callee
		args:     [arg_cast]
		scope_id: scope_id
	})
}

// rewrite_alias_calls rewrites `MyAlias(x)` `CallExpr` into a `CastExpr` and `MyEnum(x)` into an
// enum value or a generated cast function call. Both forms also work module prefixed
// (`mod.MyAlias(x)` / `mod.MyEnum(x)`).
fn (mut c Cat) rewrite_alias_calls(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.PrefixExpr && expr.operator.kind == .amp {
			c.check_heap_alias_init(mut code_ast, expr)
		}
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.UnionOrStructInitExpr {
			c.rewrite_array_alias_init(mut code_ast, ast.ExprId(u32(i)), expr)
			continue
		}
		if expr !is ast.CallExpr {
			continue
		}
		call := expr as ast.CallExpr
		callee := code_ast.expr(call.callee)
		mut type_ident := ''
		mut mod_alias := ''
		mut lookup_key := ScopeKey.from_id(code_ast.scope_id)
		if callee is ast.IdentExpr {
			type_ident = callee.value
			lookup_key = ScopeKey.from_id(callee.scope_id)
		} else if callee is ast.MemberExpr {
			left := code_ast.expr(callee.left)
			if left is ast.IdentExpr {
				if module_ast := c.facts.module_ast_of(left.value, ScopeKey.from_id(left.scope_id)) {
					mod_alias = left.value
					type_ident = callee.ident
					lookup_key = ScopeKey.from_id(module_ast.scope_id)
				}
			}
		}
		if type_ident == '' {
			continue
		}
		type_opt, _ := c.facts.find_type(type_ident, lookup_key)
		t := type_opt or { continue }
		if t is types.Alias {
			rewrite_call_to_cast(mut code_ast, ast.ExprId(u32(i)), call, type_ident, t)
		} else {
			resolved := c.facts.resolve_type(t, lookup_key)
			if resolved is types.Enum {
				c.rewrite_enum_cast_call(mut code_ast, ast.ExprId(u32(i)), call, resolved,
					mod_alias)
			}
		}
	}
}

// check_heap_alias_init checks that `&<Alias>{...}` does not heap allocate an alias of an array or a map.
fn (c &Cat) check_heap_alias_init(mut code_ast ast.AST, expr ast.PrefixExpr) {
	init := code_ast.expr(expr.right)
	if init !is ast.UnionOrStructInitExpr {
		return
	}
	type_ident := (init as ast.UnionOrStructInitExpr).type_ident
	origin_scope_id := (init as ast.UnionOrStructInitExpr).origin_scope_id
	lookup_key := if origin_scope_id != '' {
		ScopeKey.from_id(origin_scope_id)
	} else {
		ScopeKey.from_id(code_ast.scope_id)
	}
	t_opt, _ := c.facts.find_type(type_ident, lookup_key)
	t := t_opt or { return }
	if t !is types.Alias {
		return
	}
	target := c.facts.resolve_type((t as types.Alias).target_type, lookup_key, ptr: false)
	if target is types.Array || target is types.Map {
		code_ast.errors << w.make_error(.cat, 'can not heap allocate `${type_ident}`, an alias of `${target.ident()}`. Use `${type_ident}{...}` instead',
			pos:     expr.pos
			details: w.Details{
				text: 'array and map values already keep their elements on the heap'
			}
		)
	}
}

// rewrite_array_alias_init replaces a `<Alias>{}` `UnionOrStructInitExpr` with an `ArrayInitExpr`
// or a `MapInitExpr` if `Alias` is one of:
// * `Array` (`[]Type{}`)
// * `FixedArray` (`[N]Type{...}`)
// * `Map` (`#[K]V{}`).
fn (mut c Cat) rewrite_array_alias_init(mut code_ast ast.AST, id ast.ExprId, init ast.UnionOrStructInitExpr) {
	lookup_key := if init.origin_scope_id != '' {
		ScopeKey.from_id(init.origin_scope_id)
	} else {
		ScopeKey.from_id(code_ast.scope_id)
	}
	t_opt, _ := c.facts.find_type(init.type_ident, lookup_key)
	t := t_opt or { return }
	if t !is types.Alias {
		return
	}
	target := (t as types.Alias).target_type
	match target {
		types.Array {
			code_ast.set_expr(id, ast.ArrayInitExpr{
				pos:   init.pos
				type:  target
				exprs: []ast.ExprId{}
				len:   code_ast.make_expr(ast.BasicLitExpr{
					pos:   init.pos
					kind:  .integer
					value: '0'
				})
			})
			c.facts.stats.desugar.array_init_expr++
			return
		}
		types.FixedArray {
			fa := c.resolve_fixed_array_sizes_in_type(code_ast, target, lookup_key) as types.FixedArray
			elem_type := c.facts.resolve_type(c.resolve_type(fa.value_type, lookup_key),
				lookup_key,
				ptr:   false
				alias: true
			)
			mut elems := []ast.ExprId{cap: fa.len}
			for _ in 0 .. fa.len {
				elem_id := ast.type_default_value_expr(mut code_ast, elem_type, init.origin_scope_id)
				c.stats_add_desugar_node(&code_ast, elem_id)
				elems << elem_id
			}
			code_ast.set_expr(id, ast.ArrayInitExpr{
				pos:      init.pos
				type:     types.Type(fa)
				exprs:    elems
				len:      code_ast.make_expr(ast.BasicLitExpr{
					pos:   init.pos
					kind:  .integer
					value: '${fa.len}'
				})
				is_fixed: true
			})
		}
		types.Map {
			code_ast.set_expr(id, ast.MapInitExpr{
				pos:        init.pos
				key_type:   target.key_type
				value_type: target.value_type
			})
			c.facts.stats.desugar.map_init_expr++
		}
		types.TRef, types.Struct, types.Union {
			// `<AliasToStruct>{...}` / `<AliasToUnion>{...}` should already be a `UnionOrStructInitExpr` init
			// `TRef` is an internal "pointer" to a type, so it should be ignored
		}
		else {
			panic('(${@FILE_LINE}) unexpected rewrite type "${target.debug()}" for alias "${init.type_ident}"')
		}
	}
}

// rewrite_array_exprs desugars array syntax into AST nodes for builtin array struct operations:
// `a := []int{}` -> `a := __new_array(0, 0, ELEM_SIZE)`
// `a := [1, 2, 3]` -> `a := __new_array(0, 3, ELEM_SIZE)` + __push calls
// `a << elem` -> `a.__push(&elem)` (when `a` is of type `array`)
// `a[i] = elem` -> `a.__set(i, &elem)`
fn (mut c Cat) rewrite_array_exprs(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	elem_size := bc.c_sizeof_value

	c.rewrite_array_stmts(mut code_ast, mut code_ast.body, elem_size)
}

fn (mut c Cat) rewrite_array_stmts(mut code_ast ast.AST, mut body []ast.StmtId, elem_size int) {
	mut new_body := []ast.StmtId{cap: body.len}

	for stmt_id in body {
		c.rewrite_array_in_fn_literals(mut code_ast, stmt_id, elem_size)
		stmt := code_ast.stmt(stmt_id)

		match stmt {
			ast.DeclStmt {
				expr := code_ast.expr(stmt.value)
				if expr is ast.FnExpr {
					new_body << stmt_id
				} else if expr is ast.ArrayInitExpr {
					if expr.is_fixed {
						// NOTE: Fixed-size arrays should be stack-allocated (but W's VM uses the heap for all `Value`s).
						// Extract any dynamic array elements (`f := [N][]T{...}`) into temps first...
						new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.value,
							stmt.scope_id, elem_size)
						c.register_fixed_array_var(stmt.ident, stmt.scope_id, expr.type)
						new_body << stmt_id
					} else {
						extra_stmts := c.make_array_init_stmts(mut code_ast, stmt.ident,
							stmt.scope_id, expr.pos, expr, elem_size)
						new_body << extra_stmts
					}
				} else if elem_type := c.array_ptr_return_elem_type(code_ast, expr) {
					new_body << c.extract_array_pop(mut code_ast, stmt.value, elem_type,
						stmt.scope_id)
					// Register the result variable with the array's element type.
					c.upsert_var(stmt.scope_id, stmt.ident, elem_type) or {
						c.error_type(mut code_ast, err.msg(), pos: stmt.pos)
					}
					new_body << stmt_id
				} else {
					// Catches ArrayInitExprs nested inside non-trivial decl values,
					// e.g. `a := [[1,1,1]][0][0]` or `x := foo([1,2,3])`.
					new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.value,
						stmt.scope_id, elem_size)
					new_body << stmt_id
				}
			}
			ast.ExprStmt {
				// Check for ArrayInitExpr anywhere in the expression tree and extract to temp vars
				new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.expr, code_ast.scope_id,
					elem_size)
				expr := code_ast.expr(stmt.expr)
				if expr is ast.InfixExpr {
					if expr.operator.kind == .left_shift {
						left := code_ast.expr(expr.left)
						if left is ast.IdentExpr {
							key := ScopeKey.from_id(left.scope_id)
							var_opt, _ := c.facts.find_var(left.value, key)
							is_array := if var_opt != none {
								t := c.facts.resolve_type(var_opt.type, key,
									alias: true
								)
								t is types.Array
							} else {
								false
							}
							if is_array {
								scope_id := left.scope_id
								pos := expr.operator.pos()

								// Type check before desugar so error points at the original `<<`...
								if elem_type := c.array_elem_type(left.value, scope_id) {
									if c.check_array_push_value_type(mut code_ast, expr.right,
										elem_type, expr.pos)
									{
										new_body << stmt_id
										continue
									}
								}
								// Desugar `arr << val` to `__tmp := right; arr.__push(&__tmp)`
								tmp_ident := '${c_tmp_arr_push_prefix}${c.temp_id(code_ast)}'
								new_body << c.make_array_elem_temp_decl(mut code_ast,
									tmp_ident, expr.right, left.value, scope_id, pos)
								new_body << c.make_array_push_stmt(mut code_ast, left.value,
									tmp_ident, scope_id, pos)
								continue
							}
						} else if left is ast.IndexExpr || left is ast.MemberExpr {
							// `lhs[i] << val` / `obj.field << val`, where `lhs` should be a dynamic array.
							// NOTE: the dynamic array must be written back into `lhs` since __push modifies the array.
							// `__recv := lhs; __tmp := val; __recv.__push(&__tmp); lhs = __recv`
							scope_id := code_ast.scope_id
							key := ScopeKey.from_id(scope_id)
							elem_type := c.infer_type_from_expr(code_ast, key, left) or {
								new_body << stmt_id
								continue
							}
							resolved := c.facts.resolve_type(elem_type, key, alias: true)
							if resolved is types.Array {
								pos := expr.operator.pos()

								// Type check before desugar so error points at the original `<<`
								if c.check_array_push_value_type(mut code_ast, expr.right,
									resolved.value_type, expr.pos)
								{
									new_body << stmt_id
									continue
								}
								recv_ident := '${c_tmp_arr_recv_prefix}${c.temp_id(code_ast)}'
								recv_src := code_ast.copy_expr_from(&code_ast, expr.left)
								new_body << ast_decl(mut code_ast, recv_ident, recv_src,
									scope_id, pos)
								c.upsert_var(scope_id, recv_ident, resolved) or {
									c.error_type(mut code_ast, err.msg(), pos: pos)
								}

								tmp_ident := '${c_tmp_arr_push_prefix}${c.temp_id(code_ast)}'
								new_body << c.make_array_elem_temp_decl(mut code_ast,
									tmp_ident, expr.right, recv_ident, scope_id, pos)
								new_body << c.make_array_push_stmt(mut code_ast, recv_ident,
									tmp_ident, scope_id, pos)

								// array back into `lhs[i]`...
								recv_ref := ast_ident(mut code_ast, recv_ident, scope_id,
									pos)
								wb_id := ast_assign(mut code_ast, expr.left, recv_ref,
									pos)
								wb_assign := code_ast.expr(wb_id) as ast.AssignExpr
								if wb_stmts := c.desugar_array_index_assign(mut code_ast,
									wb_assign)
								{
									new_body << wb_stmts
								} else {
									new_body << ast_expr_stmt(mut code_ast, wb_id, pos)
								}
								continue
							}
						}
					}
				} else if expr is ast.AssignExpr {
					if set_stmts := c.desugar_array_index_assign(mut code_ast, expr) {
						new_body << set_stmts
						continue
					}
				} else if expr is ast.CallExpr {
					callee := code_ast.expr(expr.callee)
					if callee is ast.MemberExpr && callee.ident == 'insert' {
						scope_id := callee.scope_id
						key := ScopeKey.from_id(scope_id)
						left_type := c.infer_type_from_expr(code_ast, key, code_ast.expr(callee.left)) or {
							types.c_type_unknown
						}
						resolved_left := c.facts.resolve_type(left_type, key)
						if resolved_left is types.Array {
							// Desugar `arr.insert(i, val)` to `__tmp := val; arr.insert(i, &__tmp)`
							if expr.args.len == 3 {
								pos := callee.pos
								val_expr := code_ast.expr(expr.args[2])
								already_addr_of := if val_expr is ast.PrefixExpr {
									val_expr.operator.kind == .amp
								} else {
									false
								}
								if already_addr_of && val_expr is ast.PrefixExpr {
									inner := code_ast.expr(val_expr.right)
									if inner is ast.UnionOrStructInitExpr && expr.args.len >= 3 {
										// `a.insert(i, &Type{})` -> `__tmp := &Type{}; a.insert(i, &__tmp)`
										// Keep the &Type{} so rewrite_heap_struct_inits makes __tmp a pointer
										tmp_ident := '${c_tmp_arr_insert_prefix}${c.temp_id(code_ast)}'
										new_body << ast_decl(mut code_ast, tmp_ident,
											expr.args[2], scope_id, pos)
										addr_of := ast_addr_of(mut code_ast, ast_ident(mut code_ast,
											tmp_ident, scope_id, pos), pos)
										call := ast_call(mut code_ast, expr.callee, [
											expr.args[0],
											expr.args[1],
											addr_of,
										], expr.scope_id, pos)
										new_body << ast_expr_stmt(mut code_ast, call,
											stmt.pos)
										continue
									}
								} else if !already_addr_of {
									tmp_ident := '${c_tmp_arr_insert_prefix}${c.temp_id(code_ast)}'
									new_body << ast_decl(mut code_ast, tmp_ident, expr.args[2],
										scope_id, pos)
									c.upsert_var(scope_id, tmp_ident, resolved_left.value_type) or {
										panic('(${@FILE_LINE}) ${err.msg()}')
									}
									addr_of := ast_addr_of(mut code_ast, ast_ident(mut code_ast,
										tmp_ident, scope_id, pos), pos)
									call := ast_call(mut code_ast, expr.callee, [
										expr.args[0],
										expr.args[1],
										addr_of,
									], expr.scope_id, pos)
									new_body << ast_expr_stmt(mut code_ast, call, stmt.pos)
									continue
								}
							}
						}
					}
				}
				new_body << stmt_id
			}
			ast.PrintStmt {
				new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.expr, code_ast.scope_id,
					elem_size)
				new_body << stmt_id
			}
			ast.ReturnStmt {
				if stmt.expr != ast.c_nothing {
					rexpr := code_ast.expr(stmt.expr)
					if elem_type := c.array_ptr_return_elem_type(code_ast, rexpr) {
						// `return arr.pop()`, ... pop used as value
						new_body << c.extract_array_pop(mut code_ast, stmt.expr, elem_type,
							code_ast.scope_id)
						new_body << stmt_id
						continue
					}
					new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.expr,
						code_ast.scope_id, elem_size)
				}
				new_body << stmt_id
			}
			ast.AssertStmt {
				new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.expr, code_ast.scope_id,
					elem_size)
				new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.message,
					code_ast.scope_id, elem_size)
				new_body << stmt_id
			}
			ast.ForStmt {
				// `for k, v in m` (map iteration) is desugared later but the body is rewritten here
				if stmt.style == .for_in_array && c.for_in_map_type(code_ast, stmt) == none {
					new_body << c.make_for_in_array_stmts(mut code_ast, stmt, elem_size)
					continue
				}
				new_body << c.extract_array_inits_from_for_stmt(mut code_ast, stmt_id,
					stmt, elem_size)
				// Makes sure nested array syntax, inside the loop body, is rewritten also
				body_stmt := code_ast.stmt(stmt.body)
				if body_stmt is ast.BlockStmt {
					mut nested := body_stmt.body.clone()
					c.rewrite_array_stmts(mut code_ast, mut nested, elem_size)
					code_ast.set_stmt(stmt.body, ast.BlockStmt{
						...body_stmt
						body: nested
					})
				}
				new_body << stmt_id
			}
			ast.BlockStmt {
				mut nested := stmt.body.clone()
				c.rewrite_array_stmts(mut code_ast, mut nested, elem_size)
				code_ast.set_stmt(stmt_id, ast.BlockStmt{
					...stmt
					body: nested
				})
				new_body << stmt_id
			}
			ast.ContextPushStmt {
				body_stmt := code_ast.stmt(stmt.body)
				if body_stmt is ast.BlockStmt {
					mut nested := body_stmt.body.clone()
					c.rewrite_array_stmts(mut code_ast, mut nested, elem_size)
					code_ast.set_stmt(stmt.body, ast.BlockStmt{
						...body_stmt
						body: nested
					})
				}
				new_body << stmt_id
			}
			ast.DeferStmt {
				body_stmt := code_ast.stmt(stmt.body)
				if body_stmt is ast.BlockStmt {
					mut nested := body_stmt.body.clone()
					c.rewrite_array_stmts(mut code_ast, mut nested, elem_size)
					code_ast.set_stmt(stmt.body, ast.BlockStmt{
						...body_stmt
						body: nested
					})
				}
				new_body << stmt_id
			}
			else {
				new_body << stmt_id
			}
		}
	}
	body.clear()
	body << new_body
}

// rewrite_array_in_fn_literals rewrites the bodies of the fn literals in the expressions of `stmt_id`.
fn (mut c Cat) rewrite_array_in_fn_literals(mut code_ast ast.AST, stmt_id ast.StmtId, elem_size int) {
	for expr_id in code_ast.stmt_exprs(stmt_id) {
		for fn_id in code_ast.fn_literals_in(expr_id) {
			fe := code_ast.expr(fn_id) as ast.FnExpr
			if fe.body == ast.c_nothing {
				continue
			}
			fn_body_stmt := code_ast.stmt(fe.body)
			if fn_body_stmt is ast.BlockStmt {
				mut fn_body := fn_body_stmt.body.clone()
				c.rewrite_array_stmts(mut code_ast, mut fn_body, elem_size)
				code_ast.set_stmt(fe.body, ast.BlockStmt{
					...fn_body_stmt
					body: fn_body
				})
			}
		}
	}
}

// rewrite_array_in_if_expr recurses into the `if/else if/else` branches of `expr` so that `arr[i] = val`, `arr << val` etc.
fn (mut c Cat) rewrite_array_in_if_expr(mut code_ast ast.AST, expr ast.IfExpr, elem_size int) {
	mut branches := []ast.StmtId{cap: 1 + expr.elseif.len + 1}
	if expr.body != ast.c_nothing {
		branches << expr.body
	}
	for ei in expr.elseif {
		if ei.body != ast.c_nothing {
			branches << ei.body
		}
	}
	if expr.else != ast.c_nothing {
		branches << expr.else
	}
	c.rewrite_array_stmts(mut code_ast, mut branches, elem_size)
}

// array_ptr_return_elem_type checks if an expression is a method call on an array variable
// that returns &void (e.g., pop). Returns the array's element type if so.
fn (c &Cat) array_ptr_return_elem_type(code_ast ast.AST, expr ast.Expr) ?types.Type {
	if expr is ast.CallExpr {
		callee := code_ast.expr(expr.callee)
		if callee is ast.MemberExpr {
			if callee.ident == w.c_builtin_array_method_pop {
				left := code_ast.expr(callee.left)
				if left is ast.IdentExpr {
					key := ScopeKey.from_id(left.scope_id)
					var_opt, _ := c.facts.find_var(left.value, key)
					if var_opt != none {
						if var_opt.type is types.Array {
							return var_opt.type.value_type
						}
					}
				}
				if left is ast.MemberExpr {
					key := ScopeKey.from_id(left.scope_id)
					if lt := c.infer_type_from_expr(&code_ast, key, ast.Expr(left)) {
						resolved := c.facts.resolve_type(lt, key, alias: true, ptr: true)
						if resolved is types.Array {
							return resolved.value_type
						}
					}
				}
			}
		}
	}
	return none
}

// extract_array_pop extracts desugar AST code from an `arr.pop()` call at `call_id`.
// returned statements can take several different forms:
// `__ptr := &T(arr.pop())`
// `__val := *__ptr`
fn (mut c Cat) extract_array_pop(mut code_ast ast.AST, call_id ast.ExprId, elem_type types.Type, scope_id string) []ast.StmtId {
	call := code_ast.expr(call_id)
	pos := call.pos_bug()
	ptr_ident := '${c_tmp_arr_deref_prefix}${c.temp_id(code_ast)}'
	val_ident := '${c_tmp_arr_deref_prefix}${c.temp_id(code_ast)}'
	ptr_type := if wt := elem_type.native_scalar_wtype() {
		types.Type(types.primitive(wt)).with_refs(1)
	} else {
		elem_type.ref()
	}

	moved := code_ast.make_expr(call)
	pop_value := ast_cast(mut code_ast, ptr_type, moved, pos)
	mut stmts := [ast_decl(mut code_ast, ptr_ident, pop_value, scope_id, pos)]

	c.upsert_var(scope_id, ptr_ident, elem_type.ref()) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}
	deref := ast_deref(mut code_ast, ptr_ident, scope_id, pos)
	stmts << ast_decl(mut code_ast, val_ident, deref, scope_id, pos)
	c.upsert_var(scope_id, val_ident, elem_type) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}
	code_ast.set_expr(call_id, ast.IdentExpr{
		pos:      pos
		value:    val_ident
		scope_id: scope_id
	})
	return stmts
}

// extract_array_inits_from_expr walks `expr_id` and rewrites every `[...]` array literal.
// TODO: make it easier to visualize the rewritten AST stages more easily...
fn (mut c Cat) extract_array_inits_from_expr(mut code_ast ast.AST, expr_id ast.ExprId, scope_id string, elem_size int) []ast.StmtId {
	mut stmts := []ast.StmtId{}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.ArrayInitExpr {
			if expr.is_fixed {
				// NOTE: Fixed-size arrays should be stack-allocated (but W's VM uses the heap for all `Value`s).
				// Extract any dynamic array elements (`f := [N][]T{...}`) into temps first...
				for elem_id in expr.exprs {
					stmts << c.extract_array_inits_from_expr(mut code_ast, elem_id, scope_id,
						elem_size)
				}
			} else {
				arr_ident := '${c_tmp_arr_expr_prefix}${c.temp_id(code_ast)}'
				stmts << c.make_array_init_stmts(mut code_ast, arr_ident, scope_id, expr.pos,
					expr, elem_size)
				code_ast.set_expr(expr_id, ast.IdentExpr{
					value:    arr_ident
					scope_id: scope_id
					pos:      expr.pos
				})
			}
		}
		ast.IndexExpr {
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.left, scope_id,
				elem_size)
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.index, scope_id,
				elem_size)
			if expr.or_block != ast.c_nothing {
				or_stmt := code_ast.stmt(expr.or_block)
				if or_stmt is ast.BlockStmt {
					mut nested := or_stmt.body.clone()
					c.rewrite_array_stmts(mut code_ast, mut nested, elem_size)
					code_ast.set_stmt(expr.or_block, ast.BlockStmt{
						...or_stmt
						body: nested
					})
				}
			}
		}
		ast.MemberExpr {
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.left, scope_id,
				elem_size)
		}
		ast.CallExpr {
			for arg in expr.args {
				stmts << c.extract_array_inits_from_expr(mut code_ast, arg, scope_id,
					elem_size)
			}
			if expr.or_block != ast.c_nothing {
				or_stmt := code_ast.stmt(expr.or_block)
				if or_stmt is ast.BlockStmt {
					mut nested := or_stmt.body.clone()
					c.rewrite_array_stmts(mut code_ast, mut nested, elem_size)
					code_ast.set_stmt(expr.or_block, ast.BlockStmt{
						...or_stmt
						body: nested
					})
				}
			}
			// `b.h = arr.pop()`, `println(arr.pop())`, ... pop used as value
			if elem_type := c.array_ptr_return_elem_type(code_ast, expr) {
				stmts << c.extract_array_pop(mut code_ast, expr_id, elem_type, scope_id)
			}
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
			stmts << c.extract_array_inits_from_expr(mut code_ast, leaf_id, scope_id,
				elem_size)
			for i := rights.len - 1; i >= 0; i-- {
				stmts << c.extract_array_inits_from_expr(mut code_ast, rights[i], scope_id,
					elem_size)
			}
		}
		ast.AssignExpr {
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.left, scope_id,
				elem_size)
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.right, scope_id,
				elem_size)
		}
		ast.GroupExpr, ast.CastExpr {
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.expr, scope_id,
				elem_size)
		}
		ast.PrefixExpr {
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.right, scope_id,
				elem_size)
		}
		ast.UnionOrStructInitExpr {
			for field in expr.fields {
				stmts << c.extract_array_inits_from_expr(mut code_ast, field.value, scope_id,
					elem_size)
			}
		}
		ast.MapInitExpr {
			for kv in expr.kv_exprs {
				stmts << c.extract_array_inits_from_expr(mut code_ast, kv.key, scope_id,
					elem_size)
				stmts << c.extract_array_inits_from_expr(mut code_ast, kv.value, scope_id,
					elem_size)
			}
		}
		ast.StringInterLitExpr {
			for sub_id in expr.expr_ids {
				stmts << c.extract_array_inits_from_expr(mut code_ast, sub_id, scope_id,
					elem_size)
			}
		}
		ast.IfExpr {
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.cond, scope_id,
				elem_size)
			mut elseif := expr.elseif.clone()
			mut extracted := false
			for mut ei in elseif {
				ei_stmts := c.extract_array_inits_from_expr(mut code_ast, ei.cond, scope_id,
					elem_size)
				if ei_stmts.len == 0 {
					continue
				}
				ei.prelude << ei_stmts
				extracted = true
			}
			if extracted {
				code_ast.set_expr(expr_id, ast.IfExpr{
					...expr
					elseif: elseif
				})
			}
			// In case of `a :: if flag { [1, 2, 3] } else { [4, 5] }`
			c.rewrite_array_in_if_expr(mut code_ast, expr, elem_size)
		}
		else {
			// TODO: maybe be exhaustive?
			// panic('(${@FILE_LINE}) unexpected or unhandled array init branch "${expr.type_name()}"')
		}
	}
	return stmts
}

// extract_array_inits_from_for_stmt extracts array inits from the loop's condition into the loop's `prelude`.
fn (mut c Cat) extract_array_inits_from_for_stmt(mut code_ast ast.AST, stmt_id ast.StmtId, stmt ast.ForStmt, elem_size int) []ast.StmtId {
	scope_id := code_ast.scope_id
	mut before := []ast.StmtId{}
	mut prelude := stmt.prelude.clone()
	match stmt.style {
		.while, .for {
			if stmt.init != ast.c_nothing {
				init_stmt := code_ast.stmt(stmt.init)
				if init_stmt is ast.DeclStmt {
					before << c.extract_array_inits_from_expr(mut code_ast, init_stmt.value,
						scope_id, elem_size)
				}
			}
			prelude << c.extract_array_inits_from_expr(mut code_ast, stmt.cond, scope_id,
				elem_size)
			if expr_contains_array_init(code_ast, stmt.incr) {
				c.error_type(mut code_ast, 'an array literal in a `for` increment is not supported, declare it in front of the loop instead',
					pos: stmt.pos
				)
			}
		}
		.for_in_range {
			before << c.extract_array_inits_from_expr(mut code_ast, stmt.cond, scope_id,
				elem_size)
			prelude << c.extract_array_inits_from_expr(mut code_ast, stmt.incr, scope_id,
				elem_size)
		}
		.for_in_array {
			// `for k, v in m` (map iteration), desugared by `rewrite_map_exprs`
		}
	}
	if prelude.len != stmt.prelude.len {
		code_ast.set_stmt(stmt_id, ast.ForStmt{
			...stmt
			prelude: prelude
		})
	}
	return before
}

// expr_contains_array_init returns `true` if `id` contains an `ArrayInitExpr`.
fn expr_contains_array_init(code_ast &ast.AST, id ast.ExprId) bool {
	if id == ast.c_nothing {
		return false
	}
	expr := code_ast.expr(id)
	return match expr {
		ast.ArrayInitExpr {
			true
		}
		ast.InfixExpr, ast.AssignExpr {
			expr_contains_array_init(code_ast, expr.left)
				|| expr_contains_array_init(code_ast, expr.right)
		}
		ast.PrefixExpr {
			expr_contains_array_init(code_ast, expr.right)
		}
		ast.IndexExpr {
			expr_contains_array_init(code_ast, expr.left)
				|| expr_contains_array_init(code_ast, expr.index)
		}
		ast.MemberExpr {
			expr_contains_array_init(code_ast, expr.left)
		}
		ast.GroupExpr {
			expr_contains_array_init(code_ast, expr.expr)
		}
		ast.CastExpr {
			expr_contains_array_init(code_ast, expr.expr)
		}
		ast.CallExpr {
			mut found := expr_contains_array_init(code_ast, expr.callee)
			for arg in expr.args {
				found = found || expr_contains_array_init(code_ast, arg)
			}
			found
		}
		ast.UnionOrStructInitExpr {
			mut found := false
			for field in expr.fields {
				found = found || expr_contains_array_init(code_ast, field.value)
			}
			found
		}
		ast.StringInterLitExpr {
			mut found := false
			for sub_id in expr.expr_ids {
				found = found || expr_contains_array_init(code_ast, sub_id)
			}
			found
		}
		else {
			false
		}
	}
}

// register_fixed_array_var stores a variable with a `FixedArray` type in the scope.
fn (mut c Cat) register_fixed_array_var(ident string, scope_id string, type types.Type) {
	mut scope := c.facts.scope(ScopeKey.from_id(scope_id))
	scope.insert_var(ident, type) or {}
}

// array_elem_layout returns the native (C-ABI) byte size of one array element.
// VM and C backends store elements in C-ABI style.
fn (c &Cat) array_elem_layout(elem_type types.Type) (int, int) {
	if wt := elem_type.native_scalar_wtype() {
		return c.layout.size_of(types.primitive(wt)), 0
	}
	if elem_type.is_unknown() {
		// TODO: element type could not be inferred, this should not happen?
		// We use a pointer (array of references) and hope for the best.
		return c.layout.size_of(types.Type(types.Void{}).ref()), 0
	}
	return c.c_inline_size(elem_type), 0
}

// is_c_sized_type returns `true` if the C compiler, not W, should know the byte size of `t`.
// `@[foreign]` structs/unions can be declared only with the field W needs, so W's own layout is guesswork.
// The C backend / target can figure out the size via `sizeof()`...
fn (c &Cat) is_c_sized_type(t_in types.Type) bool {
	if c.env.backend != .c || c.rewrite.is_comptime_compile || t_in.is_ref() {
		return false
	}
	t := c.c_concrete_type(t_in)
	if t.is_ref() {
		return false
	}
	return match t {
		types.Struct { t.is_foreign }
		types.Union { t.is_foreign }
		else { false }
	}
}

// make_type_size_expr returns the byte size of `t` as an expression.
// Currently it is an integer literal *except* if `t` can be correctly sized by a C compiler (via `is_c_sized_type`).
// HACK: TODO We leave a unresolved `$sizeof` expression for `cgen` to emit as `sizeof(<C type>)`... :( *urgh*
fn (c &Cat) make_type_size_expr(mut code_ast ast.AST, t types.Type, size int, pos w.Pos) ast.ExprId {
	if !c.is_c_sized_type(t) {
		return ast_literal(mut code_ast, .integer, '${size}', pos)
	}
	return code_ast.make_expr(ast.CompTimeExpr{
		pos:       pos
		ident:     .sizeof
		poly_args: [t]
	})
}

// make_array_init_stmts generates the DeclStmt + __push stmts for an array initialization.
// Returns a list of StmtIds to insert before the consuming statement.
fn (mut c Cat) make_array_init_stmts(mut code_ast ast.AST, arr_ident string, scope_id string, pos w.Pos, expr ast.ArrayInitExpr, elem_size int) []ast.StmtId {
	mut stmts := []ast.StmtId{cap: 1 + expr.exprs.len * 2}
	c.facts.stats.desugar.array_init_expr--

	has_named_field := expr.len != ast.c_nothing || expr.cap != ast.c_nothing
		|| expr.init != ast.c_nothing || expr.allocator != ast.c_nothing
	if expr.exprs.len == 0 && has_named_field {
		// `[]Type{len:, cap:, init:, @allocator:}` form (no short elements `[1, 2]`).
		stmts << c.make_array_field_init_stmts(mut code_ast, arr_ident, scope_id, pos,
			expr, elem_size)
		return stmts
	}

	elem_type := c.infer_array_elem_type(mut code_ast, expr, ScopeKey.from_id(scope_id))
	native_size, native_elem_type := c.array_elem_layout(elem_type)
	size_arg := c.make_type_size_expr(mut code_ast, elem_type, native_size, pos)

	// arr := __new_array(0, cap, elem_size, elem_type)
	mut new_args := [ast_literal(mut code_ast, .integer, '0', pos),
		ast_literal(mut code_ast, .integer, '${expr.exprs.len}', pos), size_arg,
		ast_literal(mut code_ast,
			.integer, '${native_elem_type}', pos)]
	mut new_fn := w.c_builtin_array_new_fn
	if expr.allocator != ast.c_nothing {
		new_args << code_ast.make_expr(ast.NilExpr{
			pos: pos
		})
		new_args << expr.allocator
		new_fn = w.c_builtin_array_new_init_alloc_fn
	}
	call := ast_fn_call(mut code_ast, new_fn, new_args, scope_id, pos)
	stmts << ast_decl(mut code_ast, arr_ident, call, scope_id, pos)

	// Register the array variable in facts so the compiler can resolve .__push() etc.
	c.register_array_var(arr_ident, scope_id, elem_type) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}

	// For each element, generate: __tmp := elem; arr.__push(&__tmp)
	for elem_expr_id in expr.exprs {
		stmts << c.extract_array_inits_from_expr(mut code_ast, elem_expr_id, scope_id,
			elem_size)
		tmp_ident := '${c_tmp_arr_init_prefix}${c.temp_id(code_ast)}'
		if elem_type.has_deferred() {
			stmts << ast_decl(mut code_ast, tmp_ident, elem_expr_id, scope_id, pos)
		} else {
			stmts << ast_decl_typed(mut code_ast, tmp_ident, elem_expr_id, elem_type,
				scope_id, pos)
		}

		if !elem_type.has_deferred() {
			c.upsert_var(scope_id, tmp_ident, elem_type) or {
				c.error_type(mut code_ast, err.msg(), pos: pos)
			}
		}
		stmts << c.make_array_push_stmt(mut code_ast, arr_ident, tmp_ident, scope_id,
			pos)
	}

	return stmts
}

// register_array_var stores `arr_ident` as an `array` of `elem_type` so later stages can resolve `.__push()` etc.
fn (mut c Cat) register_array_var(arr_ident string, scope_id string, elem_type types.Type) ! {
	arr_type := types.Type(types.Array{
		value_type: elem_type
	})
	if arr_type.has_deferred() {
		return
	}
	// NOTE: keep existing Alias/TRef Vars (e.g. `sb :Builder: []u8{}`)
	if existing := c.facts.scope(ScopeKey.from_id(scope_id)).find(arr_ident) {
		if existing is types.Var && (existing.type is types.TRef || existing.type is types.Alias) {
			return
		}
	}
	c.upsert_var(scope_id, arr_ident, arr_type)!
}

// make_array_field_init_stmts desugars initializers `[]Type{len:, cap:, init:, @allocator:}` into a
// `__new_array_init`/`__new_array_init_alloc` call.
// `len` elements are filled with `init` (or `Type`'s default value when `init` is absent).
fn (mut c Cat) make_array_field_init_stmts(mut code_ast ast.AST, arr_ident string, scope_id string, pos w.Pos, expr ast.ArrayInitExpr, elem_size int) []ast.StmtId {
	mut stmts := []ast.StmtId{cap: 3}

	elem_type := c.infer_array_elem_type(mut code_ast, expr, ScopeKey.from_id(scope_id))

	len_arg := if expr.len != ast.c_nothing {
		expr.len
	} else {
		ast_literal(mut code_ast, .integer, '0', pos)
	}
	cap_arg := if expr.cap != ast.c_nothing {
		expr.cap
	} else {
		ast_literal(mut code_ast, .integer, '0', pos)
	}
	native_size, native_elem_type := c.array_elem_layout(elem_type)
	size_arg := c.make_type_size_expr(mut code_ast, elem_type, native_size, pos)
	etype_arg := ast_literal(mut code_ast, .integer, '${native_elem_type}', pos)

	mut init_ptr := ast.c_nothing
	if expr.len == ast.c_nothing && expr.init == ast.c_nothing {
		// without `len` nothing is filled, so no fill value is built
		init_ptr = code_ast.make_expr(ast.NilExpr{
			pos: pos
		})
	} else {
		// `__init := <init or Type-default>; ... &__init` is the init value passed by pointer
		init_value := if expr.init != ast.c_nothing {
			expr.init
		} else {
			c.make_type_default_expr(mut code_ast, elem_type, scope_id)
		}
		if expr.allocator != ast.c_nothing {
			c.rewrite_init_allocators_in_expr(mut code_ast, init_value, expr.allocator)
		}
		// Desugar any array literals nested in the fill value (e.g. `[][]int{...}` or struct array fields)
		stmts << c.extract_array_inits_from_expr(mut code_ast, init_value, scope_id, elem_size)
		init_tmp := '${c_tmp_arr_init_prefix}${c.temp_id(code_ast)}'
		// Type hints the temp so ref element defaults (`nil`) get a type (`__init :&T: nil`)
		stmts << code_ast.make_stmt(ast.DeclStmt{
			pos:       pos
			ident:     init_tmp
			scope_id:  scope_id
			value:     init_value
			type_hint: elem_type
		})
		if !elem_type.has_deferred() {
			c.upsert_var(scope_id, init_tmp, elem_type) or {
				c.error_type(mut code_ast, err.msg(), pos: pos)
			}
		}
		init_ptr = ast_addr_of(mut code_ast, ast_ident(mut code_ast, init_tmp, scope_id,
			pos), pos)
	}

	mut call_args := [len_arg, cap_arg, size_arg, etype_arg, init_ptr]
	fn_name := if expr.allocator != ast.c_nothing {
		call_args << expr.allocator
		w.c_builtin_array_new_init_alloc_fn
	} else {
		w.c_builtin_array_new_init_fn
	}
	call := ast_fn_call(mut code_ast, fn_name, call_args, scope_id, pos)
	stmts << ast_decl(mut code_ast, arr_ident, call, scope_id, pos)

	c.register_array_var(arr_ident, scope_id, elem_type) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}
	return stmts
}

// array_elem_type returns the element type of the array variable `arr_ident` (resolved from facts), if it is fully known.
fn (c &Cat) array_elem_type(arr_ident string, scope_id string) ?types.Type {
	key := ScopeKey.from_id(scope_id)
	var_opt, _ := c.facts.find_var(arr_ident, key)
	v := var_opt or { return none }
	t := c.facts.resolve_type(v.type, key, alias: true)
	if t is types.Array && !t.value_type.has_deferred() {
		return t.value_type
	}
	return none
}

// register_array_elem_temp registers an (array element) temp `tmp_ident` with the element type of the array `arr_ident` (resolved from facts).
fn (mut c Cat) register_array_elem_temp(tmp_ident string, arr_ident string, scope_id string) {
	elem_type := c.array_elem_type(arr_ident, scope_id) or { return }
	c.upsert_var(scope_id, tmp_ident, elem_type) or { panic('(${@FILE_LINE}) ${err.msg()}') }
}

// make_array_elem_temp_decl declares the temp that `__push`/`__set` is handed the address of.
fn (mut c Cat) make_array_elem_temp_decl(mut code_ast ast.AST, tmp_ident string, value ast.ExprId, arr_ident string, scope_id string, pos w.Pos) ast.StmtId {
	mut elem_value := value
	if elem_type := c.array_elem_type(arr_ident, scope_id) {
		if elem_kind := elem_type.scalar_wtype() {
			value_type := c.infer_type_from_expr(code_ast, ScopeKey.from_id(scope_id),
				code_ast.expr(value)) or { types.c_type_unknown }
			if value_kind := value_type.scalar_wtype() {
				if value_kind != elem_kind && !w.is_bool_kind(elem_kind)
					&& !w.is_bool_kind(value_kind) {
					elem_value = ast_cast(mut code_ast, elem_type, value, pos)
				}
			}
		}
	}
	return ast_decl(mut code_ast, tmp_ident, elem_value, scope_id, pos)
}

// make_array_push_stmt generates `arr.__push(&tmp_ident)`
fn (mut c Cat) make_array_push_stmt(mut code_ast ast.AST, arr_ident string, tmp_ident string, scope_id string, pos w.Pos) ast.StmtId {
	c.register_array_elem_temp(tmp_ident, arr_ident, scope_id)
	addr_of := ast_addr_of(mut code_ast, ast_ident(mut code_ast, tmp_ident, scope_id,
		pos), pos)
	call := ast_method_call(mut code_ast, arr_ident, w.c_builtin_array_method_push, [
		addr_of,
	], scope_id, pos)
	return ast_expr_stmt(mut code_ast, call, pos)
}

// desugar_array_index_assign desugars `arr[i] = val`, `a[i][j] = val` into `array.__set` calls.
// desugar_array_index_assign returns `none` if the target is not a dynamic array.
fn (mut c Cat) desugar_array_index_assign(mut code_ast ast.AST, expr ast.AssignExpr) ?[]ast.StmtId {
	left_expr := code_ast.expr(expr.left)
	if left_expr !is ast.IndexExpr {
		return none
	}
	idx := left_expr as ast.IndexExpr
	target := code_ast.expr(idx.left)
	if target is ast.IdentExpr {
		key := ScopeKey.from_id(target.scope_id)
		var_opt, _ := c.facts.find_var(target.value, key)
		is_array := if var_opt != none {
			t := c.facts.resolve_type(var_opt.type, key, alias: true)
			t is types.Array
		} else {
			false
		}
		if !is_array {
			return none
		}
		// TODO: Not sure this is needed, are we future proofing???
		// Type check it before desugar to make sure the error points at the original assignment
		pre_errors := code_ast.errors.len
		c.check_array_index_assign(mut code_ast, expr)
		if code_ast.errors.len > pre_errors {
			return none
		}
		scope_id := target.scope_id
		pos := expr.operator.pos()
		mut stmts := []ast.StmtId{cap: 2}
		tmp_ident := '${c_tmp_arr_set_prefix}${c.temp_id(code_ast)}'
		stmts << c.make_array_elem_temp_decl(mut code_ast, tmp_ident, expr.right, target.value,
			scope_id, pos)
		stmts << c.make_array_set_stmt(mut code_ast, target.value, idx.index, tmp_ident,
			scope_id, pos)
		return stmts
	} else if target is ast.IndexExpr || target is ast.MemberExpr {
		// Index assignment like `a[i][j] = val` or `obj.field[i] = val`
		scope_id := code_ast.scope_id
		key := ScopeKey.from_id(scope_id)
		recv_type := c.infer_type_from_expr(code_ast, key, target) or { return none }
		resolved := c.facts.resolve_type(recv_type, key, alias: true)
		if resolved !is types.Array {
			return none
		}
		pos := expr.operator.pos()
		mut stmts := []ast.StmtId{cap: 3}
		recv_ident := '${c_tmp_arr_recv_prefix}${c.temp_id(code_ast)}'
		stmts << ast_decl(mut code_ast, recv_ident, idx.left, scope_id, pos)
		c.upsert_var(scope_id, recv_ident, resolved) or {
			c.error_type(mut code_ast, err.msg(), pos: pos)
		}
		tmp_ident := '${c_tmp_arr_set_prefix}${c.temp_id(code_ast)}'
		stmts << c.make_array_elem_temp_decl(mut code_ast, tmp_ident, expr.right, recv_ident,
			scope_id, pos)
		stmts << c.make_array_set_stmt(mut code_ast, recv_ident, idx.index, tmp_ident,
			scope_id, pos)
		return stmts
	}
	return none
}

// make_array_set_stmt generates `arr.__set(i, &tmp_ident)`.
fn (mut c Cat) make_array_set_stmt(mut code_ast ast.AST, arr_ident string, index_expr ast.ExprId, tmp_ident string, scope_id string, pos w.Pos) ast.StmtId {
	c.register_array_elem_temp(tmp_ident, arr_ident, scope_id)
	addr_of := ast_addr_of(mut code_ast, ast_ident(mut code_ast, tmp_ident, scope_id,
		pos), pos)
	call := ast_method_call(mut code_ast, arr_ident, w.c_builtin_array_method_set, [
		index_expr,
		addr_of,
	], scope_id, pos)
	return ast_expr_stmt(mut code_ast, call, pos)
}

// make_for_in_array_stmts desugars `for [key,] val in <expr> { body }` into:
// ```
//   __for_arr_N := <iterable>
//   __for_len_N := __for_arr_N.len
//   for <idx> in 0..__for_len_N { val := __for_arr_N[<idx>]; body }
// ```
// where <idx> is the user's key_ident if provided (and not `_`), otherwise a
// generated name. `_` in either position means "don't bind".
fn (mut c Cat) make_for_in_array_stmts(mut code_ast ast.AST, stmt ast.ForStmt, elem_size int) []ast.StmtId {
	mut stmts := []ast.StmtId{cap: 3}
	scope_id := code_ast.scope_id
	pos := stmt.pos

	// Handle `for x in [1,2,3]`
	stmts << c.extract_array_inits_from_expr(mut code_ast, stmt.cond, scope_id, elem_size)

	// Try to determine the iterable's type
	mut elem_type := types.c_type_unknown
	mut arr_type := types.Type(types.Array{})
	mut iter_refs := 0
	cond_expr := code_ast.expr(stmt.cond)
	cond_key := ScopeKey.from_id(scope_id)
	if inferred := c.infer_type_from_expr(code_ast, cond_key, cond_expr) {
		resolved := c.facts.resolve_type(inferred, cond_key,
			nested: true
			alias:  true
			ptr:    false
		)
		if resolved is types.FixedArray && resolved.len >= 0 {
			elem_type = resolved.value_type
			arr_type = resolved
			iter_refs = int(resolved.refs)
		} else if resolved is types.FixedArray {
			elem_type = resolved.value_type
		} else if resolved is types.Array {
			elem_type = resolved.value_type
			arr_type = resolved
			iter_refs = int(resolved.refs)
		} else if resolved is types.String {
			elem_type = types.primitive(.u8).as_type()
			arr_type = resolved
			iter_refs = int(resolved.refs)
		}
	}
	if cond_expr is ast.IdentExpr {
		key := ScopeKey.from_id(cond_expr.scope_id)
		var_opt, _ := c.facts.find_var(cond_expr.value, key)
		if v := var_opt {
			resolved := c.facts.resolve_type(v.type, key, nested: true, alias: true, ptr: false)
			if resolved is types.FixedArray && resolved.len >= 0 {
				elem_type = resolved.value_type
				arr_type = resolved
				iter_refs = int(resolved.refs)
			} else if resolved is types.FixedArray {
				// Variadic parameter is declared as a fixed array *without* a length
				elem_type = resolved.value_type
			} else if resolved is types.Array {
				elem_type = resolved.value_type
				arr_type = resolved
				iter_refs = int(resolved.refs)
			} else if resolved is types.String {
				elem_type = types.primitive(.u8).as_type()
				arr_type = resolved
				iter_refs = int(resolved.refs)
			}
		}
	}
	if arr_type is types.Array {
		arr_type = types.Array{
			value_type: elem_type
		}
	}
	if iter_refs > 0 {
		// Hidden local contain dereferenced value
		arr_type = arr_type.with_refs(0)
	}

	// __for_arr_N := <iterable>
	arr_tmp := '${c_tmp_for_arr_prefix}${c.temp_id(code_ast)}'
	mut iter_expr := stmt.cond
	for _ in 0 .. iter_refs {
		iter_expr = ast_value_deref(mut code_ast, iter_expr, pos)
	}
	stmts << ast_decl(mut code_ast, arr_tmp, iter_expr, scope_id, pos)
	c.upsert_var(scope_id, arr_tmp, arr_type) or { c.error_type(mut code_ast, err.msg(), pos: pos) }

	// __for_len_N := __for_arr_N.len
	len_tmp := '${c_tmp_for_len_prefix}${c.temp_id(code_ast)}'
	arr_ident_for_len := ast_ident(mut code_ast, arr_tmp, scope_id, pos)
	mut len_access := ast_member(mut code_ast, arr_ident_for_len, 'len', scope_id, pos)
	if arr_type is types.String {
		// `string.len` is `u32`, index is `int`
		len_access = ast_cast(mut code_ast, types.primitive(.int).as_type(), len_access,
			pos)
	}
	stmts << ast_decl(mut code_ast, len_tmp, len_access, scope_id, pos)
	c.upsert_var(scope_id, len_tmp, types.primitive(.int).as_type()) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}

	// index ident: `<key>`, unless '' or `_` (ignore)
	is_generated_idx := stmt.key_ident == '' || stmt.key_ident == w.c_ignore_ident
	idx_ident := if is_generated_idx {
		gen := '${c_tmp_for_idx_prefix}${c.temp_id(code_ast)}'
		gen
	} else {
		stmt.key_ident
	}

	// new body: prepend `val := __for_arr_N[idx_ident]` unless ignored
	skip_val := stmt.ident == w.c_ignore_ident
	mut original_body := []ast.StmtId{}
	body_stmt := code_ast.stmt(stmt.body)
	body_scope := if body_stmt is ast.BlockStmt {
		original_body = body_stmt.body.clone()
		body_stmt.is_scoped
	} else {
		original_body = [stmt.body]
		false
	}
	c.rewrite_array_stmts(mut code_ast, mut original_body, elem_size)

	mut new_body_stmts := []ast.StmtId{cap: original_body.len + 1}
	if !skip_val {
		val_arr_ident := ast_ident(mut code_ast, arr_tmp, scope_id, pos)
		val_idx_ident := ast_ident(mut code_ast, idx_ident, scope_id, pos)
		idx_expr := ast_index(mut code_ast, val_arr_ident, val_idx_ident, pos)
		new_body_stmts << ast_decl(mut code_ast, stmt.ident, idx_expr, scope_id, pos)
	}
	new_body_stmts << original_body

	new_block := code_ast.make_stmt(ast.BlockStmt{
		pos:       pos
		body:      new_body_stmts
		is_scoped: body_scope
		scope_id:  scope_id // ?? '${w.c_unused_scope_id} (.if make_for_in_array_stmts)'
	})

	zero := ast_literal(mut code_ast, .integer, '0', pos)
	len_ident := ast_ident(mut code_ast, len_tmp, scope_id, pos)
	stmts << code_ast.make_stmt(ast.ForStmt{
		pos:   pos
		cond:  zero
		incr:  len_ident
		body:  new_block
		style: .for_in_range
		ident: idx_ident
		label: stmt.label
	})
	return stmts
}

fn (mut c Cat) rewrite_heap_struct_inits(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	before := c.rewrite.heap_counter
	c.rewrite_heap_struct_stmts(mut code_ast, mut code_ast.body)
	if c.rewrite.heap_counter > before {
		// Desugar injects `Allocator{}` inits so we run this again here:
		c.fill_union_or_struct_init_defaults(mut code_ast)
	}
}

// rewrite_heap_struct_stmts desugars `p := &Type{...}` into `__heap_N := &Type(__heap_alloc(SIZE)); *__heap_N = Type{...}; p := __heap_N`.
fn (mut c Cat) rewrite_heap_struct_stmts(mut code_ast ast.AST, mut body []ast.StmtId) {
	mut new_body := []ast.StmtId{cap: body.len}

	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)

		match stmt {
			ast.DeclStmt {
				new_body << c.try_rewrite_heap_decl(mut code_ast, stmt_id, stmt)
			}
			ast.ForStmt {
				c.rewrite_heap_in_branch(mut code_ast, stmt.body)
				new_body << stmt_id
			}
			ast.BlockStmt {
				mut nested := stmt.body.clone()
				c.rewrite_heap_struct_stmts(mut code_ast, mut nested)
				code_ast.set_stmt(stmt_id, ast.BlockStmt{
					...stmt
					body: nested
				})
				new_body << stmt_id
			}
			ast.ContextPushStmt {
				c.rewrite_heap_in_branch(mut code_ast, stmt.body)
				new_body << stmt_id
			}
			ast.DeferStmt {
				c.rewrite_heap_in_branch(mut code_ast, stmt.body)
				new_body << stmt_id
			}
			ast.ExprStmt {
				expr := code_ast.expr(stmt.expr)
				if expr is ast.IfExpr {
					c.rewrite_heap_in_if_expr(mut code_ast, expr)
					new_body << stmt_id
				} else if expr is ast.AssignExpr {
					new_body << c.try_rewrite_heap_assign(mut code_ast, stmt_id, stmt,
						expr)
				} else {
					new_body << stmt_id
				}
			}
			ast.ReturnStmt {
				new_body << c.try_rewrite_heap_return(mut code_ast, stmt_id, stmt)
			}
			else {
				new_body << stmt_id
			}
		}
	}
	body.clear()
	body << new_body
}

fn (mut c Cat) rewrite_heap_in_branch(mut code_ast ast.AST, branch_stmt_id ast.StmtId) {
	if branch_stmt_id == ast.c_nothing {
		return
	}
	mut single := [branch_stmt_id]
	c.rewrite_heap_struct_stmts(mut code_ast, mut single)
}

// rewrite_heap_in_if_expr recurses into the branches of an `if/else if/else` expression.
fn (mut c Cat) rewrite_heap_in_if_expr(mut code_ast ast.AST, expr ast.IfExpr) {
	mut branches := []ast.StmtId{cap: 1 + expr.elseif.len + 1}
	if expr.body != ast.c_nothing {
		branches << expr.body
	}
	for ei in expr.elseif {
		if ei.body != ast.c_nothing {
			branches << ei.body
		}
	}
	if expr.else != ast.c_nothing {
		branches << expr.else
	}
	c.rewrite_heap_struct_stmts(mut code_ast, mut branches)
}

fn (mut c Cat) try_rewrite_heap_decl(mut code_ast ast.AST, stmt_id ast.StmtId, stmt ast.DeclStmt) []ast.StmtId {
	expr := code_ast.expr(stmt.value)

	if expr is ast.FnExpr {
		if expr.body != ast.c_nothing {
			fn_body_stmt := code_ast.stmt(expr.body)
			if fn_body_stmt is ast.BlockStmt {
				saved_bootstrap := c.rewrite.in_allocator_bootstrap
				c.rewrite.in_allocator_bootstrap = expr.attributes.has(w.c_attr_w_allocator_bootstrap)
				mut fn_body := fn_body_stmt.body.clone()
				c.rewrite_heap_struct_stmts(mut code_ast, mut fn_body)
				code_ast.set_stmt(expr.body, ast.BlockStmt{
					...fn_body_stmt
					body: fn_body
				})
				c.rewrite.in_allocator_bootstrap = saved_bootstrap
			}
		}
		return [stmt_id]
	}

	if expr is ast.PrefixExpr {
		if expr.operator.kind == .amp {
			right := code_ast.expr(expr.right)
			if right is ast.UnionOrStructInitExpr {
				// The C backend heap allocate `&T{...}` via `context` unless it is a (VM) comptime compile (... and VM needs `__heap_alloc` desugar *sigh*)
				if c.env.backend == .c && !c.rewrite.is_comptime_compile
					&& !w.is_primitive_type_ident(right.type_ident) {
					return [stmt_id]
				}
				c.facts.stats.desugar.heap_init_expr--
				return c.desugar_heap_init(mut code_ast, stmt_id, stmt, expr, right)
			}
			if right is ast.ArrayInitExpr && right.is_fixed {
				return c.desugar_heap_fixed_array_init(mut code_ast, stmt, expr, right)
			}
		}
	}
	return [stmt_id]
}

// desugar_heap_fixed_array_init turns `p := &[<length expr>]<Type>{...}` into `__heap_N := [<length expr>]<Type>{...}; p := &__heap_N`.
fn (mut c Cat) desugar_heap_fixed_array_init(mut code_ast ast.AST, stmt ast.DeclStmt, expr ast.PrefixExpr, right ast.ArrayInitExpr) []ast.StmtId {
	pos := stmt.pos
	scope_id := stmt.scope_id
	tmp_ident := '${c_tmp_heap_prefix}${c.temp_id(code_ast)}'
	c.rewrite.heap_counter++
	mut result := []ast.StmtId{cap: 2}
	result << ast_decl(mut code_ast, tmp_ident, expr.right, scope_id, pos)
	c.register_fixed_array_var(tmp_ident, scope_id, right.type)
	addr_of := ast_addr_of(mut code_ast, ast_ident(mut code_ast, tmp_ident, scope_id,
		pos), pos)
	result << ast_decl(mut code_ast, stmt.ident, addr_of, scope_id, pos)
	return result
}

// try_rewrite_heap_assign desugars `var = &Type{...}`
fn (mut c Cat) try_rewrite_heap_assign(mut code_ast ast.AST, stmt_id ast.StmtId, stmt ast.ExprStmt, expr ast.AssignExpr) []ast.StmtId {
	if expr.operator.kind != .assign {
		return [stmt_id]
	}
	right_expr := code_ast.expr(expr.right)
	if right_expr !is ast.PrefixExpr {
		return [stmt_id]
	}
	prefix := right_expr as ast.PrefixExpr
	if prefix.operator.kind != .amp {
		return [stmt_id]
	}
	inner := code_ast.expr(prefix.right)
	if inner !is ast.UnionOrStructInitExpr {
		return [stmt_id]
	}
	init0 := inner as ast.UnionOrStructInitExpr
	// The C backend heap allocate `&T{...}` via `context` allocator unless a comptime compile (VM needs the `__heap_alloc` desugar)
	if c.env.backend == .c && !c.rewrite.is_comptime_compile
		&& !w.is_primitive_type_ident(init0.type_ident) {
		return [stmt_id]
	}
	c.facts.stats.desugar.heap_init_expr--
	init := init0
	left_expr := code_ast.expr(expr.left)
	if left_expr !is ast.IdentExpr {
		c.facts.stats.desugar.heap_init_expr++
		return [stmt_id]
	}
	left_ident := left_expr as ast.IdentExpr

	pos := stmt.pos
	scope_id := left_ident.scope_id
	tmp_ident, mut result := c.desugar_heap_alloc_stmts(mut code_ast, init.type_ident,
		prefix.right, scope_id, pos) or {
		c.facts.stats.desugar.heap_init_expr++
		return [stmt_id]
	}
	new_assign := code_ast.make_expr(ast.AssignExpr{
		pos:      expr.pos
		left:     expr.left
		operator: expr.operator
		right:    ast_ident(mut code_ast, tmp_ident, scope_id, pos)
	})
	result << ast_expr_stmt(mut code_ast, new_assign, pos)
	return result
}

// desugar_heap_alloc_stmts builds `__heap_N := &T(__heap_alloc(SIZE))` + `*__heap_N = T{...}` so type allocation is done by `context.@allocator`.
fn (mut c Cat) desugar_heap_alloc_stmts(mut code_ast ast.AST, struct_ident string, init ast.ExprId, scope_id string, pos w.Pos) ?(string, []ast.StmtId) {
	// `&T{}` from `mem.new` could be a primitive element type...
	is_primitive := w.is_primitive_type_ident(struct_ident)
	mut is_enum := false
	mut enum_first_value := i64(0)
	mut ptr_type := types.Type(types.c_type_void)
	mut alloc_size := bc.c_sizeof_value
	if is_primitive {
		prim := w.Type.from(struct_ident) or { return none }
		ptr_type = types.primitive(prim).as_type().with_refs(1)
	} else {
		mut type_key := ScopeKey.from_id(scope_id)
		init_origin := code_ast.expr(init)
		if init_origin is ast.UnionOrStructInitExpr {
			if init_origin.origin_scope_id != '' {
				type_key = ScopeKey.from_id(init_origin.origin_scope_id)
			}
		}
		found_type, scope_def := c.facts.find_type_or_error(struct_ident, type_key) or {
			return none
		}
		resolved_type := c.facts.resolve_type(found_type, type_key, ptr: false, alias: true)
		if resolved_type is types.Enum {
			if resolved_type.fields.len == 0 {
				return none
			}
			is_enum = true
			enum_first_value = resolved_type.fields[0].value
		}
		ptr_type = types.TRef{
			scope_id: scope_def.name
			ident:    struct_ident
			refs:     1
		}
		if ti := c.typeinfo_from_decl_ident(code_ast, scope_def.name, struct_ident, []string{}) {
			if ti.size > alloc_size {
				alloc_size = ti.size
			}
		}
	}
	tmp_ident := '${c_tmp_heap_prefix}${c.temp_id(code_ast)}'
	c.rewrite.heap_counter++
	// Hanlde semi-magic `@allocator:` init field
	mut user_alloc := ast.ExprId(ast.c_nothing)
	init_expr := code_ast.expr(init)
	if init_expr is ast.UnionOrStructInitExpr {
		if kv := init_expr.at_allocator_field(code_ast) {
			user_alloc = kv.value
			mut patched := init_expr
			patched.fields = init_expr.fields.filter(it.key != kv.key)
			code_ast.set_expr(init, patched)
		}
	}
	mut result := []ast.StmtId{cap: 3}
	// NOTE: `@[w_allocator_bootstrap]` fns are W allocator machinery.
	// Currently heap inits must *not* go through `__heap_alloc`/`context.@allocator` (a stack value + `&` is used instead)
	if c.rewrite.in_allocator_bootstrap {
		if user_alloc != ast.c_nothing {
			c.error_type(mut code_ast, '`${w.c_at_allocator_key}:` is not supported in `@[${w.c_attr_w_allocator_bootstrap}]` fn heap inits',
				pos: pos
			)
		}
		val_ident := '${c_tmp_heap_prefix}${c.temp_id(code_ast)}'
		c.rewrite.heap_counter++
		result << ast_decl(mut code_ast, val_ident, init, scope_id, pos)
		c.upsert_var(scope_id, val_ident, ptr_type.with_refs(0)) or {
			c.error_type(mut code_ast, err.msg(), pos: pos)
		}
		addr_of := ast_addr_of(mut code_ast, ast_ident(mut code_ast, val_ident, scope_id,
			pos), pos)
		result << ast_decl(mut code_ast, tmp_ident, addr_of, scope_id, pos)
		c.upsert_var(scope_id, tmp_ident, ptr_type) or {
			c.error_type(mut code_ast, err.msg(), pos: pos)
		}
		return tmp_ident, result
	}
	// `__heap_alloc` need `context.@allocator` for default behavior so program needs `context`
	c.facts.code.has_context = true
	size_lit := ast_literal(mut code_ast, .integer, '${alloc_size}', pos)
	// `__heap_alloc` takes a trailing `mem.Allocator` so here we pass the `@allocator:` value or a default `Allocator{}`...
	alloc_arg := if user_alloc != ast.c_nothing {
		user_alloc
	} else {
		code_ast.make_expr(ast.UnionOrStructInitExpr{
			pos:             pos
			type_ident:      w.c_allocator_ident
			origin_scope_id: w.c_mem_scope_id
		})
	}
	box_call := ast_fn_call(mut code_ast, w.c_builtin_heap_alloc_fn, [size_lit, alloc_arg],
		scope_id, pos)
	cast := ast_cast(mut code_ast, ptr_type, box_call, pos)
	result << ast_decl(mut code_ast, tmp_ident, cast, scope_id, pos)
	c.upsert_var(scope_id, tmp_ident, ptr_type) or {
		c.error_type(mut code_ast, err.msg(), pos: pos)
	}
	deref := ast_value_deref(mut code_ast, ast_ident(mut code_ast, tmp_ident, scope_id,
		pos), pos)
	mut assign_rhs := init
	if is_primitive {
		assign_rhs = ast.type_default_value_expr(mut code_ast, ptr_type.with_refs(0),
			scope_id)
		code_ast.delete_expr(init)
	} else if is_enum {
		lit := ast_literal(mut code_ast, .integer, '${enum_first_value}', pos)
		assign_rhs = ast_cast(mut code_ast, ptr_type.with_refs(0), lit, pos)
		code_ast.delete_expr(init)
	}
	assign := ast_assign(mut code_ast, deref, assign_rhs, pos)
	result << ast_expr_stmt(mut code_ast, assign, pos)
	return tmp_ident, result
}

// try_rewrite_heap_return desugars `return &T{...}` into `__heap_N := &T{...}; return __heap_N`
// TODO: should this even be allowed in W? We do not allow &T{} as arguments?
fn (mut c Cat) try_rewrite_heap_return(mut code_ast ast.AST, stmt_id ast.StmtId, stmt ast.ReturnStmt) []ast.StmtId {
	if stmt.expr == ast.c_nothing {
		return [stmt_id]
	}
	value_expr := code_ast.expr(stmt.expr)
	if value_expr !is ast.PrefixExpr {
		return [stmt_id]
	}
	prefix := value_expr as ast.PrefixExpr
	if prefix.operator.kind != .amp {
		return [stmt_id]
	}
	inner := code_ast.expr(prefix.right)
	if inner !is ast.UnionOrStructInitExpr {
		return [stmt_id]
	}
	init := inner as ast.UnionOrStructInitExpr
	// The C backend heap allocate `&T{...}` via `context` allocator unless a comptime compile (VM needs the `__heap_alloc` desugar)
	if c.env.backend == .c && !c.rewrite.is_comptime_compile
		&& !w.is_primitive_type_ident(init.type_ident) {
		return [stmt_id]
	}
	c.facts.stats.desugar.heap_init_expr--
	pos := stmt.pos
	scope_id := init.origin_scope_id
	tmp_ident, mut result := c.desugar_heap_alloc_stmts(mut code_ast, init.type_ident,
		prefix.right, scope_id, pos) or {
		c.facts.stats.desugar.heap_init_expr++
		return [stmt_id]
	}
	code_ast.set_stmt(stmt_id, ast.ReturnStmt{
		pos:  stmt.pos
		expr: ast_ident(mut code_ast, tmp_ident, scope_id, pos)
	})
	result << stmt_id
	return result
}

// desugar_heap_init turns `p := &T{...}` into `__heap_N := &T(__heap_alloc(SIZE)); *__heap_N = T{...}; p := __heap_N`.
fn (mut c Cat) desugar_heap_init(mut code_ast ast.AST, stmt_id ast.StmtId, stmt ast.DeclStmt, expr ast.PrefixExpr, right ast.UnionOrStructInitExpr) []ast.StmtId {
	pos := stmt.pos
	scope_id := stmt.scope_id
	tmp_ident, mut result := c.desugar_heap_alloc_stmts(mut code_ast, right.type_ident,
		expr.right, scope_id, pos) or {
		c.facts.stats.desugar.heap_init_expr++
		return [stmt_id]
	}
	result << ast_decl(mut code_ast, stmt.ident, ast_ident(mut code_ast, tmp_ident, scope_id,
		pos), scope_id, pos)
	return result
}

// rewrite_ast_passes runs a full, ordered, sequence of rewrite passes on `code_ast`.
fn (mut c Cat) rewrite_ast_passes(mut code_ast ast.AST) {
	saved_in_passes := c.rewrite.in_passes
	c.rewrite.in_passes = true
	defer {
		c.rewrite.in_passes = saved_in_passes
	}
	// OPTIMIZE: it must be possible to join some of these passes so only one loop is needed?...
	c.rewrite_index_or_exprs(mut code_ast)
	c.rewrite_fixed_array_indexes(mut code_ast)
	c.rewrite_in_array_exprs(mut code_ast)
	c.rewrite_enum_value_exprs(mut code_ast)
	c.rewrite_alias_calls(mut code_ast)
	c.rewrite_option_result_returns(mut code_ast)
	c.rewrite_defer_stmts(mut code_ast)
	c.rewrite_heap_init_allocators(mut code_ast)
	c.rewrite_array_exprs(mut code_ast)
	c.rewrite_map_exprs(mut code_ast)
	c.rewrite_heap_struct_inits(mut code_ast)
	c.rewrite_method_receivers(mut code_ast)
	c.rewrite_string_inter(mut code_ast)
	c.rewrite_print_calls(mut code_ast)
}

// rewrite rewrites the program AST in various ways that makes the program, hopefully, more reliable.
pub fn (mut c Cat) rewrite(mut code_ast ast.AST, config FinalizeConfig) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
	}

	mut facts := c.facts

	// Modules are finalized (during comptime) before builtin and (sibling) modules are merged
	for mod_alias, _ in c.facts.modules {
		mut mod_ast := c.facts.modules[mod_alias]
		if mod_ast.body.len == 0 {
			continue
		}
		mod_stats := c.facts.ast_stats[mod_alias]
		if mod_stats.rewrites > 0 && mod_stats.pending_rewrite() == 0 {
			// module AST fully rewritten, no rewrite iterations needed
			continue
		}
		saved_stats := c.module_stats_push(mod_alias)
		c.resolve_builtin_types(mut mod_ast)
		c.rewrite_ast_passes(mut mod_ast)
		{
			// TODO: this should be fixed: for a program AST the checker stage reports these, module ASTs are currently not checked after rewrites so shit is reported here for now...
			c.check_leftover_in_exprs(mut mod_ast)
			c.check_leftover_index_or_exprs(mut mod_ast)
		}
		c.facts.stats.rewrites++
		c.module_stats_pop(mod_alias, saved_stats)
		if mod_ast.errors.len > 0 {
			// module errors are program errors
			code_ast.errors << mod_ast.errors
			mod_ast.errors = []
		}
		c.facts.modules[mod_alias] = mod_ast
	}
	c.rewrite_ast_passes(mut code_ast)
	c.facts.stats.rewrites++

	if !facts.code.has_fn_main {
		facts.access_table.free_tables()
		facts.access_table = map[string]&AccessTable{}
		c.const_keys = map[string]bool{}
		c.resolve_access(mut code_ast)

		// TODO: Again... does this need to be done for each AST passing through here? Probably not? Try moving it to it's own configurable rewrite step
		for mod_alias, _ in facts.modules {
			if mod_alias == w.c_builtin_ident {
				continue
			}
			mut mod_ast := facts.modules[mod_alias]
			if mod_ast.body.len == 0 {
				continue
			}
			c.resolve_access(mut mod_ast)
			if mod_ast.errors.len > 0 {
				// module errors are program errors
				code_ast.errors << mod_ast.errors
				mod_ast.errors = []
			}
			facts.modules[mod_alias] = mod_ast
		}
	}

	// NOTE: Skip calling `facts.calls()` when the AST has errors.
	// E.g. on an invalid AST type resolution can be incomplete and thus trigger "missing type" panics inside `facts.calls()`.
	// The panics are an important way to discover type related problems
	call_s := if code_ast.has_errors() || facts.code.has_fn_main {
		map[string]Usage{}
	} else {
		facts.calls()
	}

	// TODO: these are important sanity checks to have, but expensive... DO NOT REMOVE
	for k in call_s.keys() {
		for mod_name in facts.modules.keys() {
			// Check for doubled module segments like "mod.mod." or "mod.mod" at end of key.
			// Use ".mod.mod." with surrounding dots to avoid false positives on identifiers
			// that happen to start with the module name (e.g. "mem.memcpy" matching "mem.mem").
			doubled := '${mod_name}.${mod_name}'
			assert !k.contains('.${doubled}.') && !k.ends_with('.${doubled}')
		}
	}

	$if trace_facts ? {
		eprintln('> facts === PRE COMPILE TIME (${code_ast.type} "${code_ast.scope_id}") ===')
		if call_s.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, usage in call_s {
			eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
				usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime)')
		}
	}

	// Inject builtin module's non-foreign functions (e.g. panic)
	// so the runtime compiler sees them as globals.
	mut builtin_stmts := []ast.StmtId{}
	if builtin_ast := c.facts.modules[w.c_builtin_ident] {
		// Merge builtin pools into code_ast (properly offsets all IDs)
		merged_bi_body := code_ast.merge(&builtin_ast)
		for merged_bi_id in merged_bi_body {
			bi_stmt := code_ast.stmt(merged_bi_id)
			if bi_stmt is ast.DeclStmt {
				bi_value := code_ast.expr(bi_stmt.value)
				if bi_value is ast.FnExpr {
					if !bi_value.foreign.present {
						builtin_stmts << merged_bi_id
					}
				} else {
					builtin_stmts << merged_bi_id
				}
			} else {
				builtin_stmts << merged_bi_id
			}
		}
	}

	if facts.code.has_fn_main {
		// program mode (has `fn main()`)

		mut program_stmts := unsafe { code_ast.body }
		code_ast.body = []ast.StmtId{cap: builtin_stmts.len + program_stmts.len + 4}
		for bi_stmt_id in builtin_stmts {
			code_ast.body << bi_stmt_id
		}
		code_ast.body << code_ast.make_stmt(ast.MarkStmt{
			kind: .builtin_end
		})
		if facts.code.has_context {
			code_ast.body << c.make_context_init_stmt(mut code_ast, code_ast.scope_id)
			code_ast.body << code_ast.make_stmt(ast.MarkStmt{
				kind: .context_init_end
			})
		}
		for stmt_id in program_stmts {
			code_ast.body << stmt_id
		}
		unsafe { program_stmts.free() }

		code_ast.body << code_ast.make_stmt(ast.ExprStmt{
			expr: code_ast.make_expr(ast.CallExpr{
				callee:   code_ast.make_expr(ast.IdentExpr{
					value:    w.c_main_fn_ident
					scope_id: w.c_main_fn_scope
				})
				scope_id: w.c_main_fn_scope
			})
		})
		facts.update_usage(w.c_main_fn_scope, w.c_main_fn_scope_id, references: 1, rt_calls: 1)

		// Free the default `context.temp_allocator`/`context.error_allocator` arenas when the program returns.
		if facts.code.has_context {
			c.emit_free_lazy_arena(mut code_ast, w.c_temp_allocator_field)
			c.emit_free_lazy_arena(mut code_ast, w.c_error_allocator_field)
		}
	} else {
		// script mode (has no `fn main()`)

		// TODO:script mode special-cases litter the entire code-base. It sucks, but UX will suffer...

		// Remove unused method decls from body. Preserve original statement order.
		mut script_body := []ast.StmtId{cap: code_ast.body.len}
		for stmt_id in code_ast.body {
			stmt := code_ast.stmt(stmt_id)
			if stmt is ast.DeclStmt {
				fn_expr := code_ast.expr(stmt.value)
				if fn_expr is ast.FnExpr {
					if fn_expr.is_method {
						ssk := fn_expr.scope_id()
						if usage := call_s[ssk] {
							if usage.rt_calls > 0 || usage.references > 0 {
								script_body << stmt_id
								continue
							}
						}
						code_ast.delete_stmt(fn_expr.body)
						continue
					}
				}
			}
			script_body << stmt_id
		}

		// Determine which builtin functions are used
		mut needed_bi_idents := map[string]bool{}

		mut bi_fn_by_ident := map[string][]string{}
		for bi_stmt_id in builtin_stmts {
			bi_stmt := code_ast.stmt(bi_stmt_id)
			if bi_stmt is ast.DeclStmt {
				bi_fn := code_ast.expr(bi_stmt.value)
				if bi_fn is ast.FnExpr {
					ssk := bi_fn.scope_id()
					bi_fn_by_ident[bi_stmt.ident] << ssk
					if usage := call_s[ssk] {
						if usage.rt_calls > 0 || usage.references > 0 {
							needed_bi_idents[bi_stmt.ident] = true
						}
					}
				}
			}
		}

		// Scan expressions for references to builtins from included scopes
		for {
			mut included_scopes := []string{}
			for ident, _ in needed_bi_idents {
				for ssk in bi_fn_by_ident[ident] {
					included_scopes << ssk
				}
			}
			for sb_id in script_body {
				sb_stmt := code_ast.stmt(sb_id)
				if sb_stmt is ast.DeclStmt {
					sb_fn := code_ast.expr(sb_stmt.value)
					if sb_fn is ast.FnExpr {
						included_scopes << sb_fn.scope_id()
					}
				}
			}
			mut scope_prefixes := []string{cap: included_scopes.len}
			for inc_scope in included_scopes {
				scope_prefixes << '${inc_scope}.'
			}
			mut added := false
			for i := 1; i < code_ast.exprs.len; i++ {
				e := code_ast.exprs[i]
				ref_ident, ref_scope := if e is ast.IdentExpr {
					e.value, e.scope_id
				} else if e is ast.MemberExpr {
					e.ident, e.scope_id
				} else {
					continue
				}
				if ref_ident in bi_fn_by_ident && ref_ident !in needed_bi_idents {
					for j, inc_scope in included_scopes {
						if ref_scope == inc_scope || ref_scope.starts_with(scope_prefixes[j]) {
							needed_bi_idents[ref_ident] = true
							added = true
							break
						}
					}
				}
			}
			if !added {
				break
			}
		}

		// Assemble needed builtins, then context init, then script body.
		code_ast.body.clear()
		for bi_stmt_id in builtin_stmts {
			bi_stmt := code_ast.stmt(bi_stmt_id)
			if bi_stmt is ast.DeclStmt {
				if code_ast.expr(bi_stmt.value) is ast.FnExpr {
					if bi_stmt.ident !in needed_bi_idents {
						code_ast.delete_stmt(bi_stmt_id)
						continue
					}
				}
			}
			code_ast.body << bi_stmt_id
		}

		code_ast.body << code_ast.make_stmt(ast.MarkStmt{
			kind: .builtin_end
		})

		if facts.code.has_context {
			code_ast.body << c.make_context_init_stmt(mut code_ast, code_ast.scope_id)
			code_ast.body << code_ast.make_stmt(ast.MarkStmt{
				kind: .context_init_end
			})
		}
		for stmt_id in script_body {
			code_ast.body << stmt_id
		}
	}
}

// TODO: make genralized way for the CAT generate `AST` nodes from code snippets? I.e. spin up a lexer and parser
// with separate facts? Maybe put in a cat/gen.v file?

// emit_free_lazy_arena appends `mem.__free_lazy_arena(context.<field>)`.
fn (mut c Cat) emit_free_lazy_arena(mut code_ast ast.AST, field string) {
	mem_ref := code_ast.make_expr(ast.IdentExpr{
		value:    w.c_mem_module
		scope_id: code_ast.scope_id
	})
	callee := code_ast.make_expr(ast.MemberExpr{
		left:     mem_ref
		ident:    '__free_lazy_arena'
		scope_id: code_ast.scope_id
	})
	arg := code_ast.make_expr(ast.MemberExpr{
		left:     code_ast.make_expr(ast.ContextExpr{})
		ident:    field
		scope_id: code_ast.scope_id
	})
	code_ast.body << code_ast.make_stmt(ast.ExprStmt{
		expr: code_ast.make_expr(ast.CallExpr{
			callee:   callee
			args:     [arg]
			scope_id: code_ast.scope_id
		})
	})
	c.facts.update_usage(w.c_mem_scope_id, '${w.c_mem_scope_id}.__free_lazy_arena',
		references: 1
		rt_calls:   1
	)
}

// make_context_init_stmt generates `context = context{...}` with every field of `struct context` populated.
fn (mut c Cat) make_context_init_stmt(mut code_ast ast.AST, scope_id string) ast.StmtId {
	type_opt, type_scope := c.facts.find_type(w.c_builtin_context_ident, ScopeKey.from_id(w.c_global_ident))
	mut ctx_decl_fields := map[string]ast.ExprId{}
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		if stmt is ast.UnionOrStructDeclStmt {
			if stmt.ident == w.c_builtin_context_ident {
				for sf in stmt.fields {
					ctx_decl_fields[sf.ident] = sf.default
				}
				break
			}
		}
	}
	mut fields := []ast.KeyValueExpr{}
	ctx_origin_scope_id := if type_opt != none { type_scope.name } else { scope_id }
	if t := type_opt {
		ctx_struct := t.unwrap_alias()
		if ctx_struct is types.Struct {
			for field in ctx_struct.fields {
				default_id := ctx_decl_fields[field.ident] or { ast.ExprId(ast.c_nothing) }
				value_id := if default_id != ast.c_nothing {
					default_id
				} else {
					c.make_type_default_expr(mut code_ast, field.type, ctx_origin_scope_id)
				}
				fields << ast.KeyValueExpr{
					key:   code_ast.make_expr(ast.IdentExpr{
						value:    field.ident
						scope_id: scope_id
					})
					value: value_id
				}
			}
		}
	}
	return code_ast.make_stmt(ast.ExprStmt{
		expr: code_ast.make_expr(ast.AssignExpr{
			left:     code_ast.make_expr(ast.ContextExpr{})
			operator: token.make(.assign, '=', w.Pos{})
			right:    code_ast.make_expr(ast.UnionOrStructInitExpr{
				type_ident:      w.c_builtin_context_ident
				fields:          fields
				origin_scope_id: ctx_origin_scope_id
			})
		})
	})
}

// rewrite_heap_init_allocators rewrites array and map inits in fields of `&T{..., @allocator: a}` init.
// So inits allocate via `a` (`[1, 2]` in `&T{items: [1, 2], @allocator: a}`).
fn (mut c Cat) rewrite_heap_init_allocators(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.UnionOrStructInitExpr {
			kv := expr.at_allocator_field(code_ast) or { continue }
			for field in expr.fields {
				if field.key != kv.key {
					c.rewrite_init_allocators_in_expr(mut code_ast, field.value, kv.value)
				}
			}
		}
	}
}

// rewrite_init_allocators_in_expr rewrites every array and map init in `id` ,that does not have an `@allocator:`,
// to have one - including any nested inits.
fn (mut c Cat) rewrite_init_allocators_in_expr(mut code_ast ast.AST, id ast.ExprId, alloc ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(id)
	match expr {
		ast.ArrayInitExpr {
			mut own := expr.allocator
			if !expr.is_fixed && own == ast.c_nothing {
				own = code_ast.copy_expr_from(&code_ast, alloc)
				code_ast.set_expr(id, ast.ArrayInitExpr{
					...expr
					allocator: own
				})
			}
			if own == ast.c_nothing {
				own = alloc
			}
			c.rewrite_init_allocators_in_expr(mut code_ast, expr.init, own)
			for elem in expr.exprs {
				c.rewrite_init_allocators_in_expr(mut code_ast, elem, own)
			}
		}
		ast.MapInitExpr {
			mut own := expr.allocator
			if own == ast.c_nothing {
				own = code_ast.copy_expr_from(&code_ast, alloc)
				code_ast.set_expr(id, ast.MapInitExpr{
					...expr
					allocator: own
				})
			}
			for kv in expr.kv_exprs {
				c.rewrite_init_allocators_in_expr(mut code_ast, kv.key, own)
				c.rewrite_init_allocators_in_expr(mut code_ast, kv.value, own)
			}
		}
		ast.UnionOrStructInitExpr {
			if _ := expr.at_allocator_field(code_ast) {
				return
			}
			for field in expr.fields {
				c.rewrite_init_allocators_in_expr(mut code_ast, field.value, alloc)
			}
		}
		ast.GroupExpr {
			c.rewrite_init_allocators_in_expr(mut code_ast, expr.expr, alloc)
		}
		else {}
	}
}

fn (c &Cat) has_init_without_allocator(code_ast &ast.AST, id ast.ExprId) bool {
	if id == ast.c_nothing {
		return false
	}
	expr := code_ast.expr(id)
	match expr {
		ast.ArrayInitExpr {
			if !expr.is_fixed && expr.allocator == ast.c_nothing {
				return true
			}
			return c.has_init_without_allocator(code_ast, expr.init)
				|| expr.exprs.any(c.has_init_without_allocator(code_ast, it))
		}
		ast.MapInitExpr {
			return expr.allocator == ast.c_nothing
				|| expr.kv_exprs.any(c.has_init_without_allocator(code_ast, it.key)
				|| c.has_init_without_allocator(code_ast, it.value))
		}
		ast.UnionOrStructInitExpr {
			if _ := expr.at_allocator_field(code_ast) {
				return false
			}
			return expr.fields.any(c.has_init_without_allocator(code_ast, it.value))
		}
		ast.GroupExpr {
			return c.has_init_without_allocator(code_ast, expr.expr)
		}
		else {
			return false
		}
	}
}

// make_type_default_expr returns a default value expression for `t` in `code_ast`.
fn (mut c Cat) make_type_default_expr(mut code_ast ast.AST, t types.Type, scope_id string) ast.ExprId {
	if t.is_ref() {
		return code_ast.make_expr(ast.NilExpr{})
	}
	resolved := c.facts.resolve_type(t, ScopeKey.from_id(scope_id),
		ptr:   false
		alias: true
	)
	if resolved is types.Deferred {
		key := ScopeKey.from_id(scope_id)
		if resolved.poly_args.len > 0 {
			// unbaked polymorphic instance?
			if fqi := c.bake_find_poly_type(resolved, key) {
				pt := c.decls.poly_types[fqi]
				if pt.is_enum {
					c.error_type(mut code_ast, 'cannot build a default value for the polymorphic enum instance `${resolved.ident}`, give the field an explicit default value (`= .<variant>`)',
						pos: pt.src.stmt(pt.decl_id).pos
					)
					return code_ast.make_expr(ast.NilExpr{})
				}
				return code_ast.make_expr(ast.UnionOrStructInitExpr{
					type_ident:      resolved.ident
					is_union:        pt.is_union
					origin_scope_id: if resolved.scope_id != '' {
						resolved.scope_id
					} else {
						scope_id
					}
					poly_args:       resolved.poly_args
				})
			}
		}
		r := c.resolve_type(resolved, key)
		if r !is types.Deferred {
			return c.make_type_default_expr(mut code_ast, r, scope_id)
		}
	}
	mut origin_scope_id := scope_id
	if t is types.TRef {
		origin_scope_id = t.scope_id
	} else if resolved is types.Struct || resolved is types.Union || resolved is types.Enum {
		ident := resolved.ident()
		declared_scope_id := match resolved {
			types.Struct { resolved.scope_id }
			types.Union { resolved.scope_id }
			types.Enum { resolved.scope_id }
			else { '' }
		}
		_, type_scope := c.facts.find_type(ident, ScopeKey.from_id(scope_id), module_scopes: true)
		if declared_scope_id != '' {
			origin_scope_id = declared_scope_id
		} else if type_scope != unsafe { nil } {
			origin_scope_id = type_scope.name
		} else {
			for _, mod_ast in c.facts.modules {
				mod_scope := c.facts.scopes[mod_ast.scope_id] or { continue }
				if found := mod_scope.find(ident) {
					if found is types.Type {
						origin_scope_id = mod_ast.scope_id
						break
					}
				}
			}
		}
	}
	if resolved is types.Struct {
		if resolved.is_foreign {
			return code_ast.make_expr(ast.UnionOrStructInitExpr{
				type_ident:      resolved.ident
				origin_scope_id: origin_scope_id
			})
		}
		mut fields := []ast.KeyValueExpr{cap: resolved.fields.len}
		for field in resolved.fields {
			fields << ast.KeyValueExpr{
				key:   code_ast.make_expr(ast.IdentExpr{
					value:    field.ident
					scope_id: scope_id
				})
				value: c.struct_field_default_value(mut code_ast, resolved.ident, origin_scope_id,
					field)
			}
		}
		return code_ast.make_expr(ast.UnionOrStructInitExpr{
			type_ident:      resolved.ident
			fields:          fields
			origin_scope_id: origin_scope_id
		})
	}
	if resolved is types.Union {
		mut fields := []ast.KeyValueExpr{}
		if resolved.fields.len > 0 {
			field := resolved.fields[0]
			fields << ast.KeyValueExpr{
				key:   code_ast.make_expr(ast.IdentExpr{
					value:    field.ident
					scope_id: scope_id
				})
				value: c.struct_field_default_value(mut code_ast, resolved.ident, origin_scope_id,
					field)
			}
		}
		return code_ast.make_expr(ast.UnionOrStructInitExpr{
			type_ident:      resolved.ident
			is_union:        true
			fields:          fields
			origin_scope_id: origin_scope_id
		})
	}
	if resolved is types.Enum {
		// Default enum value is the first declared field, as `Enum.first_field`.
		if resolved.fields.len > 0 {
			enum_ident_id := ast_scoped_ident(mut code_ast, resolved.ident, origin_scope_id,
				scope_id, w.Pos{})
			return ast_member(mut code_ast, enum_ident_id, resolved.fields[0].ident, scope_id,
				w.Pos{})
		}
	}
	if resolved is types.FixedArray && resolved.len >= 0 {
		mut elems := []ast.ExprId{cap: resolved.len}
		for _ in 0 .. resolved.len {
			elems << c.make_type_default_expr(mut code_ast, resolved.value_type, scope_id)
		}
		return code_ast.make_expr(ast.ArrayInitExpr{
			type:     resolved
			is_fixed: true
			exprs:    elems
			len:      code_ast.make_expr(ast.BasicLitExpr{
				kind:  .integer
				value: '${resolved.len}'
			})
		})
	}
	default_id := ast.type_default_value_expr(mut code_ast, resolved, origin_scope_id)
	// array/map default inits are rewritten later so they should be tracked in stats
	c.stats_add_desugar_node(&code_ast, default_id)
	return default_id
}

enum HeapInitRule {
	here
	not_here
	nowhere
}

// rewrite_method_receivers rewrites each method call receiver to match first param.
pub fn (mut c Cat) rewrite_method_receivers(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	before := c.rewrite.heap_counter
	code_ast.body = c.rewrite_method_receivers_stmts(mut code_ast, code_ast.body)
	if c.rewrite.heap_counter > before {
		c.fill_union_or_struct_init_defaults(mut code_ast)
	}
}

fn (mut c Cat) rewrite_method_receivers_stmts(mut code_ast ast.AST, body []ast.StmtId) []ast.StmtId {
	mut new_body := []ast.StmtId{cap: body.len}
	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.DeclStmt {
				value := code_ast.expr(stmt.value)
				if value is ast.FnExpr && value.body != ast.c_nothing {
					c.rewrite_method_receivers_body(mut code_ast, value.body, false)
				}
				pre, post := c.rewrite_method_receivers_in_expr(mut code_ast, stmt.value,
					stmt.scope_id, stmt.pos)
				new_body << pre
				new_body << stmt_id
				new_body << post
			}
			ast.ExprStmt {
				pre, post := c.rewrite_method_receivers_in_expr(mut code_ast, stmt.expr,
					code_ast.scope_id, stmt.pos)
				new_body << pre
				assign := code_ast.expr(stmt.expr)
				if assign is ast.AssignExpr && post.len > 0 {
					new_body << c.order_assign_write_backs(mut code_ast, stmt_id, stmt.expr,
						assign, post, stmt.pos)
				} else {
					new_body << stmt_id
					new_body << post
				}
			}
			ast.AssertStmt {
				pre, post := c.rewrite_method_receivers_in_expr(mut code_ast, stmt.expr,
					code_ast.scope_id, stmt.pos)
				msg_pre, msg_post := c.rewrite_method_receivers_in_expr(mut code_ast,
					stmt.message, code_ast.scope_id, stmt.pos)
				new_body << pre
				new_body << msg_pre
				new_body << stmt_id
				new_body << post
				new_body << msg_post
			}
			ast.PrintStmt {
				pre, post := c.rewrite_method_receivers_in_expr(mut code_ast, stmt.expr,
					code_ast.scope_id, stmt.pos)
				new_body << pre
				new_body << stmt_id
				new_body << post
			}
			ast.ReturnStmt {
				if stmt.expr != ast.c_nothing {
					pre, _ := c.rewrite_method_receivers_in_expr(mut code_ast, stmt.expr,
						code_ast.scope_id, stmt.pos)
					new_body << pre
					new_body << stmt_id
				} else {
					new_body << stmt_id
				}
			}
			ast.BlockStmt {
				new_inner := c.rewrite_method_receivers_stmts(mut code_ast, stmt.body)
				code_ast.set_stmt(stmt_id, ast.BlockStmt{
					...stmt
					body: new_inner
				})
				new_body << stmt_id
			}
			ast.ForStmt {
				c.rewrite_method_receivers_body(mut code_ast, stmt.body, false)
				new_body << stmt_id
			}
			ast.ContextPushStmt {
				c.rewrite_method_receivers_body(mut code_ast, stmt.body, false)
				new_body << stmt_id
			}
			ast.DeferStmt {
				c.rewrite_method_receivers_body(mut code_ast, stmt.body, false)
				new_body << stmt_id
			}
			else {
				new_body << stmt_id
			}
		}
	}
	return new_body
}

fn write_back_path(code_ast &ast.AST, stmt_id ast.StmtId) ?string {
	stmt := code_ast.stmt(stmt_id)
	if stmt is ast.ExprStmt {
		e := code_ast.expr(stmt.expr)
		if e is ast.AssignExpr {
			return code_ast.member_ident_path(e.left)
		}
	}
	return none
}

fn path_covers(outer string, inner string) bool {
	return inner == outer || inner.starts_with('${outer}.') || inner.starts_with('${outer}[')
}

fn (mut c Cat) order_assign_write_backs(mut code_ast ast.AST, stmt_id ast.StmtId, assign_id ast.ExprId, assign ast.AssignExpr, post []ast.StmtId, pos w.Pos) []ast.StmtId {
	lhs := code_ast.member_ident_path(assign.left) or {
		mut out := [stmt_id]
		out << post
		return out
	}
	mut before := []ast.StmtId{}
	mut after := []ast.StmtId{}
	for wb in post {
		if path := write_back_path(code_ast, wb) {
			if path_covers(lhs, path) {
				continue
			}
			if path_covers(path, lhs) {
				before << wb
				continue
			}
		}
		after << wb
	}
	mut out := []ast.StmtId{}
	if before.len > 0 {
		scope_id := code_ast.scope_id
		key := ScopeKey.from_id(scope_id)
		inferred := c.infer_type_from_expr(code_ast, key, code_ast.expr(assign.right)) or {
			types.Type(types.Void{})
		}
		value_type := c.deferred_to_ref(inferred, key)
		if value_type is types.Void {
			out << stmt_id
			out << before
			out << after
			return out
		}
		tmp_ident := '${c_tmp_assign_value_prefix}${c.temp_id(code_ast)}'
		c.upsert_var(scope_id, tmp_ident, value_type) or { panic('(${@FILE_LINE}) ${err.msg()}') }
		out << ast_decl(mut code_ast, tmp_ident, assign.right, scope_id, pos)
		out << before
		code_ast.set_expr(assign_id, ast.AssignExpr{
			...assign
			right: ast_ident(mut code_ast, tmp_ident, scope_id, pos)
		})
	}
	out << stmt_id
	out << after
	return out
}

// rewrite_method_receivers_body rewrites statements in block body `body_stmt_id`.
fn (mut c Cat) rewrite_method_receivers_body(mut code_ast ast.AST, body_stmt_id ast.StmtId, is_value bool) {
	inner := code_ast.stmt(body_stmt_id)
	if inner !is ast.BlockStmt {
		return
	}
	block := inner as ast.BlockStmt
	if block.body.len == 0 {
		return
	}
	value_stmt_id := block.body.last()
	value_stmt := code_ast.stmt(value_stmt_id)
	is_value_block := is_value && value_stmt is ast.ExprStmt

	prev_share := c.rewrite.method_recv_share
	c.rewrite.method_recv_share = is_value_block
	mut new_body := c.rewrite_method_receivers_stmts(mut code_ast, block.body)
	c.rewrite.method_recv_share = prev_share

	value_idx := new_body.index(value_stmt_id)
	if is_value_block && new_body.last() != value_stmt_id && value_idx >= 0 {
		value_expr_stmt := value_stmt as ast.ExprStmt
		pos := value_expr_stmt.pos
		scope_id := code_ast.scope_id
		key := ScopeKey.from_id(scope_id)
		inferred := c.infer_type_from_expr(code_ast, key, code_ast.expr(value_expr_stmt.expr)) or {
			types.Type(types.Void{})
		}

		value_type := c.deferred_to_ref(inferred, key)
		if value_type !is types.Void {
			tmp_ident := '${c_tmp_branch_value_prefix}${c.temp_id(code_ast)}'
			c.upsert_var(scope_id, tmp_ident, value_type) or {
				panic('(${@FILE_LINE}) ${err.msg()}')
			}
			new_body[value_idx] = ast_decl(mut code_ast, tmp_ident, value_expr_stmt.expr,
				scope_id, pos)
			new_body << ast_expr_stmt(mut code_ast, ast_ident(mut code_ast, tmp_ident,
				scope_id, pos), pos)
		}
	}
	code_ast.set_stmt(body_stmt_id, ast.BlockStmt{
		...block
		body: new_body
	})
}

fn (mut c Cat) rewrite_method_receivers_in_expr(mut code_ast ast.AST, expr_id ast.ExprId, scope_id string, pos w.Pos) ([]ast.StmtId, []ast.StmtId) {
	mut pre := []ast.StmtId{}
	mut post := []ast.StmtId{}
	share := c.rewrite.method_recv_share
	mut outer_temps := c.rewrite.method_recv_temps.clone()
	if !share {
		c.rewrite.method_recv_temps.clear() // Receiver temp vars are for *one* statement
	}
	c.rewrite_method_receivers_expr_rec(mut code_ast, expr_id, scope_id, pos, .here, mut
		pre, mut post)
	if !share {
		c.rewrite.method_recv_temps = outer_temps.move()
	}
	return pre, post
}

fn (mut c Cat) rewrite_method_receivers_expr_rec(mut code_ast ast.AST, expr_id ast.ExprId, scope_id string, pos w.Pos, heap_rule HeapInitRule, mut pre []ast.StmtId, mut post []ast.StmtId) {
	if expr_id == ast.c_nothing {
		return
	}
	inner_rule := if heap_rule == .nowhere { HeapInitRule.nowhere } else { HeapInitRule.here }
	expr := code_ast.expr(expr_id)
	match expr {
		ast.CallExpr {
			arg_rule := if heap_rule == .nowhere {
				HeapInitRule.nowhere
			} else {
				HeapInitRule.not_here
			}
			for arg_id in expr.args {
				c.rewrite_method_receivers_expr_rec(mut code_ast, arg_id, scope_id, pos,
					arg_rule, mut pre, mut post)
			}
			callee := code_ast.expr(expr.callee)
			if callee is ast.MemberExpr && expr.args.len > 0 {
				c.rewrite_method_call(mut code_ast, expr_id, expr, callee, scope_id, pos, mut
					pre, mut post)
			}
			if expr.or_block != ast.c_nothing {
				c.rewrite_method_receivers_body(mut code_ast, expr.or_block, true)
			}
		}
		ast.PrefixExpr {
			right_rule := if expr.operator.kind == .amp
				&& code_ast.expr(expr.right) is ast.PrefixExpr {
				HeapInitRule.nowhere
			} else {
				inner_rule
			}
			c.rewrite_method_receivers_expr_rec(mut code_ast, expr.right, scope_id, pos,
				right_rule, mut pre, mut post)
			if heap_rule == .here {
				c.rewrite_nested_heap_init(mut code_ast, expr_id, expr, scope_id, mut
					pre)
			}
		}
		ast.InfixExpr {
			c.rewrite_method_receivers_expr_rec(mut code_ast, expr.left, scope_id, pos,
				inner_rule, mut pre, mut post)
			c.rewrite_method_receivers_expr_rec(mut code_ast, expr.right, scope_id, pos,
				inner_rule, mut pre, mut post)
		}
		ast.AssignExpr {
			c.rewrite_method_receivers_expr_rec(mut code_ast, expr.left, scope_id, pos,
				inner_rule, mut pre, mut post)
			c.rewrite_method_receivers_expr_rec(mut code_ast, expr.right, scope_id, pos,
				inner_rule, mut pre, mut post)
		}
		ast.GroupExpr {
			c.rewrite_method_receivers_expr_rec(mut code_ast, expr.expr, scope_id, pos,
				inner_rule, mut pre, mut post)
		}
		ast.CastExpr {
			c.rewrite_method_receivers_expr_rec(mut code_ast, expr.expr, scope_id, pos,
				inner_rule, mut pre, mut post)
		}
		ast.StringInterLitExpr {
			for e in expr.expr_ids {
				c.rewrite_method_receivers_expr_rec(mut code_ast, e, scope_id, pos, inner_rule, mut
					pre, mut post)
			}
		}
		ast.ArrayInitExpr {
			for e in expr.exprs {
				c.rewrite_method_receivers_expr_rec(mut code_ast, e, scope_id, pos, inner_rule, mut
					pre, mut post)
			}
		}
		ast.UnionOrStructInitExpr {
			for kv in expr.fields {
				c.rewrite_method_receivers_expr_rec(mut code_ast, kv.value, scope_id,
					pos, inner_rule, mut pre, mut post)
			}
		}
		ast.IndexExpr {
			c.rewrite_method_receivers_expr_rec(mut code_ast, expr.left, scope_id, pos,
				inner_rule, mut pre, mut post)
			c.rewrite_method_receivers_expr_rec(mut code_ast, expr.index, scope_id, pos,
				inner_rule, mut pre, mut post)
			if expr.or_block != ast.c_nothing {
				c.rewrite_method_receivers_body(mut code_ast, expr.or_block, true)
			}
		}
		ast.MemberExpr {
			// `(&Type{...}).field` is reported by `check_member_expr`
			c.rewrite_method_receivers_expr_rec(mut code_ast, expr.left, scope_id, pos,
				.nowhere, mut pre, mut post)
		}
		ast.IfExpr {
			c.rewrite_method_receivers_expr_rec(mut code_ast, expr.cond, scope_id, pos,
				.nowhere, mut pre, mut post)
			c.rewrite_method_receivers_body(mut code_ast, expr.body, expr.is_expr)
			for elseif in expr.elseif {
				c.rewrite_method_receivers_expr_rec(mut code_ast, elseif.cond, scope_id,
					pos, .nowhere, mut pre, mut post)
				c.rewrite_method_receivers_body(mut code_ast, elseif.body, expr.is_expr)
			}
			if expr.else != ast.c_nothing {
				c.rewrite_method_receivers_body(mut code_ast, expr.else, expr.is_expr)
			}
		}
		else {}
	}
}

// rewrite_nested_heap_init rewrites `&Type{...}` inside nested expressions.
// Because `rewrite_heap_struct_inits` can not reach it for some reason (a struct init field, a call argument, an `if` expression branch, ...).
fn (mut c Cat) rewrite_nested_heap_init(mut code_ast ast.AST, expr_id ast.ExprId, expr ast.PrefixExpr, scope_id string, mut pre []ast.StmtId) {
	if expr.operator.kind != .amp {
		return
	}
	init := code_ast.expr(expr.right)
	if init !is ast.UnionOrStructInitExpr {
		return
	}
	type_ident := (init as ast.UnionOrStructInitExpr).type_ident
	c.facts.stats.desugar.heap_init_expr--
	// The C backend allocates `&Type{...}` as-is but VM needs `__heap_alloc` desugar :(
	if c.env.backend == .c && !c.rewrite.is_comptime_compile
		&& !w.is_primitive_type_ident(type_ident) {
		return
	}
	pos := expr.pos
	tmp_ident, stmts := c.desugar_heap_alloc_stmts(mut code_ast, type_ident, expr.right,
		scope_id, pos) or {
		c.facts.stats.desugar.heap_init_expr++
		return
	}
	pre << stmts
	code_ast.set_expr(expr_id, ast.IdentExpr{
		value:    tmp_ident
		scope_id: scope_id
		pos:      pos
	})
}

// is_assignable_expr returns `true` if `id` is considered "assignable".
// This could be a variable, a field (or element of one), anything going through a reference.
fn (c &Cat) is_assignable_expr(code_ast &ast.AST, key ScopeKey, id ast.ExprId) bool {
	expr := code_ast.expr(id)
	match expr {
		ast.IdentExpr {
			return true
		}
		ast.GroupExpr {
			return c.is_assignable_expr(code_ast, key, expr.expr)
		}
		ast.PrefixExpr {
			return expr.operator.kind == .star
		}
		ast.MemberExpr {
			if c.is_assignable_expr(code_ast, key, expr.left) {
				return true
			}
			left_type := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.left)) or {
				return false
			}
			return left_type.is_ref()
		}
		ast.IndexExpr {
			if c.is_assignable_expr(code_ast, key, expr.left) {
				return true
			}
			left_type := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.left)) or {
				return false
			}
			resolved := c.facts.resolve_type(left_type, key, alias: true, ptr: false)
			return left_type.is_ref() || resolved is types.Array
		}
		else {
			return false
		}
	}
}

// rewrite_method_call rewrites a single method call receiver to match the first-param `refs()`.
// See also: `rewrite_method_receivers`
fn (mut c Cat) rewrite_method_call(mut code_ast ast.AST, expr_id ast.ExprId, expr ast.CallExpr, callee ast.MemberExpr, stmt_scope_id string, stmt_pos w.Pos, mut pre []ast.StmtId, mut post []ast.StmtId) {
	arg0_id := expr.args[0]
	arg0 := code_ast.expr(arg0_id)
	if arg0 is ast.ContextExpr {
		return
	}
	if arg0 is ast.PrefixExpr && arg0.operator.kind == .amp {
		return
	}
	ft := c.resolve_method_fn_type(code_ast, expr.scope_id, callee) or { return }
	if ft.params.len == 0 {
		return
	}
	key := ScopeKey.from_id(expr.scope_id)
	// NOTE: `alias: true` counts the `&` inside an alias like `alias PtRef = &Pt`
	param_refs := c.facts.resolve_type(ft.params[0].type, key, alias: true, ptr: false).refs()

	mut working_arg0_id := arg0_id
	mut working_recv_refs := u8(0)
	mut recv_tmp_source := ast.ExprId(ast.c_nothing)
	mut recv_tmp_ident := ''
	mut map_elem := ?MapElemTemp(none)
	mut map_elem_ident := ''

	if arg0 is ast.MemberExpr || arg0 is ast.IndexExpr {
		recv_type := c.infer_type_from_expr(code_ast, key, arg0) or { return }
		recv_refs := c.facts.resolve_type(recv_type, key, alias: true, ptr: false).refs()
		if recv_refs == param_refs {
			return
		}
		recv_path := code_ast.member_ident_path(arg0_id)

		// TODO: this is not a very nice way to do things... but it works, eh?
		recv_collection := c.facts.resolve_type(recv_type, key, alias: true, ptr: false)
		is_builtin_collection_method :=
			(recv_collection is types.Array || recv_collection is types.Map)
			&& w.is_builtin_array_or_map_method(callee.ident)
		if arg0 is ast.MemberExpr && recv_path != none && param_refs > recv_refs && recv_refs == 0
			&& !is_builtin_collection_method {
			working_arg0_id = arg0_id
			working_recv_refs = recv_refs
			mut wrapped_direct := working_arg0_id
			for _ in 0 .. param_refs {
				wrapped_direct = ast_addr_of(mut code_ast, wrapped_direct, stmt_pos)
			}
			mut new_args := []ast.ExprId{cap: expr.args.len}
			new_args << wrapped_direct
			for i in 1 .. expr.args.len {
				new_args << expr.args[i]
			}
			code_ast.set_expr(expr_id, ast.CallExpr{
				...expr
				args:                 new_args
				is_receiver_injected: true
			})
			return
		}
		mut tmp_ident := if path := recv_path {
			c.rewrite.method_recv_temps[path]
		} else {
			''
		}

		is_new_temp := tmp_ident == ''
		if is_new_temp {
			tmp_ident = '${c_tmp_method_recv_prefix}${c.temp_id(code_ast)}'
			pre << ast_decl(mut code_ast, tmp_ident, arg0_id, stmt_scope_id, stmt_pos)
			c.upsert_var(stmt_scope_id, tmp_ident, recv_type) or {
				panic('(${@FILE_LINE}) ${@FN}: ${err.msg()}')
			}
			if path := recv_path {
				c.rewrite.method_recv_temps[path] = tmp_ident
			}
		}
		recv_tmp_ident = tmp_ident
		new_ident_id := ast_ident(mut code_ast, tmp_ident, stmt_scope_id, stmt_pos)

		code_ast.set_expr(expr.callee, ast.MemberExpr{
			pos:      callee.pos
			left:     ast_ident(mut code_ast, tmp_ident, stmt_scope_id, stmt_pos)
			ident:    callee.ident
			scope_id: callee.scope_id
		})
		mut new_args := []ast.ExprId{cap: expr.args.len}
		new_args << new_ident_id
		for i in 1 .. expr.args.len {
			new_args << expr.args[i]
		}
		code_ast.set_expr(expr_id, ast.CallExpr{
			...expr
			args:                 new_args
			is_receiver_injected: true
		})
		working_arg0_id = new_ident_id
		working_recv_refs = recv_refs
		if is_new_temp && param_refs > recv_refs && c.is_assignable_expr(code_ast, key, arg0_id) {
			recv_tmp_source = arg0_id
		}
	} else if arg0 is ast.IdentExpr {
		v_opt, _ := c.facts.find_var_or_error(arg0.value, key) or { return }
		working_recv_refs = c.facts.resolve_type(v_opt.type, key, alias: true, ptr: false).refs()
		if working_recv_refs == param_refs {
			return
		}
		if param_refs > working_recv_refs {
			if elem := c.rewrite.map_elem_temps['${arg0.scope_id}.${arg0.value}'] {
				map_elem = elem
				map_elem_ident = arg0.value
			}
		}
	} else {
		return
	}

	mut wrapped := working_arg0_id
	working_pos := stmt_pos
	if working_recv_refs < param_refs {
		for _ in 0 .. (param_refs - working_recv_refs) {
			wrapped = ast_addr_of(mut code_ast, wrapped, working_pos)
		}
	} else {
		for _ in 0 .. (working_recv_refs - param_refs) {
			wrapped = ast_addr_of(mut code_ast, ast_addr_of(mut code_ast, wrapped, working_pos),
				working_pos)
		}
	}
	updated_expr := code_ast.expr(expr_id)
	if updated_expr is ast.CallExpr {
		mut new_args := []ast.ExprId{cap: updated_expr.args.len}
		new_args << wrapped
		for i in 1 .. updated_expr.args.len {
			new_args << updated_expr.args[i]
		}
		code_ast.set_expr(expr_id, ast.CallExpr{
			...updated_expr
			args:                 new_args
			is_receiver_injected: true
		})
	}

	if elem := map_elem {
		post << c.store_modified_copy_of_map_elem(mut code_ast, elem, map_elem_ident,
			stmt_pos)
		post << c.store_modified_copy_of_map_base(mut code_ast, elem.map_ident, elem.scope_id,
			stmt_pos)
		return
	}

	if recv_tmp_source != ast.c_nothing {
		ident_for_assign := ast_ident(mut code_ast, recv_tmp_ident, stmt_scope_id, stmt_pos)
		assign_id := ast_assign(mut code_ast, recv_tmp_source, ident_for_assign, stmt_pos)
		assign := code_ast.expr(assign_id)
		if assign is ast.AssignExpr {
			if stmts := c.desugar_array_index_assign(mut code_ast, assign) {
				post << stmts
				return
			}
		}
		post << ast_expr_stmt(mut code_ast, assign_id, stmt_pos)
	}
}
