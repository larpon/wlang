// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.bytecode
$import w.facts
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

// Various desugar temporaries
c_tmp_arr_deref_prefix :: '__arr_deref_'

c_tmp_branch_value_prefix :: '__branch_value_'

c_tmp_assign_value_prefix :: '__assign_value_'

c_tmp_arr_expr_prefix :: '__arr_expr_'

c_tmp_arr_init_prefix :: '__arr_init_'

c_tmp_arr_insert_prefix :: '__arr_insert_'

c_tmp_arr_push_prefix :: '__arr_push_'

c_tmp_arr_recv_prefix :: '__arr_recv_'

c_tmp_arr_set_prefix :: '__arr_set_'

c_tmp_for_arr_prefix :: '__for_arr_'

c_tmp_for_idx_prefix :: '__for_idx_'

c_tmp_for_len_prefix :: '__for_len_'

c_tmp_heap_prefix :: '__heap_'

c_tmp_method_recv_prefix :: '__method_recv_'

// enum_scope_visible_from returns `true` if a type declared in `decl_scope` is visible from `use_scope`.
fn enum_scope_visible_from(decl_scope string, use_scope string) bool {
	if decl_scope == use_scope {
		return true
	}
	// NOTE: the host builds `'${decl_scope}.'` for its `starts_with`; the port compares the
	// separator byte instead, the scan runs once per enum shorthand per scope object
	if use_scope.len <= decl_scope.len {
		return false
	}
	return use_scope.starts_with(decl_scope) && use_scope.at(int(decl_scope.len)) == u8(46)
}

// rewrite_enum_value_exprs rewrites EnumValueExpr (`.<ident>`, enum field shorthand, e.g. `.circle`) to MemberExpr.
fn (c &Cat) rewrite_enum_value_exprs(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_enum_value_exprs took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	has_array_inits := c.facts.stats.desugar.array_init_expr > u16(0)
	has_map_inits := c.facts.stats.desugar.map_init_expr > u16(0)
	if c.facts.stats.desugar.enum_value_expr == u16(0) && !has_array_inits && !has_map_inits {
		return
	}
	// TODO: this whole thing seems like a waste of CPU cycles - can we not collect these things earlier?
	hints := #[int]types.TypeId{@allocator: c.allocator}
	c.collect_type_hints(code_ast, hints)
	if c.facts.stats.desugar.enum_value_expr == u16(0) {
		hints.free()
		return
	}

	n := code_ast.exprs.len
	for i := ast.ExprId(1); i < n; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .enum_value {
			continue
		}
		c.facts.stats.desugar.enum_value_expr--
		found_enum_ident := ''
		found_scope_name := ''
		found_count := 0

		if i in hints {
			hint_tid := hints[i]
			hrec := c.types_reg.get(hint_tid)
			hint_scope := if hrec.data.en.scope_id != '' {
				hrec.data.en.scope_id
			} else {
				expr.data.ident.scope_id
			}
			enum_scope := c.find_type_scope_name(hrec.data.en.ident, hint_scope) or { '' }
			if enum_scope != '' {
				found_enum_ident = hrec.data.en.ident
				found_scope_name = enum_scope
				found_count = 1
			}
		}

		if found_count == 0 {
			visible_count := 0
			visible_depth := -1
			any_count := 0
			any_ident := ''
			any_scope := ''
			for _, scope in c.facts.scopes {
				for _, obj in scope.objects {
					if obj.kind != .type_obj || obj.tid <= 0 {
						continue
					}
					orec := c.types_reg.get(obj.tid)
					if orec.kind != .enum_type || orec.refs > 0 {
						continue
					}
					if !c.types_reg.has_field(obj.tid, expr.data.ident.value) {
						continue
					}
					if c.is_poly_type_template(orec.data.en.ident, scope.name) {
						// NOTE: the host extracts a `.<$T>` template declaration out of its
						// facts before this pass; the port keeps it registered next to the
						// baked instances, which declare the same fields
						continue
					}
					any_count++
					any_ident = orec.data.en.ident
					any_scope = scope.name
					if !enum_scope_visible_from(scope.name, expr.data.ident.scope_id) {
						continue
					}
					depth := scope.name.count('.')
					if depth > visible_depth {
						visible_depth = depth
						visible_count = 1
						found_enum_ident = orec.data.en.ident
						found_scope_name = scope.name
					} else if depth == visible_depth {
						visible_count++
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
			enum_ident_id := ast_scoped_ident(code_ast, found_enum_ident, found_scope_name, expr.data.ident.scope_id, expr.pos)
			code_ast.set_expr(i, ast.Expr{
				kind: .member
				pos:  expr.pos
				data: ast.ExprData{
					ident: ast.IdentData{
						value:     expr.data.ident.value
						scope_id:  expr.data.ident.scope_id
						left:      enum_ident_id
						dyn_ident: ast.c_nothing
					}
				}
			})
		} else if found_count > 1 {
			// NOTE: the host collects the candidate names while it scans; the port re-scans
			// here, so the common (single match) case allocates nothing
			candidates := c.enum_field_candidates(expr.data.ident.value)
			code_ast.errors << w.make_error(.cat, 'ambiguous enum field ".${expr.data.ident.value}" in scope "${expr.data.ident.scope_id}": found in ${found_count} enum types (${candidates}); use explicit form',
				pos: expr.pos
			)
			c.allocator.free(candidates.str)
		} else {
			code_ast.errors << w.make_error(.cat, 'no enum type with field ".${expr.data.ident.value}" found in scope',
				pos: expr.pos
			)
		}
	}
	hints.free()
}

// enum_field_candidates returns `<scope>.<Enum>` for every enum declaring `field`, joined by `, `.
fn (c &Cat) enum_field_candidates(field string) string {
	out := ''
	for _, scope in c.facts.scopes {
		for _, obj in scope.objects {
			if obj.kind != .type_obj || obj.tid <= 0 {
				continue
			}
			orec := c.types_reg.get(obj.tid)
			if orec.kind != .enum_type || orec.refs > 0 {
				continue
			}
			if !c.types_reg.has_field(obj.tid, field) {
				continue
			}
			if c.is_poly_type_template(orec.data.en.ident, scope.name) {
				continue
			}
			next := if out == '' {
				'${scope.name}.${orec.data.en.ident}'@(c.allocator)
			} else {
				'${out}, ${scope.name}.${orec.data.en.ident}'@(c.allocator)
			}
			if out != '' {
				c.allocator.free(out.str)
			}
			out = next
		}
	}
	return out
}

// is_poly_type_template returns `true` if `ident` in `scope_id` is a `.<$T>` type template.
fn (c &Cat) is_poly_type_template(ident string, scope_id string) bool {
	fqi := '${scope_id}.${ident}' // scratch
	found := fqi in c.decls.poly_types
	context.@allocator.free(fqi.str)
	return found
}

// find_type_scope_name returns the name of the scope type `ident` is declared in, searching
// `scope_id`'s parents and then every module scope (the host's `find_type(module_scopes: true)`).
fn (c &Cat) find_type_scope_name(ident string, scope_id string) ?string {
	r := c.facts.find_object(ident, scope_id)
	if r.found() && c.facts.object_at(r.si, r.oi).kind == .type_obj {
		return c.facts.scopes[r.si].name
	}
	for _, m in c.facts.modules {
		mod_scope := '${w.c_global_ident}.${m.alias_name}'@(c.allocator)
		mr := c.facts.find_object(ident, mod_scope)
		c.allocator.free(mod_scope.str)
		if mr.found() && c.facts.object_at(mr.si, mr.oi).kind == .type_obj {
			return c.facts.scopes[mr.si].name
		}
	}
	return none
}

// collect_type_hints collects type hints from context into `hints`.
fn (c &Cat) collect_type_hints(code_ast &ast.Ast, hints #[int]types.TypeId) {
	key := code_ast.scope_id
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .assign {
			if expr.data.infix.operator.kind == .assign {
				target := c.infer.infer_type_from_expr(code_ast, key, expr.data.infix.left) or { 0 }
				if target > 0 {
					c.hint_literal_elem_types(code_ast, expr.data.infix.right, target, key)
				}
			}
			continue
		}
		if expr.kind == .infix && expr.data.infix.operator.kind == .left_shift {
			// `arr << [1, 2]`
			left_type := c.infer.infer_type_from_expr(code_ast, key, expr.data.infix.left) or { 0 }
			if left_type > 0 {
				resolved := c.facts.resolve_type(c.infer.resolve_type(left_type, key), key, ptr: false, alias: true)
				rec := c.types_reg.get(resolved)
				if rec.kind == .array && rec.refs == 0 {
					c.hint_literal_elem_types(code_ast, expr.data.infix.right, rec.data.wrap.value_type, key)
				}
			}
			continue
		}
		if expr.kind == .infix {
			left := code_ast.expr(expr.data.infix.left)
			right := code_ast.expr(expr.data.infix.right)
			if left.kind == .enum_value && right.kind == .enum_value {
				code_ast.errors << w.make_error(.cat, 'enum field shorthand `.${left.data.ident.value}` requires type context. At least one operand must be a full enum value',
					pos: expr.pos
				)
			} else if left.kind == .enum_value {
				e := c.try_resolve_enum_type(code_ast, expr.data.infix.right, left.data.ident.scope_id) or {
					0
				}
				if e > 0 {
					hints[expr.data.infix.left] = e
				}
			} else if right.kind == .enum_value {
				e := c.try_resolve_enum_type(code_ast, expr.data.infix.left, right.data.ident.scope_id) or {
					0
				}
				if e > 0 {
					hints[expr.data.infix.right] = e
				}
			}
			continue
		}
		if expr.kind == .call {
			c.collect_type_hints_call_args(code_ast, expr, hints)
			continue
		}
		if expr.kind == .struct_init {
			c.collect_type_hints_init_fields(code_ast, expr, hints)
			continue
		}
		if expr.kind == .array_init {
			c.collect_enum_value_hints_array_elems(code_ast, expr, hints)
			continue
		}
		if expr.kind == .fn_expr {
			c.collect_type_hints_returns(code_ast, expr, hints)
			continue
		}
		// TODO: maybe be exhaustive?
		// panic('(${@FILE_LINE}) unexpected or unhandled enum value hint branch "${expr.type_name()}"')
	}
	for _, st in code_ast.stmts {
		if st.kind == .decl {
			c.collect_type_hints_decl(code_ast, st, hints)
		} else if st.kind == .struct_decl {
			c.collect_type_hints_field_defaults(code_ast, st, hints)
		}
	}
}

// collect_type_hints_field_defaults collects the enum types of fields with a default into `hints`.
fn (c &Cat) collect_type_hints_field_defaults(code_ast &ast.Ast, st ast.Stmt, hints #[int]types.TypeId) {
	scope_id := code_ast.struct_decl_data(st).scope_id
	for _, field in code_ast.struct_decl_data(st).struct_fields {
		if field.default_id == ast.c_nothing || field.tid <= 0 || c.types_reg.is_unknown(field.tid) {
			continue
		}
		resolved := c.facts.resolve_type(field.tid, scope_id, ptr: false)
		if c.types_reg.kind_of(resolved) == .enum_type {
			c.hint_enum_result_expr(code_ast, field.default_id, resolved, hints)
		}
	}
}

// collect_type_hints_decl collects declared types into `hints`.
fn (c &Cat) collect_type_hints_decl(code_ast &ast.Ast, st ast.Stmt, hints #[int]types.TypeId) {
	th := st.data.decl.type_hint_tid
	if st.data.decl.value == ast.c_nothing || th <= 0 || c.types_reg.is_unknown(th) {
		return
	}
	c.hint_literal_elem_types(code_ast, st.data.decl.value, th, st.data.decl.scope_id)
	c.check_container_decl_hint(code_ast, st)
	resolved := c.facts.resolve_type(th, st.data.decl.scope_id, ptr: false)
	if c.types_reg.kind_of(resolved) == .enum_type {
		c.hint_enum_result_expr(code_ast, st.data.decl.value, resolved, hints)
	}
}

// collect_type_hints_call_args collects types from function/method parameter lists into `hints`.
// NOTE: the host types the callee itself (its scope objects *are* `types.FnType`); the port
// asks `resolve_call_fn_type`, which answers for the same callee forms.
fn (c &Cat) collect_type_hints_call_args(code_ast &ast.Ast, expr ast.Expr, hints #[int]types.TypeId) {
	ft := c.resolve_call_fn_type(code_ast, expr) or { return }
	params := c.types_reg.get(ft).data.fnt.params
	for i, arg_id in expr.data.call.exprs {
		arg_idx := i
		if arg_idx >= params.len {
			break
		}
		c.hint_literal_elem_types(code_ast, arg_id, params[arg_idx].tid, expr.data.call.scope_id)
		arg_expr := code_ast.expr(arg_id)
		if arg_expr.kind != .enum_value {
			continue
		}
		param_type := c.facts.resolve_type(params[arg_idx].tid, expr.data.call.scope_id, ptr: false)

		// NOTE: the host panics on a non-enum parameter here; the port leaves the shorthand
		// for the scope scan and the checker to report
		if c.types_reg.kind_of(param_type) == .enum_type {
			hints[arg_id] = param_type
		}
	}
}

// collect_type_hints_init_fields collects types from struct/union init field types into `hints`.
fn (c &Cat) collect_type_hints_init_fields(code_ast &ast.Ast, expr ast.Expr, hints #[int]types.TypeId) {
	lookup_scope := if expr.data.struct_ini.origin_scope_id != '' {
		expr.data.struct_ini.origin_scope_id
	} else {
		code_ast.scope_id
	}
	t := c.facts.find_type(expr.data.struct_ini.value, lookup_scope)
	if t <= 0 {
		return
	}
	type_type := c.facts.resolve_type(t, lookup_scope, ptr: false, alias: true)
	trec := c.types_reg.get(type_type)
	if trec.kind != .struct_type && trec.kind != .union_type {
		return
	}
	for _, kv in expr.data.struct_ini.kvs {
		value_expr := code_ast.expr(kv.value)
		if value_expr.kind != .enum_value && value_expr.kind != .array_init && value_expr.kind != .map_init {
			continue
		}
		key_expr := code_ast.expr(kv.key)
		if key_expr.kind != .ident {
			continue
		}
		if !c.types_reg.has_field(type_type, key_expr.data.ident.value) {
			continue
		}
		ft := c.types_reg.field_type(type_type, key_expr.data.ident.value)
		if value_expr.kind != .enum_value {
			c.hint_literal_elem_types(code_ast, kv.value, ft, lookup_scope)
			continue
		}
		resolved := c.facts.resolve_type(ft, value_expr.data.ident.scope_id, ptr: false)
		if c.types_reg.kind_of(resolved) == .enum_type {
			hints[kv.value] = resolved
		}
	}
}

// collect_enum_value_hints_array_elems collects the element type of `[N]E{.a, .b}` and `[]E{init: .a}` inits in `hints`.
fn (c &Cat) collect_enum_value_hints_array_elems(code_ast &ast.Ast, expr ast.Expr, hints #[int]types.TypeId) {
	t := expr.data.array_ini.tid
	trec := c.types_reg.get(t)
	elem_type := if expr.data.array_ini.is_fixed && trec.kind == .fixed_array {
		trec.data.fa.value_type
	} else {
		t
	}
	if c.types_reg.is_unknown(elem_type) {
		if expr.data.array_ini.exprs.len < 2 {
			return
		}
		first := code_ast.expr(expr.data.array_ini.exprs[0])
		if first.kind != .member {
			return
		}
		access := c.infer.resolve_enum_member_access(code_ast, first, first.data.ident.scope_id) or {
			return
		}
		for j, id in expr.data.array_ini.exprs {
			if j == 0 {
				continue
			}
			value_expr := code_ast.expr(id)
			if value_expr.kind == .enum_value {
				hints[id] = access.enum_tid
			}
		}
		return
	}
	for _, id in expr.data.array_ini.exprs {
		c.hint_enum_array_elem(code_ast, id, elem_type, hints)
	}
	if expr.data.array_ini.init_id != ast.c_nothing {
		c.hint_enum_array_elem(code_ast, expr.data.array_ini.init_id, elem_type, hints)
	}
}

fn (c &Cat) hint_enum_array_elem(code_ast &ast.Ast, id ast.ExprId, elem_type types.TypeId, hints #[int]types.TypeId) {
	value_expr := code_ast.expr(id)
	if value_expr.kind != .enum_value {
		return
	}
	resolved := c.facts.resolve_type(elem_type, value_expr.data.ident.scope_id, ptr: false)
	if c.types_reg.kind_of(resolved) == .enum_type {
		hints[id] = resolved
	}
}

// collect_type_hints_returns collects return types into `hints`.
fn (c &Cat) collect_type_hints_returns(code_ast &ast.Ast, expr ast.Expr, hints #[int]types.TypeId) {
	rt := code_ast.fn_data(expr).return_tid
	if rt <= 0 {
		return
	}
	key := code_ast.fn_data(expr).scope_id
	resolved := c.facts.resolve_type(rt, key, ptr: false)
	// NOTE: port: `0` for no enum, the host's `?types.Enum`
	enum_tid := if c.types_reg.kind_of(resolved) == .enum_type { resolved } else { types.TypeId(0) }
	// `?T`/`!T` (option/result) function returns a value of its inner type `T`
	fit_target := c.types_reg.unwrap_option_result(rt)
	c.hint_return_stmts(code_ast, code_ast.fn_data(expr).body, enum_tid, fit_target, key, hints)
}

// hint_return_stmts collects types from return statements into `hints`.
fn (c &Cat) hint_return_stmts(code_ast &ast.Ast, stmt_id ast.StmtId, enum_tid types.TypeId, fit_target types.TypeId, key string, hints #[int]types.TypeId) {
	if stmt_id == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	if stmt.kind == .block {
		for _, id in stmt.data.block.body {
			c.hint_return_stmts(code_ast, id, enum_tid, fit_target, key, hints)
		}
		return
	}
	if stmt.kind == .expr_stmt {
		inner := code_ast.expr(stmt.data.es.expr)
		if inner.kind == .if_expr {
			c.hint_return_stmts(code_ast, inner.data.if.body, enum_tid, fit_target, key, hints)
			for _, ei in inner.data.if.elseif {
				c.hint_return_stmts(code_ast, ei.body, enum_tid, fit_target, key, hints)
			}
			c.hint_return_stmts(code_ast, inner.data.if.else_id, enum_tid, fit_target, key, hints)
		}
		return
	}
	if stmt.kind == .for_stmt {
		c.hint_return_stmts(code_ast, stmt.data.for.stmt_body, enum_tid, fit_target, key, hints)
		return
	}
	if stmt.kind == .return_stmt {
		if stmt.data.es.expr != ast.c_nothing {
			c.hint_literal_elem_types(code_ast, stmt.data.es.expr, fit_target, key)
			if enum_tid > 0 {
				c.hint_enum_result_expr(code_ast, stmt.data.es.expr, enum_tid, hints)
			}
		}
	}
}

fn (c &Cat) hint_enum_result_expr(code_ast &ast.Ast, expr_id ast.ExprId, enum_tid types.TypeId, hints #[int]types.TypeId) {
	expr := code_ast.expr(expr_id)
	if expr.kind == .enum_value {
		hints[expr_id] = enum_tid
		return
	}
	if expr.kind == .if_expr {
		c.hint_enum_block_result(code_ast, expr.data.if.body, enum_tid, hints)
		for _, ei in expr.data.if.elseif {
			c.hint_enum_block_result(code_ast, ei.body, enum_tid, hints)
		}
		c.hint_enum_block_result(code_ast, expr.data.if.else_id, enum_tid, hints)
	}
}

fn (c &Cat) hint_enum_block_result(code_ast &ast.Ast, stmt_id ast.StmtId, enum_tid types.TypeId, hints #[int]types.TypeId) {
	if stmt_id == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	if stmt.kind == .block {
		if stmt.data.block.body.len > 0 {
			last := code_ast.stmt(stmt.data.block.body[stmt.data.block.body.len - 1])
			if last.kind == .expr_stmt {
				c.hint_enum_result_expr(code_ast, last.data.es.expr, enum_tid, hints)
			}
		}
		return
	}
	if stmt.kind == .expr_stmt {
		c.hint_enum_result_expr(code_ast, stmt.data.es.expr, enum_tid, hints)
	}
}

// try_resolve_enum_type returns the Enum type of `expr_id` if its type resolves to an enum.
fn (c &Cat) try_resolve_enum_type(code_ast &ast.Ast, expr_id ast.ExprId, scope_id string) ?types.TypeId {
	t := c.infer.infer_type_from_expr(code_ast, scope_id, expr_id) or { return none }
	resolved := c.facts.resolve_type(t, scope_id, ptr: false)
	if c.types_reg.kind_of(resolved) == .enum_type {
		return resolved
	}
	return none
}

// rewrite_call_to_cast replaces the `CallExpr` at `id` with a `CastExpr` to type `tid`.
fn (c &Cat) rewrite_call_to_cast(code_ast &ast.Ast, id ast.ExprId, call ast.Expr, type_ident string, tid types.TypeId) {
	if call.data.call.exprs.len != 1 {
		code_ast.errors << w.make_error(.cat, 'cast `${type_ident}(...)` must have exactly one argument',
			pos: call.pos
		)
		return
	}
	code_ast.set_expr(id, ast.Expr{
		kind: .cast_expr
		pos:  call.pos
		data: ast.ExprData{
			group: ast.GroupData{left: call.data.call.exprs[0], tid: tid}
		}
	})
}

// rewrite_enum_cast_call replaces the `<Enum>(<expr>)` `CallExpr` at `id` with the matching enum
// value for a constant integer literal, or with a `__enum_from_int_<Enum>` call for runtime values.
fn (c &Cat) rewrite_enum_cast_call(code_ast &ast.Ast, id ast.ExprId, call ast.Expr, enum_tid types.TypeId, mod_alias string) {
	erec := c.types_reg.get(enum_tid)
	if call.data.call.exprs.len != 1 {
		code_ast.errors << w.make_error(.cat, 'cast `${erec.data.en.ident}(...)` must have exactly one argument',
			pos: call.pos
		)
		return
	}
	pos := call.pos
	scope_id := call.data.call.scope_id
	arg := code_ast.expr(call.data.call.exprs[0])
	lit_value := c.integer_literal_string(code_ast, arg) or { '' }
	if lit_value != '' {
		// constant integer literal: validate at compile time, rewrite to the enum value
		pi := w.parse_integer_literal(lit_value, c.allocator) or {
			code_ast.errors << w.make_error(.cat, '`${lit_value}` is not a valid value for enum `${erec.data.en.ident}`',
				pos: pos
			)
			return
		}
		for _, f in erec.data.en.enum_fields {
			if f.value == pi.signed {
				left := if mod_alias != '' {
					ast_member(code_ast, ast_ident(code_ast, mod_alias, scope_id, pos), erec.data.en.ident, scope_id, pos)
				} else {
					ast_ident(code_ast, erec.data.en.ident, scope_id, pos)
				}
				code_ast.set_expr(id, ast.Expr{
					kind: .member
					pos:  pos
					data: ast.ExprData{
						ident: ast.IdentData{
							value:     f.ident
							scope_id:  scope_id
							left:      left
							dyn_ident: ast.c_nothing
						}
					}
				})
				return
			}
		}
		code_ast.errors << w.make_error(.cat, '`${lit_value}` is not a valid value for enum `${erec.data.en.ident}`',
			pos: pos
		)
		return
	}
	// runtime value: call the generated `__enum_from_int_<Enum>` function
	arg_cast := ast_cast(code_ast, c.types_reg.add_primitive(.i64), call.data.call.exprs[0], pos)
	cast_fn := c.facts.intern(enum_cast_fn_ident(erec.data.en.ident, c.allocator))
	args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
	callee := if mod_alias != '' {
		mod_ident := ast_ident(code_ast, mod_alias, scope_id, pos)
		ast_member(code_ast, mod_ident, cast_fn, scope_id, pos)
	} else {
		ast_ident(code_ast, cast_fn, scope_id, pos)
	}
	args << arg_cast
	code_ast.set_expr(id, ast.Expr{
		kind: .call
		pos:  pos
		data: ast.ExprData{
			call: ast.CallData{
				left:     callee
				exprs:    args
				scope_id: scope_id
				or_block: ast.c_nothing
			}
		}
	})
}

// rewrite_alias_calls rewrites `MyAlias(x)` `CallExpr` into a `CastExpr` and `MyEnum(x)` into an
// enum value or a generated cast function call. Both forms also work module prefixed
// (`mod.MyAlias(x)` / `mod.MyEnum(x)`).
fn (c &Cat) rewrite_alias_calls(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_alias_calls took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .prefix && expr.data.prefix.operator.kind == .amp {
			c.check_heap_alias_init(code_ast, expr)
		}
	}
	for i := ast.ExprId(1); i < n; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .struct_init {
			c.rewrite_array_alias_init(code_ast, i, expr)
			continue
		}
		if expr.kind != .call {
			continue
		}
		callee := code_ast.expr(expr.data.call.left)
		type_ident := ''
		mod_alias := ''
		lookup_scope := code_ast.scope_id
		if callee.kind == .ident {
			type_ident = callee.data.ident.value
			lookup_scope = callee.data.ident.scope_id
		} else if callee.kind == .member {
			left := code_ast.expr(callee.data.ident.left)
			if left.kind == .ident {
				if module_ast := c.facts.module_ast_of(left.data.ident.value, left.data.ident.scope_id) {
					mod_alias = left.data.ident.value
					type_ident = callee.data.ident.value
					lookup_scope = module_ast.scope_id
				}
			}
		}
		if type_ident == '' {
			continue
		}
		t := c.facts.find_type(type_ident, lookup_scope)
		if t <= 0 {
			continue
		}
		if c.types_reg.kind_of(t) == .alias_type {
			c.rewrite_call_to_cast(code_ast, i, expr, type_ident, t)
			continue
		}
		resolved := c.facts.resolve_type(t, lookup_scope, ptr: false, alias: true)
		if c.types_reg.kind_of(resolved) == .enum_type {
			c.rewrite_enum_cast_call(code_ast, i, expr, resolved, mod_alias)
		}
	}
}

