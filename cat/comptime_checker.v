// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.types
import w.facts as _ { ScopeKey }

$if time_cat ? || time_all ? {
	import time
}

// comptime_checker runs CAT checks that can be done *before* the `comptime` stage.
// Aka. "pre-comptime"
// NOTE: there should never be redundant checks run here and in the final checker stage.
// See also: @Cat.checker
fn (mut c Cat) comptime_checker(mut code_ast ast.AST, config CheckerConfig) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")')
		}
	}

	c.check_comptime_body(mut code_ast, code_ast.body)
}

// check_top_level_if_stmt checks every branch of a top-level `$if` statement.
fn (mut c Cat) check_top_level_if_stmt(mut code_ast ast.AST, stmt ast.CompTimeStmt) {
	inner := code_ast.stmt(stmt.stmt)
	if inner !is ast.ExprStmt {
		return
	}
	expr_stmt := inner as ast.ExprStmt
	if_expr := code_ast.expr(expr_stmt.expr)
	if if_expr !is ast.IfExpr {
		return
	}
	ie := if_expr as ast.IfExpr
	c.check_top_level_if_branch(mut code_ast, ie.body)
	for ei in ie.elseif {
		c.check_top_level_if_branch(mut code_ast, ei.body)
	}
	if ie.else != ast.c_nothing {
		c.check_top_level_if_branch(mut code_ast, ie.else)
	}
}

fn (mut c Cat) check_top_level_if_branch(mut code_ast ast.AST, branch_stmt_id ast.StmtId) {
	if branch_stmt_id == ast.c_nothing {
		return
	}
	branch_stmt := code_ast.stmt(branch_stmt_id)
	if branch_stmt !is ast.BlockStmt {
		return
	}
	block := branch_stmt as ast.BlockStmt
	outer_scope := c.facts.scope(ScopeKey.from_id(code_ast.scope_id))
	for inner_stmt_id in block.body {
		inner := code_ast.stmt(inner_stmt_id)
		match inner {
			ast.DeclStmt {
				if existing := outer_scope.find(inner.ident) {
					code_ast.errors << w.make_error(.cat, '`\$if` branch "${inner.ident}" redeclares an existing ${existing.type_name().all_after_last('.')} in the surrounding scope "${outer_scope.name}"${c.declared_at(code_ast,
						inner.ident, outer_scope.name, inner.pos)}',
						pos:     inner.pos
						details: w.Details{
							text: 'remove the outer "${inner.ident}" declaration, or rename the one inside the `\$if` branch'
						}
					)
				}
			}
			ast.CompTimeStmt {
				if inner.ident == .if {
					c.check_top_level_if_stmt(mut code_ast, inner)
				}
			}
			else {}
		}
	}
}

fn (mut c Cat) check_comptime_body(mut code_ast ast.AST, body []ast.StmtId) {
	for stmt_id in body {
		c.check_comptime_stmt(mut code_ast, code_ast.stmt(stmt_id))
	}
}

