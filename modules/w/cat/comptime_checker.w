// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.facts
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

fn (c &Cat) comptime_checker(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat comptime_checker took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}
	c.check_comptime_body(code_ast, code_ast.body)
}

fn (c &Cat) check_comptime_body(code_ast &ast.Ast, body []ast.StmtId) {
	for _, stmt_id in body {
		c.check_comptime_stmt(code_ast, code_ast.stmt(stmt_id))
	}
}

fn (c &Cat) check_comptime_stmt(code_ast &ast.Ast, st ast.Stmt) {
	match st.kind {
		.comptime_stmt {
			if st.data.ct.ct_ident == .if && c.checker_state.is_top_level() && c.facts.stats.comptime.if_stmt > u16(0) {
				c.check_top_level_if_stmt(code_ast, st)
			}
		}
		.decl {
			val := code_ast.expr(st.data.decl.value)
			if val.kind == .fn_expr {
				if code_ast.fn_data(val).foreign_lib != '' {
					return
				}
				c.check_primitive_receiver(code_ast, val)
				c.check_noreturn_fn(code_ast, val)
				saved := c.checker_state.current_fn_return_tid
				// NOTE: port: the scope the return value infers from (the host infers from the tree's scope)
				saved_scope := c.checker_state.current_fn_scope_id
				saved_inside_defer := c.checker_state.inside_defer
				saved_is_in_noreturn_fn := c.checker_state.is_in_noreturn_fn
				c.checker_state.is_in_noreturn_fn = code_ast.fn_data(val).attributes.has(w.c_attr_noreturn)
				c.checker_state.current_fn_return_tid = code_ast.fn_data(val).return_tid
				c.checker_state.current_fn_scope_id = code_ast.fn_data(val).scope_id
				c.checker_state.inside_defer = false
				c.checker_state.fn_depth = c.checker_state.fn_depth + 1
				block := code_ast.stmt(code_ast.fn_data(val).body)
				if block.kind == .block {
					c.check_comptime_body(code_ast, block.data.block.body)
				}
				c.checker_state.fn_depth = c.checker_state.fn_depth - 1
				c.checker_state.current_fn_return_tid = saved
				c.checker_state.current_fn_scope_id = saved_scope
				c.checker_state.inside_defer = saved_inside_defer
				c.checker_state.is_in_noreturn_fn = saved_is_in_noreturn_fn
			} else if val.kind == .comptime_expr && val.data.ct.ct_ident == .if {
				inner := code_ast.expr(val.data.ct.left)
				if inner.kind == .if_expr {
					c.check_comptime_if_branches(code_ast, inner)
				}
			}
		}
		.struct_decl {
			kind := if code_ast.struct_decl_data(st).is_union {
				w.c_keyword_union_ident
			} else {
				w.c_keyword_struct_ident
			}
			is_c_type := code_ast.struct_decl_data(st).attributes.has(w.c_attr_foreign) || code_ast.struct_decl_data(st).attributes.has(w.c_attr_typedef)
			c.check_type_decl_case(code_ast, kind, code_ast.struct_decl_data(st).ident, st.pos, is_c_type)
			if code_ast.struct_decl_data(st).is_pub {
				c.check_foreign_type_not_pub(code_ast, kind, code_ast.struct_decl_data(st).ident, st.pos, code_ast.struct_decl_data(st).attributes)
			}
		}
		.enum_decl {
			c.check_type_decl_case(code_ast, w.c_keyword_enum_ident, code_ast.enum_decl_data(st).ident, st.pos, code_ast.enum_decl_data(st).attributes.has(w.c_attr_foreign))
			if code_ast.enum_decl_data(st).is_pub {
				c.check_foreign_type_not_pub(code_ast, w.c_keyword_enum_ident, code_ast.enum_decl_data(st).ident, st.pos, code_ast.enum_decl_data(st).attributes)
			}
		}
		.alias_decl {
			c.check_type_decl_case(code_ast, w.c_keyword_alias_ident, st.data.alias_decl.ident, st.pos, false)
		}
		.block {
			c.check_comptime_body(code_ast, st.data.block.body)
		}
		.for_stmt {
			c.check_comptime_stmt(code_ast, code_ast.stmt(st.data.for.stmt_body))
		}
		.context_push {
			c.check_comptime_stmt(code_ast, code_ast.stmt(st.data.defer.stmt_body))
		}
		.defer_stmt {
			saved_inside_defer := c.checker_state.inside_defer
			c.checker_state.inside_defer = true
			c.check_comptime_stmt(code_ast, code_ast.stmt(st.data.defer.stmt_body))
			c.checker_state.inside_defer = saved_inside_defer
		}
		.expr_stmt {
			c.check_comptime_expr(code_ast, code_ast.expr(st.data.es.expr))
		}
		.return_stmt {
			if c.checker_state.is_in_noreturn_fn {
				code_ast.errors << w.make_error(.cat, '`@[noreturn]` functions cannot use `return` statements',
					pos: st.pos
				)
			}
			c.check_return_stmt(code_ast, st)
		}
		.break_stmt {
			if c.checker_state.inside_defer {
				code_ast.errors << w.make_error(.cat, '`break` statement is not allowed in `defer` statements',
					pos: st.pos
				)
			}
		}
		.continue_stmt {
			if c.checker_state.inside_defer {
				code_ast.errors << w.make_error(.cat, '`continue` statement is not allowed in `defer` statements',
					pos: st.pos
				)
			}
		}
		else {}
	}
}