// check_heap_alias_init checks that `&<Alias>{...}` does not heap allocate an alias of an array or a map.
fn (c &Cat) check_heap_alias_init(code_ast &ast.Ast, expr ast.Expr) {
	init := code_ast.expr(expr.data.prefix.right)
	if init.kind != .struct_init {
		return
	}
	type_ident := init.data.struct_ini.value
	lookup_scope := if init.data.struct_ini.origin_scope_id != '' {
		init.data.struct_ini.origin_scope_id
	} else {
		code_ast.scope_id
	}
	t := c.facts.find_type(type_ident, lookup_scope)
	if t <= 0 || c.types_reg.kind_of(t) != .alias_type {
		return
	}
	target := c.facts.resolve_type(c.types_reg.get(t).data.al.value_type, lookup_scope, ptr: false)
	target_kind := c.types_reg.kind_of(target)
	if target_kind == .array || target_kind == .map_type {
		code_ast.errors << w.make_error(.cat, 'can not heap allocate `${type_ident}`, an alias of `${c.types_reg.ident(target)}`. Use `${type_ident}{...}` instead'@error,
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
fn (c &Cat) rewrite_array_alias_init(code_ast &ast.Ast, id ast.ExprId, init ast.Expr) {
	lookup_scope := if init.data.struct_ini.origin_scope_id != '' {
		init.data.struct_ini.origin_scope_id
	} else {
		code_ast.scope_id
	}
	t := c.facts.find_type(init.data.struct_ini.value, lookup_scope)
	if t <= 0 || c.types_reg.kind_of(t) != .alias_type {
		return
	}
	target := c.types_reg.get(t).data.al.value_type
	trec := c.types_reg.get(target)
	match trec.kind {
		.array {
			code_ast.set_expr(id, ast.Expr{
				kind: .array_init
				pos:  init.pos
				data: ast.ExprData{
					array_ini: ast.ArrayInitData{
						tid:    trec.data.wrap.value_type
						len_id: ast_literal(code_ast, .integer, '0', init.pos)
					}
				}
			})
			c.facts.stats.desugar.array_init_expr++
			return
		}
		.fixed_array {
			fa := c.resolve_fixed_array_sizes_in_type(code_ast, target, lookup_scope)
			fa_rec := c.types_reg.get(fa)
			elem_type := c.facts.resolve_type(c.infer.resolve_type(fa_rec.data.fa.value_type, lookup_scope), lookup_scope, ptr: false, alias: true)
			elems := []ast.ExprId{cap: fa_rec.data.fa.len, @allocator: code_ast.allocator}
			for _ in 0..fa_rec.data.fa.len {
				elem_id := ast.type_default_value_expr(code_ast, c.types_reg, elem_type, init.data.struct_ini.origin_scope_id)
				c.stats_add_desugar_node(code_ast, elem_id)
				elems << elem_id
			}
			code_ast.set_expr(id, ast.Expr{
				kind: .array_init
				pos:  init.pos
				data: ast.ExprData{
					array_ini: ast.ArrayInitData{
						tid:      fa
						exprs:    elems
						len_id:   ast_literal(code_ast, .integer, '${fa_rec.data.fa.len}'@(code_ast.allocator), init.pos)
						is_fixed: true
					}
				}
			})
		}
		.map_type {
			code_ast.set_expr(id, ast.Expr{
				kind: .map_init
				pos:  init.pos
				data: ast.ExprData{
					map_ini: ast.MapInitData{
						key_tid:   trec.data.mp.key_type
						value_tid: trec.data.mp.value_type
					}
				}
			})
			c.facts.stats.desugar.map_init_expr++
		}
		.tref, .deferred, .struct_type, .union_type {
			// `<AliasToStruct>{...}` / `<AliasToUnion>{...}` should already be a `UnionOrStructInitExpr` init
			// `TRef` is an internal "pointer" to a type, so it should be ignored
		}
		else {
			panic('(${@code.file}:${@code.line}) unexpected rewrite type "${c.types_reg.ident(target)}" for alias "${init.data.struct_ini.value}"')
		}
	}
}

// rewrite_array_exprs desugars array syntax into AST nodes for builtin array struct operations:
// `a := []int{}` -> `a := __new_array(0, 0, ELEM_SIZE)`
// `a := [1, 2, 3]` -> `a := __new_array(0, 3, ELEM_SIZE)` + __push calls
// `a << elem` -> `a.__push(&elem)` (when `a` is of type `array`)
// `a[i] = elem` -> `a.__set(i, &elem)`
fn (c &Cat) rewrite_array_exprs(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_array_exprs took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	elem_size := bytecode.sizeof_value()

	body := code_ast.body
	code_ast.body = c.rewrite_array_stmts(code_ast, body, elem_size)
	body.free()
}

// rewrite_array_stmts returns `body` with every array construct desugared.
// NOTE: the host rewrites `body` in place, the port returns the new statement list; its
// statement arms take that list and append to it, where the host builds a `[]ast.StmtId` per
// arm and pushes it (W has no array to array push).
fn (c &Cat) rewrite_array_stmts(code_ast &ast.Ast, body []ast.StmtId, elem_size int) []ast.StmtId {
	new_body := []ast.StmtId{cap: body.len, @allocator: code_ast.allocator}
	for _, stmt_id in body {
		c.rewrite_array_in_fn_literals(code_ast, stmt_id, elem_size)
		stmt := code_ast.stmt(stmt_id)
		if stmt.kind == .decl {
			c.rewrite_array_decl_stmt(code_ast, new_body, stmt_id, stmt, elem_size)
			continue
		}
		if stmt.kind == .expr_stmt {
			c.rewrite_array_expr_stmt(code_ast, new_body, stmt_id, stmt, elem_size)
			continue
		}
		if stmt.kind == .print_stmt {
			c.extract_array_inits_from_expr(code_ast, new_body, stmt.data.print.expr, code_ast.scope_id, elem_size)
			new_body << stmt_id
			continue
		}
		if stmt.kind == .return_stmt {
			if stmt.data.es.expr != ast.c_nothing {
				elem_type := c.array_ptr_return_elem_type(code_ast, stmt.data.es.expr) or { 0 }
				if elem_type > 0 {
					// `return arr.pop()`, ... pop used as value
					c.extract_array_pop(code_ast, new_body, stmt.data.es.expr, elem_type, code_ast.scope_id)
					new_body << stmt_id
					continue
				}
				c.extract_array_inits_from_expr(code_ast, new_body, stmt.data.es.expr, code_ast.scope_id, elem_size)
			}
			new_body << stmt_id
			continue
		}
		if stmt.kind == .assert_stmt {
			c.extract_array_inits_from_expr(code_ast, new_body, stmt.data.es.expr, code_ast.scope_id, elem_size)
			c.extract_array_inits_from_expr(code_ast, new_body, stmt.data.es.message, code_ast.scope_id, elem_size)
			new_body << stmt_id
			continue
		}
		if stmt.kind == .for_stmt {
			// `for k, v in m` (map iteration) is desugared later but the body is rewritten here
			is_map_loop := c.for_in_map_type(code_ast, stmt) or { 0 } > 0
			if stmt.data.for.style == .for_in_array && !is_map_loop {
				c.make_for_in_array_stmts(code_ast, new_body, stmt, elem_size)
				continue
			}
			c.extract_array_inits_from_for_stmt(code_ast, new_body, stmt_id, stmt, elem_size)
			// Makes sure nested array syntax, inside the loop body, is rewritten also
			c.rewrite_array_block(code_ast, stmt.data.for.stmt_body, elem_size)
			new_body << stmt_id
			continue
		}
		if stmt.kind == .block {
			nested := stmt.data.block.body
			rewritten := c.rewrite_array_stmts(code_ast, nested, elem_size)
			code_ast.set_stmt(stmt_id, ast.Stmt{
				kind: .block
				pos:  stmt.pos
				data: ast.StmtData{
					block: ast.BlockData{
						is_scoped: stmt.data.block.is_scoped
						scope_id:  stmt.data.block.scope_id
						body:      rewritten
					}
				}
			})
			new_body << stmt_id
			continue
		}
		if stmt.kind == .context_push || stmt.kind == .defer_stmt {
			c.rewrite_array_block(code_ast, stmt.data.defer.stmt_body, elem_size)
			new_body << stmt_id
			continue
		}
		new_body << stmt_id
	}
	return new_body
}

// rewrite_array_block rewrites the statements of the block statement `body_stmt_id` in place.
// rewrite_array_in_fn_literals rewrites the bodies of the fn literals in the expressions of `stmt_id`.
fn (c &Cat) rewrite_array_in_fn_literals(code_ast &ast.Ast, stmt_id ast.StmtId, elem_size int) {
	exprs := code_ast.stmt_exprs(stmt_id, c.allocator)
	for _, expr_id in exprs {
		fns := code_ast.fn_literals_in(expr_id, c.allocator)
		for _, fn_id in fns {
			c.rewrite_array_block(code_ast, code_ast.fn_data(code_ast.expr(fn_id)).body, elem_size)
		}
		fns.free()
	}
	exprs.free()
}

fn (c &Cat) rewrite_array_block(code_ast &ast.Ast, body_stmt_id ast.StmtId, elem_size int) {
	if body_stmt_id == ast.c_nothing {
		return
	}
	inner := code_ast.stmt(body_stmt_id)
	if inner.kind != .block {
		return
	}
	nested := inner.data.block.body
	rewritten := c.rewrite_array_stmts(code_ast, nested, elem_size)
	code_ast.set_stmt(body_stmt_id, ast.Stmt{
		kind: .block
		pos:  inner.pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: inner.data.block.is_scoped
				scope_id:  inner.data.block.scope_id
				body:      rewritten
			}
		}
	})
}

// rewrite_array_decl_stmt handles the `DeclStmt` arm of `rewrite_array_stmts`.
fn (c &Cat) rewrite_array_decl_stmt(code_ast &ast.Ast, new_body []ast.StmtId, stmt_id ast.StmtId, stmt ast.Stmt, elem_size int) {
	if stmt.data.decl.value == ast.c_nothing {
		new_body << stmt_id
		return
	}
	expr := code_ast.expr(stmt.data.decl.value)
	if expr.kind == .fn_expr {
		new_body << stmt_id
		return
	}
	if expr.kind == .array_init {
		if expr.data.array_ini.is_fixed {
			// NOTE: Fixed-size arrays should be stack-allocated (but W's VM uses the heap for all `Value`s).
			// Extract any dynamic array elements (`f := [N][]T{...}`) into temps first...
			c.extract_array_inits_from_expr(code_ast, new_body, stmt.data.decl.value, stmt.data.decl.scope_id, elem_size)
			c.register_fixed_array_var(stmt.data.decl.ident, stmt.data.decl.scope_id, expr.data.array_ini.tid)
			new_body << stmt_id
			return
		}
		c.make_array_init_stmts(code_ast, new_body, stmt.data.decl.ident, stmt.data.decl.scope_id, expr.pos, expr, elem_size, stmt.data.decl.type_hint_tid)
		return
	}
	elem_type := c.array_ptr_return_elem_type(code_ast, stmt.data.decl.value) or { 0 }
	if elem_type > 0 {
		c.extract_array_pop(code_ast, new_body, stmt.data.decl.value, elem_type, stmt.data.decl.scope_id)
		// Register the result variable with the array's element type.
		c.upsert_var(stmt.data.decl.scope_id, stmt.data.decl.ident, elem_type) or {
			c.error_type(code_ast, err.msg(), pos: stmt.pos)
		}
		new_body << stmt_id
		return
	}
	// Catches array inits nested inside non-trivial decl values,
	// e.g. `a := [[1,1,1]][0][0]` or `x := foo([1,2,3])`.
	c.extract_array_inits_from_expr(code_ast, new_body, stmt.data.decl.value, stmt.data.decl.scope_id, elem_size)
	new_body << stmt_id
}

// rewrite_array_expr_stmt handles the `ExprStmt` arm of `rewrite_array_stmts`.
fn (c &Cat) rewrite_array_expr_stmt(code_ast &ast.Ast, new_body []ast.StmtId, stmt_id ast.StmtId, stmt ast.Stmt, elem_size int) {
	// Check for array inits anywhere in the expression tree and extract to temp vars
	c.extract_array_inits_from_expr(code_ast, new_body, stmt.data.es.expr, code_ast.scope_id, elem_size)
	expr := code_ast.expr(stmt.data.es.expr)
	if expr.kind == .infix && expr.data.infix.operator.kind == .left_shift {
		if c.rewrite_array_push_stmt(code_ast, new_body, expr, stmt_id, elem_size) {
			return
		}
		new_body << stmt_id
		return
	}
	if expr.kind == .assign {
		if c.desugar_array_index_assign(code_ast, new_body, expr) {
			return
		}
		new_body << stmt_id
		return
	}
	if expr.kind == .call {
		if c.rewrite_array_insert_call(code_ast, new_body, expr, stmt) {
			return
		}
	}
	new_body << stmt_id
}

// rewrite_array_push_stmt desugars `<arr> << <val>`, returning `true` if it consumed the
// statement. `<arr>` is either an array variable or an `lhs[i]` / `obj.field` the array is
// written back into.
fn (c &Cat) rewrite_array_push_stmt(code_ast &ast.Ast, new_body []ast.StmtId, expr ast.Expr, stmt_id ast.StmtId, elem_size int) bool {
	left := code_ast.expr(expr.data.infix.left)
	if left.kind == .ident {
		var_tid := c.facts.find_var(left.data.ident.value, left.data.ident.scope_id)
		if var_tid <= 0 {
			return false
		}
		resolved := c.facts.resolve_type(var_tid, left.data.ident.scope_id, ptr: false, alias: true)
		if c.types_reg.kind_of(resolved) != .array {
			return false
		}
		scope_id := left.data.ident.scope_id
		pos := expr.data.infix.operator.pos

		// Type check before desugar so error points at the original `<<`...
		elem_type := c.array_elem_type(left.data.ident.value, scope_id) or { 0 }
		if elem_type > 0 {
			if c.check_array_push_value_type(code_ast, expr.data.infix.right, elem_type, scope_id, expr.pos) {
				return false
			}
		}
		// Desugar `arr << val` to `__tmp := right; arr.__push(&__tmp)`
		tmp_ident := c.facts.intern('${c_tmp_arr_push_prefix}${c.temp_id(code_ast)}'@(c.allocator))
		new_body << c.make_array_elem_temp_decl(code_ast, tmp_ident, expr.data.infix.right, left.data.ident.value, scope_id, pos)
		new_body << c.make_array_push_stmt(code_ast, left.data.ident.value, tmp_ident, scope_id, pos)
		return true
	}
	if left.kind != .index && left.kind != .member {
		return false
	}
	// `lhs[i] << val` / `obj.field << val`, where `lhs` should be a dynamic array.
	// NOTE: the dynamic array must be written back into `lhs` since __push modifies the array.
	// `__recv := lhs; __tmp := val; __recv.__push(&__tmp); lhs = __recv`
	scope_id := code_ast.scope_id
	left_tid := c.infer.infer_type_from_expr(code_ast, scope_id, expr.data.infix.left) or {
		return false
	}
	resolved := c.facts.resolve_type(left_tid, scope_id, ptr: false, alias: true)
	rec := c.types_reg.get(resolved)
	if rec.kind != .array {
		return false
	}
	pos := expr.data.infix.operator.pos

	// Type check before desugar so error points at the original `<<`
	if c.check_array_push_value_type(code_ast, expr.data.infix.right, rec.data.wrap.value_type, scope_id, expr.pos) {
		return false
	}
	recv_ident := c.facts.intern('${c_tmp_arr_recv_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	// a copy, the map rewrite normalizes the decl's index expr in place
	recv_src := code_ast.copy_expr_from(code_ast, expr.data.infix.left)
	new_body << ast_decl_typed(code_ast, recv_ident, recv_src, resolved, scope_id, pos)
	c.upsert_var(scope_id, recv_ident, resolved) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}

	tmp_ident := c.facts.intern('${c_tmp_arr_push_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	new_body << c.make_array_elem_temp_decl(code_ast, tmp_ident, expr.data.infix.right, recv_ident, scope_id, pos)
	new_body << c.make_array_push_stmt(code_ast, recv_ident, tmp_ident, scope_id, pos)

	// array back into `lhs[i]`...
	recv_ref := ast_ident(code_ast, recv_ident, scope_id, pos)
	wb_id := ast_assign(code_ast, expr.data.infix.left, recv_ref, pos)
	wb_assign := code_ast.expr(wb_id)
	if !c.desugar_array_index_assign(code_ast, new_body, wb_assign) {
		new_body << ast_expr_stmt(code_ast, wb_id, pos)
	}
	return true
}

// rewrite_array_insert_call desugars `arr.insert(i, val)` into `__tmp := val; arr.insert(i, &__tmp)`,
// returning `true` if it consumed the statement.
fn (c &Cat) rewrite_array_insert_call(code_ast &ast.Ast, new_body []ast.StmtId, expr ast.Expr, stmt ast.Stmt) bool {
	callee := code_ast.expr(expr.data.call.left)
	if callee.kind != .member || callee.data.ident.value != w.c_builtin_array_method_insert {
		return false
	}
	// NOTE: the receiver can be any array expression (`h.items.insert(i, v)`), its element type
	// comes from its inferred type
	scope_id := callee.data.ident.scope_id
	left_type := c.infer.infer_type_from_expr(code_ast, scope_id, callee.data.ident.left) or { 0 }
	if left_type <= 0 {
		return false
	}
	resolved_left := c.facts.resolve_type(left_type, scope_id, ptr: false, alias: true)
	if c.types_reg.kind_of(resolved_left) != .array {
		return false
	}
	if expr.data.call.exprs.len != 3 {
		return false
	}
	pos := callee.pos
	val_expr := code_ast.expr(expr.data.call.exprs[2])
	already_addr_of := val_expr.kind == .prefix && val_expr.data.prefix.operator.kind == .amp
	if already_addr_of {
		inner := code_ast.expr(val_expr.data.prefix.right)
		if inner.kind != .struct_init {
			return false
		}
		// `a.insert(i, &Type{})` -> `__tmp := &Type{}; a.insert(i, &__tmp)`
		// Keep the &Type{} so rewrite_heap_struct_inits makes __tmp a pointer
		tmp_ident := c.facts.intern('${c_tmp_arr_insert_prefix}${c.temp_id(code_ast)}'@(c.allocator))
		new_body << ast_decl(code_ast, tmp_ident, expr.data.call.exprs[2], scope_id, pos)
		new_body << c.make_array_insert_call_stmt(code_ast, expr, tmp_ident, scope_id, pos, stmt.pos)
		return true
	}
	tmp_ident := c.facts.intern('${c_tmp_arr_insert_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	new_body << ast_decl(code_ast, tmp_ident, expr.data.call.exprs[2], scope_id, pos)
	c.upsert_var(scope_id, tmp_ident, c.types_reg.get(resolved_left).data.wrap.value_type) or {
		panic('(${@code.file}:${@code.line}) ${err.msg()}')
	}
	new_body << c.make_array_insert_call_stmt(code_ast, expr, tmp_ident, scope_id, pos, stmt.pos)
	return true
}

// make_array_insert_call_stmt rebuilds `arr.insert(<i>, &<tmp_ident>)`.
fn (c &Cat) make_array_insert_call_stmt(code_ast &ast.Ast, expr ast.Expr, tmp_ident string, scope_id string, pos w.Pos, stmt_pos w.Pos) ast.StmtId {
	addr_of := ast_addr_of(code_ast, ast_ident(code_ast, tmp_ident, scope_id, pos), pos)
	args := []ast.ExprId{cap: 3, @allocator: code_ast.allocator}
	args << expr.data.call.exprs[0]
	args << expr.data.call.exprs[1]
	args << addr_of
	call := ast_call(code_ast, expr.data.call.left, args, expr.data.call.scope_id, pos)
	return ast_expr_stmt(code_ast, call, stmt_pos)
}

// rewrite_array_in_if_expr recurses into the `if/else if/else` branches of `expr` so that `arr[i] = val`, `arr << val` etc.
fn (c &Cat) rewrite_array_in_if_expr(code_ast &ast.Ast, expr ast.Expr, elem_size int) {
	branches := []ast.StmtId{cap: 2 + expr.data.if.elseif.len, @allocator: code_ast.allocator}
	if expr.data.if.body != ast.c_nothing {
		branches << expr.data.if.body
	}
	for _, ei in expr.data.if.elseif {
		if ei.body != ast.c_nothing {
			branches << ei.body
		}
	}
	if expr.data.if.else_id != ast.c_nothing {
		branches << expr.data.if.else_id
	}
	// the branches are block statements, rewritten in place, so the result is thrown away
	rewritten := c.rewrite_array_stmts(code_ast, branches, elem_size)
	branches.free()
	rewritten.free()
}

// array_ptr_return_elem_type checks if an expression is a method call on an array variable
// that returns &void (e.g., pop). Returns the array's element type if so.
fn (c &Cat) array_ptr_return_elem_type(code_ast &ast.Ast, expr_id ast.ExprId) ?types.TypeId {
	expr := code_ast.expr(expr_id)
	if expr.kind != .call {
		return none
	}
	callee := code_ast.expr(expr.data.call.left)
	if callee.kind != .member || callee.data.ident.value != w.c_builtin_array_method_pop {
		return none
	}
	left := code_ast.expr(callee.data.ident.left)
	if left.kind == .ident {
		var_tid := c.facts.find_var(left.data.ident.value, left.data.ident.scope_id)
		if var_tid > 0 {
			rec := c.types_reg.get(var_tid)
			if rec.kind == .array {
				return rec.data.wrap.value_type
			}
		}
		return none
	}
	if left.kind == .member {
		lt := c.infer.infer_type_from_expr(code_ast, left.data.ident.scope_id, callee.data.ident.left) or {
			return none
		}
		resolved := c.facts.resolve_type(lt, left.data.ident.scope_id, alias: true)
		rec := c.types_reg.get(resolved)
		if rec.kind == .array {
			return rec.data.wrap.value_type
		}
	}
	return none
}

// extract_array_pop appends the desugar of an `arr.pop()` call at `call_id` to `out`.
// The statements take the form:
// `__ptr := &T(arr.pop())`
// `__val := *__ptr`
fn (c &Cat) extract_array_pop(code_ast &ast.Ast, out []ast.StmtId, call_id ast.ExprId, elem_tid types.TypeId, scope_id string) {
	call := code_ast.expr(call_id)
	pos := call.pos
	ptr_ident := c.facts.intern('${c_tmp_arr_deref_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	val_ident := c.facts.intern('${c_tmp_arr_deref_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	prim := c.types_reg.native_scalar_prim(elem_tid) or { types.Prim.unknown }
	ptr_tid := if prim != types.Prim.unknown {
		c.types_reg.with_refs(c.types_reg.add_primitive(prim), 1)
	} else {
		c.types_reg.ref_up(elem_tid)
	}

	moved := code_ast.make_expr(call)
	pop_value := ast_cast(code_ast, ptr_tid, moved, pos)
	out << ast_decl_typed(code_ast, ptr_ident, pop_value, c.types_reg.ref_up(elem_tid), scope_id, pos)

	c.upsert_var(scope_id, ptr_ident, c.types_reg.ref_up(elem_tid)) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}
	deref := ast_deref(code_ast, ptr_ident, scope_id, pos)
	out << ast_decl_typed(code_ast, val_ident, deref, elem_tid, scope_id, pos)
	c.upsert_var(scope_id, val_ident, elem_tid) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}
	code_ast.set_expr(call_id, ast.Expr{
		kind: .ident
		pos:  pos
		data: ast.ExprData{
			ident: ast.IdentData{value: val_ident, scope_id: scope_id, dyn_ident: ast.c_nothing}
		}
	})
}

// extract_array_inits_from_expr walks `expr_id` and rewrites every `[...]` array literal,
// appending the statements it generates to `out`.
fn (c &Cat) extract_array_inits_from_expr(code_ast &ast.Ast, out []ast.StmtId, expr_id ast.ExprId, scope_id string, elem_size int) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	if expr.kind == .array_init {
		if expr.data.array_ini.is_fixed {
			// NOTE: Fixed-size arrays should be stack-allocated (but W's VM uses the heap for all `Value`s).
			// Extract any dynamic array elements (`f := [N][]T{...}`) into temps first...
			for _, elem_id in expr.data.array_ini.exprs {
				c.extract_array_inits_from_expr(code_ast, out, elem_id, scope_id, elem_size)
			}
			return
		}
		arr_ident := c.facts.intern('${c_tmp_arr_expr_prefix}${c.temp_id(code_ast)}'@(c.allocator))
		c.make_array_init_stmts(code_ast, out, arr_ident, scope_id, expr.pos, expr, elem_size, 0)
		code_ast.set_expr(expr_id, ast.Expr{
			kind: .ident
			pos:  expr.pos
			data: ast.ExprData{
				ident: ast.IdentData{value: arr_ident, scope_id: scope_id, dyn_ident: ast.c_nothing}
			}
		})
		return
	}
	if expr.kind == .index {
		c.extract_array_inits_from_expr(code_ast, out, expr.data.index.left, scope_id, elem_size)
		c.extract_array_inits_from_expr(code_ast, out, expr.data.index.right, scope_id, elem_size)
		c.rewrite_array_block(code_ast, expr.data.index.or_block, elem_size)
		return
	}
	if expr.kind == .member {
		c.extract_array_inits_from_expr(code_ast, out, expr.data.ident.left, scope_id, elem_size)
		return
	}
	if expr.kind == .call {
		for _, arg in expr.data.call.exprs {
			c.extract_array_inits_from_expr(code_ast, out, arg, scope_id, elem_size)
		}
		c.rewrite_array_block(code_ast, expr.data.call.or_block, elem_size)
		// `b.h = arr.pop()`, `println(arr.pop())`, ... pop used as value
		elem_type := c.array_ptr_return_elem_type(code_ast, expr_id) or { 0 }
		if elem_type > 0 {
			c.extract_array_pop(code_ast, out, expr_id, elem_type, scope_id)
		}
		return
	}
	if expr.kind == .infix {
		rights := []ast.ExprId{@allocator: code_ast.allocator}
		rights << expr.data.infix.right
		leaf_id := expr.data.infix.left
		for {
			leaf := code_ast.expr(leaf_id)
			if leaf.kind != .infix {
				break
			}
			rights << leaf.data.infix.right
			leaf_id = leaf.data.infix.left
		}
		c.extract_array_inits_from_expr(code_ast, out, leaf_id, scope_id, elem_size)
		for i := rights.len - 1; i >= 0; i-- {
			c.extract_array_inits_from_expr(code_ast, out, rights[i], scope_id, elem_size)
		}
		rights.free()
		return
	}
	if expr.kind == .assign {
		c.extract_array_inits_from_expr(code_ast, out, expr.data.infix.left, scope_id, elem_size)
		c.extract_array_inits_from_expr(code_ast, out, expr.data.infix.right, scope_id, elem_size)
		return
	}
	if expr.kind == .group || expr.kind == .cast_expr {
		c.extract_array_inits_from_expr(code_ast, out, expr.data.group.left, scope_id, elem_size)
		return
	}
	if expr.kind == .prefix {
		c.extract_array_inits_from_expr(code_ast, out, expr.data.prefix.right, scope_id, elem_size)
		return
	}
	if expr.kind == .struct_init {
		for _, kv in expr.data.struct_ini.kvs {
			c.extract_array_inits_from_expr(code_ast, out, kv.value, scope_id, elem_size)
		}
		return
	}
	if expr.kind == .map_init {
		for _, kv in expr.data.map_ini.kvs {
			c.extract_array_inits_from_expr(code_ast, out, kv.key, scope_id, elem_size)
			c.extract_array_inits_from_expr(code_ast, out, kv.value, scope_id, elem_size)
		}
		return
	}
	if expr.kind == .string_inter {
		for _, sub_id in code_ast.sinter_data(expr).exprs {
			c.extract_array_inits_from_expr(code_ast, out, sub_id, scope_id, elem_size)
		}
		return
	}
	if expr.kind == .if_expr {
		c.extract_array_inits_from_expr(code_ast, out, expr.data.if.cond, scope_id, elem_size)
		c.extract_array_inits_in_elseif(code_ast, expr_id, expr, scope_id, elem_size)
		// In case of `a :: if flag { [1, 2, 3] } else { [4, 5] }`
		c.rewrite_array_in_if_expr(code_ast, expr, elem_size)
	}
}

// extract_array_inits_in_elseif extracts the array inits of every `else if` condition into
// that branch's `prelude`.
fn (c &Cat) extract_array_inits_in_elseif(code_ast &ast.Ast, expr_id ast.ExprId, expr ast.Expr, scope_id string, elem_size int) {
	elseif := []ast.ElseIf{cap: expr.data.if.elseif.len, @allocator: code_ast.allocator}
	extracted := false
	for _, ei in expr.data.if.elseif {
		ei_stmts := []ast.StmtId{@allocator: code_ast.allocator}
		c.extract_array_inits_from_expr(code_ast, ei_stmts, ei.cond, scope_id, elem_size)
		if ei_stmts.len == 0 {
			ei_stmts.free()
			elseif << ei
			continue
		}
		prelude := []ast.StmtId{cap: ei.prelude.len + ei_stmts.len, @allocator: code_ast.allocator}
		append_stmts(prelude, ei.prelude)
		append_stmts(prelude, ei_stmts)
		ei_stmts.free()
		elseif << ast.ElseIf{
			pos:     ei.pos
			cond:    ei.cond
			body:    ei.body
			prelude: prelude
		}
		extracted = true
	}
	if !extracted {
		elseif.free()
		return
	}
	code_ast.set_expr(expr_id, ast.Expr{
		kind: .if_expr
		pos:  expr.pos
		data: ast.ExprData{
			if: ast.IfExprData{
				is_expr:      expr.data.if.is_expr
				match_expr:   expr.data.if.match_expr
				cond:         expr.data.if.cond
				body:         expr.data.if.body
				else_id:      expr.data.if.else_id
				unwrap_ident: expr.data.if.unwrap_ident
				elseif:       elseif
			}
		}
	})
}

// extract_array_inits_from_for_stmt extracts array inits from the loop's condition into the
// loop's `prelude`, appending the statements that belong in front of the loop to `out`.
fn (c &Cat) extract_array_inits_from_for_stmt(code_ast &ast.Ast, out []ast.StmtId, stmt_id ast.StmtId, stmt ast.Stmt, elem_size int) {
	scope_id := code_ast.scope_id
	prelude := []ast.StmtId{cap: stmt.data.for.prelude.len, @allocator: code_ast.allocator}
	append_stmts(prelude, stmt.data.for.prelude)
	style := stmt.data.for.style
	if style == .while || style == .for {
		if stmt.data.for.init != ast.c_nothing {
			init_stmt := code_ast.stmt(stmt.data.for.init)
			if init_stmt.kind == .decl {
				c.extract_array_inits_from_expr(code_ast, out, init_stmt.data.decl.value, scope_id, elem_size)
			}
		}
		c.extract_array_inits_from_expr(code_ast, prelude, stmt.data.for.cond, scope_id, elem_size)
		if c.expr_contains_array_init(code_ast, stmt.data.for.incr) {
			c.error_type(code_ast, 'an array literal in a `for` increment is not supported, declare it in front of the loop instead'@error,
				pos: stmt.pos
			)
		}
	} else if style == .for_in_range {
		c.extract_array_inits_from_expr(code_ast, out, stmt.data.for.cond, scope_id, elem_size)
		c.extract_array_inits_from_expr(code_ast, prelude, stmt.data.for.incr, scope_id, elem_size)
	}
	// `.for_in_array` is `for k, v in m` (map iteration), desugared by `rewrite_map_exprs`
	if prelude.len != stmt.data.for.prelude.len {
		code_ast.set_stmt(stmt_id, ast.Stmt{
			kind: .for_stmt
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
					prelude:   prelude
				}
			}
		})
		return
	}
	prelude.free()
}