fn (mut c Cat) check_comptime_stmt(mut code_ast ast.AST, stmt ast.Stmt) {
	match stmt {
		ast.CompTimeStmt {
			if stmt.ident == .if && c.checker.is_top_level() && c.facts.stats.comptime.if_stmt > 0 {
				c.check_top_level_if_stmt(mut code_ast, stmt)
			}
		}
		ast.DeclStmt {
			val := code_ast.expr(stmt.value)
			if val is ast.FnExpr {
				if val.foreign.present {
					return
				}
				c.check_primitive_receiver(mut code_ast, val)
				saved := c.checker.current_fn_return_type
				saved_inside_defer := c.checker.inside_defer
				c.checker.current_fn_return_type = val.return_type.get()
				c.checker.inside_defer = false
				c.checker.fn_depth++
				block := code_ast.stmt(val.body)
				if block is ast.BlockStmt {
					c.check_comptime_body(mut code_ast, block.body)
				}
				c.checker.fn_depth--
				c.checker.current_fn_return_type = saved
				c.checker.inside_defer = saved_inside_defer
			} else if val is ast.CompTimeExpr {
				if val.ident == .if {
					inner := code_ast.expr(val.expr)
					if inner is ast.IfExpr {
						c.check_comptime_if_branches(mut code_ast, inner)
					}
				}
			}
		}
		ast.UnionOrStructDeclStmt {
			kind := if stmt.is_union { w.c_keyword_union_ident } else { w.c_keyword_struct_ident }
			is_c_type := stmt.attributes.has(w.c_attr_foreign)
				|| stmt.attributes.has(w.c_attr_typedef)
			c.check_type_decl_case(mut code_ast, kind, stmt.ident, stmt.pos, is_c_type)
			if stmt.is_pub {
				c.check_foreign_type_not_pub(mut code_ast, kind, stmt.ident, stmt.pos,
					stmt.attributes)
			}
		}
		ast.EnumDeclStmt {
			c.check_type_decl_case(mut code_ast, w.c_keyword_enum_ident, stmt.ident, stmt.pos,
				stmt.attributes.has(w.c_attr_foreign))
			if stmt.is_pub {
				c.check_foreign_type_not_pub(mut code_ast, w.c_keyword_enum_ident, stmt.ident,
					stmt.pos, stmt.attributes)
			}
		}
		ast.AliasDeclStmt {
			c.check_type_decl_case(mut code_ast, w.c_keyword_alias_ident, stmt.ident,
				stmt.pos, false)
		}
		ast.BlockStmt {
			c.check_comptime_body(mut code_ast, stmt.body)
		}
		ast.ForStmt {
			c.check_comptime_stmt(mut code_ast, code_ast.stmt(stmt.body))
		}
		ast.ContextPushStmt {
			c.check_comptime_stmt(mut code_ast, code_ast.stmt(stmt.body))
		}
		ast.DeferStmt {
			saved_inside_defer := c.checker.inside_defer
			c.checker.inside_defer = true
			c.check_comptime_stmt(mut code_ast, code_ast.stmt(stmt.body))
			c.checker.inside_defer = saved_inside_defer
		}
		ast.ExprStmt {
			c.check_comptime_expr(mut code_ast, code_ast.expr(stmt.expr))
		}
		ast.ReturnStmt {
			c.check_return_stmt(mut code_ast, stmt)
		}
		ast.BreakStmt {
			if c.checker.inside_defer {
				code_ast.errors << w.make_error(.cat, '`break` statement is not allowed in `defer` statements',
					pos: stmt.pos
				)
			}
		}
		ast.ContinueStmt {
			if c.checker.inside_defer {
				code_ast.errors << w.make_error(.cat, '`continue` statement is not allowed in `defer` statements',
					pos: stmt.pos
				)
			}
		}
		else {}
	}
}

fn (mut c Cat) check_comptime_expr(mut code_ast ast.AST, expr ast.Expr) {
	match expr {
		ast.IfExpr {
			c.check_comptime_stmt(mut code_ast, code_ast.stmt(expr.body))
			for elseif in expr.elseif {
				c.check_comptime_stmt(mut code_ast, code_ast.stmt(elseif.body))
			}
			if expr.else != ast.c_nothing {
				c.check_comptime_stmt(mut code_ast, code_ast.stmt(expr.else))
			}
		}
		else {}
	}
}

// is_input_from_builtin returns `true` if the source at `input_id` stems from the W `builtin` module path.
// OPTIMIZE: this is probably a shit heuristic, `contains` scan is clumsy, consider caching a per-input flag.
fn (c &Cat) is_input_from_builtin(input_id int) bool {
	input := c.facts.get_input(input_id) or { return false }
	return input.type == .file && (input.source.contains('/modules/builtin/')
		|| input.source.contains('\\modules\\builtin\\'))
}

// check_primitive_receiver checks that methods on a primitive type receiver
// (e.g. `fn (n int) ...`) are only declared in the W `builtin` module.
fn (c &Cat) check_primitive_receiver(mut code_ast ast.AST, fn_expr ast.FnExpr) {
	if !fn_expr.is_method {
		return
	}
	receiver := fn_expr.receiver() or { return }
	recv_type := if receiver.type.is_ref() {
		receiver.type.with_refs(0)
	} else {
		receiver.type
	}
	if recv_type !is types.Primitive {
		return
	}
	if c.is_input_from_builtin(fn_expr.pos.input_id) {
		return
	}
	prim := recv_type as types.Primitive
	code_ast.errors << w.make_error(.cat, 'methods on primitive type `${prim.ident()}` are only allowed in the `builtin` module',
		pos:     fn_expr.pos
		details: w.Details{
			text: 'A method on an `alias` is an alternative. For example: `alias My${prim.ident().capitalize()} = ${prim.ident()}; fn (n My${prim.ident().capitalize()}) x2() { ... }`'
		}
	)
}