fn (c &Cat) check_comptime_expr(code_ast &ast.Ast, e ast.Expr) {
	match e.kind {
		.if_expr {
			c.check_comptime_stmt(code_ast, code_ast.stmt(e.data.if.body))
			for _, elseif in e.data.if.elseif {
				c.check_comptime_stmt(code_ast, code_ast.stmt(elseif.body))
			}
			if e.data.if.else_id != ast.c_nothing {
				c.check_comptime_stmt(code_ast, code_ast.stmt(e.data.if.else_id))
			}
		}
		else {}
	}
}

// is_input_from_builtin returns `true` if the source at `input_id` stems from the W `builtin` module path.
fn (c &Cat) is_input_from_builtin(input_id int) bool {
	input := c.facts.get_input(w.InputId(u16(input_id))) or { return false }
	return input.type == .file && (input.source.contains('/modules/builtin/') || input.source.contains('\\modules\\builtin\\'))
}

// check_primitive_receiver checks that methods on a primitive type receiver
// (e.g. `fn (n int) ...`) are only declared in the W `builtin` module.
fn (c &Cat) check_primitive_receiver(code_ast &ast.Ast, fn_expr ast.Expr) {
	if !code_ast.fn_data(fn_expr).is_method {
		return
	}
	if code_ast.fn_data(fn_expr).params.len == 0 {
		return
	}
	recv_tid := c.types_reg.with_refs(code_ast.fn_data(fn_expr).params[0].tid, 0)
	rec := c.types_reg.get(recv_tid)
	if rec.kind != .primitive {
		return
	}
	if c.is_input_from_builtin(int(fn_expr.pos.input_id)) {
		return
	}
	prim := types.prim_name(rec.data.prim.prim)
	code_ast.errors << w.make_error(.cat, 'methods on primitive type `${prim}` are only allowed in the `builtin` module',
		pos:     fn_expr.pos
		details: w.Details{
			text: 'A method on an `alias` is an alternative. For example: `alias My${prim.capitalize(c.allocator)} = ${prim}; fn (n My${prim.capitalize(c.allocator)}) x2() { ... }`'
		}
	)
}

// check_foreign_type_not_pub checks that a `@[foreign]` C type is not "leaked" from the files they were declared in.
fn (c &Cat) check_foreign_type_not_pub(code_ast &ast.Ast, kind string, ident string, pos w.Pos, attributes [4]ast.Attribute) {
	if !attributes.has(w.c_attr_foreign) {
		return
	}
	code_ast.errors << w.make_error(.cat, '`@[${w.c_attr_foreign}]` ${kind} `${ident}` can not be `pub`',
		pos:     pos
		details: w.Details{
			text: 'Expose the C type through an alias instead, for example: `pub ${w.c_keyword_alias_ident} <Name> = ${ident}`'
		}
	)
}