// expr_contains_array_init returns `true` if `id` contains an array init.
fn (c &Cat) expr_contains_array_init(code_ast &ast.Ast, id ast.ExprId) bool {
	if id == ast.c_nothing {
		return false
	}
	expr := code_ast.expr(id)
	if expr.kind == .array_init {
		return true
	}
	if expr.kind == .infix || expr.kind == .assign {
		return c.expr_contains_array_init(code_ast, expr.data.infix.left) || c.expr_contains_array_init(code_ast, expr.data.infix.right)
	}
	if expr.kind == .prefix {
		return c.expr_contains_array_init(code_ast, expr.data.prefix.right)
	}
	if expr.kind == .index {
		return c.expr_contains_array_init(code_ast, expr.data.index.left) || c.expr_contains_array_init(code_ast, expr.data.index.right)
	}
	if expr.kind == .member {
		return c.expr_contains_array_init(code_ast, expr.data.ident.left)
	}
	if expr.kind == .group || expr.kind == .cast_expr {
		return c.expr_contains_array_init(code_ast, expr.data.group.left)
	}
	if expr.kind == .call {
		if c.expr_contains_array_init(code_ast, expr.data.call.left) {
			return true
		}
		for _, arg in expr.data.call.exprs {
			if c.expr_contains_array_init(code_ast, arg) {
				return true
			}
		}
		return false
	}
	if expr.kind == .struct_init {
		for _, kv in expr.data.struct_ini.kvs {
			if c.expr_contains_array_init(code_ast, kv.value) {
				return true
			}
		}
		return false
	}
	if expr.kind == .string_inter {
		for _, sub_id in code_ast.sinter_data(expr).exprs {
			if c.expr_contains_array_init(code_ast, sub_id) {
				return true
			}
		}
		return false
	}
	return false
}