// check_foreign_type_not_pub checks that a `@[foreign]` C type is not "leaked" from the files they were declared in.
fn (c &Cat) check_foreign_type_not_pub(mut code_ast ast.AST, kind string, ident string, pos w.Pos, attributes [4]ast.Attribute) {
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
fn (c &Cat) check_type_decl_case(mut code_ast ast.AST, kind string, ident string, pos w.Pos, is_foreign bool) {
	if c.is_input_from_builtin(pos.input_id) {
		return
	}
	if w.is_complex_type_ident(ident) {
		return
	}
	// `@[foreign: <lib>]`
	if is_foreign {
		return
	}

	kw_pos := pos.with_len(kind.len)
	if !ident.starts_with_capital() {
		code_ast.errors << w.make_error(.cat, '${kind} `${ident}` must use PascalCase (e.g. `${ident.capitalize()}`)',
			pos: kw_pos
		)
		return
	}
	if ident.len == 1 {
		code_ast.errors << w.make_error(.cat, '${kind} `${ident}` must be at least two characters (single letters are not allowed)',
			pos: kw_pos
		)
	}
}

// check_decl_case checks that variable, constant, function and method names are not PascalCase.
// `$foreign` symbols are allowed to match the original symbol name.
fn (c &Cat) check_decl_case(mut code_ast ast.AST, stmt ast.DeclStmt) {
	if stmt.foreign.present {
		return
	}
	if c.is_input_from_builtin(stmt.pos.input_id) {
		return
	}
	val := code_ast.expr(stmt.value)
	if val is ast.FnExpr {
		if val.foreign.present || val.is_anonymous {
			return
		}
	}
	if !stmt.ident.starts_with_capital() {
		return
	}
	kind := if val is ast.FnExpr {
		if val.is_method { 'method' } else { 'function' }
	} else {
		'declaration'
	}
	code_ast.errors << w.make_error(.cat, '${kind} `${stmt.ident}` must use snake_case (e.g. `${stmt.ident.camel_to_snake()}`)',
		pos: stmt.pos
	)
}

// check_comptime_if_branches verifies every branch of a `$if` *expression* has a last
// expression value compatible with the first inferable branch's type.
fn (mut c Cat) check_comptime_if_branches(mut code_ast ast.AST, if_expr ast.IfExpr) {
	c.check_if_else_body_end_stmt(mut code_ast, if_expr.body)
	for ei in if_expr.elseif {
		c.check_if_else_body_end_stmt(mut code_ast, ei.body)
	}
	if if_expr.else != ast.c_nothing {
		c.check_if_else_body_end_stmt(mut code_ast, if_expr.else)
	}

	key := ScopeKey.from_id(code_ast.scope_id)
	mut ref_type := c.infer_branch_result_type(code_ast, key, if_expr.body) or {
		types.c_type_unknown
	}
	if ref_type.is_unknown() {
		for ei in if_expr.elseif {
			if t := c.infer_branch_result_type(code_ast, key, ei.body) {
				ref_type = t
				break
			}
		}
	}
	if ref_type.is_unknown() && if_expr.else != ast.c_nothing {
		if t := c.infer_branch_result_type(code_ast, key, if_expr.else) {
			ref_type = t
		}
	}
	if ref_type.is_unknown() {
		return
	}
	for ei in if_expr.elseif {
		c.check_branch_is_compatible(mut code_ast, key, ref_type, ei.body, ei.pos)
	}
	if if_expr.else != ast.c_nothing {
		c.check_branch_is_compatible(mut code_ast, key, ref_type, if_expr.else, pos_calc_else_keyword(code_ast,
			if_expr))
	}
}

// pos_calc_else_keyword returns the position of the `($)else` keyword.
fn pos_calc_else_keyword(code_ast &ast.AST, if_expr ast.IfExpr) w.Pos {
	prev_id := if if_expr.elseif.len > 0 { if_expr.elseif.last().body } else { if_expr.body }
	prev_block := code_ast.stmt(prev_id)
	else_block := code_ast.stmt(if_expr.else)
	if prev_block !is ast.BlockStmt || else_block !is ast.BlockStmt {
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
fn (mut c Cat) check_if_else_body_end_stmt(mut code_ast ast.AST, stmt_id ast.StmtId) {
	if stmt_id == ast.c_nothing {
		panic('(${@FILE_LINE}) expected a branch StmtId, got `c_nothing`')
	}
	branch_stmt := code_ast.stmt(stmt_id)
	if branch_stmt !is ast.BlockStmt {
		panic('(${@FILE_LINE}) expected an ast.BlockStmt as branch body, got ${branch_stmt.type_name()}')
	}
	block := branch_stmt as ast.BlockStmt
	if block.body.len == 0 {
		return
	}
	last := code_ast.stmt(block.body.last())
	if last !is ast.DeclStmt {
		return
	}
	decl := last as ast.DeclStmt
	value := code_ast.expr(decl.value)
	if value !is ast.FnExpr {
		return
	}
	fn_expr := value as ast.FnExpr
	if fn_expr.is_anonymous {
		return
	}
	code_ast.errors << w.make_error(.cat, '`\$if` expression branches should end with *anonymous* fn expressions',
		pos:     fn_expr.pos
		details: w.Details{
			text: 'Use `fn(...) ... { ... }` instead of the named declaration `fn ${fn_expr.ident}(...) ... { ... }` as the last expression'
		}
	)
}

fn (mut c Cat) check_branch_is_compatible(mut code_ast ast.AST, key ScopeKey, ref_type types.Type, branch_stmt_id ast.StmtId, pos w.Pos) {
	other := c.infer_branch_result_type(code_ast, key, branch_stmt_id) or { return }
	if !other.can_be_assigned_to(ref_type) && !ref_type.can_be_assigned_to(other) {
		code_ast.errors << w.make_error(.cat, '`\$if` expression branches produce incompatible types: inferred type branch is `${ref_type.debug()}` but other branch is `${other.debug()}`',
			pos: pos
		)
	}
}

// check_return_stmt checks that a `return <expr>` can be assigned to its enclosing function's declared return type.
fn (mut c Cat) check_return_stmt(mut code_ast ast.AST, stmt ast.ReturnStmt) {
	expected_raw := c.checker.current_fn_return_type or { return }
	if stmt.expr == ast.c_nothing {
		return
	}
	if expected_raw is types.Void {
		return
	}
	expr := code_ast.expr(stmt.expr)
	// `return none` / `return error(...)`
	if expr.is_none() {
		return
	}
	if expr.is_error_call(code_ast) {
		return
	}
	if expr is ast.FnExpr && !expr.type().return_type.present {
		// closure/fn literal may omit its return type (`fn[a]() { return a }`)
		return
	}
	actual_raw := c.infer_type(code_ast, expr) or { return }
	key := ScopeKey.from_id(code_ast.scope_id)
	expected := c.facts.resolve_type(c.resolve_type(expected_raw, key), key, ptr: false, alias: true)
	actual := c.facts.resolve_type(actual_raw, key, ptr: false, alias: true)
	// `?T`/`!T` (option/result) function accepts a returned value of its inner type `T`
	target := match expected {
		types.OptionType {
			c.facts.resolve_type(expected.value_type, key, ptr: false, alias: true)
		}
		types.ResultType {
			c.facts.resolve_type(expected.value_type, key, ptr: false, alias: true)
		}
		else {
			expected
		}
	}
	// `&void` (including `?&void`/`!&void`) allows any reference depth
	if target is types.Void && target.refs > 0 && actual.is_ref() {
		return
	}
	if prim := target.primitive() {
		if w.is_number_kind(prim) {
			c.set_literal_type(mut code_ast, stmt.expr, prim)
		}
	}
	if actual is types.Deferred {
		return
	}
	// `[<const>]T` from a `$load`ed/`$code`d file may not have a length yet
	if target.has_deferred(fixed_array_only: true) || actual.has_deferred(fixed_array_only: true) {
		return
	}

	if !actual.can_be_assigned_to(target) && !c.untyped_literal_fits(actual, target, key) {
		code_ast.errors << w.make_error(.cat, 'cannot return value of type `${actual.ident()}` from function declared to return `${expected.ident()}`. Use an explicit cast like `${target.ident()}(<expr>)`',
			pos: stmt.pos
		)
	} else {
		c.check_same_named_type(mut code_ast, actual, target, key, stmt.pos)
	}
}