// check_type_decl_case checks for PascalCase names of complex types (struct, union, enum, alias etc.).
// lowercase names are only accepted if the type is from the W `builtin` module.
fn (c &Cat) check_type_decl_case(code_ast &ast.Ast, kind string, ident string, pos w.Pos, is_foreign bool) {
	if c.is_input_from_builtin(int(pos.input_id)) {
		return
	}
	if w.is_complex_type_ident(ident) {
		return
	}
	// `@[foreign: <lib>]`
	if is_foreign {
		return
	}

	kw_pos := pos.with_len(int(kind.len))
	if !ident.starts_with_capital() {
		code_ast.errors << w.make_error(.cat, '${kind} `${ident}` must use PascalCase (e.g. `${ident.capitalize(c.allocator)}`)',
			pos: kw_pos
		)
		return
	}
	if int(ident.len) == 1 {
		code_ast.errors << w.make_error(.cat, '${kind} `${ident}` must be at least two characters (single letters are not allowed)',
			pos: kw_pos
		)
	}
}

// check_decl_case checks that variable, constant, function and method names are not PascalCase.
// `$foreign` symbols are allowed to match the original symbol name.
fn (c &Cat) check_decl_case(code_ast &ast.Ast, st ast.Stmt) {
	if st.data.decl.foreign_lib != '' {
		return
	}
	if c.is_input_from_builtin(int(st.pos.input_id)) {
		return
	}
	val := code_ast.expr(st.data.decl.value)
	if val.kind == .fn_expr {
		if code_ast.fn_data(val).foreign_lib != '' || code_ast.fn_data(val).is_anonymous {
			return
		}
	}
	if !st.data.decl.ident.starts_with_capital() {
		return
	}
	kind := if val.kind == .fn_expr {
		if code_ast.fn_data(val).is_method {
			'method'
		} else {
			'function'
		}
	} else {
		'declaration'
	}
	code_ast.errors << w.make_error(.cat, '${kind} `${st.data.decl.ident}` must use snake_case (e.g. `${st.data.decl.ident.camel_to_snake(c.allocator)}`)',
		pos: st.pos
	)
}

// check_noreturn_fn checks that a `@[noreturn]` fn `fe` has no return type.
fn (c &Cat) check_noreturn_fn(code_ast &ast.Ast, fe ast.Expr) {
	fd := code_ast.fn_data(fe)
	if !fd.attributes.has(w.c_attr_noreturn) {
		return
	}
	if fd.return_tid > 0 {
		code_ast.errors << w.make_error(.cat, '`@[noreturn]` functions cannot have a return type',
			pos: fe.pos
		)
	}
	pos := fe.pos
	body := code_ast.stmt(fd.body)
	if body.kind == .block && body.data.block.body.len > 0 {
		last := code_ast.stmt(body.data.block.body[body.data.block.body.len - 1])
		if last.kind == .expr_stmt && c.is_no_return_call(code_ast, code_ast.expr(last.data.es.expr)) {
			return
		}
		if last.kind == .for_stmt && last.data.for.style == .while {
			cond := code_ast.expr(last.data.for.cond)
			loop_body := code_ast.stmt(last.data.for.stmt_body)
			if cond.kind == .basic_lit && cond.data.lit.value == 'true' && loop_body.kind == .block
				&& loop_body.data.block.body.len == 0 {
				return
			}
		}
		pos = last.pos
	}
	code_ast.errors << w.make_error(.cat, '`@[noreturn]` functions must end with a call of another `@[noreturn]` function or with an empty `for {}` loop',
		pos: pos
	)
}