// register_fixed_array_var stores a variable with a fixed array type in the scope.
fn (c &Cat) register_fixed_array_var(ident string, scope_id string, tid types.TypeId) {
	c.facts.insert(scope_id, facts.ObjectRec{
		kind:  .var_obj
		ident: ident
		tid:   tid
	})
}

// array_elem_layout returns the native (C-ABI) byte size of one array element.
// VM and C backends store elements in C-ABI style.
// NOTE: the host returns `(size, elem_type)`; the second is always `0`, and W has no tuple
// returns, so the callers pass the `0` themselves.
fn (c &Cat) array_elem_layout(elem_tid types.TypeId) int {
	if p := c.types_reg.native_scalar_prim(elem_tid) {
		return c.layout.size_of(c.types_reg, c.types_reg.add_primitive(p))
	}
	if c.types_reg.is_unknown(elem_tid) {
		// TODO: element type could not be inferred, this should not happen?
		// We use a pointer (array of references) and hope for the best.
		return c.layout.size_of(c.types_reg, c.void_ref_tid())
	}
	return c.c_inline_size(elem_tid)
}

// is_c_sized_type returns `true` if a C compiler sizes `tid` better than the port can: a
// `@[foreign]` C type mirror, whose real size only its header knows.
fn (c &Cat) is_c_sized_type(tid_in types.TypeId) bool {
	if c.env.backend != .c || c.rewrite_state.is_comptime_compile || c.types_reg.is_ref(tid_in) {
		return false
	}
	tid := c.c_concrete_type(tid_in)
	rec := c.types_reg.get(tid)
	if rec.refs > 0 {
		return false
	}
	if rec.kind != .struct_type && rec.kind != .union_type {
		return false
	}
	return rec.data.st.is_foreign
}

// make_type_size_expr returns the byte size of `tid` as an expression.
// Currently it is an integer literal *except* if `tid` can be correctly sized by a C compiler (via `is_c_sized_type`).
// HACK: TODO We leave a unresolved `$sizeof` expression for `cgen` to emit as `sizeof(<C type>)`... :( *urgh*
fn (c &Cat) make_type_size_expr(code_ast &ast.Ast, tid types.TypeId, size int, pos w.Pos) ast.ExprId {
	if !c.is_c_sized_type(tid) {
		return ast_literal(code_ast, .integer, '${size}'@(code_ast.allocator), pos)
	}
	poly_args := []types.TypeId{cap: 1, @allocator: code_ast.allocator}
	poly_args << tid
	return code_ast.make_expr(ast.Expr{
		kind: .comptime_expr
		pos:  pos
		data: ast.ExprData{
			ct: ast.ComptimeExprData{
				ct_ident:  .sizeof
				poly_args: poly_args
			}
		}
	})
}

// make_array_init_stmts appends the decl + `__push` statements of an array initialization to
// `out`.
// NOTE: `hint_tid` is the port's own: the host declares the array temp untyped and lets facts
// answer for it, the port's backends type a local from its declaration, so a `sb :Builder:
// []u8{}` keeps the alias its `:<type>:` hint states.
fn (c &Cat) make_array_init_stmts(code_ast &ast.Ast, out []ast.StmtId, arr_ident string, scope_id string, pos w.Pos, expr ast.Expr, elem_size int, hint_tid types.TypeId) {
	c.facts.stats.desugar.array_init_expr--

	has_named_field := expr.data.array_ini.len_id != ast.c_nothing || expr.data.array_ini.cap_id != ast.c_nothing || expr.data.array_ini.init_id != ast.c_nothing || expr.data.array_ini.alloc_id != ast.c_nothing
	if expr.data.array_ini.exprs.len == 0 && has_named_field {
		// `[]Type{len:, cap:, init:, @allocator:}` form (no short elements `[1, 2]`).
		c.make_array_field_init_stmts(code_ast, out, arr_ident, scope_id, pos, expr, elem_size, hint_tid)
		return
	}

	elem_type := c.infer_array_elem_type(code_ast, expr, scope_id)
	native_size := c.array_elem_layout(elem_type)
	size_arg := c.make_type_size_expr(code_ast, elem_type, native_size, pos)

	// arr := __new_array(0, cap, elem_size, elem_type)
	args := []ast.ExprId{cap: 6, @allocator: code_ast.allocator}
	args << ast_literal(code_ast, .integer, '0', pos)
	args << ast_literal(code_ast, .integer, '${expr.data.array_ini.exprs.len}'@(code_ast.allocator), pos)
	args << size_arg
	args << ast_literal(code_ast, .integer, '0', pos)
	new_fn := w.c_builtin_array_new_fn
	if expr.data.array_ini.alloc_id != ast.c_nothing {
		args << code_ast.make_expr(ast.Expr{
			kind: .nil_lit
			pos:  pos
		})
		args << expr.data.array_ini.alloc_id
		new_fn = w.c_builtin_array_new_init_alloc_fn
	}
	call := ast_fn_call(code_ast, new_fn, args, scope_id, pos)
	// NOTE: the host declares the temp untyped; the port's backends type a local from its
	// value expression, and `__new_array` returns the builtin `array` *struct*, so the
	// declaration states `[]T` (as every other port desugar temp does)
	out << ast_decl_typed(code_ast, arr_ident, call, c.array_decl_tid(hint_tid, elem_type), scope_id, pos)

	// Register the array variable in facts so the compiler can resolve .__push() etc.
	c.register_array_var(arr_ident, scope_id, elem_type) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}

	// For each element, generate: __tmp := elem; arr.__push(&__tmp)
	for _, elem_expr_id in expr.data.array_ini.exprs {
		c.extract_array_inits_from_expr(code_ast, out, elem_expr_id, scope_id, elem_size)
		tmp_ident := c.facts.intern('${c_tmp_arr_init_prefix}${c.temp_id(code_ast)}'@(c.allocator))
		if c.types_reg.has_deferred(elem_type) {
			out << ast_decl(code_ast, tmp_ident, elem_expr_id, scope_id, pos)
		} else {
			out << ast_decl_typed(code_ast, tmp_ident, elem_expr_id, elem_type, scope_id, pos)
			c.upsert_var(scope_id, tmp_ident, elem_type) or {
				c.error_type(code_ast, err.msg(), pos: pos)
			}
		}
		out << c.make_array_push_stmt(code_ast, arr_ident, tmp_ident, scope_id, pos)
	}
}

// array_decl_tid returns the type the desugared array declaration states: the declaration's
// own `:<type>:` hint if it has one (an alias keeps its identity, `sb :Builder: []u8{}`),
// else `[]<elem>`.
fn (c &Cat) array_decl_tid(hint_tid types.TypeId, elem_tid types.TypeId) types.TypeId {
	if hint_tid > 0 && !c.types_reg.is_unknown(hint_tid) {
		return hint_tid
	}
	return c.types_reg.add_array(elem_tid)
}

// register_array_var stores `arr_ident` as an `array` of `elem_tid` so later stages can resolve `.__push()` etc.
fn (c &Cat) register_array_var(arr_ident string, scope_id string, elem_tid types.TypeId) ! {
	arr_tid := c.types_reg.add_array(elem_tid)
	if c.types_reg.has_deferred(arr_tid) {
		return
	}
	// NOTE: keep existing Alias/TRef Vars (e.g. `sb :Builder: []u8{}`)
	r := c.facts.find_in_scope(arr_ident, scope_id)
	if r.found() {
		existing := c.facts.object_at(r.si, r.oi)
		if existing.kind == .var_obj && existing.tid > 0 {
			ekind := c.types_reg.kind_of(existing.tid)
			if ekind == .tref || ekind == .alias_type {
				return
			}
		}
	}
	c.upsert_var(scope_id, arr_ident, arr_tid)!
}

// make_array_field_init_stmts desugars initializers `[]Type{len:, cap:, init:, @allocator:}` into a
// `__new_array_init`/`__new_array_init_alloc` call.
// `len` elements are filled with `init` (or `Type`'s default value when `init` is absent).
fn (c &Cat) make_array_field_init_stmts(code_ast &ast.Ast, out []ast.StmtId, arr_ident string, scope_id string, pos w.Pos, expr ast.Expr, elem_size int, hint_tid types.TypeId) {
	elem_type := c.infer_array_elem_type(code_ast, expr, scope_id)

	len_arg := if expr.data.array_ini.len_id != ast.c_nothing {
		expr.data.array_ini.len_id
	} else {
		ast_literal(code_ast, .integer, '0', pos)
	}
	cap_arg := if expr.data.array_ini.cap_id != ast.c_nothing {
		expr.data.array_ini.cap_id
	} else {
		ast_literal(code_ast, .integer, '0', pos)
	}
	native_size := c.array_elem_layout(elem_type)
	size_arg := c.make_type_size_expr(code_ast, elem_type, native_size, pos)
	etype_arg := ast_literal(code_ast, .integer, '0', pos)

	init_ptr := ast.c_nothing
	if expr.data.array_ini.len_id == ast.c_nothing && expr.data.array_ini.init_id == ast.c_nothing {
		// without `len` nothing is filled, so no fill value is built
		init_ptr = code_ast.make_expr(ast.Expr{
			kind: .nil_lit
			pos:  pos
		})
	} else {
		// `__init := <init or Type-default>; ... &__init` is the init value passed by pointer
		init_value := if expr.data.array_ini.init_id != ast.c_nothing {
			expr.data.array_ini.init_id
		} else {
			c.make_type_default_expr(code_ast, elem_type, scope_id)
		}
		if expr.data.array_ini.alloc_id != ast.c_nothing {
			c.rewrite_init_allocators_in_expr(code_ast, init_value, expr.data.array_ini.alloc_id)
		}

		// Desugar any array literals nested in the fill value (e.g. `[][]int{...}` or struct array fields)
		c.extract_array_inits_from_expr(code_ast, out, init_value, scope_id, elem_size)
		init_tmp := c.facts.intern('${c_tmp_arr_init_prefix}${c.temp_id(code_ast)}'@(c.allocator))
		// Type hints the temp so ref element defaults (`nil`) get a type (`__init :&T: nil`)
		out << ast_decl_typed(code_ast, init_tmp, init_value, elem_type, scope_id, pos)
		if !c.types_reg.has_deferred(elem_type) {
			c.upsert_var(scope_id, init_tmp, elem_type) or {
				c.error_type(code_ast, err.msg(), pos: pos)
			}
		}
		init_ptr = ast_addr_of(code_ast, ast_ident(code_ast, init_tmp, scope_id, pos), pos)
	}

	call_args := []ast.ExprId{cap: 6, @allocator: code_ast.allocator}
	call_args << len_arg
	call_args << cap_arg
	call_args << size_arg
	call_args << etype_arg
	call_args << init_ptr
	fn_name := if expr.data.array_ini.alloc_id != ast.c_nothing {
		call_args << expr.data.array_ini.alloc_id
		w.c_builtin_array_new_init_alloc_fn
	} else {
		w.c_builtin_array_new_init_fn
	}
	call := ast_fn_call(code_ast, fn_name, call_args, scope_id, pos)
	out << ast_decl_typed(code_ast, arr_ident, call, c.array_decl_tid(hint_tid, elem_type), scope_id, pos)

	c.register_array_var(arr_ident, scope_id, elem_type) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}
}

// array_elem_type returns the element type of the array variable `arr_ident` (resolved from facts), if it is fully known.
// NOTE: the port's checker declared this first (it needs it for `arr << v`), so it also
// rejects a `&[]T` receiver and a type still carrying a `$T`, which the host's callers cannot
// reach.
fn (c &Cat) array_elem_type(arr_ident string, scope_id string) ?types.TypeId {
	var_tid := c.facts.find_var(arr_ident, scope_id)
	if var_tid <= 0 {
		return none
	}
	t := c.facts.resolve_type(var_tid, scope_id, alias: true)
	rec := c.types_reg.get(t)
	if rec.kind == .array && !c.types_reg.has_deferred(rec.data.wrap.value_type) {
		return rec.data.wrap.value_type
	}
	return none
}

// register_array_elem_temp registers an (array element) temp `tmp_ident` with the element type of the array `arr_ident` (resolved from facts).
fn (c &Cat) register_array_elem_temp(tmp_ident string, arr_ident string, scope_id string) {
	elem_type := c.array_elem_type(arr_ident, scope_id) or { return }
	c.upsert_var(scope_id, tmp_ident, elem_type) or { panic('(${@code.file}:${@code.line}) ${err.msg()}') }
}

// make_array_elem_temp_decl declares the temp that `__push`/`__set` is handed the address of.
fn (c &Cat) make_array_elem_temp_decl(code_ast &ast.Ast, tmp_ident string, value ast.ExprId, arr_ident string, scope_id string, pos w.Pos) ast.StmtId {
	elem_value := value
	elem_type := c.array_elem_type(arr_ident, scope_id) or { 0 }
	if elem_type > 0 {
		elem_kind := c.types_reg.scalar_prim(elem_type) or { types.Prim.unknown }
		if elem_kind != types.Prim.unknown {
			value_type := c.infer.infer_type_from_expr(code_ast, scope_id, value) or {
				c.types_reg.tid_unknown()
			}
			value_kind := c.types_reg.scalar_prim(value_type) or { types.Prim.unknown }
			is_bool_pair := prim_is_bool(elem_kind) || prim_is_bool(value_kind)
			if value_kind != types.Prim.unknown && value_kind != elem_kind && !is_bool_pair {
				elem_value = ast_cast(code_ast, elem_type, value, pos)
			}
		}
	}
	return ast_decl(code_ast, tmp_ident, elem_value, scope_id, pos)
}

// prim_is_bool returns `true` for the boolean primitive kinds (the host's `w.is_bool_kind`).
@[inline]
fn prim_is_bool(p types.Prim) bool {
	return p == types.Prim.bool || p == types.Prim.untyped_bool
}

// make_array_push_stmt generates `arr.__push(&tmp_ident)`
fn (c &Cat) make_array_push_stmt(code_ast &ast.Ast, arr_ident string, tmp_ident string, scope_id string, pos w.Pos) ast.StmtId {
	c.register_array_elem_temp(tmp_ident, arr_ident, scope_id)
	addr_of := ast_addr_of(code_ast, ast_ident(code_ast, tmp_ident, scope_id, pos), pos)
	args := []ast.ExprId{cap: 1, @allocator: code_ast.allocator}
	args << addr_of
	call := ast_method_call(code_ast, arr_ident, w.c_builtin_array_method_push, args, scope_id, pos)
	args.free()
	return ast_expr_stmt(code_ast, call, pos)
}