// check_return_stmt checks that a `return <expr>` can be assigned to its enclosing function's declared return type.
fn (c &Cat) check_return_stmt(code_ast &ast.Ast, st ast.Stmt) {
	expected_raw := c.checker_state.current_fn_return_tid
	if expected_raw <= 0 || st.data.es.expr == ast.c_nothing {
		return
	}
	key := c.checker_state.current_fn_scope_id
	expected := c.facts.resolve_type(c.infer.resolve_type(expected_raw, key), key, ptr: false, alias: true)
	if c.types_reg.kind_of(c.types_reg.with_refs(expected, 0)) == .void_type {
		return
	}
	e := code_ast.expr(st.data.es.expr)
	if e.kind == .nil_lit && e.is_none {
		return
	}
	if code_ast.is_error_call(e) {
		return
	}
	if e.kind == .ident && e.data.ident.value == w.c_or_err_ident {
		return
	}
	if e.kind == .fn_expr && code_ast.fn_data(e).return_tid <= 0 {
		return
	}
	if e.kind == .if_expr {
		return
	}
	actual_prop := c.infer.infer_type_from_expr(code_ast, key, st.data.es.expr) or { return }
	actual_raw := c.types_reg.unwrap_option_result(actual_prop)
	actual := c.facts.resolve_type(actual_raw, key, ptr: false, alias: true)
	target := c.facts.resolve_type(c.types_reg.unwrap_option_result(expected), key, ptr: false, alias: true)
	// `&void` (including `?&void`/`!&void`) allows any reference depth
	if c.types_reg.kind_of(target) == .void_type && c.types_reg.refs(target) > 0 && c.types_reg.refs(actual) > 0 {
		return
	}
	target_rec := c.types_reg.get(target)
	if target_rec.kind == .primitive && target_rec.refs == 0 && types.prim_is_number(target_rec.data.prim.prim) {
		c.set_literal_type(code_ast, st.data.es.expr, target_rec.data.prim.prim)
	}
	arec := c.types_reg.get(c.types_reg.with_refs(actual, 0))
	if arec.kind == .deferred || arec.kind == .tref {
		return
	}
	trec := c.types_reg.get(c.types_reg.with_refs(target, 0))
	if trec.kind == .deferred || trec.kind == .tref || c.cat_tid_has_poly(target) || c.cat_tid_has_poly(actual) {
		return
	}
	if c.types_reg.has_deferred(target) || c.types_reg.has_deferred(actual) {
		return
	}

	if c.return_type_assignable(actual, target) || c.untyped_literal_fits(actual, target, key) {
		return
	}
	code_ast.errors << w.make_error(.cat, 'cannot return value of type `${c.types_reg.ident(actual)}` from function declared to return `${c.types_reg.ident(expected)}`. Use an explicit cast like `${c.types_reg.ident(target)}(<expr>)`',
		pos: st.pos
	)
}

// return_type_assignable returns `true` if `actual` can be returned as `target`, recursing
// into containers so an untyped-element literal fits its typed counterpart (interns nothing).
fn (c &Cat) return_type_assignable(actual types.TypeId, target types.TypeId) bool {
	a := c.types_reg.unwrap_alias(actual)
	t := c.types_reg.unwrap_alias(target)
	arec := c.types_reg.get(a)
	trec := c.types_reg.get(t)
	if arec.refs == 0 && trec.refs == 0 && arec.kind == trec.kind {
		if arec.kind == .array {
			return c.return_type_assignable(arec.data.wrap.value_type, trec.data.wrap.value_type)
		}
		if arec.kind == .fixed_array {
			return c.return_type_assignable(arec.data.fa.value_type, trec.data.fa.value_type)
		}
		if arec.kind == .map_type {
			return c.return_type_assignable(arec.data.mp.key_type, trec.data.mp.key_type) && c.return_type_assignable(arec.data.mp.value_type, trec.data.mp.value_type)
		}
	}
	return c.types_reg.can_be_assigned_to(actual, target)
}

// check_top_level_if_stmt checks every branch of a top-level `$if` statement.
fn (c &Cat) check_top_level_if_stmt(code_ast &ast.Ast, st ast.Stmt) {
	inner := code_ast.stmt(st.data.ct.stmt_body)
	if inner.kind != .expr_stmt {
		return
	}
	if_expr := code_ast.expr(inner.data.es.expr)
	if if_expr.kind != .if_expr {
		return
	}
	c.check_top_level_if_branch(code_ast, if_expr.data.if.body)
	for _, ei in if_expr.data.if.elseif {
		c.check_top_level_if_branch(code_ast, ei.body)
	}
	if if_expr.data.if.else_id != ast.c_nothing {
		c.check_top_level_if_branch(code_ast, if_expr.data.if.else_id)
	}
}