// desugar_array_index_assign desugars `arr[i] = val`, `a[i][j] = val` into `array.__set` calls,
// returning `true` if it consumed the assignment. It returns `false` if the target is not a
// dynamic array.
fn (c &Cat) desugar_array_index_assign(code_ast &ast.Ast, out []ast.StmtId, expr ast.Expr) bool {
	left_expr := code_ast.expr(expr.data.infix.left)
	if left_expr.kind != .index {
		return false
	}
	target := code_ast.expr(left_expr.data.index.left)
	if target.kind == .ident {
		var_tid := c.facts.find_var(target.data.ident.value, target.data.ident.scope_id)
		if var_tid <= 0 {
			return false
		}
		resolved := c.facts.resolve_type(var_tid, target.data.ident.scope_id, alias: true)
		if c.types_reg.kind_of(resolved) != .array {
			return false
		}
		// TODO: Not sure this is needed, are we future proofing???
		// Type check it before desugar to make sure the error points at the original assignment
		pre_errors := code_ast.errors.len
		c.check_array_index_assign(code_ast, expr)
		if code_ast.errors.len > pre_errors {
			return false
		}
		scope_id := target.data.ident.scope_id
		pos := expr.data.infix.operator.pos
		tmp_ident := c.facts.intern('${c_tmp_arr_set_prefix}${c.temp_id(code_ast)}'@(c.allocator))
		out << c.make_array_elem_temp_decl(code_ast, tmp_ident, expr.data.infix.right, target.data.ident.value, scope_id, pos)
		out << c.make_array_set_stmt(code_ast, target.data.ident.value, left_expr.data.index.right, tmp_ident, scope_id, pos)
		return true
	}
	if target.kind != .index && target.kind != .member {
		return false
	}
	// Index assignment like `a[i][j] = val` or `obj.field[i] = val`
	scope_id := code_ast.scope_id
	recv_type := c.infer.infer_type_from_expr(code_ast, scope_id, left_expr.data.index.left) or {
		return false
	}
	resolved := c.facts.resolve_type(recv_type, scope_id, alias: true)
	if c.types_reg.kind_of(resolved) != .array {
		return false
	}
	pos := expr.data.infix.operator.pos
	recv_ident := c.facts.intern('${c_tmp_arr_recv_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	out << ast_decl(code_ast, recv_ident, left_expr.data.index.left, scope_id, pos)
	c.upsert_var(scope_id, recv_ident, resolved) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}
	tmp_ident := c.facts.intern('${c_tmp_arr_set_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	out << c.make_array_elem_temp_decl(code_ast, tmp_ident, expr.data.infix.right, recv_ident, scope_id, pos)
	out << c.make_array_set_stmt(code_ast, recv_ident, left_expr.data.index.right, tmp_ident, scope_id, pos)
	return true
}

// make_array_set_stmt generates `arr.__set(i, &tmp_ident)`.
fn (c &Cat) make_array_set_stmt(code_ast &ast.Ast, arr_ident string, index_expr ast.ExprId, tmp_ident string, scope_id string, pos w.Pos) ast.StmtId {
	c.register_array_elem_temp(tmp_ident, arr_ident, scope_id)
	addr_of := ast_addr_of(code_ast, ast_ident(code_ast, tmp_ident, scope_id, pos), pos)
	args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
	args << index_expr
	args << addr_of
	call := ast_method_call(code_ast, arr_ident, w.c_builtin_array_method_set, args, scope_id, pos)
	args.free()
	return ast_expr_stmt(code_ast, call, pos)
}

// make_for_in_array_stmts desugars `for [key,] val in <expr> { body }` into:
// ```
//   __for_arr_N := <iterable>
//   __for_len_N := __for_arr_N.len
//   for <idx> in 0..__for_len_N { val := __for_arr_N[<idx>]; body }
// ```
// where <idx> is the user's key_ident if provided (and not `_`), otherwise a
// generated name. `_` in either position means "don't bind".
fn (c &Cat) make_for_in_array_stmts(code_ast &ast.Ast, out []ast.StmtId, stmt ast.Stmt, elem_size int) {
	scope_id := code_ast.scope_id
	pos := stmt.pos

	// Handle `for x in [1,2,3]`
	c.extract_array_inits_from_expr(code_ast, out, stmt.data.for.cond, scope_id, elem_size)

	// Try to determine the iterable's type
	elem_type := c.types_reg.tid_unknown()
	arr_tid :types.TypeId= 0
	iter_refs := 0
	cond_expr := code_ast.expr(stmt.data.for.cond)
	inferred := c.infer.infer_type_from_expr(code_ast, scope_id, stmt.data.for.cond) or { 0 }
	if inferred > 0 {
		resolved := c.facts.resolve_type(inferred, scope_id, ptr: false, alias: true, nested: true)
		rec := c.types_reg.get(resolved)
		if rec.kind == .fixed_array {
			elem_type = rec.data.fa.value_type
			if rec.data.fa.len >= 0 {
				arr_tid = resolved
				iter_refs = rec.refs
			}
		} else if rec.kind == .array {
			elem_type = rec.data.wrap.value_type
			arr_tid = resolved
			iter_refs = rec.refs
		} else if rec.kind == .string_type {
			elem_type = c.types_reg.add_primitive(.u8)
			arr_tid = resolved
			iter_refs = rec.refs
		}
	}
	if cond_expr.kind == .ident {
		var_tid := c.facts.find_var(cond_expr.data.ident.value, cond_expr.data.ident.scope_id)
		if var_tid > 0 {
			resolved := c.facts.resolve_type(var_tid, cond_expr.data.ident.scope_id, ptr: false, alias: true, nested: true)
			rec := c.types_reg.get(resolved)
			if rec.kind == .fixed_array {
				// A variadic parameter is declared as a fixed array *without* a length
				elem_type = rec.data.fa.value_type
				if rec.data.fa.len >= 0 {
					arr_tid = resolved
					iter_refs = rec.refs
				}
			} else if rec.kind == .array {
				elem_type = rec.data.wrap.value_type
				arr_tid = resolved
				iter_refs = rec.refs
			} else if rec.kind == .string_type {
				elem_type = c.types_reg.add_primitive(.u8)
				arr_tid = resolved
				iter_refs = rec.refs
			}
		}
	}
	if arr_tid == 0 || c.types_reg.kind_of(arr_tid) == .array {
		arr_tid = c.types_reg.add_array(elem_type)
	}
	if iter_refs > 0 {
		// Hidden local contain dereferenced value
		arr_tid = c.types_reg.with_refs(arr_tid, 0)
	}

	// __for_arr_N := <iterable>
	arr_tmp := c.facts.intern('${c_tmp_for_arr_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	iter_expr := stmt.data.for.cond
	for _ in 0..iter_refs {
		iter_expr = ast_value_deref(code_ast, iter_expr, pos)
	}
	out << ast_decl_typed(code_ast, arr_tmp, iter_expr, arr_tid, scope_id, pos)
	c.upsert_var(scope_id, arr_tmp, arr_tid) or { c.error_type(code_ast, err.msg(), pos: pos) }

	// __for_len_N := __for_arr_N.len
	len_tmp := c.facts.intern('${c_tmp_for_len_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	arr_ident_for_len := ast_ident(code_ast, arr_tmp, scope_id, pos)
	len_access := ast_member(code_ast, arr_ident_for_len, w.c_array_len_field, scope_id, pos)
	if c.types_reg.kind_of(arr_tid) == .string_type {
		// `string.len` is `u32`, index is `int`
		len_access = ast_cast(code_ast, c.types_reg.add_primitive(.int), len_access, pos)
	}
	out << ast_decl_typed(code_ast, len_tmp, len_access, c.types_reg.add_primitive(.int), scope_id, pos)
	c.upsert_var(scope_id, len_tmp, c.types_reg.add_primitive(.int)) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}

	// index ident: `<key>`, unless '' or `_` (ignore)
	is_generated_idx := stmt.data.for.key_ident == '' || stmt.data.for.key_ident == w.c_ignore_ident
	idx_ident := if is_generated_idx {
		gen := c.facts.intern('${c_tmp_for_idx_prefix}${c.temp_id(code_ast)}'@(c.allocator))
		gen
	} else {
		stmt.data.for.key_ident
	}

	// new body: prepend `val := __for_arr_N[idx_ident]` unless ignored
	skip_val := stmt.data.for.ident == w.c_ignore_ident || stmt.data.for.ident == ''
	original_body := []ast.StmtId{@allocator: code_ast.allocator}
	body_stmt := code_ast.stmt(stmt.data.for.stmt_body)
	// NOTE: the host declares the loop variable in `code_ast.scope_id`; the port's parser
	// registers it in the body block's own scope, so the desugar keeps that scope
	body_scope_id := scope_id
	body_scoped := false
	if body_stmt.kind == .block {
		append_stmts(original_body, body_stmt.data.block.body)
		body_scope_id = body_stmt.data.block.scope_id
		body_scoped = body_stmt.data.block.is_scoped
	} else {
		original_body << stmt.data.for.stmt_body
	}
	rewritten_body := c.rewrite_array_stmts(code_ast, original_body, elem_size)
	original_body.free()

	new_body_stmts := []ast.StmtId{cap: rewritten_body.len + 1, @allocator: code_ast.allocator}
	if !skip_val {
		val_arr_ident := ast_ident(code_ast, arr_tmp, body_scope_id, pos)
		val_idx_ident := ast_ident(code_ast, idx_ident, body_scope_id, pos)
		idx_expr := ast_index(code_ast, val_arr_ident, val_idx_ident, pos)
		new_body_stmts << ast_decl_typed(code_ast, stmt.data.for.ident, idx_expr, elem_type, body_scope_id, pos)
	}
	append_stmts(new_body_stmts, rewritten_body)
	rewritten_body.free()

	new_block := code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: body_scoped
				scope_id:  body_scope_id
				body:      new_body_stmts
			}
		}
	})

	zero := ast_literal(code_ast, .integer, '0', pos)
	out << code_ast.make_stmt(ast.Stmt{
		kind: .for_stmt
		pos:  pos
		data: ast.StmtData{
			for: ast.ForData{
				cond:      zero
				incr:      ast_ident(code_ast, len_tmp, scope_id, pos)
				stmt_body: new_block
				style:     .for_in_range
				ident:     idx_ident
				label:     stmt.data.for.label
			}
		}
	})
}

// rewrite_heap_struct_inits desugars every child `&Type{...}` of a statement.
// NOTE: the host re-runs `fill_union_or_struct_init_defaults` if the desugar injected an
// `Allocator{}` init here; the port's backends fill an init's declared field defaults
// themselves (`emit_zero_value` / `fill_struct_init_defaults_cb`), so there is nothing to
// re-run.
fn (c &Cat) rewrite_heap_struct_inits(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_heap_struct_inits took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	body := code_ast.body
	code_ast.body = c.rewrite_heap_struct_stmts(code_ast, body)
	body.free()
}

// rewrite_heap_struct_stmts desugars `p := &Type{...}` into `__heap_N := &Type(__heap_alloc(SIZE)); *__heap_N = Type{...}; p := __heap_N`.
// NOTE: the host rewrites `body` in place; the port returns the new statement list, as its
// other rewrites do.
fn (c &Cat) rewrite_heap_struct_stmts(code_ast &ast.Ast, body []ast.StmtId) []ast.StmtId {
	new_body := []ast.StmtId{cap: body.len, @allocator: code_ast.allocator}
	for _, stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		if stmt.kind == .decl {
			c.try_rewrite_heap_decl(code_ast, new_body, stmt_id, stmt)
			continue
		}
		if stmt.kind == .for_stmt {
			c.rewrite_heap_in_branch(code_ast, stmt.data.for.stmt_body)
			new_body << stmt_id
			continue
		}
		if stmt.kind == .block {
			nested := stmt.data.block.body
			rewritten := c.rewrite_heap_struct_stmts(code_ast, nested)
			code_ast.set_stmt(stmt_id, ast.Stmt{
				kind: .block
				pos:  stmt.pos
				data: ast.StmtData{
					block: ast.BlockData{
						is_scoped: stmt.data.block.is_scoped
						scope_id:  stmt.data.block.scope_id
						body:      rewritten
					}
				}
			})
			new_body << stmt_id
			continue
		}
		if stmt.kind == .context_push || stmt.kind == .defer_stmt {
			c.rewrite_heap_in_branch(code_ast, stmt.data.defer.stmt_body)
			new_body << stmt_id
			continue
		}
		if stmt.kind == .expr_stmt {
			expr := code_ast.expr(stmt.data.es.expr)
			if expr.kind == .if_expr {
				c.rewrite_heap_in_if_expr(code_ast, expr)
				new_body << stmt_id
				continue
			}
			if expr.kind == .assign {
				c.try_rewrite_heap_assign(code_ast, new_body, stmt_id, stmt, expr)
				continue
			}
			new_body << stmt_id
			continue
		}
		if stmt.kind == .return_stmt {
			c.try_rewrite_heap_return(code_ast, new_body, stmt_id, stmt)
			continue
		}
		new_body << stmt_id
	}
	return new_body
}

fn (c &Cat) rewrite_heap_in_branch(code_ast &ast.Ast, branch_stmt_id ast.StmtId) {
	if branch_stmt_id == ast.c_nothing {
		return
	}
	single := []ast.StmtId{cap: 1, @allocator: code_ast.allocator}
	single << branch_stmt_id
	// the branch is a block statement, rewritten in place, so the result is thrown away
	rewritten := c.rewrite_heap_struct_stmts(code_ast, single)
	single.free()
	rewritten.free()
}

// rewrite_heap_in_if_expr recurses into the branches of an `if/else if/else` expression.
fn (c &Cat) rewrite_heap_in_if_expr(code_ast &ast.Ast, expr ast.Expr) {
	branches := []ast.StmtId{cap: 2 + expr.data.if.elseif.len, @allocator: code_ast.allocator}
	if expr.data.if.body != ast.c_nothing {
		branches << expr.data.if.body
	}
	for _, ei in expr.data.if.elseif {
		if ei.body != ast.c_nothing {
			branches << ei.body
		}
	}
	if expr.data.if.else_id != ast.c_nothing {
		branches << expr.data.if.else_id
	}
	rewritten := c.rewrite_heap_struct_stmts(code_ast, branches)
	branches.free()
	rewritten.free()
}

fn (c &Cat) try_rewrite_heap_decl(code_ast &ast.Ast, new_body []ast.StmtId, stmt_id ast.StmtId, stmt ast.Stmt) {
	if stmt.data.decl.value == ast.c_nothing {
		new_body << stmt_id
		return
	}
	expr := code_ast.expr(stmt.data.decl.value)

	if expr.kind == .fn_expr {
		if code_ast.fn_data(expr).body != ast.c_nothing {
			fn_body_stmt := code_ast.stmt(code_ast.fn_data(expr).body)
			if fn_body_stmt.kind == .block {
				saved_bootstrap := c.rewrite_state.in_allocator_bootstrap
				c.rewrite_state.in_allocator_bootstrap = code_ast.fn_data(expr).attributes.has(w.c_attr_w_allocator_bootstrap)
				fn_body := fn_body_stmt.data.block.body
				rewritten := c.rewrite_heap_struct_stmts(code_ast, fn_body)
				code_ast.set_stmt(code_ast.fn_data(expr).body, ast.Stmt{
					kind: .block
					pos:  fn_body_stmt.pos
					data: ast.StmtData{
						block: ast.BlockData{
							is_scoped: fn_body_stmt.data.block.is_scoped
							scope_id:  fn_body_stmt.data.block.scope_id
							body:      rewritten
						}
					}
				})
				c.rewrite_state.in_allocator_bootstrap = saved_bootstrap
			}
		}
		new_body << stmt_id
		return
	}

	if expr.kind == .prefix && expr.data.prefix.operator.kind == .amp {
		right := code_ast.expr(expr.data.prefix.right)
		if right.kind == .struct_init {
			// The C backend heap allocate `&T{...}` via `context` unless it is a (VM) comptime compile (... and VM needs `__heap_alloc` desugar *sigh*)
			if c.env.backend == .c && !c.rewrite_state.is_comptime_compile
				&& !w.is_primitive_type_ident(right.data.struct_ini.value) {
				new_body << stmt_id
				return
			}
			c.facts.stats.desugar.heap_init_expr--
			c.desugar_heap_init(code_ast, new_body, stmt_id, stmt, expr, right)
			return
		}
		if right.kind == .array_init && right.data.array_ini.is_fixed {
			c.desugar_heap_fixed_array_init(code_ast, new_body, stmt, expr, right)
			return
		}
	}
	new_body << stmt_id
}

// desugar_heap_fixed_array_init turns `p := &[<length expr>]<Type>{...}` into `__heap_N := [<length expr>]<Type>{...}; p := &__heap_N`.
fn (c &Cat) desugar_heap_fixed_array_init(code_ast &ast.Ast, new_body []ast.StmtId, stmt ast.Stmt, expr ast.Expr, right ast.Expr) {
	pos := stmt.pos
	scope_id := stmt.data.decl.scope_id
	tmp_ident := c.facts.intern('${c_tmp_heap_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	new_body << ast_decl_typed(code_ast, tmp_ident, expr.data.prefix.right, right.data.array_ini.tid, scope_id, pos)
	c.register_fixed_array_var(tmp_ident, scope_id, right.data.array_ini.tid)
	addr_of := ast_addr_of(code_ast, ast_ident(code_ast, tmp_ident, scope_id, pos), pos)
	new_body << ast_decl(code_ast, stmt.data.decl.ident, addr_of, scope_id, pos)
}

// try_rewrite_heap_assign desugars `var = &Type{...}`
fn (c &Cat) try_rewrite_heap_assign(code_ast &ast.Ast, new_body []ast.StmtId, stmt_id ast.StmtId, stmt ast.Stmt, expr ast.Expr) {
	if expr.data.infix.operator.kind != .assign {
		new_body << stmt_id
		return
	}
	prefix := code_ast.expr(expr.data.infix.right)
	if prefix.kind != .prefix || prefix.data.prefix.operator.kind != .amp {
		new_body << stmt_id
		return
	}
	init := code_ast.expr(prefix.data.prefix.right)
	if init.kind != .struct_init {
		new_body << stmt_id
		return
	}
	// The C backend heap allocate `&T{...}` via `context` allocator unless a comptime compile (VM needs the `__heap_alloc` desugar)
	if c.env.backend == .c && !c.rewrite_state.is_comptime_compile
		&& !w.is_primitive_type_ident(init.data.struct_ini.value) {
		new_body << stmt_id
		return
	}
	c.facts.stats.desugar.heap_init_expr--
	left_expr := code_ast.expr(expr.data.infix.left)
	if left_expr.kind != .ident {
		c.facts.stats.desugar.heap_init_expr++
		new_body << stmt_id
		return
	}

	pos := stmt.pos
	scope_id := left_expr.data.ident.scope_id
	heap := c.desugar_heap_alloc_stmts(code_ast, init.data.struct_ini.value, prefix.data.prefix.right, scope_id, pos) or {
		c.facts.stats.desugar.heap_init_expr++
		new_body << stmt_id
		return
	}
	for _, heap_stmt in heap.stmts {
		new_body << heap_stmt
	}
	heap.stmts.free()
	tmp_ident := heap.ident
	new_assign := ast_assign(code_ast, expr.data.infix.left, ast_ident(code_ast, tmp_ident, scope_id, pos), pos)
	new_body << ast_expr_stmt(code_ast, new_assign, pos)
}

struct DesugarHeapAllocStmtsRetRes {
	ident string
	stmts []ast.StmtId
}

// desugar_heap_alloc_stmts returns the temp's ident and the `__heap_N := &T(__heap_alloc(SIZE))` +
// `*__heap_N = T{...}` statements so type allocation is done by `context.@allocator`.
// NOTE: port: W has no tuples
fn (c &Cat) desugar_heap_alloc_stmts(code_ast &ast.Ast, struct_ident string, init ast.ExprId, scope_id string, pos w.Pos) ?DesugarHeapAllocStmtsRetRes {
	// `&T{}` from `mem.new` could be a primitive element type...
	is_primitive := w.is_primitive_type_ident(struct_ident)
	is_enum := false
	enum_first_value := i64(0)
	ptr_tid := c.types_reg.tid_void()
	alloc_size := bytecode.sizeof_value()
	if is_primitive {
		prim := types.prim_from_ident(struct_ident)
		if prim == types.Prim.unknown {
			return none
		}
		ptr_tid = c.types_reg.with_refs(c.types_reg.add_primitive(prim), 1)
	} else {
		type_scope := scope_id
		init_origin := code_ast.expr(init)
		if init_origin.kind == .struct_init && init_origin.data.struct_ini.origin_scope_id != '' {
			type_scope = init_origin.data.struct_ini.origin_scope_id
		}
		r := c.facts.find_object(struct_ident, type_scope)
		if !r.found() {
			return none
		}
		found_obj := c.facts.object_at(r.si, r.oi)
		if found_obj.kind != .type_obj || found_obj.tid <= 0 {
			return none
		}
		scope_def_name := c.facts.scopes[r.si].name
		resolved_tid := c.facts.resolve_type(found_obj.tid, type_scope, ptr: false, alias: true)
		resolved := c.types_reg.get(resolved_tid)
		if resolved.kind == .enum_type {
			if resolved.data.en.enum_fields.len == 0 {
				return none
			}
			is_enum = true
			enum_first_value = resolved.data.en.enum_fields[0].value
		}
		ptr_tid = c.types_reg.add_tref(scope_def_name, struct_ident, 1)
		visited := c.no_visited()
		// NOTE: port: W's `if x := <call> { }` takes an option only, not a result
		ti := c.typeinfo_from_decl_ident(code_ast, scope_def_name, struct_ident, visited) or {
			c.tinfo_new('', '', 0, 0)
		}
		if ti.size > alloc_size {
			alloc_size = ti.size
		}
		c.free_tinfo(ti)
		visited.free()
	}
	out := []ast.StmtId{@allocator: code_ast.allocator}
	tmp_ident := c.facts.intern('${c_tmp_heap_prefix}${c.temp_id(code_ast)}'@(c.allocator))
	// Hanlde semi-magic `@allocator:` init field
	user_alloc := c.take_at_allocator_field(code_ast, init)
	// NOTE: `@[w_allocator_bootstrap]` fns are W allocator machinery.
	// Currently heap inits must *not* go through `__heap_alloc`/`context.@allocator` (a stack value + `&` is used instead)
	if c.rewrite_state.in_allocator_bootstrap {
		if user_alloc != ast.c_nothing {
			c.error_type(code_ast, '`${w.c_at_allocator_key}:` is not supported in `@[${w.c_attr_w_allocator_bootstrap}]` fn heap inits'@error,
				pos: pos
			)
		}
		val_ident := c.facts.intern('${c_tmp_heap_prefix}${c.temp_id(code_ast)}'@(c.allocator))
		value_tid := c.types_reg.with_refs(ptr_tid, 0)
		out << ast_decl_typed(code_ast, val_ident, init, value_tid, scope_id, pos)
		c.upsert_var(scope_id, val_ident, value_tid) or {
			c.error_type(code_ast, err.msg(), pos: pos)
		}
		addr_of := ast_addr_of(code_ast, ast_ident(code_ast, val_ident, scope_id, pos), pos)
		out << ast_decl_typed(code_ast, tmp_ident, addr_of, ptr_tid, scope_id, pos)
		c.upsert_var(scope_id, tmp_ident, ptr_tid) or {
			c.error_type(code_ast, err.msg(), pos: pos)
		}
		return DesugarHeapAllocStmtsRetRes{
			ident: tmp_ident
			stmts: out
		}
	}
	// `__heap_alloc` need `context.@allocator` for default behavior so program needs `context`
	c.facts.code.has_context = true
	size_lit := ast_literal(code_ast, .integer, '${alloc_size}'@(code_ast.allocator), pos)

	// `__heap_alloc` takes a trailing `mem.Allocator` so here we pass the `@allocator:` value or a default `Allocator{}`...
	alloc_arg := if user_alloc != ast.c_nothing {
		user_alloc
	} else {
		code_ast.make_expr(ast.Expr{
			kind: .struct_init
			pos:  pos
			data: ast.ExprData{
				struct_ini: ast.StructInitData{
					value:           w.c_allocator_ident
					origin_scope_id: w.c_mem_scope_id
				}
			}
		})
	}
	args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
	args << size_lit
	args << alloc_arg
	box_call := ast_fn_call(code_ast, w.c_builtin_heap_alloc_fn, args, scope_id, pos)
	cast := ast_cast(code_ast, ptr_tid, box_call, pos)
	out << ast_decl_typed(code_ast, tmp_ident, cast, ptr_tid, scope_id, pos)
	c.upsert_var(scope_id, tmp_ident, ptr_tid) or {
		c.error_type(code_ast, err.msg(), pos: pos)
	}
	deref := ast_value_deref(code_ast, ast_ident(code_ast, tmp_ident, scope_id, pos), pos)
	value_tid := c.types_reg.with_refs(ptr_tid, 0)
	assign_rhs := init
	if is_primitive {
		assign_rhs = ast.type_default_value_expr(code_ast, c.types_reg, value_tid, scope_id)
	} else if is_enum {
		lit := ast_literal(code_ast, .integer, '${enum_first_value}'@(code_ast.allocator), pos)
		assign_rhs = ast_cast(code_ast, value_tid, lit, pos)
	}
	assign := ast_assign(code_ast, deref, assign_rhs, pos)
	out << ast_expr_stmt(code_ast, assign, pos)
	return DesugarHeapAllocStmtsRetRes{
		ident: tmp_ident
		stmts: out
	}
}

// take_at_allocator_field returns the `@allocator:` init field value of the init at `init_id`
// and removes the field from the init, or `ast.c_nothing` if it has none.
// NOTE: the host reads it with `ast.UnionOrStructInitExpr.at_allocator_field` and writes the
// filtered field list back with a `...expr` struct update.
fn (c &Cat) take_at_allocator_field(code_ast &ast.Ast, init_id ast.ExprId) ast.ExprId {
	init_expr := code_ast.expr(init_id)
	if init_expr.kind != .struct_init {
		return ast.c_nothing
	}
	value := ast.c_nothing
	for _, kv in init_expr.data.struct_ini.kvs {
		key := code_ast.expr(kv.key)
		if key.kind == .ident && key.data.ident.value == w.c_at_allocator_key {
			value = kv.value
		}
	}
	if value == ast.c_nothing {
		return ast.c_nothing
	}
	kept := []ast.KeyValue{cap: init_expr.data.struct_ini.kvs.len, @allocator: code_ast.allocator}
	for _, kv in init_expr.data.struct_ini.kvs {
		key := code_ast.expr(kv.key)
		if key.kind == .ident && key.data.ident.value == w.c_at_allocator_key {
			continue
		}
		kept << kv
	}
	code_ast.set_expr(init_id, ast.Expr{
		kind: .struct_init
		pos:  init_expr.pos
		data: ast.ExprData{
			struct_ini: ast.StructInitData{
				value:           init_expr.data.struct_ini.value
				origin_scope_id: init_expr.data.struct_ini.origin_scope_id
				is_union:        init_expr.data.struct_ini.is_union
				kvs:             kept
				poly_args:       init_expr.data.struct_ini.poly_args
			}
		}
	})
	return value
}

// try_rewrite_heap_return desugars `return &T{...}` into `__heap_N := &T{...}; return __heap_N`
// TODO: should this even be allowed in W? We do not allow &T{} as arguments?
fn (c &Cat) try_rewrite_heap_return(code_ast &ast.Ast, new_body []ast.StmtId, stmt_id ast.StmtId, stmt ast.Stmt) {
	if stmt.data.es.expr == ast.c_nothing {
		new_body << stmt_id
		return
	}
	prefix := code_ast.expr(stmt.data.es.expr)
	if prefix.kind != .prefix || prefix.data.prefix.operator.kind != .amp {
		new_body << stmt_id
		return
	}
	init := code_ast.expr(prefix.data.prefix.right)
	if init.kind != .struct_init {
		new_body << stmt_id
		return
	}
	// The C backend heap allocate `&T{...}` via `context` allocator unless a comptime compile (VM needs the `__heap_alloc` desugar)
	if c.env.backend == .c && !c.rewrite_state.is_comptime_compile
		&& !w.is_primitive_type_ident(init.data.struct_ini.value) {
		new_body << stmt_id
		return
	}
	c.facts.stats.desugar.heap_init_expr--
	pos := stmt.pos
	scope_id := init.data.struct_ini.origin_scope_id
	heap := c.desugar_heap_alloc_stmts(code_ast, init.data.struct_ini.value, prefix.data.prefix.right, scope_id, pos) or {
		c.facts.stats.desugar.heap_init_expr++
		new_body << stmt_id
		return
	}
	for _, heap_stmt in heap.stmts {
		new_body << heap_stmt
	}
	heap.stmts.free()
	tmp_ident := heap.ident
	code_ast.set_stmt(stmt_id, ast.Stmt{
		kind: .return_stmt
		pos:  stmt.pos
		data: ast.StmtData{
			es: ast.ExprStmtData{
				expr: ast_ident(code_ast, tmp_ident, scope_id, pos)
			}
		}
	})
	new_body << stmt_id
}

// desugar_heap_init turns `p := &T{...}` into `__heap_N := &T(__heap_alloc(SIZE)); *__heap_N = T{...}; p := __heap_N`.
fn (c &Cat) desugar_heap_init(code_ast &ast.Ast, new_body []ast.StmtId, stmt_id ast.StmtId, stmt ast.Stmt, expr ast.Expr, right ast.Expr) {
	pos := stmt.pos
	scope_id := stmt.data.decl.scope_id
	heap := c.desugar_heap_alloc_stmts(code_ast, right.data.struct_ini.value, expr.data.prefix.right, scope_id, pos) or {
		c.facts.stats.desugar.heap_init_expr++
		new_body << stmt_id
		return
	}
	for _, heap_stmt in heap.stmts {
		new_body << heap_stmt
	}
	heap.stmts.free()
	tmp_ident := heap.ident
	new_body << ast_decl(code_ast, stmt.data.decl.ident, ast_ident(code_ast, tmp_ident, scope_id, pos), scope_id, pos)
}

// rewrite_ast_passes runs a full, ordered, sequence of rewrite passes on `code_ast`.
fn (c &Cat) rewrite_ast_passes(code_ast &ast.Ast) {
	saved_in_passes := c.rewrite_state.in_passes
	c.rewrite_state.in_passes = true
	defer {
		c.rewrite_state.in_passes = saved_in_passes
	}

	// OPTIMIZE: it must be possible to join some of these passes so only one loop is needed...
	c.rewrite_index_or_exprs(code_ast)
	c.rewrite_fixed_array_indexes(code_ast)
	c.rewrite_in_array_exprs(code_ast)
	c.rewrite_enum_value_exprs(code_ast)
	c.rewrite_alias_calls(code_ast)
	c.rewrite_option_result_returns(code_ast)
	c.rewrite_defer_stmts(code_ast)
	c.rewrite_heap_init_allocators(code_ast)
	c.rewrite_array_exprs(code_ast)
	c.rewrite_map_exprs(code_ast)
	c.rewrite_heap_struct_inits(code_ast)
	c.rewrite_method_receivers(code_ast)
	c.rewrite_string_inter(code_ast)
	c.rewrite_print_calls(code_ast)
}

// rewrite rewrites the program AST in various ways that makes the program, hopefully, more reliable.
fn (c &Cat) rewrite(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}

	// Modules are finalized (during comptime) before builtin and (sibling) modules are merged
	for mk, _ in c.facts.modules {
		if c.module_ast(mk).body.len == 0 {
			continue
		}
		key := c.module_stats_key(mk)
		if key in c.facts.ast_stats {
			mod_stats := c.facts.ast_stats[key]
			if mod_stats.rewrites > u16(0) && mod_stats.pending_rewrite() == u16(0) {
				// module AST fully rewritten, no rewrite iterations needed
				continue
			}
		}
		saved_stats := c.module_stats_push(mk)
		mod_ast := c.module_ast(mk)
		c.resolve_builtin_types(mod_ast)
		c.rewrite_ast_passes(mod_ast)
		{
			// TODO: this should be fixed: for a program AST the checker stage reports these, module ASTs are currently not checked after rewrites so shit is reported here for now...
			c.check_leftover_in_exprs(mod_ast)
			c.check_leftover_index_or_exprs(mod_ast)
		}
		c.facts.stats.rewrites++
		c.move_module_errors(mod_ast, code_ast)
		c.module_stats_pop(mk, saved_stats)
	}
	c.rewrite_ast_passes(code_ast)
	c.facts.stats.rewrites++

	if !c.facts.code.has_fn_main {
		c.facts.access_table.free_tables()
		c.facts.access_table = #[string]&facts.AccessTable{@allocator: c.facts.allocator}
		c.const_keys.clear()
		c.resolve_access(code_ast)

		// TODO: Again... does this need to be done for each AST passing through here? Probably not? Try moving it to it's own configurable rewrite step
		for mk, _ in c.facts.modules {
			if c.facts.modules[mk].alias_name == '' {
				continue
			}
			if c.module_ast(mk).body.len == 0 {
				continue
			}
			mod_ast := c.module_ast(mk)
			c.resolve_access(mod_ast)
			c.move_module_errors(mod_ast, code_ast)
		}
	}

	// NOTE: Skip calling `facts.calls()` when the AST has errors.
	// E.g. on an invalid AST type resolution can be incomplete and thus trigger "missing type" panics inside `facts.calls()`.
	// The panics are an important way to discover type related problems
	call_s := if code_ast.has_errors() || c.facts.code.has_fn_main {
		#[string]facts.Usage{@allocator: c.allocator}
	} else {
		c.facts.calls()
	}
	defer {
		call_s.free()
	}

	// TODO: these are important sanity checks to have, but expensive... DO NOT REMOVE
	for k, _ in call_s {
		for mk, _ in c.facts.modules {
			mod_name := c.module_stats_key(mk)
			// Check for doubled module segments like "mod.mod." or "mod.mod" at end of key.
			// Use ".mod.mod." with surrounding dots to avoid false positives on identifiers
			// that happen to start with the module name (e.g. "mem.memcpy" matching "mem.mem").
			doubled := '.${mod_name}.${mod_name}'
			doubled_dot := '${doubled}.'
			assert !k.contains(doubled_dot) && !k.ends_with(doubled)
			context.@allocator.free(doubled.str)
			context.@allocator.free(doubled_dot.str)
		}
	}

	// Inject builtin module's non-foreign functions (e.g. panic)
	// so the runtime compiler sees them as globals.
	builtin_stmts := []ast.StmtId{@allocator: code_ast.allocator}
	defer {
		builtin_stmts.free()
	}
	if builtin_ast := c.facts.module_of(w.c_builtin_ident) {
		// Merge builtin pools into code_ast (properly offsets all IDs)
		merged_bi_body := code_ast.merge(builtin_ast)
		for _, merged_bi_id in merged_bi_body {
			bi_stmt := code_ast.stmt(merged_bi_id)
			if bi_stmt.kind == .decl {
				bi_value := code_ast.expr(bi_stmt.data.decl.value)
				if bi_value.kind == .fn_expr {
					if code_ast.fn_data(bi_value).foreign_lib == '' {
						builtin_stmts << merged_bi_id
					}
				} else {
					builtin_stmts << merged_bi_id
				}
			} else {
				builtin_stmts << merged_bi_id
			}
		}
		merged_bi_body.free()
	}

	nopos := w.Pos{}
	if c.facts.code.has_fn_main {
		// program mode (has `fn main()`)

		program_stmts := code_ast.body
		code_ast.body = []ast.StmtId{cap: builtin_stmts.len + program_stmts.len + 4, @allocator: code_ast.allocator}
		for _, bi_stmt_id in builtin_stmts {
			code_ast.body << bi_stmt_id
		}
		code_ast.body << c.make_mark_stmt(code_ast, .builtin_end)
		if c.facts.code.has_context {
			code_ast.body << c.make_context_init_stmt(code_ast, code_ast.scope_id)
			code_ast.body << c.make_mark_stmt(code_ast, .context_init_end)
		}
		for _, stmt_id in program_stmts {
			code_ast.body << stmt_id
		}
		program_stmts.free()

		code_ast.body << ast_expr_stmt(code_ast, ast_call(code_ast, ast_ident(code_ast, w.c_main_fn_ident, w.c_main_fn_scope, nopos), []ast.ExprId{@allocator: code_ast.allocator}, w.c_main_fn_scope, nopos), nopos)
		c.facts.update_usage(w.c_main_fn_scope, w.c_main_fn_scope_id, facts.Usage{
			references: 1
			rt_calls:   1
		})

		// Free the default `context.temp_allocator`/`context.error_allocator` arenas when the program returns.
		if c.facts.code.has_context {
			c.emit_free_lazy_arena(code_ast, w.c_temp_allocator_field)
			c.emit_free_lazy_arena(code_ast, w.c_error_allocator_field)
		}
	} else {
		// script mode (has no `fn main()`)

		// TODO:script mode special-cases litter the entire code-base. It sucks, but UX will suffer...

		// Remove unused method decls from body. Preserve original statement order.
		script_body := []ast.StmtId{cap: code_ast.body.len, @allocator: code_ast.allocator}
		defer {
			script_body.free()
		}
		for _, stmt_id in code_ast.body {
			stmt := code_ast.stmt(stmt_id)
			if stmt.kind == .decl {
				fn_expr := code_ast.expr(stmt.data.decl.value)
				if fn_expr.kind == .fn_expr {
					if code_ast.fn_data(fn_expr).is_method {
						ssk := ast.fn_scope_id(c.types_reg, code_ast.fn_data(fn_expr))
						if ssk in call_s {
							usage := call_s[ssk]
							if usage.rt_calls > 0 || usage.references > 0 {
								script_body << stmt_id
								continue
							}
						}
						code_ast.delete_stmt(code_ast.fn_data(fn_expr).body)
						continue
					}
				}
			}
			script_body << stmt_id
		}

		// Determine which builtin functions are used
		needed_bi_idents := #[string]bool{@allocator: c.allocator}

		bi_fn_by_ident := #[string][]string{@allocator: c.allocator}
		defer {
			needed_bi_idents.free()
			for _, ssks in bi_fn_by_ident {
				ssks.free()
			}
			bi_fn_by_ident.free()
		}
		for _, bi_stmt_id in builtin_stmts {
			bi_stmt := code_ast.stmt(bi_stmt_id)
			if bi_stmt.kind == .decl {
				bi_fn := code_ast.expr(bi_stmt.data.decl.value)
				if bi_fn.kind == .fn_expr {
					ssk := ast.fn_scope_id(c.types_reg, code_ast.fn_data(bi_fn))
					if bi_stmt.data.decl.ident !in bi_fn_by_ident {
						bi_fn_by_ident[bi_stmt.data.decl.ident] = []string{@allocator: c.allocator}
					}
					bi_fn_by_ident[bi_stmt.data.decl.ident] << ssk
					if ssk in call_s {
						usage := call_s[ssk]
						if usage.rt_calls > 0 || usage.references > 0 {
							needed_bi_idents[bi_stmt.data.decl.ident] = true
						}
					}
				}
			}
		}

		// Scan expressions for references to builtins from included scopes
		for {
			included_scopes := []string{@allocator: c.allocator}
			for ident, _ in needed_bi_idents {
				ssks := bi_fn_by_ident[ident] or { continue }
				for _, ssk in ssks {
					included_scopes << ssk
				}
			}
			for _, sb_id in script_body {
				sb_stmt := code_ast.stmt(sb_id)
				if sb_stmt.kind == .decl {
					sb_fn := code_ast.expr(sb_stmt.data.decl.value)
					if sb_fn.kind == .fn_expr {
						included_scopes << ast.fn_scope_id(c.types_reg, code_ast.fn_data(sb_fn))
					}
				}
			}
			scope_prefixes := []string{cap: included_scopes.len, @allocator: c.allocator}
			for _, inc_scope in included_scopes {
				scope_prefixes << '${inc_scope}.'
			}
			added := false
			for i := 1; i < code_ast.exprs.len; i++ {
				e := code_ast.exprs[i]
				if e.kind != .ident && e.kind != .member {
					continue
				}
				ref_ident := e.data.ident.value
				ref_scope := e.data.ident.scope_id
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
			for _, sp in scope_prefixes {
				context.@allocator.free(sp.str)
			}
			scope_prefixes.free()
			included_scopes.free()
			if !added {
				break
			}
		}

		// Assemble needed builtins, then context init, then script body.
		code_ast.body.clear()
		for _, bi_stmt_id in builtin_stmts {
			bi_stmt := code_ast.stmt(bi_stmt_id)
			if bi_stmt.kind == .decl {
				if code_ast.expr(bi_stmt.data.decl.value).kind == .fn_expr {
					if bi_stmt.data.decl.ident !in needed_bi_idents {
						code_ast.delete_stmt(bi_stmt_id)
						continue
					}
				}
			}
			code_ast.body << bi_stmt_id
		}

		code_ast.body << c.make_mark_stmt(code_ast, .builtin_end)

		if c.facts.code.has_context {
			code_ast.body << c.make_context_init_stmt(code_ast, code_ast.scope_id)
			code_ast.body << c.make_mark_stmt(code_ast, .context_init_end)
		}
		for _, stmt_id in script_body {
			code_ast.body << stmt_id
		}
	}
}

// make_mark_stmt returns a new `MarkStmt` of `kind`.
// NOTE: port: the host builds the `ast.MarkStmt{kind: ...}` in place
fn (c &Cat) make_mark_stmt(code_ast &ast.Ast, kind ast.MarkKind) ast.StmtId {
	return code_ast.make_stmt(ast.Stmt{
		kind: .mark
		data: ast.StmtData{
			mark: ast.StmtMarkData{
				mark_kind: kind
			}
		}
	})
}

// TODO: make genralized way for the CAT generate `AST` nodes from code snippets? I.e. spin up a lexer and parser
// with separate facts? Maybe put in a cat/gen.v file?

// emit_free_lazy_arena appends `mem.__free_lazy_arena(context.<field>)`.
fn (c &Cat) emit_free_lazy_arena(code_ast &ast.Ast, field string) {
	nopos := w.Pos{}
	mem_ref := ast_ident(code_ast, w.c_mem_module, code_ast.scope_id, nopos)
	callee := ast_member(code_ast, mem_ref, '__free_lazy_arena', code_ast.scope_id, nopos)
	arg := ast_member(code_ast, code_ast.make_expr(ast.Expr{
		kind: .context_expr
	}), field, code_ast.scope_id, nopos)
	args := []ast.ExprId{cap: 1, @allocator: code_ast.allocator}
	args << arg
	code_ast.body << ast_expr_stmt(code_ast, ast_call(code_ast, callee, args, code_ast.scope_id, nopos), nopos)
	c.facts.update_usage(w.c_mem_scope_id, '${w.c_mem_scope_id}.__free_lazy_arena'@comptime, facts.Usage{
		references: 1
		rt_calls:   1
	})
}

// make_context_init_stmt generates `context = context{...}` with every field of `struct context` populated.
fn (c &Cat) make_context_init_stmt(code_ast &ast.Ast, scope_id string) ast.StmtId {
	type_tid := c.facts.find_type(w.c_builtin_context_ident, w.c_global_ident)
	ctx_decl_fields := #[string]ast.ExprId{@allocator: c.allocator}
	defer {
		ctx_decl_fields.free()
	}

	for _, stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		if stmt.kind == .struct_decl && code_ast.struct_decl_data(stmt).ident == w.c_builtin_context_ident {
			for _, sf in code_ast.struct_decl_data(stmt).struct_fields {
				ctx_decl_fields[sf.ident] = sf.default_id
			}
			break
		}
	}
	fields := []ast.KeyValue{@allocator: code_ast.allocator}
	ctx_struct := if type_tid > 0 {
		c.facts.resolve_type(type_tid, scope_id, ptr: false, alias: true)
	} else {
		0
	}
	ctx_origin_scope_id := if ctx_struct > 0 && c.types_reg.kind_of(ctx_struct) == .struct_type {
		c.types_reg.get(ctx_struct).data.st.scope_id
	} else {
		scope_id
	}
	if ctx_struct > 0 && c.types_reg.kind_of(ctx_struct) == .struct_type {
		for _, field in c.types_reg.get(ctx_struct).data.st.fields {
			default_id := if field.ident in ctx_decl_fields { ctx_decl_fields[field.ident] } else { ast.c_nothing }
			value_id := if default_id != ast.c_nothing {
				default_id
			} else {
				c.make_type_default_expr(code_ast, field.tid, ctx_origin_scope_id)
			}
			fields << ast.KeyValue{
				key:   ast_ident(code_ast, field.ident, scope_id, w.Pos{})
				value: value_id
			}
		}
	}
	right := code_ast.make_expr(ast.Expr{
		kind: .struct_init
		data: ast.ExprData{
			struct_ini: ast.StructInitData{
				value:           w.c_builtin_context_ident
				kvs:             fields
				origin_scope_id: ctx_origin_scope_id
			}
		}
	})
	left := code_ast.make_expr(ast.Expr{
		kind: .context_expr
	})
	return ast_expr_stmt(code_ast, ast_assign(code_ast, left, right, w.Pos{}), w.Pos{})
}