fn (c &Cat) check_top_level_if_branch(code_ast &ast.Ast, branch_stmt_id ast.StmtId) {
	if branch_stmt_id == ast.c_nothing {
		return
	}
	branch_stmt := code_ast.stmt(branch_stmt_id)
	if branch_stmt.kind != .block {
		return
	}
	outer_scope_id := code_ast.scope_id
	for _, inner_stmt_id in branch_stmt.data.block.body {
		inner := code_ast.stmt(inner_stmt_id)
		if inner.kind == .comptime_stmt {
			if inner.data.ct.ct_ident == .if {
				c.check_top_level_if_stmt(code_ast, inner)
			}
			continue
		}
		if inner.kind != .decl {
			continue
		}
		existing := c.facts.find_in_scope(inner.data.decl.ident, outer_scope_id)
		if !existing.found() {
			continue
		}
		obj := c.facts.object_at(existing.si, existing.oi)
		code_ast.errors << w.make_error(.cat, '`\$if` branch "${inner.data.decl.ident}" redeclares an existing ${obj_kind_name(obj.kind)} in the surrounding scope "${outer_scope_id}"${c.declared_at(code_ast, inner.data.decl.ident, outer_scope_id, inner.pos)}',
			pos:     inner.pos
			details: w.Details{
				text: 'remove the outer "${inner.data.decl.ident}" declaration, or rename the one inside the `\$if` branch'
			}
		)
	}
}

// obj_kind_name returns the scope object kind the host prints.
// NOTE: the host's scope `Object` is `Fn | Var | Type` and a top level fn declaration is in it as `types.FnType`, so both a fn and a type read as "Type" there.
fn obj_kind_name(kind facts.ObjKind) string {
	if kind == .var_obj {
		return 'Var'
	}
	return 'Type'
}

// check_comptime_if_branches checks the branches of a `$if` *expression*: each must end in an
// anonymous fn expression if it ends in a fn at all, and all must produce compatible types.
fn (c &Cat) check_comptime_if_branches(code_ast &ast.Ast, if_expr ast.Expr) {
	c.check_if_else_body_end_stmt(code_ast, if_expr.data.if.body)
	for _, ei in if_expr.data.if.elseif {
		c.check_if_else_body_end_stmt(code_ast, ei.body)
	}
	if if_expr.data.if.else_id != ast.c_nothing {
		c.check_if_else_body_end_stmt(code_ast, if_expr.data.if.else_id)
	}

	key := code_ast.scope_id
	ref_type := c.comptime_branch_type(code_ast, key, if_expr.data.if.body)
	if ref_type <= 0 {
		for _, ei in if_expr.data.if.elseif {
			ref_type = c.comptime_branch_type(code_ast, key, ei.body)
			if ref_type > 0 {
				break
			}
		}
	}
	if ref_type <= 0 && if_expr.data.if.else_id != ast.c_nothing {
		ref_type = c.comptime_branch_type(code_ast, key, if_expr.data.if.else_id)
	}
	if ref_type <= 0 {
		return
	}
	for _, ei in if_expr.data.if.elseif {
		c.check_branch_is_compatible(code_ast, key, ref_type, ei.body, ei.pos)
	}
	if if_expr.data.if.else_id != ast.c_nothing {
		c.check_branch_is_compatible(code_ast, key, ref_type, if_expr.data.if.else_id, pos_calc_else_keyword(code_ast, if_expr))
	}
}