// rewrite_heap_init_allocators rewrites array and map inits in fields of `&T{..., @allocator: a}` init.
// So inits allocate via `a` (`[1, 2]` in `&T{items: [1, 2], @allocator: a}`).
fn (c &Cat) rewrite_heap_init_allocators(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_heap_init_allocators took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .struct_init {
			continue
		}
		kv := code_ast.at_allocator_field(expr) or { continue }
		for _, field in expr.data.struct_ini.kvs {
			if field.key != kv.key {
				c.rewrite_init_allocators_in_expr(code_ast, field.value, kv.value)
			}
		}
	}
}

// rewrite_init_allocators_in_expr rewrites every array and map init in `id` ,that does not have an `@allocator:`,
// to have one - including any nested inits.
fn (c &Cat) rewrite_init_allocators_in_expr(code_ast &ast.Ast, id ast.ExprId, alloc ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(id)
	if expr.kind == .array_init {
		own := expr.data.array_ini.alloc_id
		if !expr.data.array_ini.is_fixed && own == ast.c_nothing {
			own = code_ast.copy_expr_from(code_ast, alloc)
			updated := expr
			updated.data.array_ini.alloc_id = own
			code_ast.set_expr(id, updated)
		}
		if own == ast.c_nothing {
			own = alloc
		}
		c.rewrite_init_allocators_in_expr(code_ast, expr.data.array_ini.init_id, own)
		for _, elem in expr.data.array_ini.exprs {
			c.rewrite_init_allocators_in_expr(code_ast, elem, own)
		}
	} else if expr.kind == .map_init {
		own := expr.data.map_ini.alloc_id
		if own == ast.c_nothing {
			own = code_ast.copy_expr_from(code_ast, alloc)
			updated := expr
			updated.data.map_ini.alloc_id = own
			code_ast.set_expr(id, updated)
		}
		for _, kv in expr.data.map_ini.kvs {
			c.rewrite_init_allocators_in_expr(code_ast, kv.key, own)
			c.rewrite_init_allocators_in_expr(code_ast, kv.value, own)
		}
	} else if expr.kind == .struct_init {
		// a `&T{...}` init with an `@allocator:` of its own is handled by `rewrite_heap_init_allocators`
		if _ := code_ast.at_allocator_field(expr) {
			return
		}
		for _, field in expr.data.struct_ini.kvs {
			c.rewrite_init_allocators_in_expr(code_ast, field.value, alloc)
		}
	} else if expr.kind == .group {
		c.rewrite_init_allocators_in_expr(code_ast, expr.data.group.left, alloc)
	}
}

fn (c &Cat) has_init_without_allocator(code_ast &ast.Ast, id ast.ExprId) bool {
	if id == ast.c_nothing {
		return false
	}
	expr := code_ast.expr(id)
	if expr.kind == .array_init {
		if !expr.data.array_ini.is_fixed && expr.data.array_ini.alloc_id == ast.c_nothing {
			return true
		}
		if c.has_init_without_allocator(code_ast, expr.data.array_ini.init_id) {
			return true
		}
		for _, elem in expr.data.array_ini.exprs {
			if c.has_init_without_allocator(code_ast, elem) {
				return true
			}
		}
		return false
	}
	if expr.kind == .map_init {
		if expr.data.map_ini.alloc_id == ast.c_nothing {
			return true
		}
		for _, kv in expr.data.map_ini.kvs {
			if c.has_init_without_allocator(code_ast, kv.key) || c.has_init_without_allocator(code_ast, kv.value) {
				return true
			}
		}
		return false
	}
	if expr.kind == .struct_init {
		if _ := code_ast.at_allocator_field(expr) {
			return false
		}
		for _, field in expr.data.struct_ini.kvs {
			if c.has_init_without_allocator(code_ast, field.value) {
				return true
			}
		}
		return false
	}
	if expr.kind == .group {
		return c.has_init_without_allocator(code_ast, expr.data.group.left)
	}
	return false
}

// make_type_default_expr returns the default value expression of type `tid` in `scope_id`.
fn (c &Cat) make_type_default_expr(code_ast &ast.Ast, tid types.TypeId, scope_id string) ast.ExprId {
	if c.types_reg.is_ref(tid) {
		return code_ast.make_expr(ast.Expr{
			kind: .nil_lit
		})
	}
	resolved := c.facts.resolve_type(tid, scope_id, ptr: false, alias: true)
	drec := c.types_reg.get(resolved)
	if drec.kind == .deferred {
		named := drec.data.named
		if named.poly_args.len > 0 {
			// unbaked polymorphic instance?
			lookup := if named.scope_id != '' { named.scope_id } else { scope_id }
			if fqi := c.bake_find_poly_type(named.ident, lookup) {
				pt := c.decls.poly_types[fqi]
				if pt.is_enum {
					c.error_type(code_ast, 'cannot build a default value for the polymorphic enum instance `${named.ident}`, give the field an explicit default value (`= .<variant>`)'@error,
						pos: pt.src.stmt(pt.decl_id).pos
					)
					return code_ast.make_expr(ast.Expr{
						kind: .nil_lit
					})
				}
				return code_ast.make_expr(ast.Expr{
					kind: .struct_init
					data: ast.ExprData{
						struct_ini: ast.StructInitData{
							value:           named.ident
							is_union:        pt.is_union
							origin_scope_id: lookup
							poly_args:       named.poly_args.clone(code_ast.allocator)
						}
					}
				})
			}
		}
		r := c.infer.resolve_type(resolved, scope_id)
		if c.types_reg.kind_of(r) != .deferred {
			return c.make_type_default_expr(code_ast, r, scope_id)
		}
	}
	rec := c.types_reg.get(resolved)
	origin_scope_id := if rec.kind == .struct_type || rec.kind == .union_type {
		if rec.data.st.scope_id != '' {
			rec.data.st.scope_id
		} else {
			scope_id
		}
	} else if rec.kind == .enum_type {
		if rec.data.en.scope_id != '' {
			rec.data.en.scope_id
		} else {
			scope_id
		}
	} else {
		scope_id
	}
	if rec.kind == .enum_type {
		// Default enum value is the first declared field, as `Enum.first_field`.
		if rec.data.en.enum_fields.len > 0 {
			nopos := w.Pos{}
			enum_ident_id := ast_scoped_ident(code_ast, rec.data.en.ident, origin_scope_id, scope_id, nopos)
			return ast_member(code_ast, enum_ident_id, rec.data.en.enum_fields[0].ident, scope_id, nopos)
		}
	}
	if rec.kind == .struct_type {
		if rec.data.st.is_foreign {
			return code_ast.make_expr(ast.Expr{
				kind: .struct_init
				data: ast.ExprData{
					struct_ini: ast.StructInitData{
						value:           rec.data.st.ident
						origin_scope_id: origin_scope_id
					}
				}
			})
		}
		fields := []ast.KeyValue{cap: rec.data.st.fields.len, @allocator: code_ast.allocator}
		for _, field in rec.data.st.fields {
			fields << ast.KeyValue{
				key:   ast_ident(code_ast, field.ident, scope_id, w.Pos{})
				value: c.struct_field_default_value(code_ast, rec.data.st.ident, origin_scope_id, field)
			}
		}
		return code_ast.make_expr(ast.Expr{
			kind: .struct_init
			data: ast.ExprData{
				struct_ini: ast.StructInitData{
					value:           rec.data.st.ident
					kvs:             fields
					origin_scope_id: origin_scope_id
				}
			}
		})
	}
	if rec.kind == .union_type {
		fields := []ast.KeyValue{cap: 1, @allocator: code_ast.allocator}
		if rec.data.st.fields.len > 0 {
			field := rec.data.st.fields[0]
			fields << ast.KeyValue{
				key:   ast_ident(code_ast, field.ident, scope_id, w.Pos{})
				value: c.struct_field_default_value(code_ast, rec.data.st.ident, origin_scope_id, field)
			}
		}
		return code_ast.make_expr(ast.Expr{
			kind: .struct_init
			data: ast.ExprData{
				struct_ini: ast.StructInitData{
					value:           rec.data.st.ident
					is_union:        true
					kvs:             fields
					origin_scope_id: origin_scope_id
				}
			}
		})
	}
	if rec.kind == .fixed_array && rec.data.fa.len >= 0 {
		elems := []ast.ExprId{cap: rec.data.fa.len, @allocator: code_ast.allocator}
		for _ in 0..rec.data.fa.len {
			elems << c.make_type_default_expr(code_ast, rec.data.fa.value_type, scope_id)
		}
		return code_ast.make_expr(ast.Expr{
			kind: .array_init
			data: ast.ExprData{
				array_ini: ast.ArrayInitData{
					tid:      resolved
					is_fixed: true
					exprs:    elems
					len_id:   ast_literal(code_ast, .integer, '${rec.data.fa.len}'@(code_ast.allocator), w.Pos{})
				}
			}
		})
	}
	default_id := ast.type_default_value_expr(code_ast, c.types_reg, resolved, origin_scope_id)
	// array/map default inits are rewritten later so they should be tracked in stats
	c.stats_add_desugar_node(code_ast, default_id)
	return default_id
}

// HeapInitRule tells `rewrite_method_receivers_expr_rec` where a nested `&Type{...}` may be
// desugared.
pub enum HeapInitRule {
	here
	not_here
	nowhere
}

// rewrite_method_receivers rewrites each method call receiver to match first param.
// NOTE: the host re-runs `fill_union_or_struct_init_defaults` if the nested heap init desugar
// added an init here; the port's backends fill an init's declared field defaults themselves.
fn (c &Cat) rewrite_method_receivers(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_method_receivers took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	body := code_ast.body
	code_ast.body = c.rewrite_method_receivers_stmts(code_ast, body)
	body.free()
}

fn (c &Cat) write_back_path(code_ast &ast.Ast, stmt_id ast.StmtId) ?string {
	stmt := code_ast.stmt(stmt_id)
	if stmt.kind != .expr_stmt {
		return none
	}
	e := code_ast.expr(stmt.data.es.expr)
	if e.kind != .assign {
		return none
	}
	return code_ast.member_ident_path(e.data.infix.left, c.allocator)
}

fn path_covers(outer string, inner string) bool {
	if inner == outer {
		return true
	}
	if inner.len <= outer.len || !inner.starts_with(outer) {
		return false
	}
	return inner[outer.len] == `.` || inner[outer.len] == `[`
}

fn (c &Cat) order_assign_write_backs(code_ast &ast.Ast, stmt_id ast.StmtId, assign_id ast.ExprId, post []ast.StmtId, pos w.Pos) []ast.StmtId {
	out := []ast.StmtId{cap: post.len + 2, @allocator: code_ast.allocator}
	assign := code_ast.expr(assign_id)
	lhs := code_ast.member_ident_path(assign.data.infix.left, c.allocator) or {
		out << stmt_id
		append_stmts(out, post)
		return out
	}
	before := []ast.StmtId{@allocator: code_ast.allocator}
	after := []ast.StmtId{@allocator: code_ast.allocator}
	for _, wb in post {
		if path := c.write_back_path(code_ast, wb) {
			covered := path_covers(lhs, path)
			parent := path_covers(path, lhs)
			c.allocator.free(path.str)
			if covered {
				continue
			}
			if parent {
				before << wb
				continue
			}
		}
		after << wb
	}
	c.allocator.free(lhs.str)
	if before.len > 0 {
		scope_id := code_ast.scope_id
		inferred := c.infer.infer_type_from_expr(code_ast, scope_id, assign.data.infix.right) or { 0 }
		value_type := if inferred > 0 { c.infer.resolve_type(inferred, scope_id) } else { inferred }
		if value_type > 0 && c.types_reg.kind_of(value_type) != .void_type {
			tmp_ident := c.facts.intern('${c_tmp_assign_value_prefix}${c.temp_id(code_ast)}'@(c.allocator))
			c.upsert_var(scope_id, tmp_ident, value_type) or {
				c.error_type(code_ast, err.msg(), pos: pos)
			}
			out << ast_decl_typed(code_ast, tmp_ident, assign.data.infix.right, value_type, scope_id, pos)
			append_stmts(out, before)
			na := assign
			na.data.infix.right = ast_ident(code_ast, tmp_ident, scope_id, pos)
			code_ast.set_expr(assign_id, na)
		} else {
			out << stmt_id
			append_stmts(out, before)
			append_stmts(out, after)
			before.free()
			after.free()
			return out
		}
	}
	out << stmt_id
	append_stmts(out, after)
	before.free()
	after.free()
	return out
}

fn (c &Cat) rewrite_method_receivers_stmts(code_ast &ast.Ast, body []ast.StmtId) []ast.StmtId {
	new_body := []ast.StmtId{cap: body.len, @allocator: code_ast.allocator}
	for _, stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		if stmt.kind == .decl {
			value := code_ast.expr(stmt.data.decl.value)
			if value.kind == .fn_expr && code_ast.fn_data(value).body != ast.c_nothing {
				c.rewrite_method_receivers_body(code_ast, code_ast.fn_data(value).body, false)
			}
			recv := c.rewrite_method_receivers_in_expr(code_ast, stmt.data.decl.value, stmt.data.decl.scope_id, stmt.pos)
			append_stmts(new_body, recv.pre)
			new_body << stmt_id
			append_stmts(new_body, recv.post)
			recv.pre.free()
			recv.post.free()
			continue
		}
		if stmt.kind == .expr_stmt {
			recv := c.rewrite_method_receivers_in_expr(code_ast, stmt.data.es.expr, code_ast.scope_id, stmt.pos)
			append_stmts(new_body, recv.pre)
			if code_ast.expr(stmt.data.es.expr).kind == .assign && recv.post.len > 0 {
				ordered := c.order_assign_write_backs(code_ast, stmt_id, stmt.data.es.expr, recv.post, stmt.pos)
				append_stmts(new_body, ordered)
				ordered.free()
			} else {
				new_body << stmt_id
				append_stmts(new_body, recv.post)
			}
			recv.pre.free()
			recv.post.free()
			continue
		}
		if stmt.kind == .print_stmt {
			recv := c.rewrite_method_receivers_in_expr(code_ast, stmt.data.print.expr, code_ast.scope_id, stmt.pos)
			append_stmts(new_body, recv.pre)
			new_body << stmt_id
			append_stmts(new_body, recv.post)
			recv.pre.free()
			recv.post.free()
			continue
		}
		if stmt.kind == .assert_stmt {
			recv := c.rewrite_method_receivers_in_expr(code_ast, stmt.data.es.expr, code_ast.scope_id, stmt.pos)
			msg_recv := c.rewrite_method_receivers_in_expr(code_ast, stmt.data.es.message, code_ast.scope_id, stmt.pos)
			append_stmts(new_body, recv.pre)
			append_stmts(new_body, msg_recv.pre)
			new_body << stmt_id
			append_stmts(new_body, recv.post)
			append_stmts(new_body, msg_recv.post)
			recv.pre.free()
			recv.post.free()
			msg_recv.pre.free()
			msg_recv.post.free()
			continue
		}
		if stmt.kind == .return_stmt {
			if stmt.data.es.expr != ast.c_nothing {
				recv := c.rewrite_method_receivers_in_expr(code_ast, stmt.data.es.expr, code_ast.scope_id, stmt.pos)
				append_stmts(new_body, recv.pre)
				new_body << stmt_id
				recv.pre.free()
				recv.post.free()
				continue
			}
			new_body << stmt_id
			continue
		}
		if stmt.kind == .block {
			nested := stmt.data.block.body
			rewritten := c.rewrite_method_receivers_stmts(code_ast, nested)
			code_ast.set_stmt(stmt_id, ast.Stmt{
				kind: .block
				pos:  stmt.pos
				data: ast.StmtData{
					block: ast.BlockData{
						is_scoped: stmt.data.block.is_scoped
						scope_id:  stmt.data.block.scope_id
						body:      rewritten
					}
				}
			})
			new_body << stmt_id
			continue
		}
		if stmt.kind == .for_stmt {
			c.rewrite_method_receivers_body(code_ast, stmt.data.for.stmt_body, false)
			new_body << stmt_id
			continue
		}
		if stmt.kind == .context_push || stmt.kind == .defer_stmt {
			c.rewrite_method_receivers_body(code_ast, stmt.data.defer.stmt_body, false)
			new_body << stmt_id
			continue
		}
		new_body << stmt_id
	}
	return new_body
}

// rewrite_method_receivers_body rewrites statements in block body `body_stmt_id`.
fn (c &Cat) rewrite_method_receivers_body(code_ast &ast.Ast, body_stmt_id ast.StmtId, is_value bool) {
	inner := code_ast.stmt(body_stmt_id)
	if inner.kind != .block {
		return
	}
	block_body := inner.data.block.body
	if block_body.len == 0 {
		return
	}
	value_stmt_id := block_body[block_body.len - 1]
	value_stmt := code_ast.stmt(value_stmt_id)
	is_value_block := is_value && value_stmt.kind == .expr_stmt

	prev_share := c.rewrite_state.method_recv_share
	c.rewrite_state.method_recv_share = is_value_block
	new_body := c.rewrite_method_receivers_stmts(code_ast, block_body)
	c.rewrite_state.method_recv_share = prev_share

	value_idx := -1
	for i, sid in new_body {
		if sid == value_stmt_id {
			value_idx = i
			break
		}
	}
	if is_value_block && new_body[new_body.len - 1] != value_stmt_id && value_idx >= 0 {
		pos := value_stmt.pos
		scope_id := code_ast.scope_id
		inferred := c.infer.infer_type_from_expr(code_ast, scope_id, value_stmt.data.es.expr) or { 0 }

		value_type := if inferred > 0 { c.infer.resolve_type(inferred, scope_id) } else { inferred }
		if value_type > 0 && c.types_reg.kind_of(value_type) != .void_type {
			tmp_ident := c.facts.intern('${c_tmp_branch_value_prefix}${c.temp_id(code_ast)}'@(c.allocator))
			c.upsert_var(scope_id, tmp_ident, value_type) or {
				c.error_type(code_ast, err.msg(), pos: pos)
			}
			new_body[value_idx] = ast_decl_typed(code_ast, tmp_ident, value_stmt.data.es.expr, value_type, scope_id, pos)
			new_body << ast_expr_stmt(code_ast, ast_ident(code_ast, tmp_ident, scope_id, pos), pos)
		}
	}
	code_ast.set_stmt(body_stmt_id, ast.Stmt{
		kind: .block
		pos:  inner.pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: inner.data.block.is_scoped
				scope_id:  inner.data.block.scope_id
				body:      new_body
			}
		}
	})
}

struct RewriteMethodReceiversInExprRetRes {
	pre  []ast.StmtId
	post []ast.StmtId
}

// rewrite_method_receivers_in_expr rewrites the receivers in `expr_id` and returns the statements
// that go before and after the statement holding it.
// NOTE: port: W has no tuples
fn (c &Cat) rewrite_method_receivers_in_expr(code_ast &ast.Ast, expr_id ast.ExprId, scope_id string, pos w.Pos) RewriteMethodReceiversInExprRetRes {
	pre := []ast.StmtId{@allocator: code_ast.allocator}
	post := []ast.StmtId{@allocator: code_ast.allocator}
	if c.rewrite_state.method_recv_share {
		c.rewrite_method_receivers_expr_rec(code_ast, expr_id, scope_id, pos, .here, pre, post)
	} else {
		// Receiver temp vars are for *one* statement
		outer_temps := c.rewrite_state.method_recv_temps
		c.rewrite_state.method_recv_temps = #[string]string{@allocator: c.allocator}
		c.rewrite_method_receivers_expr_rec(code_ast, expr_id, scope_id, pos, .here, pre, post)
		c.rewrite_state.method_recv_temps.free()
		c.rewrite_state.method_recv_temps = outer_temps
	}
	return RewriteMethodReceiversInExprRetRes{
		pre:  pre
		post: post
	}
}

fn (c &Cat) rewrite_method_receivers_expr_rec(code_ast &ast.Ast, expr_id ast.ExprId, scope_id string, pos w.Pos, heap_rule HeapInitRule, pre []ast.StmtId, post []ast.StmtId) {
	if expr_id == ast.c_nothing {
		return
	}
	inner_rule := if heap_rule == .nowhere { HeapInitRule.nowhere } else { HeapInitRule.here }
	expr := code_ast.expr(expr_id)
	if expr.kind == .call {
		arg_rule := if heap_rule == .nowhere {
			HeapInitRule.nowhere
		} else {
			HeapInitRule.not_here
		}
		for _, arg_id in expr.data.call.exprs {
			c.rewrite_method_receivers_expr_rec(code_ast, arg_id, scope_id, pos, arg_rule, pre, post)
		}
		callee := code_ast.expr(expr.data.call.left)
		if callee.kind == .member && expr.data.call.exprs.len > 0 {
			c.rewrite_method_call(code_ast, expr_id, expr, callee, scope_id, pos, pre, post)
		}
		if expr.data.call.or_block != ast.c_nothing {
			c.rewrite_method_receivers_body(code_ast, expr.data.call.or_block, true)
		}
		return
	}
	if expr.kind == .prefix {
		right_expr := code_ast.expr(expr.data.prefix.right)
		right_rule := if expr.data.prefix.operator.kind == .amp && right_expr.kind == .prefix {
			HeapInitRule.nowhere
		} else {
			inner_rule
		}
		c.rewrite_method_receivers_expr_rec(code_ast, expr.data.prefix.right, scope_id, pos, right_rule, pre, post)
		if heap_rule == .here {
			c.rewrite_nested_heap_init(code_ast, expr_id, expr, scope_id, pre)
		}
		return
	}
	if expr.kind == .infix || expr.kind == .assign {
		c.rewrite_method_receivers_expr_rec(code_ast, expr.data.infix.left, scope_id, pos, inner_rule, pre, post)
		c.rewrite_method_receivers_expr_rec(code_ast, expr.data.infix.right, scope_id, pos, inner_rule, pre, post)
		return
	}
	if expr.kind == .group || expr.kind == .cast_expr {
		c.rewrite_method_receivers_expr_rec(code_ast, expr.data.group.left, scope_id, pos, inner_rule, pre, post)
		return
	}
	if expr.kind == .string_inter {
		for _, e in code_ast.sinter_data(expr).exprs {
			c.rewrite_method_receivers_expr_rec(code_ast, e, scope_id, pos, inner_rule, pre, post)
		}
		return
	}
	if expr.kind == .array_init {
		for _, e in expr.data.array_ini.exprs {
			c.rewrite_method_receivers_expr_rec(code_ast, e, scope_id, pos, inner_rule, pre, post)
		}
		return
	}
	if expr.kind == .struct_init {
		for _, kv in expr.data.struct_ini.kvs {
			c.rewrite_method_receivers_expr_rec(code_ast, kv.value, scope_id, pos, inner_rule, pre, post)
		}
		return
	}
	if expr.kind == .index {
		c.rewrite_method_receivers_expr_rec(code_ast, expr.data.index.left, scope_id, pos, inner_rule, pre, post)
		c.rewrite_method_receivers_expr_rec(code_ast, expr.data.index.right, scope_id, pos, inner_rule, pre, post)
		if expr.data.index.or_block != ast.c_nothing {
			c.rewrite_method_receivers_body(code_ast, expr.data.index.or_block, true)
		}
		return
	}
	if expr.kind == .member {
		// `(&Type{...}).field` is reported by `check_member_expr`
		c.rewrite_method_receivers_expr_rec(code_ast, expr.data.ident.left, scope_id, pos, .nowhere, pre, post)
		return
	}
	if expr.kind == .if_expr {
		c.rewrite_method_receivers_expr_rec(code_ast, expr.data.if.cond, scope_id, pos, .nowhere, pre, post)
		c.rewrite_method_receivers_body(code_ast, expr.data.if.body, expr.data.if.is_expr)
		for _, elseif in expr.data.if.elseif {
			c.rewrite_method_receivers_expr_rec(code_ast, elseif.cond, scope_id, pos, .nowhere, pre, post)
			c.rewrite_method_receivers_body(code_ast, elseif.body, expr.data.if.is_expr)
		}
		if expr.data.if.else_id != ast.c_nothing {
			c.rewrite_method_receivers_body(code_ast, expr.data.if.else_id, expr.data.if.is_expr)
		}
	}
}

// rewrite_nested_heap_init rewrites `&Type{...}` inside nested expressions.
// Because `rewrite_heap_struct_inits` can not reach it for some reason (a struct init field, a call argument, an `if` expression branch, ...).
fn (c &Cat) rewrite_nested_heap_init(code_ast &ast.Ast, expr_id ast.ExprId, expr ast.Expr, scope_id string, pre []ast.StmtId) {
	if expr.data.prefix.operator.kind != .amp {
		return
	}
	init := code_ast.expr(expr.data.prefix.right)
	if init.kind != .struct_init {
		return
	}
	type_ident := init.data.struct_ini.value
	c.facts.stats.desugar.heap_init_expr--
	// The C backend allocates `&Type{...}` as-is but VM needs `__heap_alloc` desugar :(
	if c.env.backend == .c && !c.rewrite_state.is_comptime_compile && !w.is_primitive_type_ident(type_ident) {
		return
	}
	pos := expr.pos
	heap := c.desugar_heap_alloc_stmts(code_ast, type_ident, expr.data.prefix.right, scope_id, pos) or {
		c.facts.stats.desugar.heap_init_expr++
		return
	}
	for _, heap_stmt in heap.stmts {
		pre << heap_stmt
	}
	heap.stmts.free()
	tmp_ident := heap.ident
	code_ast.set_expr(expr_id, ast.Expr{
		kind: .ident
		pos:  pos
		data: ast.ExprData{
			ident: ast.IdentData{value: tmp_ident, scope_id: scope_id, dyn_ident: ast.c_nothing}
		}
	})
}

// is_assignable_expr returns `true` if `id` is can be assigned to.
// variable, field or element of one, or anything going through a reference.
fn (c &Cat) is_assignable_expr(code_ast &ast.Ast, scope_id string, id ast.ExprId) bool {
	expr := code_ast.expr(id)
	match expr.kind {
		.ident {
			return true
		}
		.group {
			return c.is_assignable_expr(code_ast, scope_id, expr.data.group.left)
		}
		.prefix {
			return expr.data.prefix.operator.kind == .star
		}
		.member {
			if c.is_assignable_expr(code_ast, scope_id, expr.data.ident.left) {
				return true
			}
			left_type := c.infer.infer_type_from_expr(code_ast, scope_id, expr.data.ident.left) or { return false }
			return c.types_reg.is_ref(left_type)
		}
		.index {
			if c.is_assignable_expr(code_ast, scope_id, expr.data.index.left) {
				return true
			}
			left_type := c.infer.infer_type_from_expr(code_ast, scope_id, expr.data.index.left) or { return false }
			resolved := c.facts.resolve_type(left_type, scope_id, ptr: false, alias: true)
			return c.types_reg.is_ref(left_type) || c.types_reg.kind_of(resolved) == .array
		}
		else {
			return false
		}
	}
}

// rewrite_method_call rewrites a single method call receiver to match the first-param `refs()`.
// See also: `rewrite_method_receivers`
fn (c &Cat) rewrite_method_call(code_ast &ast.Ast, expr_id ast.ExprId, expr ast.Expr, callee ast.Expr, stmt_scope_id string, stmt_pos w.Pos, pre []ast.StmtId, post []ast.StmtId) {
	arg0_id := expr.data.call.exprs[0]
	arg0 := code_ast.expr(arg0_id)
	if arg0.kind == .context_expr {
		return
	}
	if arg0.kind == .prefix && arg0.data.prefix.operator.kind == .amp {
		return
	}
	ft := c.infer.resolve_method_fn_type(code_ast, expr.data.call.scope_id, callee) or { return }
	ft_rec := c.types_reg.get(ft)
	if ft_rec.data.fnt.params.len == 0 {
		return
	}
	scope_id := expr.data.call.scope_id
	// NOTE: `alias: true` counts the `&` inside an alias like `alias PtRef = &Pt`
	param_refs := c.types_reg.refs(c.facts.resolve_type(ft_rec.data.fnt.params[0].tid, scope_id, ptr: false, alias: true))

	working_arg0_id := arg0_id
	working_recv_refs := 0
	recv_tmp_source := ast.c_nothing
	recv_tmp_ident := ''
	map_elem_key := ''
	map_elem_ident := ''

	if arg0.kind == .member || arg0.kind == .index {
		recv_type := c.infer.infer_type_from_expr(code_ast, scope_id, arg0_id) or { return }
		recv_refs := c.types_reg.refs(c.facts.resolve_type(recv_type, scope_id, ptr: false, alias: true))
		if recv_refs == param_refs {
			return
		}
		recv_path := code_ast.member_ident_path(arg0_id, c.allocator) or { '' }

		// TODO: this is not a very nice way to do things... but it works, eh?
		recv_collection := c.facts.resolve_type(recv_type, scope_id, ptr: false, alias: true)
		recv_collection_kind := c.types_reg.kind_of(recv_collection)
		is_builtin_collection_method := (recv_collection_kind == .array || recv_collection_kind == .fixed_array || recv_collection_kind == .map_type) && w.is_builtin_array_or_map_method(callee.data.ident.value)
		if arg0.kind == .member && recv_path != '' && param_refs > recv_refs && recv_refs == 0
			&& !is_builtin_collection_method {
			c.allocator.free(recv_path.str)
			wrapped_direct := arg0_id
			for _ in 0..param_refs {
				wrapped_direct = ast_addr_of(code_ast, wrapped_direct, stmt_pos)
			}
			c.set_call_arg0(code_ast, expr_id, expr, wrapped_direct)
			return
		}
		tmp_ident := ''
		path_key := ''
		if recv_path != '' {
			path_key = c.facts.intern(recv_path)
			if path_key in c.rewrite_state.method_recv_temps {
				tmp_ident = c.rewrite_state.method_recv_temps[path_key]
			}
		}

		if tmp_ident == '' {
			tmp_ident = c.facts.intern('${c_tmp_method_recv_prefix}${c.temp_id(code_ast)}'@(c.allocator))
			pre << ast_decl_typed(code_ast, tmp_ident, arg0_id, recv_type, stmt_scope_id, stmt_pos)
			c.upsert_var(stmt_scope_id, tmp_ident, recv_type) or {
				c.error_type(code_ast, err.msg(), pos: stmt_pos)
			}
			if path_key != '' {
				c.rewrite_state.method_recv_temps[path_key] = tmp_ident
			}
			if param_refs > recv_refs && c.is_assignable_expr(code_ast, scope_id, arg0_id) {
				recv_tmp_source = arg0_id
			}
		}
		recv_tmp_ident = tmp_ident
		new_ident_id := ast_ident(code_ast, tmp_ident, stmt_scope_id, stmt_pos)

		code_ast.set_expr(expr.data.call.left, ast.Expr{
			kind: .member
			pos:  callee.pos
			data: ast.ExprData{
				ident: ast.IdentData{
					value:     callee.data.ident.value
					scope_id:  callee.data.ident.scope_id
					left:      ast_ident(code_ast, tmp_ident, stmt_scope_id, stmt_pos)
					dyn_ident: callee.data.ident.dyn_ident
				}
			}
		})
		c.set_call_arg0(code_ast, expr_id, expr, new_ident_id)
		working_arg0_id = new_ident_id
		working_recv_refs = recv_refs
	} else if arg0.kind == .ident {
		var_tid := c.facts.find_var(arg0.data.ident.value, scope_id)
		if var_tid <= 0 {
			return
		}
		working_recv_refs = c.types_reg.refs(c.facts.resolve_type(var_tid, scope_id, ptr: false, alias: true))
		if working_recv_refs == param_refs {
			return
		}
		if param_refs > working_recv_refs {
			key := '${arg0.data.ident.scope_id}.${arg0.data.ident.value}'@(c.allocator)
			if key in c.rewrite_state.map_elem_temps {
				map_elem_key = c.facts.intern(key)
				map_elem_ident = arg0.data.ident.value
			} else {
				c.allocator.free(key.str)
			}
		}
	} else {
		return
	}

	wrapped := working_arg0_id
	working_pos := stmt_pos
	if working_recv_refs < param_refs {
		for _ in 0..(param_refs - working_recv_refs) {
			wrapped = ast_addr_of(code_ast, wrapped, working_pos)
		}
	} else {
		for _ in 0..(working_recv_refs - param_refs) {
			wrapped = ast_addr_of(code_ast, ast_addr_of(code_ast, wrapped, working_pos), working_pos)
		}
	}
	updated_expr := code_ast.expr(expr_id)
	if updated_expr.kind == .call {
		c.set_call_arg0(code_ast, expr_id, updated_expr, wrapped)
	}

	if map_elem_key != '' {
		elem := c.rewrite_state.map_elem_temps[map_elem_key]
		post << c.store_modified_copy_of_map_elem(code_ast, elem, map_elem_ident, stmt_pos)
		move_stmts(post, c.store_modified_copy_of_map_base(code_ast, elem.map_ident, elem.scope_id, stmt_pos))
		return
	}

	if recv_tmp_source != ast.c_nothing {
		ident_for_assign := ast_ident(code_ast, recv_tmp_ident, stmt_scope_id, stmt_pos)
		assign_id := ast_assign(code_ast, recv_tmp_source, ident_for_assign, stmt_pos)
		if c.desugar_array_index_assign(code_ast, post, code_ast.expr(assign_id)) {
			return
		}
		post << ast_expr_stmt(code_ast, assign_id, stmt_pos)
	}
}

// set_call_arg0 replaces the first argument (the injected receiver) of call `expr_id`.
// NOTE: the host writes the new argument list inline with `...expr` struct updates, the port
// fills the whole `CallData` here instead of at each site.
fn (c &Cat) set_call_arg0(code_ast &ast.Ast, expr_id ast.ExprId, expr ast.Expr, arg0 ast.ExprId) {
	new_args := []ast.ExprId{cap: expr.data.call.exprs.len, @allocator: code_ast.allocator}
	new_args << arg0
	for i, a in expr.data.call.exprs {
		if i == 0 {
			continue
		}
		new_args << a
	}
	patched := expr
	patched.data.call.exprs = new_args
	patched.data.call.is_receiver_injected = true
	code_ast.set_expr(expr_id, patched)
}