// pos_calc_else_keyword returns the position of the `($)else` keyword.
fn pos_calc_else_keyword(code_ast &ast.Ast, if_expr ast.Expr) w.Pos {
	prev_id := if if_expr.data.if.elseif.len > 0 {
		if_expr.data.if.elseif[if_expr.data.if.elseif.len - 1].body
	} else {
		if_expr.data.if.body
	}
	prev_block := code_ast.stmt(prev_id)
	else_block := code_ast.stmt(if_expr.data.if.else_id)
	if prev_block.kind != .block || else_block.kind != .block {
		return if_expr.pos
	}
	prev_end := prev_block.pos.index + prev_block.pos.len
	gap_len := else_block.pos.index - prev_end
	// on the same line as the else block's ??
	if gap_len <= 0 || else_block.pos.col <= gap_len {
		return else_block.pos
	}
	return w.Pos{
		input_id: else_block.pos.input_id
		index:    prev_end
		len:      gap_len
		col:      else_block.pos.col - gap_len
		line:     else_block.pos.line
	}
}

// check_if_else_body_end_stmt checks if end/tail fn expression is anonymous.
// TODO: this seems a bit overkill in the unwrapping :/
fn (c &Cat) check_if_else_body_end_stmt(code_ast &ast.Ast, stmt_id ast.StmtId) {
	if stmt_id == ast.c_nothing {
		panic('(${@code.file}:${@code.line}) expected a branch StmtId, got `c_nothing`')
	}
	branch_stmt := code_ast.stmt(stmt_id)
	if branch_stmt.kind != .block {
		panic('(${@code.file}:${@code.line}) expected a block statement as branch body, got kind ${int(branch_stmt.kind)}')
	}
	if branch_stmt.data.block.body.len == 0 {
		return
	}
	last := code_ast.stmt(branch_stmt.data.block.body[branch_stmt.data.block.body.len - 1])
	if last.kind != .decl {
		return
	}
	value := code_ast.expr(last.data.decl.value)
	if value.kind != .fn_expr || code_ast.fn_data(value).is_anonymous {
		return
	}
	code_ast.errors << w.make_error(.cat, '`\$if` expression branches should end with *anonymous* fn expressions',
		pos:     value.pos
		details: w.Details{
			text: 'Use `fn(...) ... { ... }` instead of the named declaration `fn ${code_ast.fn_data(value).value}(...) ... { ... }` as the last expression'
		}
	)
}

// comptime_branch_type returns the type a `$if` expression branch produces, `0` when it is not
// known here.
// NOTE: the port's own filter. This check runs before `resolve_types`, and where the host's
// `infer_branch_result_type` answers `none` for a value it cannot type, the port's answers a
// `Deferred` named after the expression - which would read as a branch type of its own
// (`tests/common/compile_time_if_top_level_test.w` reported `mode_plus` against `untyped int`).
fn (c &Cat) comptime_branch_type(code_ast &ast.Ast, key string, branch_id ast.StmtId) types.TypeId {
	tid := c.infer.infer_branch_result_type(code_ast, key, branch_id) or { return 0 }
	if tid <= 0 {
		return 0
	}
	rec := c.types_reg.get(c.types_reg.with_refs(tid, 0))
	if rec.kind == .deferred || rec.kind == .tref || rec.kind == .err || rec.kind == .poly_param {
		return 0
	}
	return tid
}

// check_branch_is_compatible checks that branch `branch_stmt_id` produces a type `ref_type`
// can be assigned to, or the other way around.
fn (c &Cat) check_branch_is_compatible(code_ast &ast.Ast, key string, ref_type types.TypeId, branch_stmt_id ast.StmtId, pos w.Pos) {
	other := c.comptime_branch_type(code_ast, key, branch_stmt_id)
	if other <= 0 {
		return
	}
	// NOTE: the identity check is the port's. The host compares by-value types, where an
	// `untyped int` equals an `untyped int`; the port interns them and `can_be_assigned_to`
	// answers `false` for an untyped *target* (`accepts_untyped` wants a concrete one)
	if other == ref_type || c.types_reg.ident(other) == c.types_reg.ident(ref_type) {
		return
	}
	if c.types_reg.can_be_assigned_to(other, ref_type) || c.types_reg.can_be_assigned_to(ref_type, other) {
		return
	}
	code_ast.errors << w.make_error(.cat, '`\$if` expression branches produce incompatible types: inferred type branch is `${c.types_reg.ident(ref_type)}` but other branch is `${c.types_reg.ident(other)}`',
		pos: pos
	)
}
