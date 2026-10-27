// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.types
import w.facts as _ { Scope, ScopeKey }
import w.util

$if time_cat ? || time_all ? {
	import time
}

// Checker state for `comptime_checker` and `checker`.
pub struct Checker {
mut:
	current_fn_return_type ?types.Type
	fn_depth               int
	stmt_depth             int
	inside_defer           bool
	loop_labels            []string
	// Node IDs "touched" (visited) during checks. NOTE: may contain duplicates!
	touched_exprs []ast.ExprId
	touched_stmts []ast.StmtId
	// For tracking down truly undefined idents
	undefined_idents    map[string]bool   // key: `<input_id>:<pos index>:<ident>` already registered undefined idents
	lexical             []map[string]bool // source code declared idents
	reported_casts      map[string]bool   // key: `<input_id>:<pos index>` already reported (unnecessary) casts (guards against polymorphic repeats)
	reported_overflows  map[string]bool   // key: `<input_id>:<pos index>` already reported out-of-range literals (guards against polymorphic repeats)
	reported_compares   map[string]bool   // key: `<input_id>:<pos index>` already reported comparison mismatches
	reported_operands   map[string]bool   // key: `<input_id>:<pos index>` already reported operand type mismatches
	reported_same_named map[string]bool   // key: `<input_id>:<pos index>` already reported same name type mismatches (rewrites revisit exprs)
	declared            map[string]string // key: `<fn scope id>`, value: `<input id>:<pos index>` of the declaration
	//
	after_rewrite bool // `true` if rewrite stage has run on the AST being checked
}

const c_lexical_fn_marker = '#fn'

fn (mut ch Checker) lexical_push() {
	ch.lexical << map[string]bool{}
}

fn (mut ch Checker) lexical_pop() {
	ch.lexical.pop()
}

fn (mut ch Checker) lexical_add(ident string) {
	if ch.lexical.len > 0 {
		ch.lexical[ch.lexical.len - 1][ident] = true
	}
}

// lexical_level returns the index of the innermost `lexical` level declaring `ident`, or `-1`.
fn (ch &Checker) lexical_level(ident string) int {
	for i := ch.lexical.len - 1; i >= 0; i-- {
		if ident in ch.lexical[i] {
			return i
		}
	}
	return -1
}

// lexical_has_fn returns `true` if a `lexical` level in `[from, to)` is the level of a fn literal.
fn (ch &Checker) lexical_has_fn(from int, to int) bool {
	for i in from .. to {
		if c_lexical_fn_marker in ch.lexical[i] {
			return true
		}
	}
	return false
}

fn (ch &Checker) lexical_has(ident string) bool {
	for i := ch.lexical.len - 1; i >= 0; i-- {
		if ident in ch.lexical[i] {
			return true
		}
	}
	return false
}

fn (mut ch Checker) touch_expr(id ast.ExprId) {
	$if dump_orphaned ? {
		if id != ast.c_nothing {
			ch.touched_exprs << id
		}
	}
}

fn (mut ch Checker) touch_stmt(id ast.StmtId) {
	$if dump_orphaned ? {
		if id != ast.c_nothing {
			ch.touched_stmts << id
		}
	}
}

pub fn (c &Checker) is_top_level() bool {
	return c.fn_depth == 0
}

@[params]
pub struct CheckerConfig {
pub:
	after_rewrite bool = true // `true` if rewrite stage has run on the AST being checked
}

// checker runs CAT checks that can only be done *after* all `comptime` stages.
// NOTE: there should never be redundant checks run here and in the comptime checker stage.
// See also: @Cat.comptime_checker
fn (mut c Cat) checker(mut code_ast ast.AST, config CheckerConfig) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
		// BUG: ' <- fixes (TS?) syntax highlighting :(
	}

	c.checker.after_rewrite = config.after_rewrite
	c.check_declared_literals(mut code_ast)
	c.check_fixed_array_lengths(mut code_ast)
	c.checker.lexical_push()
	c.check_body(mut code_ast, code_ast.body)
	c.checker.lexical_pop()
}

// check_redeclaration checks that `stmt` is not already declared in same scope.
// TODO: Functions and values are checked elsewhere it should probably be joined in one place if possible
fn (mut c Cat) check_redeclaration(mut code_ast ast.AST, stmt ast.DeclStmt, val ast.Expr) {
	// TODO: Some `__` prefixed idents are compiler generated currenty, that should be changed to somehting predictable, since userspace `__` prefixes should be allowed...
	if stmt.ident == w.c_ignore_ident || stmt.ident.starts_with('__') {
		return
	}
	if val is ast.FnExpr {
		// NOTE: `scope_id()`. Methods with same name but with *different receivers* are ok
		key := val.scope_id()
		at := '${stmt.pos.input_id}:${stmt.pos.index}'
		if first := c.checker.declared[key] {
			if first != at {
				c.error_type(mut code_ast, 'redeclaration of function `${stmt.ident}`${c.declared_at(code_ast,
					stmt.ident, stmt.scope_id, stmt.pos)} is not allowed',
					pos: stmt.pos
				)
			}
			return
		}
		c.checker.declared[key] = at
		return
	}
	if c.checker.lexical.len > 0 && stmt.ident in c.checker.lexical.last() {
		c.error_type(mut code_ast, 'redeclaration of `${stmt.ident}`${c.declared_at(code_ast,
			stmt.ident, stmt.scope_id, stmt.pos)} is not allowed',
			pos: stmt.pos
		)
	}
}

// check_declared_literals checks all literals are the type the init or decl says they are.
// See also: `check_unnecessary_cast`
// See also: `check_literal_overflow`
fn (mut c Cat) check_declared_literals(mut code_ast ast.AST) {
	for i in 1 .. code_ast.exprs.len {
		expr := code_ast.exprs[i]
		if expr is ast.ArrayInitExpr {
			hint, first_states_type := ast.array_init_elem_hint(code_ast, expr)
			for j, entry in expr.exprs {
				if j == 0 && first_states_type {
					continue
				}
				c.check_declared_literal(mut code_ast, entry, hint)
			}
			c.check_declared_literal(mut code_ast, expr.init, hint)
		} else if expr is ast.MapInitExpr {
			key_hint, value_hint := ast.map_init_kv_hint(code_ast, expr)
			for j, kv in expr.kv_exprs {
				// first pair determine is key/value types
				if j == 0 {
					continue
				}
				c.check_declared_literal(mut code_ast, kv.key, key_hint)
				c.check_declared_literal(mut code_ast, kv.value, value_hint)
			}
		}
	}
	for i in 1 .. code_ast.stmts.len {
		stmt := code_ast.stmts[i]
		// `x :<type>: ..` / `x :<type>= ..` states the type of its value
		if stmt is ast.DeclStmt {
			if !stmt.ident.starts_with(c_tmp_arr_init_prefix) {
				c.check_declared_literal(mut code_ast, stmt.value, stmt.type_hint)
			}
			c.check_declared_int_expr(mut code_ast, stmt)
		}
	}
}

fn (mut c Cat) check_declared_literal(mut code_ast ast.AST, id ast.ExprId, hint types.Type) {
	c.check_unnecessary_cast(mut code_ast, id, hint)
	c.check_literal_overflow(mut code_ast, id, hint)
}

// check_no_amp_init errors on specific `&Type{...}` heap instantiations in `id`.
// W only supports `&Type{...}` in *some* places to avoid implicit/hard to spot heap allocations.
fn (mut c Cat) check_no_amp_init(mut code_ast ast.AST, id ast.ExprId, recurse bool) {
	if id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(id)
	if expr is ast.PrefixExpr {
		if expr.operator.kind == .amp && code_ast.expr(expr.right) is ast.UnionOrStructInitExpr {
			code_ast.errors << w.make_error(.cat, '"&" only supported on identifiers',
				pos:     expr.operator.pos()
				details: w.Details{
					text: 'Use `instance := &Type{}; func(instance)` instead of `func(&Type{})`'
				}
			)
			return
		}
	}
	if !recurse {
		return
	}
	match expr {
		ast.InfixExpr {
			c.check_no_amp_init(mut code_ast, expr.left, recurse)
			c.check_no_amp_init(mut code_ast, expr.right, recurse)
		}
		ast.PrefixExpr {
			c.check_no_amp_init(mut code_ast, expr.right, recurse)
		}
		ast.GroupExpr, ast.CastExpr {
			c.check_no_amp_init(mut code_ast, expr.expr, recurse)
		}
		ast.IndexExpr {
			c.check_no_amp_init(mut code_ast, expr.left, recurse)
			c.check_no_amp_init(mut code_ast, expr.index, recurse)
		}
		ast.MemberExpr {
			c.check_no_amp_init(mut code_ast, expr.left, recurse)
		}
		else {}
	}
}

fn (mut c Cat) check_body(mut code_ast ast.AST, body []ast.StmtId) {
	for stmt_id in body {
		c.check_stmt(mut code_ast, stmt_id)
	}
}

fn (mut c Cat) check_stmt(mut code_ast ast.AST, stmt_id ast.StmtId) {
	if stmt_id == ast.c_nothing {
		return
	}
	c.checker.touch_stmt(stmt_id)
	c.checker.stmt_depth++
	defer { c.checker.stmt_depth-- }
	stmt := code_ast.stmt(stmt_id)
	match stmt {
		ast.ExprStmt {
			c.check_expr(mut code_ast, stmt.expr)
		}
		ast.DeclStmt {
			c.check_decl_stmt(mut code_ast, stmt)
		}
		ast.BlockStmt {
			if stmt.is_scoped {
				c.checker.lexical_push()
			}
			c.check_body(mut code_ast, stmt.body)
			if stmt.is_scoped {
				c.checker.lexical_pop()
			}
		}
		ast.ForStmt {
			c.check_no_amp_init(mut code_ast, stmt.cond, true)
			c.check_no_amp_init(mut code_ast, stmt.incr, true)
			c.checker.lexical_push()
			if stmt.ident != '' {
				c.checker.lexical_add(stmt.ident)
			}
			if stmt.key_ident != '' {
				c.checker.lexical_add(stmt.key_ident)
			}
			c.check_stmt(mut code_ast, stmt.init)
			for sid in stmt.prelude {
				c.check_stmt(mut code_ast, sid)
			}
			c.check_expr(mut code_ast, stmt.cond)
			c.check_expr(mut code_ast, stmt.incr)
			c.checker.loop_labels << stmt.label
			c.check_stmt(mut code_ast, stmt.body)
			c.checker.loop_labels.pop()
			c.checker.lexical_pop()
		}
		ast.ContextPushStmt {
			c.check_stmt(mut code_ast, stmt.body)
		}
		ast.DeferStmt {
			c.check_stmt(mut code_ast, stmt.body)
		}
		ast.CompTimeStmt {
			code_ast.errors << w.make_error(.cat, 'CompTimeStmt should be resolved by now',
				pos: stmt.pos
			)
			c.check_stmt(mut code_ast, stmt.stmt)
		}
		ast.ContinueStmt {
			in_loop := stmt.scope_id.split('.').any(it.starts_with('for#'))
			if !in_loop {
				code_ast.errors << w.make_error(.cat, '`continue` statement is not inside a loop',
					pos: stmt.pos
				)
			} else if stmt.label != '' && stmt.label !in c.checker.loop_labels {
				code_ast.errors << w.make_error(.cat, 'invalid label name `${stmt.label}`',
					pos: stmt.pos
				)
			}
		}
		ast.BreakStmt {
			in_loop := stmt.scope_id.split('.').any(it.starts_with('for#'))
			if !in_loop {
				code_ast.errors << w.make_error(.cat, '`break` statement is not inside a loop',
					pos: stmt.pos
				)
			} else if stmt.label != '' && stmt.label !in c.checker.loop_labels {
				code_ast.errors << w.make_error(.cat, 'invalid label name `${stmt.label}`',
					pos: stmt.pos
				)
			}
		}
		ast.AssertStmt {
			c.check_expr(mut code_ast, stmt.expr)
			c.check_expr(mut code_ast, stmt.message)
		}
		ast.PrintStmt {
			c.check_expr(mut code_ast, stmt.expr)
		}
		ast.ReturnStmt {
			c.check_expr(mut code_ast, stmt.expr)
		}
		ast.UnionOrStructDeclStmt {
			kind := if stmt.is_union { w.c_keyword_union_ident } else { w.c_keyword_struct_ident }
			c.check_type_decl_is_top_level(mut code_ast, kind, stmt.ident, stmt.pos)
			for field in stmt.fields {
				if field.ident.starts_with('@') && stmt.ident != w.c_builtin_context_ident {
					code_ast.errors << w.make_error(.cat, '`@` prefixed field `${field.ident}` is only allowed in the builtin `${w.c_builtin_context_ident}` struct',
						pos: field.pos
					)
				}
				c.check_expr(mut code_ast, field.default)
			}
		}
		ast.EnumDeclStmt {
			c.check_type_decl_is_top_level(mut code_ast, w.c_keyword_enum_ident, stmt.ident,
				stmt.pos)
			c.checker.lexical_push()
			for field in stmt.fields {
				c.check_expr(mut code_ast, field.value)
				c.checker.lexical_add(field.ident)
			}
			c.checker.lexical_pop()
		}
		ast.AliasDeclStmt {
			c.check_type_decl_is_top_level(mut code_ast, w.c_keyword_alias_ident, stmt.ident,
				stmt.pos)
		}
		ast.ErrorStmt, ast.SemicolonStmt, ast.CBlockStmt, ast.ImportStmt, ast.MarkStmt {}
	}
}

fn (c &Cat) check_type_decl_is_top_level(mut code_ast ast.AST, kind string, ident string, pos w.Pos) {
	if c.checker.stmt_depth <= 1 {
		return
	}
	code_ast.errors << w.make_error(.cat, '${kind} `${ident}` is declared inside a function or block, W only supports top-level type declarations',
		pos:     pos.with_len(kind.len)
		details: w.Details{
			text: 'Move the `${kind} ${ident}` declaration to the top level'
		}
	)
}

// check_cast_from_bool checks that cast value `expr` is not a `bool`.
fn (mut c Cat) check_cast_from_bool(mut code_ast ast.AST, expr ast.CastExpr) {
	key := ScopeKey.from_id(c.expr_scope_id(code_ast, expr.expr) or { code_ast.scope_id })
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.expr)) or { return }
	operand := c.facts.resolve_type(t, key, ptr: false, alias: true)
	if !(operand is types.Primitive && operand.type == .bool && operand.refs == 0) {
		return
	}
	pos_key := '${expr.pos.input_id}:${expr.pos.index}'
	if pos_key !in c.checker.reported_casts {
		c.checker.reported_casts[pos_key] = true
		code_ast.errors << w.make_error(.cat, 'cast from `bool` to `${expr.type.ident()}` is not allowed. Use `if x { 1 } else { 0 }` instead',
			pos: expr.pos
		)
	}
}

enum OperandKind {
	boolean
	number
}

// operand_mismatch returns type of `id` if it is not a value of `kind`, or `none`.
fn (c &Cat) operand_mismatch(code_ast &ast.AST, id ast.ExprId, kind OperandKind) ?types.Type {
	key := ScopeKey.from_id(c.expr_scope_id(code_ast, id) or { code_ast.scope_id })
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(id)) or { return none }
	operand := c.facts.resolve_type(t, key, ptr: false, alias: true)
	if operand.is_unresolved() || operand.is_unknown() || operand is types.PolyParam
		|| operand is types.PolyValue {
		return none
	}
	if operand is types.Primitive && operand.refs == 0 {
		ok := match kind {
			.boolean { w.is_bool_kind(operand.type) }
			.number { w.is_number_kind(operand.type) }
		}
		if ok {
			return none
		}
	}
	return operand
}

// check_operand checks that `id` is a value of `kind`. Error is prefixed with `what`.
fn (mut c Cat) check_operand(mut code_ast ast.AST, id ast.ExprId, kind OperandKind, what string, pos w.Pos) {
	operand := c.operand_mismatch(code_ast, id, kind) or { return }
	reported_key := '${pos.input_id}:${pos.index}'
	if reported_key in c.checker.reported_operands {
		return
	}
	c.checker.reported_operands[reported_key] = true
	want := if kind == .boolean { 'a `bool`' } else { 'a number' }
	code_ast.errors << w.make_error(.cat, '${what} must be ${want}, not `${operand.ident(ptr: true)}`',
		pos: pos
	)
}

// check_if_cond checks that `if` condition `id` is a `bool`.
fn (mut c Cat) check_if_cond(mut code_ast ast.AST, id ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	c.check_operand(mut code_ast, id, .boolean, 'the `if` condition', code_ast.expr(id).pos_bug())
}

fn cast_targets_bool(t types.Type) bool {
	if t is types.Primitive {
		return t.type == .bool
	}
	if t.is_ref() {
		inner := t.with_refs(0)
		if inner is types.Primitive {
			return inner.type == .bool
		}
	}
	return false
}

// check_unnecessary_cast appends a `.cat` error to AST `errors` if the cast `id` if `hint` a (declaration) `hint` is already provided.
// NOTE: one `wlang fmt` would remove...
fn (mut c Cat) check_unnecessary_cast(mut code_ast ast.AST, id ast.ExprId, hint types.Type) {
	operand := ast.redundant_cast_operand(code_ast, id, hint) or { return }
	cast := code_ast.expr(id) as ast.CastExpr
	if literal_overflows(code_ast, operand, cast.type) {
		// let `check_literal_overflow` error on it
		return
	}
	key := '${cast.pos.input_id}:${cast.pos.index}'
	if key in c.checker.reported_casts {
		return
	}
	c.checker.reported_casts[key] = true
	code_ast.errors << w.make_error(.cat, 'unnecessary `${cast.type.ident()}` cast, run `wlang fmt` to remove it',
		pos: cast.pos
	)
}

// check_literal_overflow appends a `.cat` error to AST `errors` if literal `id` is out of bounds for declared `hint`.
fn (mut c Cat) check_literal_overflow(mut code_ast ast.AST, id ast.ExprId, hint types.Type) {
	if !literal_overflows(code_ast, id, hint) {
		return
	}
	expr := code_ast.expr(id)
	lit_value := integer_literal_string(code_ast, expr) or { return }
	mut pos := expr.pos_bug()
	if expr is ast.PrefixExpr {
		// underline all of `-129`, not just the `-`
		pos = pos.extend(code_ast.expr(expr.right).pos_bug())
	}
	key := '${pos.input_id}:${pos.index}'
	if key in c.checker.reported_overflows {
		return
	}
	c.checker.reported_overflows[key] = true
	code_ast.errors << w.make_error(.cat, 'constant `${lit_value}` overflows `${hint.ident()}`',
		pos: pos
	)
}

// check_declared_int_expr checks that a const int expression fit its declaration type.
fn (mut c Cat) check_declared_int_expr(mut code_ast ast.AST, stmt ast.DeclStmt) {
	if stmt.value == ast.c_nothing {
		return
	}
	key := ScopeKey.from_id(stmt.scope_id)
	mut target := types.Type(types.primitive(.int))
	if !stmt.type_hint.is_unknown() {
		resolved := c.facts.resolve_type(stmt.type_hint, key, ptr: false, alias: true)
		wtype := resolved.native_scalar_wtype() or { return }
		if !w.is_integer_kind(wtype) {
			return
		}
		target = resolved
	}
	const_value := c.eval_const_int(code_ast, stmt.value, key) or { return }
	wtype := target.native_scalar_wtype() or { return }
	// Signed, so unsigned type read same bits unsigned `x :u64: 1 << 63` is `9223372036854775808`, not the negative `i64`
	unsigned := wtype in [.u8, .u16, .u32, .u64, .usize, .char]!
	mut signed, mut magnitude, mut negative := w.parse_integer_literal(const_value.str()) or {
		return
	}
	if unsigned && negative {
		magnitude = u64(const_value)
		negative = false
	}
	if !wtype.integer_fits(signed, magnitude, negative) {
		value_expr := code_ast.expr(stmt.value)
		pos := value_expr.pos_bug()
		lit_value := integer_literal_string(code_ast, value_expr) or { const_value.str() }
		reported_key := '${pos.input_id}:${pos.index}'
		if reported_key in c.checker.reported_overflows {
			return
		}
		c.checker.reported_overflows[reported_key] = true
		// CAT temp (`__arr_init_<n>`)
		code_ast.errors << w.make_error(.cat, 'constant `${lit_value}` overflows `${target.ident()}`',
			pos:     pos
			details: w.Details{
				text: if stmt.ident.starts_with('__') {
					'Use a value that fits `${target.ident()}`'
				} else {
					'Use a type hint, e.g. `${stmt.ident} :i64: ...` or cast the value'
				}
			}
		)
		return
	}
	if wtype == .int || (const_value < 0 && !unsigned)
		|| code_ast.expr(stmt.value) is ast.BasicLitExpr {
		return
	}
	code_ast.set_expr(stmt.value, ast.BasicLitExpr{
		pos:   code_ast.expr(stmt.value).pos_bug()
		kind:  .integer
		value: if unsigned { magnitude.str() } else { const_value.str() }
	})
}

// literal_overflows returns `true` if `id` is out of bounds for `t` type range, `false` otherwise.
fn literal_overflows(code_ast &ast.AST, id ast.ExprId, t types.Type) bool {
	if id == ast.c_nothing {
		return false
	}
	target := t.native_scalar_wtype() or { return false }
	if !w.is_integer_kind(target) {
		return false
	}
	lit_value := integer_literal_string(code_ast, code_ast.expr(id)) or { return false }
	signed, magnitude, negative := w.parse_integer_literal(lit_value) or { return false }
	return !target.integer_fits(signed, magnitude, negative)
}

// check_cast_constant_overflow appends a `.cat` error to AST `errors` if the cast value of a constant
// integer literal falls outside cast target's range.
fn check_cast_constant_overflow(mut code_ast ast.AST, expr ast.CastExpr, inner ast.Expr) {
	lit_value := integer_literal_string(code_ast, inner) or { return }
	target := expr.type.primitive() or { return }
	signed, magnitude, negative := w.parse_integer_literal(lit_value) or { return }
	if target.integer_fits(signed, magnitude, negative) {
		return
	}
	code_ast.errors << w.make_error(.cat, 'constant `${lit_value}` overflows `${expr.type.ident()}`',
		pos: expr.pos
	)
}

// integer_literal_string returns an integer literal's text when `expr` is a `BasicLitExpr.integer` or a negative
// prefixed integer.
// integer_literal_string returns `none` otherwise.
fn integer_literal_string(code_ast &ast.AST, expr ast.Expr) ?string {
	if expr is ast.BasicLitExpr {
		if expr.kind == .integer {
			return expr.value
		}
		return none
	}
	if expr is ast.PrefixExpr {
		if expr.operator.kind == .dash {
			right := code_ast.expr(expr.right)
			if right is ast.BasicLitExpr {
				if right.kind == .integer {
					return '-${right.value}'
				}
			}
		}
	}
	return none
}

// allow_taking_address_of returns `true` if `&` is allowed (and can) take the address of `expr_id`.
fn (c &Cat) allow_taking_address_of(code_ast &ast.AST, expr_id ast.ExprId) bool {
	mut id := expr_id
	for {
		e := code_ast.expr(id)
		match e {
			ast.IdentExpr { return true }
			ast.MemberExpr { id = e.left }
			ast.IndexExpr { id = e.left }
			ast.GroupExpr { id = e.expr }
			else { return false }
		}
	}
	return false
}

fn (mut c Cat) check_expr(mut code_ast ast.AST, expr_id ast.ExprId) {
	if expr_id == ast.c_nothing {
		return
	}
	c.checker.touch_expr(expr_id)
	expr := code_ast.expr(expr_id)
	match expr {
		ast.PrefixExpr {
			mut skip_recurse := false
			if expr.operator.kind == .amp {
				right := code_ast.expr(expr.right)
				if right is ast.UnionOrStructInitExpr {
					struct_ident := right.type_ident
					if kv := right.at_allocator_field(code_ast) {
						// leftover `@allocator:` desugar did not touch
						if c.env.backend == .vm && code_ast.type != .module {
							// TODO: why only VM backend?
							code_ast.errors << w.make_error(.cat, '`${w.c_at_allocator_key}:` in `&${struct_ident}{...}` is only supported in declarations (`:=`) and assignments (`=`)',
								pos: code_ast.expr(kv.key).pos_bug()
							)
						}
						c.check_union_or_struct_init(mut code_ast, right, true)
						skip_recurse = true
					}
				} else if right is ast.PrefixExpr {
					inner := c.unwrap_amp_chain(code_ast, right.right)
					if inner is ast.UnionOrStructInitExpr {
						code_ast.errors << w.make_error(.cat, 'only a single `&` is allowed before a type literal',
							pos: expr.pos.extend(inner.pos)
						)
						// NOTE: Skips recursion since inner .amp(s) re-fires the same error?!
						skip_recurse = true
					}
				} else if right is ast.ArrayInitExpr && right.is_fixed {
					// TODO: disallow: `&[<length expr>]<Type>{...}` heap allocate a fixed-size array literal?
				} else if !c.allow_taking_address_of(code_ast, expr.right) {
					code_ast.errors << w.make_error(.cat, 'address-of operator `&` requires a variable, field or element operand. Use e.g. `&var`, `&s.field` or `&a[i]`',
						pos: expr.pos.extend(right.pos_bug())
					)
				}
			}
			errors_before := code_ast.errors.len
			if !skip_recurse {
				c.check_expr(mut code_ast, expr.right)
			}

			if code_ast.errors.len == errors_before {
				if expr.operator.kind == .not {
					c.check_operand(mut code_ast, expr.right, .boolean, 'the operand of `!`',
						expr.pos)
				} else if expr.operator.kind == .dash {
					c.check_operand(mut code_ast, expr.right, .number, 'the operand of `-`',
						expr.pos)
				}
			}
		}
		ast.IfExpr {
			c.check_no_amp_init(mut code_ast, expr.cond, true)
			for elseif in expr.elseif {
				c.check_no_amp_init(mut code_ast, elseif.cond, true)
			}
			if expr.is_expr && expr.else == ast.c_nothing && !expr.is_match() {
				code_ast.errors << w.make_error(.cat, '`if` expression must have an `else` branch',
					pos: expr.pos
				)
			}
			if expr.is_expr {
				c.check_if_expr_branches(mut code_ast, expr)
			}
			if expr.is_match() {
				c.check_match(mut code_ast, expr)
			}
			c.check_expr(mut code_ast, expr.match_expr)
			cond_errors := code_ast.errors.len
			c.check_expr(mut code_ast, expr.cond)
			if !expr.is_match() && expr.unwrap_ident == '' && code_ast.errors.len == cond_errors {
				c.check_if_cond(mut code_ast, expr.cond)
			}
			if expr.unwrap_ident != '' {
				c.checker.lexical_push()
				c.checker.lexical_add(expr.unwrap_ident)
				c.check_stmt(mut code_ast, expr.body)
				c.checker.lexical_pop()
			} else {
				c.check_stmt(mut code_ast, expr.body)
			}
			for elseif in expr.elseif {
				for sid in elseif.prelude {
					c.check_stmt(mut code_ast, sid)
				}
				elseif_errors := code_ast.errors.len
				c.check_expr(mut code_ast, elseif.cond)
				if !expr.is_match() && code_ast.errors.len == elseif_errors {
					c.check_if_cond(mut code_ast, elseif.cond)
				}
				c.check_stmt(mut code_ast, elseif.body)
			}
			c.check_stmt(mut code_ast, expr.else)
		}
		ast.CallExpr {
			callee := code_ast.expr(expr.callee)
			if callee is ast.GroupExpr {
				code_ast.errors << w.make_error(.cat, 'calling a group is not allowed',
					pos: callee.pos.extend(expr.pos)
				)
			}
			c.check_expr(mut code_ast, expr.callee)
			c.check_callee_callable(mut code_ast, expr)
			c.fit_call_arg_literals(mut code_ast, expr)
			if fn_type := c.resolve_call_fn_type(code_ast, expr) {
				c.check_call_arity(mut code_ast, expr, fn_type)
				c.check_call_arg_literals(mut code_ast, expr, fn_type)
				c.check_call_arg_types(mut code_ast, expr, fn_type)
			}
			for arg_id in expr.args {
				c.check_no_amp_init(mut code_ast, arg_id, false)
				c.check_expr(mut code_ast, arg_id)
			}
			if expr.or_block != ast.c_nothing {
				c.checker.lexical_push()
				c.checker.lexical_add(w.c_or_err_ident)
				c.check_stmt(mut code_ast, expr.or_block)
				c.checker.lexical_pop()
			}
		}
		ast.CastExpr {
			// Disallow `bool(x)` and `&bool(x)`
			if !expr.is_generated && cast_targets_bool(expr.type) {
				code_ast.errors << w.make_error(.cat, 'cast to `${expr.type.ident()}` is not allowed. Use `x != 0` instead',
					pos: expr.pos
				)
			} else if !expr.is_generated {
				c.check_cast_from_bool(mut code_ast, expr)
			}
			inner := code_ast.expr(expr.expr)
			check_cast_constant_overflow(mut code_ast, expr, inner)
			c.check_expr(mut code_ast, expr.expr)
		}
		ast.InfixExpr {
			mut cur_id := expr_id
			for {
				cur := code_ast.expr(cur_id)
				if cur is ast.InfixExpr {
					if c.checker.after_rewrite && cur.operator.kind in [.key_in, .not_in]! {
						code_ast.errors << w.make_error(.cat, 'the `${cur.operator.lexeme}` operator is only supported for map (`<key>, <value> ${cur.operator.lexeme} <map>`) and array (`<value> ${cur.operator.lexeme} <array>`) tests',
							pos: cur.pos
						)
					}
					c.check_fixed_array_push(mut code_ast, cur)
					c.check_string_concat(mut code_ast, cur)
					c.check_compare_types(mut code_ast, cur)
					c.fit_infix_literals(mut code_ast, cur)
					c.check_expr(mut code_ast, cur.right)
					cur_id = cur.left
				} else {
					c.check_expr(mut code_ast, cur_id)
					break
				}
			}
		}
		ast.AssignExpr {
			c.check_assign_lvalue(mut code_ast, expr)
			c.check_assign_to_const(mut code_ast, expr)
			c.check_assign_types(mut code_ast, expr)
			left := code_ast.expr(expr.left)

			if !(left is ast.IdentExpr && left.value == w.c_ignore_ident
				&& expr.operator.kind == .assign) {
				c.check_expr(mut code_ast, expr.left)
			}
			c.check_expr(mut code_ast, expr.right)
		}
		ast.IndexExpr {
			if c.checker.after_rewrite && expr.or_block != ast.c_nothing {
				// `x[index] or { }` blocks should have been rewritten before the checker runs
				code_ast.errors << w.make_error(.cat, '`or { }` blocks are only supported on array and string index expressions',
					pos: expr.pos
				)
			}
			c.check_fixed_array_index_bounds(mut code_ast, expr)
			c.check_expr(mut code_ast, expr.left)
			c.check_expr(mut code_ast, expr.index)
		}
		ast.MemberExpr {
			c.check_member_expr(mut code_ast, expr)
			c.check_call_result_member(mut code_ast, expr)
			c.check_expr(mut code_ast, expr.left)
		}
		ast.GroupExpr {
			c.check_expr(mut code_ast, expr.expr)
		}
		ast.UnionOrStructInitExpr {
			c.check_union_or_struct_init(mut code_ast, expr, false)
		}
		ast.ArrayInitExpr {
			for eid in expr.exprs {
				c.check_expr(mut code_ast, eid)
			}
			c.check_expr(mut code_ast, expr.init)
			c.check_expr(mut code_ast, expr.cap)
			c.check_expr(mut code_ast, expr.len)
		}
		ast.MapInitExpr {
			for kv in expr.kv_exprs {
				c.check_expr(mut code_ast, kv.key)
				c.check_expr(mut code_ast, kv.value)
			}
			c.check_expr(mut code_ast, expr.allocator)
		}
		ast.FnExpr {
			c.check_fn_params_count(mut code_ast, expr)
			c.check_fn_ref_container_params(mut code_ast, expr)
			mut global_captures := []string{}
			for capture in expr.captures {
				level := c.checker.lexical_level(capture)
				if level >= 0 && !c.checker.lexical_has_fn(0, level + 1) {
					global_captures << capture
					code_ast.errors << w.make_error(.cat, 'no need to capture variable `${capture}` from global scope',
						pos: expr.pos
					)
				}
			}
			c.checker.lexical_push()
			c.checker.lexical_add(c_lexical_fn_marker)
			if expr.is_anonymous {
				// `f :: fn () { f() }`
				c.checker.lexical_add(expr.ident)
			}
			for param in expr.params {
				c.checker.lexical_add(param.ident)
			}
			for capture in expr.captures {
				if capture !in global_captures {
					c.checker.lexical_add(capture)
				}
			}
			c.check_stmt(mut code_ast, expr.body)
			c.checker.lexical_pop()
		}
		ast.CompTimeExpr {
			c.check_expr(mut code_ast, expr.expr)
		}
		ast.IdentExpr {
			c.check_ident_expr(mut code_ast, expr)
		}
		ast.ErrorExpr, ast.NilExpr, ast.BasicLitExpr, ast.StringInterLitExpr, ast.ContextExpr,
		ast.EnumValueExpr, ast.CompTimeConstExpr, ast.MarkExpr {}
		ast.ChanExpr {
			panic('(${@FILE_LINE}) unexpected ChanExpr{.${expr.kind}}, it should have been desugared by the parser')
		}
	}
}

// check_ident_expr checks that an ident resolves to a known "thing" (variable, function, type or module)
fn (mut c Cat) check_ident_expr(mut code_ast ast.AST, expr ast.IdentExpr) {
	if expr.value == w.c_ignore_ident {
		report_key := '${expr.pos.input_id}:${expr.pos.index}:${expr.value}'
		if report_key !in c.checker.undefined_idents {
			c.checker.undefined_idents[report_key] = true
			code_ast.errors << w.make_error(.cat, 'cannot use `_` as a value', pos: expr.pos)
		}
		return
	}
	if code_ast.type == .module {
		// TODO: module builtin scopes (`panic`, `join`, ...) are not merged in yet so calls to them will error
		return
	}
	if expr.value == w.c_ignore_ident || expr.value.starts_with('@') || expr.scope_id == '' {
		return
	}
	level := c.checker.lexical_level(expr.value)
	if level >= 0 {
		// a local of an enclosing fn, used in a closure
		if c.checker.lexical_has_fn(0, level + 1)
			&& c.checker.lexical_has_fn(level + 1, c.checker.lexical.len) {
			code_ast.errors << w.make_error(.cat, '`${expr.value}` is a variable of an enclosing fn, the closure must capture it',
				pos:     expr.pos
				details: w.Details{
					text: 'capture it `fn [${expr.value}](...) { ... }`'
				}
			)
		}
		return
	}
	key := ScopeKey.from_id(expr.scope_id)
	var_opt, _ := c.facts.find_var(expr.value, key)
	if var_opt != none {
		return
	}
	type_opt, _ := c.facts.find_type(expr.value, key)
	if type_opt != none {
		return
	}
	if c.facts.is_module_ident(expr.value, key) {
		return
	}
	report_key := '${expr.pos.input_id}:${expr.pos.index}:${expr.value}'
	if report_key in c.checker.undefined_idents {
		return
	}
	c.checker.undefined_idents[report_key] = true
	code_ast.errors << w.make_error(.cat, 'undefined identifier `${expr.value}`',
		pos: expr.pos
	)
}

// check_fixed_array_push checks for disallowed `fa << x` on a fixed-size array.
fn (c &Cat) check_fixed_array_push(mut code_ast ast.AST, expr ast.InfixExpr) {
	if expr.operator.kind != .left_shift {
		return
	}
	scope_id := c.expr_scope_id(code_ast, expr.left) or { code_ast.scope_id }
	key := ScopeKey.from_id(scope_id)
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.left)) or { return }
	r := c.facts.resolve_type(t, key, alias: true)
	if r.is_ref() || r.unwrap_alias() !is types.FixedArray {
		return
	}
	code_ast.errors << w.make_error(.cat, 'cannot `<<` (push) to fixed-size array of type `${r.ident()}`',
		pos: expr.pos
	)
}

// check_string_concat checks for disallowed `'mon' + 'key'` (string interpolation should be used instead)
fn (c &Cat) check_string_concat(mut code_ast ast.AST, expr ast.InfixExpr) {
	if expr.operator.kind != .plus {
		return
	}
	scope_id := c.expr_scope_id(code_ast, expr.left) or {
		c.expr_scope_id(code_ast, expr.right) or { code_ast.scope_id }
	}
	key := ScopeKey.from_id(scope_id)
	// A `string` on *either* side of infix operator is concatenation e.g. `'a' + 1` or `'a' + 'b'`
	if !c.is_string_operand(code_ast, key, expr.left)
		&& !c.is_string_operand(code_ast, key, expr.right) {
		return
	}
	code_ast.errors << w.make_error(.cat, 'string concatenation with `+` is not allowed. Use string interpolation instead via `"\${x}\${y}"`',
		pos: expr.pos
	)
}

enum CmpGroup {
	number
	boolean
	str
	enumeration
	pointer
	nil_ptr
	function
	aggregate
}

// cmp_group returns the `CmpGroup` of `t`, or `none` if comparisons with `t` are not checked.
fn cmp_group(t types.Type) ?CmpGroup {
	if t is types.Nil {
		return .nil_ptr
	}
	if t.is_ref() {
		return .pointer
	}
	u := t.unwrap_alias()
	return match u {
		types.Primitive {
			if u.type in [.bool, .untyped_bool]! {
				CmpGroup.boolean
			} else if u.type == .unknown {
				none
			} else {
				CmpGroup.number
			}
		}
		types.Rune {
			CmpGroup.number
		}
		types.String {
			CmpGroup.str
		}
		types.Enum {
			CmpGroup.enumeration
		}
		types.FnType {
			CmpGroup.function
		}
		types.Struct, types.Union, types.Array, types.FixedArray, types.Map {
			CmpGroup.aggregate
		}
		else {
			none
		}
	}
}

// cmp_groups_match returns `true` if operands of group `a` and `b` compare to each other.
fn cmp_groups_match(a CmpGroup, b CmpGroup) bool {
	if a == b {
		return true
	}
	if a == .nil_ptr {
		return b in [.pointer, .function]!
	}
	if b == .nil_ptr {
		return a in [.pointer, .function]!
	}
	return false
}

// is_untyped_float returns `true` if `t` is an untyped float constant.
fn is_untyped_float(t types.Type) bool {
	prim := t.primitive() or { return false }
	return prim == .untyped_float
}

// check_compare_types checks that the operands of a comparison compare to each other.
fn (mut c Cat) check_compare_types(mut code_ast ast.AST, expr ast.InfixExpr) {
	if !expr.operator.kind.is_cmp_operator() {
		return
	}
	scope_id := c.expr_scope_id(code_ast, expr.left) or {
		c.expr_scope_id(code_ast, expr.right) or { code_ast.scope_id }
	}
	key := ScopeKey.from_id(scope_id)
	lt := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.left)) or { return }
	rt := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr.right)) or { return }
	left := c.facts.resolve_type(lt, key, ptr: false, alias: true)
	right := c.facts.resolve_type(rt, key, ptr: false, alias: true)
	if left.is_unresolved() || right.is_unresolved() {
		return
	}
	lg := cmp_group(left) or { return }
	rg := cmp_group(right) or { return }
	if lg == .aggregate {
		// `rewrite_cmp` checks these
		return
	}
	op := expr.operator.lexeme
	mut msg := ''
	mut details := ''
	if !cmp_groups_match(lg, rg) || (lg == .enumeration && (left.unwrap_alias().fqi() or { '' }) != (right.unwrap_alias().fqi() or {
		''
	})) || (lg == .pointer && rg == .pointer && !left.is_voidptr() && !right.is_voidptr() && left.ident(
		ptr: true
	) != right.ident(ptr: true)) {
		msg = '`${left.ident(ptr: true)}` does not compare to `${right.ident(ptr: true)}`'
		details = 'both operands of `${op}` must be of the same type'
	} else if lg == .boolean && op !in ['==', '!=']! {
		msg = '`${op}` is not defined for `bool`'
	} else if lg == .number && is_untyped_float(left) != is_untyped_float(right) {
		lit_id, other := if is_untyped_float(left) { expr.left, right } else { expr.right, left }
		prim := other.primitive() or { return }
		if !w.is_integer_kind(prim) || w.is_untyped_kind(prim) {
			return
		}
		lit := code_ast.expr(lit_id)
		if lit !is ast.BasicLitExpr {
			return
		}
		value := (lit as ast.BasicLitExpr).value
		if value.f64() == f64(i64(value.f64())) {
			return
		}
		msg = 'float constant `${value}` does not compare to `${other.ident(ptr: true)}`'
		details = 'an integer only compares to integer constants'
	} else {
		return
	}
	reported_key := '${expr.pos.input_id}:${expr.pos.index}'
	if reported_key in c.checker.reported_compares {
		return
	}
	c.checker.reported_compares[reported_key] = true
	code_ast.errors << w.make_error(.cat, msg,
		pos:     expr.pos
		details: w.Details{
			text: details
		}
	)
}

// is_string_operand returns `true` if `expr_id` is a `string` value.
// NOTE: `&string` is *not* one considered a string value
fn (c &Cat) is_string_operand(code_ast &ast.AST, key ScopeKey, expr_id ast.ExprId) bool {
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr_id)) or { return false }
	r := c.facts.resolve_type(t, key, alias: true)
	return !r.is_ref() && r.unwrap_alias() is types.String
}

// fit_infix_literals fits infix `expr` of untyped integer literal (right) into (right) integer type.
fn (mut c Cat) fit_infix_literals(mut code_ast ast.AST, expr ast.InfixExpr) {
	if expr.operator.kind !in [.eq, .ne, .gt, .lt, .ge, .le, .plus, .dash, .star, .slash, .mod,
		.amp, .pipe, .xor]! {
		return
	}
	left_lit := code_ast.is_untyped_int_literal(expr.left)
	if left_lit == code_ast.is_untyped_int_literal(expr.right) {
		return
	}
	mut lit_id, mut other_id := expr.left, expr.right
	if !left_lit {
		lit_id, other_id = expr.right, expr.left
	}
	scope_id := c.expr_scope_id(code_ast, other_id) or { return }
	key := ScopeKey.from_id(scope_id)
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(other_id)) or { return }
	resolved := c.facts.resolve_type(t, key, ptr: false, alias: true)
	if resolved.is_ref() {
		// pointer arithmetic
		return
	}
	prim := resolved.primitive() or { return }
	if !w.is_integer_kind(prim) || w.is_untyped_kind(prim) {
		return
	}
	c.check_literal_overflow(mut code_ast, lit_id, resolved)
	c.fit_literals_to_target(mut code_ast, lit_id, resolved)
}

// check_unresolved_dyn_members checks for `.$(<expr>)` left after `$for`.
fn (c &Cat) check_unresolved_dyn_members(mut code_ast ast.AST) {
	if c.facts.stats.comptime.dyn_member_expr == 0 {
		return
	}
	for i in 1 .. code_ast.exprs.len {
		expr := code_ast.exprs[i]
		if expr is ast.MemberExpr && expr.dyn_ident != ast.c_nothing {
			c.check_member_expr(mut code_ast, expr)
		}
	}
}

fn (c &Cat) check_member_expr(mut code_ast ast.AST, expr ast.MemberExpr) {
	if expr.dyn_ident != ast.c_nothing {
		code_ast.errors << w.make_error(.cat, 'dynamic member access `.\$(<expr>)` could not be resolved at compile time',
			pos:     expr.pos
			details: w.Details{
				text: '`.\$(<expr>)` is only supported inside `\$for`'
			}
		)
		return
	}
	left := code_ast.expr(expr.left)
	mut ungrouped := left
	for ungrouped is ast.GroupExpr {
		ungrouped = code_ast.expr((ungrouped as ast.GroupExpr).expr)
	}
	if ungrouped is ast.PrefixExpr && (ungrouped as ast.PrefixExpr).operator.kind == .amp {
		amp := ungrouped as ast.PrefixExpr
		amp_right := code_ast.expr(amp.right)
		if amp_right is ast.UnionOrStructInitExpr {
			code_ast.errors << w.make_error(.cat, 'Heap allocated types `&Type` requires an identifier operand',
				pos:     amp.pos.extend(amp_right.pos)
				details: w.Details{
					text: 'Use an intermediate variable instead: `x :: &Type{w: 42}; x.w`'
				}
			)
		}
	}
	if left is ast.IndexExpr {
		indexed := code_ast.expr(left.left)
		if indexed is ast.IdentExpr {
			key := ScopeKey.from_id(expr.scope_id)
			var_opt, _ := c.facts.find_var(indexed.value, key)
			if var_obj := var_opt {
				resolved := c.facts.resolve_type(var_obj.type, key, ptr: false)
				if resolved.is_ref() {
					inner := resolved.with_refs(0).unwrap_alias()
					if inner !is types.Struct && inner !is types.Union {
						// Allows methods for pointer types (e.g. `raw[i].str()`)
						byte_type := types.Type(types.primitive(.u8))
						mut has_method := false
						if scope_id := c.facts.scope_id_of(byte_type, key) {
							if sc := c.facts.scopes[scope_id] {
								if obj := sc.find(expr.ident) {
									has_method = obj.type() is types.FnType
								}
							}
						}
						if !has_method {
							code_ast.errors << w.make_error(.cat, 'member access on pointer index is not supported; `${indexed.value}[i]` returns a byte, not a struct',
								pos: expr.pos
							)
						}
					}
				}
			}
		}
	}
	c.check_enum_field_access(mut code_ast, expr)
}

// check_call_result_member checks that the call of `<call>.<ident>` `expr` returns a value.
fn (mut c Cat) check_call_result_member(mut code_ast ast.AST, expr ast.MemberExpr) {
	call := code_ast.expr(expr.left)
	if call !is ast.CallExpr {
		return
	}
	fn_type := c.resolve_call_fn_type(code_ast, call as ast.CallExpr) or { return }
	if fn_type.return_type.present {
		return
	}
	reported_key := '${expr.pos.input_id}:${expr.pos.index}'
	if reported_key in c.checker.reported_operands {
		return
	}
	c.checker.reported_operands[reported_key] = true
	code_ast.errors << w.make_error(.cat, 'can not access `${expr.ident}` since `${c.facts.call_expr_fn_name(code_ast,
		call as ast.CallExpr)}` does not return a value',
		pos: expr.pos
	)
}

// check_enum_field_access errors when member `expr` accesses a field on an enum type and that field is not declared on the enum.
// NOTE: Handles `EnumName.field` and `module.EnumName.field`.
fn (c &Cat) check_enum_field_access(mut code_ast ast.AST, expr ast.MemberExpr) {
	access := c.resolve_enum_member_access(code_ast, expr, ScopeKey.from_id(expr.scope_id)) or {
		return
	}
	if !access.enum_type.has_field(expr.ident) {
		code_ast.errors << w.make_error(.cat, 'enum `${access.label}` has no field `.${expr.ident}`',
			pos: expr.pos
		)
	}
}

// check_enum_field_accesses checks every member access of `code_ast` with `check_enum_field_access`.
fn (c &Cat) check_enum_field_accesses(mut code_ast ast.AST) {
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.MemberExpr {
			c.check_enum_field_access(mut code_ast, expr)
		}
	}
}

// check_fn_params_count checks that the number of parameters in `FnExpr` does not exceed `w.c_max_fn_parameters`.
fn (c &Cat) check_fn_params_count(mut code_ast ast.AST, expr ast.FnExpr) {
	user_params := if expr.is_method { expr.params.len - 1 } else { expr.params.len }
	if user_params <= w.c_max_fn_parameters {
		return
	}
	code_ast.errors << w.make_error(.cat, 'function `${expr.ident}` declares ${user_params} parameters. Maximum is ${w.c_max_fn_parameters}',
		pos:     expr.pos
		details: w.Details{
			text: 'group related parameters into a struct and pass that instead'
		}
	)
}

// check_fn_ref_container_params checks that no parameter is declared `&[]T` or `&#[K]V`.
// NOTE: *declared* type is tested so aliases of arrays/maps (`&Bb` where `alias Bb = []u8`) is allowed.
fn (c &Cat) check_fn_ref_container_params(mut code_ast ast.AST, expr ast.FnExpr) {
	first := if expr.is_method { 1 } else { 0 }
	for i := first; i < expr.params.len; i++ {
		param := expr.params[i]
		if !param.type.is_ref() {
			continue
		}
		if param.type is types.Array {
			code_ast.errors << w.make_error(.cat, 'parameter `${param.ident}` cannot be `&[]Type`. Arrays are always passed by reference, use `[]Type` instead',
				pos: param.pos
			)
		} else if param.type is types.Map {
			code_ast.errors << w.make_error(.cat, 'parameter `${param.ident}` cannot be `&#[K]V`. Maps are always passed by reference, use `#[K]V` instead',
				pos: param.pos
			)
		}
	}
}

// check_module_shadowing checks that no declared identifier shadows a module name.
fn (c &Cat) check_module_shadowing(mut code_ast ast.AST) {
	own := code_ast.module_ident()
	mut imports := map[string][]w.InputId{}
	for i in 1 .. code_ast.stmts.len {
		stmt := code_ast.stmts[i]
		if stmt is ast.ImportStmt {
			if stmt.pos.input_id !in imports[stmt.alias] {
				imports[stmt.alias] << stmt.pos.input_id
			}
		}
	}
	if own == '' && imports.len == 0 {
		return
	}
	for i in 1 .. code_ast.stmts.len {
		stmt := code_ast.stmts[i]
		match stmt {
			ast.DeclStmt {
				val := code_ast.expr(stmt.value)
				if val is ast.FnExpr && val.is_method {
					continue
				}
				what := if val is ast.FnExpr { 'function' } else { 'variable' }
				c.check_module_ident_shadowing(mut code_ast, stmt.ident, stmt.pos, what,
					own, imports)
			}
			ast.UnionOrStructDeclStmt {
				what := if stmt.is_union { 'union' } else { 'struct' }
				c.check_module_ident_shadowing(mut code_ast, stmt.ident, stmt.pos, what,
					own, imports)
			}
			ast.EnumDeclStmt {
				c.check_module_ident_shadowing(mut code_ast, stmt.ident, stmt.pos, 'enum',
					own, imports)
			}
			ast.AliasDeclStmt {
				c.check_module_ident_shadowing(mut code_ast, stmt.ident, stmt.pos, 'alias',
					own, imports)
			}
			ast.ForStmt {
				c.check_module_ident_shadowing(mut code_ast, stmt.ident, stmt.pos, 'loop variable',
					own, imports)
				c.check_module_ident_shadowing(mut code_ast, stmt.key_ident, stmt.pos,
					'loop variable', own, imports)
			}
			else {}
		}
	}
	for i in 1 .. code_ast.exprs.len {
		expr := code_ast.exprs[i]
		if expr is ast.FnExpr {
			for j, param in expr.params {
				what := if expr.is_method && j == 0 { 'receiver' } else { 'parameter' }
				c.check_module_ident_shadowing(mut code_ast, param.ident, param.pos, what,
					own, imports)
			}
		}
	}
}

// check_module_ident_shadowing checks that `ident` is not the name of the module it is declared in.
fn (c &Cat) check_module_ident_shadowing(mut code_ast ast.AST, ident string, pos w.Pos, what string, own string, imports map[string][]w.InputId) {
	if ident == '' || ident == w.c_ignore_ident || ident.starts_with('__') {
		return
	}
	if ident == own {
		code_ast.errors << w.make_error(.cat, 'shadowing of module `${ident}` is not allowed',
			pos:     pos
			details: w.Details{
				text: '${util.article(what)} ${what} and the module it is declared in can not share the same name `${ident}`, rename the ${what}'
			}
		)
		return
	}
	if pos.input_id !in imports[ident] {
		return
	}
	code_ast.errors << w.make_error(.cat, 'shadowing of imported module `${ident}` is not allowed',
		pos:     pos
		details: w.Details{
			text: '${util.article(what)} ${what} and an imported module can not share the same name `${ident}`, rename the ${what}'
		}
	)
}

// check_decl_shadowing checks that a variable declaration does not shadow an identifier already
// visible in an enclosing scope (parent block, function, or module level).
fn (c &Cat) check_decl_shadowing(mut code_ast ast.AST, stmt ast.DeclStmt, val ast.Expr) {
	// Function/method declarations are registered as types, not vars; skip.
	if val is ast.FnExpr {
		return
	}
	mut parent_key := ScopeKey.from_id(stmt.scope_id)
	if parent_key.components() <= 1 {
		return
	}
	parent_key.pop()

	// NOTE: `lexical_has` is cheaper than `find_var`...
	if c.checker.lexical_has(stmt.ident) {
		existing_var, var_scope := c.facts.find_var(stmt.ident, parent_key)
		if existing_var != none {
			code_ast.errors << w.make_error(.cat, 'shadowing of existing identifier `${stmt.ident}`${c.declared_at(code_ast,
				stmt.ident, scope_name(var_scope), stmt.pos)} is not allowed',
				pos: stmt.pos
			)
			return
		}
	}
	// NOTE: this is for e.g.: `MyEnum := x` - the variable ident name is pseudo-valid W (C function names)
	existing_type, type_scope := c.facts.find_type(stmt.ident, parent_key)
	// TODO: not sure `is_type_member_scope` is the most efficient / smart solution for this...
	if existing_type != none && !c.is_type_member_scope(type_scope) {
		code_ast.errors << w.make_error(.cat, 'shadowing of existing type `${stmt.ident}`${c.declared_at(code_ast,
			stmt.ident, scope_name(type_scope), stmt.pos)} is not allowed',
			pos: stmt.pos
		)
	}
}

// declared_at returns a ` (declared in <file>:<line>:<col>)` `string` for the declaration of `ident` in `scope`, or an empty `string`.
// It is helpful extra information for users to know for e.g. a shadowed ident or when `$load` and `$code` has merged declarations into the AST.
// `skip` is the position of the declaration being checked/reported.
// NOTE: declared_at is relatively expensive so only use for, for example, enriching error messages
fn (c &Cat) declared_at(code_ast &ast.AST, ident string, scope_id string, skip w.Pos) string {
	for stmt in code_ast.stmts {
		if stmt is ast.DeclStmt {
			if stmt.ident != ident || (scope_id != '' && stmt.scope_id != scope_id) {
				continue
			}
			if stmt.pos.input_id == skip.input_id && stmt.pos.index == skip.index {
				continue
			}
			input := c.facts.get_input(stmt.pos.input_id) or { return '' }
			name := match input.type {
				.file { input.source.all_after_last('/') }
				else { '<memory>' }
			}
			return ' (declared in `${name}:${stmt.pos.line}:${stmt.pos.col}`)'
		}
	}
	return ''
}

// scope_name returns `scope`'s name, or an empty `string` if `scope` is `nil`.
fn scope_name(scope &Scope) string {
	return if isnil(scope) { '' } else { scope.name }
}

// is_type_member_scope returns `true` if `scope` is a struct or union's scope.
fn (c &Cat) is_type_member_scope(scope &Scope) bool {
	if isnil(scope) || scope.name == '' {
		return false
	}
	mut key := ScopeKey.from_id(scope.name)
	if key.components() <= 1 {
		return false
	}
	name := key.pop()
	type_opt, _ := c.facts.find_type(name, key)
	found := type_opt or { return false }
	return match c.facts.resolve_type(found, key, alias: true) {
		types.Struct, types.Union { true }
		else { false }
	}
}

// check_assign_lvalue checks that the left side of an assignment is a target that can be assigned to.
fn (c &Cat) check_assign_lvalue(mut code_ast ast.AST, expr ast.AssignExpr) {
	left := code_ast.expr(expr.left)
	match left {
		ast.IdentExpr, ast.MemberExpr, ast.IndexExpr, ast.ContextExpr {}
		ast.PrefixExpr {
			// `*<expr> = ...` (assign to a dereferenced pointer)
			if left.operator.kind != .star {
				code_ast.errors << w.make_error(.cat, 'left side of `=` can not be assigned to',
					pos: expr.pos
				)
			}
		}
		else {
			code_ast.errors << w.make_error(.cat, 'left side of `=` can not be assigned to',
				pos: expr.pos
			)
		}
	}
}

// check_assign_to_const checks if the assignment is not done to a constant like: `x :: 1; x = 2`.
fn (c &Cat) check_assign_to_const(mut code_ast ast.AST, expr ast.AssignExpr) {
	left := code_ast.expr(expr.left)
	if left is ast.IdentExpr {
		var_opt, _ := c.facts.find_var(left.value, ScopeKey.from_id(left.scope_id))
		v := var_opt or { return }
		if !v.hints.has(.const) || v.foreign.present {
			return
		}
		code_ast.errors << w.make_error(.cat, 'cannot assign to constant `${left.value}` (declared with `::`)',
			pos: expr.pos
		)
		return
	}
	if left is ast.PrefixExpr && left.operator.kind == .star {
		inner := code_ast.expr(left.right)
		if inner is ast.IdentExpr {
			var_opt, _ := c.facts.find_var(inner.value, ScopeKey.from_id(inner.scope_id))
			v := var_opt or { return }
			if !v.hints.has(.const) || v.foreign.present {
				return
			}
			code_ast.errors << w.make_error(.cat, 'cannot write through `*${inner.value}`: `${inner.value}` is a constant pointer (declared with `::`)',
				pos: expr.pos
			)
		}
	}
}

// scalar_conversion_hint returns a string hinting how to get from `actual` to `expected` type if types do not match.
// TODO:: only scalars are checked here. Other implicit conversions (`&T` <-> `&void`, `[N]T` -> `[]T`, `&#[K]V` -> `&map`, ...) is not checked (yet??)
fn scalar_conversion_hint(actual types.Type, expected types.Type) ?string {
	act_kind := actual.scalar_wtype() or { return none }
	exp_kind := expected.scalar_wtype() or { return none }
	if w.is_bool_kind(act_kind) || w.is_bool_kind(exp_kind) {
		// W does not support casting to and from `bool`
		return '`bool` does not convert to, or from, any other type'
	}
	return 'use an explicit `${expected.ident()}(...)` cast'
}

// arg_type_converts returns `true` if `actual` implicitly converts to `expected`.
fn (c &Cat) arg_type_converts(actual types.Type, expected types.Type, key ScopeKey) bool {
	act := c.arg_base_type(actual, key)
	exp := c.arg_base_type(expected, key)
	if !arg_type_is_checkable(act) || !arg_type_is_checkable(exp) {
		return true
	}
	if c.arg_types_match(act, exp, key) || act.can_be_assigned_to(exp)
		|| act.can_be_promoted_to(exp) {
		return true
	}
	if act.is_ref() && exp.is_ref() {
		if act.is_voidptr() || exp.is_voidptr() {
			return true
		}
		if act.refs() != exp.refs() {
			return false
		}
		act_base := act.with_refs(0)
		exp_base := exp.with_refs(0)
		if act_base.is_c_byte() && exp_base.is_c_byte() {
			return true
		}
		// `&[]T` and `&#[K]V` passed to the builtin `&array` and `&map`
		if exp_base is types.Struct {
			return (exp_base.ident == w.c_builtin_array_ident && act_base is types.Array)
				|| (exp_base.ident == w.c_builtin_map_ident && act_base is types.Map)
		}
		return false
	}
	if act is types.FixedArray && exp is types.Array {
		return c.arg_types_match(act.value_type, exp.value_type, key)
	}
	return false
}

fn (c &Cat) arg_base_type(t types.Type, key ScopeKey) types.Type {
	mut base := c.map_concrete(t, key)
	for base is types.Alias {
		alias := base as types.Alias
		base = c.map_concrete(alias.target_type, key)
		base = base.with_refs(base.refs() + alias.refs)
	}
	return base
}

// arg_types_match returns `true` if `a` and `b` are of same type *after* unwrapping aliases.
fn (c &Cat) arg_types_match(a types.Type, b types.Type, key ScopeKey) bool {
	at := c.arg_base_type(a, key)
	bt := c.arg_base_type(b, key)
	if at.refs() != bt.refs() {
		return false
	}
	match at {
		types.Array {
			return bt is types.Array && c.arg_types_match(at.value_type, bt.value_type, key)
		}
		types.FixedArray {
			return bt is types.FixedArray && at.len == bt.len
				&& c.arg_types_match(at.value_type, bt.value_type, key)
		}
		types.Map {
			return bt is types.Map && c.arg_types_match(at.key_type, bt.key_type, key)
				&& c.arg_types_match(at.value_type, bt.value_type, key)
		}
		types.FnType {
			if bt !is types.FnType {
				return false
			}
			bf := bt as types.FnType
			if at.params.len != bf.params.len {
				return false
			}
			for i, ap in at.params {
				if !c.arg_types_match(ap.type, bf.params[i].type, key) {
					return false
				}
			}
			ar := at.return_type.get() or { types.Type(types.Void{}) }
			br := bf.return_type.get() or { types.Type(types.Void{}) }
			return c.arg_types_match(ar, br, key)
		}
		else {
			return at.can_be_assigned_to(bt)
		}
	}
}

fn arg_type_is_checkable(t types.Type) bool {
	return !t.is_unresolved() && t !is types.PolyValue && !t.has_poly_param() && !t.has_deferred()
}

fn (c &Cat) arg_conversion_hint(actual types.Type, expected types.Type, key ScopeKey) ?string {
	act := c.arg_base_type(actual, key)
	exp := c.arg_base_type(expected, key)
	if !act.is_ref() && exp.refs() == 1 && c.arg_types_match(act, exp.with_refs(0), key) {
		return 'pass a reference with `&`'
	}
	if exp is types.Enum && !exp.is_ref() {
		if kind := act.scalar_wtype() {
			if w.is_integer_kind(kind) {
				return 'use an explicit `${exp.ident}(...)` cast'
			}
		}
	}
	return none
}

fn (c &Cat) string_conversion_hint(actual types.Type, expected types.Type, key ScopeKey) ?string {
	exp := c.map_concrete(expected, key)
	act := c.map_concrete(actual, key)
	if exp !is types.String || exp.is_ref() || act.is_ref() {
		return none
	}
	return match act {
		types.Struct {
			if act.ident == w.c_builtin_ierror_ident {
				'use `.msg()` for the error message'
			} else {
				'use `.str()` for a string conversion'
			}
		}
		types.Primitive, types.Union, types.Enum, types.Array, types.FixedArray, types.Map {
			'use `.str()` for a string conversion'
		}
		else {
			none
		}
	}
}

// check_same_named_type checks that `actual` also *declares* as `expected`.
fn (mut c Cat) check_same_named_type(mut code_ast ast.AST, actual types.Type, expected types.Type, key ScopeKey, pos w.Pos) {
	exp_fqi := c.map_concrete(expected, key).fqi() or { return }
	act_fqi := c.map_concrete(actual, key).fqi() or { return }
	if act_fqi != exp_fqi {
		reported_key := '${pos.input_id}:${pos.index}'
		if reported_key in c.checker.reported_same_named {
			return
		}
		c.checker.reported_same_named[reported_key] = true
		code_ast.errors << w.make_error(.cat, '`${act_fqi}` is not `${exp_fqi}`',
			pos:     pos
			details: w.Details{
				text: 'both types are named `${expected.ident()}` but they are declared in different modules'
			}
		)
	}
}

// source_type_ident returns the ident of `tid` as written in source code.
fn (c &Cat) source_type_ident(t types.Type) string {
	refs := '&'.repeat(t.refs())
	base := t.with_refs(0)
	inst := c.decls.poly_instances[base.ident()] or { return refs + base.ident() }
	args := inst.args.map(c.source_type_ident(it))
	if c.is_chan_type(base) && args.len == 1 {
		return refs + 'chan ${args[0]}'
	}
	return refs + '${inst.template_ident}.<${args.join(', ')}>'
}

// check_decl_hint_type checks `x :<type>: <expr>`.
fn (mut c Cat) check_decl_hint_type(mut code_ast ast.AST, stmt ast.DeclStmt) {
	if stmt.value == ast.c_nothing || stmt.type_hint.is_unknown() || stmt.foreign.present {
		return
	}
	decl_key := ScopeKey.from_id(stmt.scope_id)
	expected := c.facts.resolve_type(stmt.type_hint, decl_key, ptr: false)
	actual := c.infer_type_from_expr(code_ast, decl_key, code_ast.expr(stmt.value)) or { return }
	if actual.can_be_assigned_to(expected) || actual.can_be_promoted_to(expected) {
		c.check_same_named_type(mut code_ast, actual, expected, decl_key, code_ast.expr(stmt.value).pos_bug())
		return
	}
	if hint := scalar_conversion_hint(actual, expected) {
		c.error_type(mut code_ast, 'cannot use a value of type `${actual.ident()}` to declare `${stmt.ident}` of type `${expected.ident()}`, ${hint}',
			pos: code_ast.expr(stmt.value).pos_bug()
		)
		return
	}
	// `a :Foo= Bar{}`
	act := c.map_concrete(actual, decl_key)
	exp := c.map_concrete(expected, decl_key)
	if (act is types.Struct || act is types.Union) && (exp is types.Struct || exp is types.Union) {
		act_fqi := act.fqi() or { return }
		exp_fqi := exp.fqi() or { return }
		if act_fqi != exp_fqi || act.refs() != exp.refs() {
			c.error_type(mut code_ast, 'cannot use a value of type `${c.source_type_ident(act)}` to declare `${stmt.ident}` of type `${c.source_type_ident(exp)}`',
				pos: code_ast.expr(stmt.value).pos_bug()
			)
		}
		return
	}
	// `a :int= 'x'`, `b :Foo= 1`
	if actual.is_untyped() && (exp is types.Primitive || exp is types.Rune) {
		return
	}
	if !act.is_value_type(containers: false) || !exp.is_value_type(containers: false)
		|| act.is_ref() || exp.is_ref() || act.can_be_assigned_to(exp)
		|| act.can_be_promoted_to(exp) {
		return
	}
	mut msg := 'cannot use a value of type `${c.source_type_ident(act)}` to declare `${stmt.ident}` of type `${c.source_type_ident(exp)}`'
	if hint := c.string_conversion_hint(act, exp, decl_key) {
		msg += ', ${hint}'
	}
	c.error_type(mut code_ast, msg, pos: code_ast.expr(stmt.value).pos_bug())
}

// check_container_decl_hint checks the literal of `x :[]T= [...]` and `x :#[K]V= #{...}` against the type hint.
fn (mut c Cat) check_container_decl_hint(mut code_ast ast.AST, stmt ast.DeclStmt, key ScopeKey) {
	value := code_ast.expr(stmt.value)
	if value !is ast.ArrayInitExpr && value !is ast.MapInitExpr {
		return
	}
	expected := c.facts.resolve_type(c.resolve_type(stmt.type_hint, key), key,
		alias:  true
		nested: true
	)
	if expected.is_ref() || (expected !is types.Array && expected !is types.Map) {
		return
	}
	inferred := c.infer_type_from_expr(code_ast, key, value) or { return }
	literal := c.facts.resolve_type(c.resolve_type(inferred, key), key, alias: true, nested: true)
	if literal.has_deferred() || c.untyped_fits(literal, expected, key) {
		return
	}
	c.error_type(mut code_ast, 'cannot use a value of type `${c.source_type_ident(literal.default_type())}` to declare `${stmt.ident}` of type `${c.source_type_ident(expected)}`',
		pos: value.pos_bug()
	)
}

// check_assign_types checks that the right side of an assignment fit the target's type.
fn (mut c Cat) check_assign_types(mut code_ast ast.AST, expr ast.AssignExpr) {
	if expr.left == ast.c_nothing || expr.right == ast.c_nothing {
		return
	}
	left := code_ast.expr(expr.left)
	if left is ast.IndexExpr {
		// NOTE: `arr[i] = <expr>` is checked by `check_array_index_assign` *before* desugaring...
		return
	}
	c.check_value_is_not_void(mut code_ast, expr.right)
	expected := c.infer_type(code_ast, left) or { return }
	c.fit_literals_to_target(mut code_ast, expr.right, expected)
	actual := c.infer_type(code_ast, code_ast.expr(expr.right)) or { return }
	if actual.can_be_assigned_to(expected) || actual.can_be_promoted_to(expected) {
		c.check_same_named_type(mut code_ast, actual, expected, ScopeKey.from_id(code_ast.scope_id),
			code_ast.expr(expr.right).pos_bug())
		return
	}
	hint := scalar_conversion_hint(actual, expected) or { return }
	c.error_type(mut code_ast, 'cannot assign value of type `${actual.ident()}` to a target of type `${expected.ident()}`, ${hint}',
		pos: code_ast.expr(expr.right).pos_bug()
	)
}

// check_array_push_value_type checks if valid for `arr << <expr>`.
// check_array_push_value_type returns `true` if the push is invalid.
fn (mut c Cat) check_array_push_value_type(mut code_ast ast.AST, value ast.ExprId, elem_type types.Type, pos w.Pos) bool {
	actual := c.infer_type(code_ast, code_ast.expr(value)) or { return false }
	if actual.can_be_assigned_to(elem_type) || actual.can_be_promoted_to(elem_type) {
		return false
	}
	key := ScopeKey.from_id(code_ast.scope_id)
	res_actual := c.facts.resolve_type(actual, key, nested: true, alias: true, ptr: false)
	res_elem := c.facts.resolve_type(elem_type, key, nested: true, alias: true, ptr: false)
	if res_actual.can_be_assigned_to(res_elem) || res_actual.can_be_promoted_to(res_elem) {
		return false
	}
	mut msg := 'cannot push a value of type `${actual.ident()}` to an array of `${elem_type.ident()}`'
	if hint := scalar_conversion_hint(actual, elem_type) {
		msg += ', ${hint}'
	}
	c.error_type(mut code_ast, msg, pos: pos)
	return true
}

// check_array_index_assign checks that `arr[i] = <expr>` has a type assignable to the array's element type.
fn (c &Cat) check_array_index_assign(mut code_ast ast.AST, expr ast.AssignExpr) {
	left := code_ast.expr(expr.left)
	if left is ast.IndexExpr {
		target := code_ast.expr(left.left)
		if target is ast.IdentExpr {
			var_opt, _ := c.facts.find_var(target.value, ScopeKey.from_id(target.scope_id))
			if v := var_opt {
				if v.type is types.Array {
					expected := v.type.value_type
					right := code_ast.expr(expr.right)
					actual := c.infer_type(code_ast, right) or { return }
					if actual.can_be_assigned_to(expected) || actual.can_be_promoted_to(expected) {
						return
					}
					key := ScopeKey.from_id(target.scope_id)
					res_actual := c.facts.resolve_type(actual, key,
						nested: true
						alias:  true
						ptr:    false
					)
					res_expected := c.facts.resolve_type(expected, key,
						nested: true
						alias:  true
						ptr:    false
					)
					if !res_actual.can_be_assigned_to(res_expected)
						&& !res_actual.can_be_promoted_to(res_expected) {
						code_ast.errors << w.make_error(.cat, 'cannot assign value of type `${actual.ident()}` to array element of type `${expected.ident()}`',
							pos: expr.pos
						)
					}
				}
			}
		}
	}
}

// check_method_field_shadowing checks if a method has the same name as a field on the receiver.
fn (mut c Cat) check_method_field_shadowing(mut code_ast ast.AST, stmt ast.DeclStmt, fe ast.FnExpr) {
	key := ScopeKey.from_id(stmt.scope_id)
	recv := c.facts.resolve_type(fe.params[0].type, key, alias: true).unwrap_alias().with_refs(0)
	shadows := match recv {
		types.Struct { recv.has_field(stmt.ident) }
		types.Union { recv.has_field(stmt.ident) }
		types.String { stmt.ident in [w.c_string_str_field, 'len']! }
		else { false }
	}
	if shadows {
		recv_ident := fe.params[0].type.ident(ptr: false)
		code_ast.errors << w.make_error(.cat, 'method `${stmt.ident}` shadows the `${recv_ident}.${stmt.ident}` field, shadowing a field with a method is not allowed',
			pos: stmt.pos
		)
	}
}

// check_value_is_not_void checks that `id` is not a void function call (`fn f()`, `fn f() !`, `fn f() ?`).
fn (mut c Cat) check_value_is_not_void(mut code_ast ast.AST, id ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(id)
	if expr !is ast.CallExpr {
		return
	}
	call := expr as ast.CallExpr
	if call.is_spawn {
		// `spawn f()` is a `thread` value, also if `f` returns no value
		return
	}
	fn_type := c.resolve_call_fn_type(code_ast, call) or { return }
	if ret := fn_type.return_type.get() {
		key := ScopeKey.from_id(call.scope_id)
		resolved := c.facts.resolve_type(ret, key, ptr: false, alias: true)
		value_type := match resolved {
			types.ResultType {
				c.facts.resolve_type(resolved.value_type, key,
					ptr:   false
					alias: true
				)
			}
			types.OptionType {
				c.facts.resolve_type(resolved.value_type, key,
					ptr:   false
					alias: true
				)
			}
			else {
				resolved
			}
		}
		if !value_type.is_void() {
			return
		}
	}
	callee := code_ast.expr(call.callee)
	name := match callee {
		ast.IdentExpr { callee.value }
		ast.MemberExpr { callee.ident }
		else { 'the call' }
	}
	code_ast.errors << w.make_error(.cat, '`${name}()` returns no value and can not be used as a value',
		pos: call.pos
	)
}

fn (mut c Cat) check_decl_stmt(mut code_ast ast.AST, stmt ast.DeclStmt) {
	val := code_ast.expr(stmt.value)
	c.check_value_is_not_void(mut code_ast, stmt.value)
	// Disallow shadowing builtin types.
	// A variable with the same name as primitive or builting type (`u8`, `f64`, `array`, `string`, ...) is disallowed.
	is_method := if val is ast.FnExpr { val.is_method } else { false }
	// allow module fn named as builtin types (e.g. `rand.int()`)
	is_module_fn := val is ast.FnExpr && code_ast.type == .module
	if !is_method && !is_module_fn && w.is_builtin_type_ident(stmt.ident) {
		code_ast.errors << w.make_error(.cat, 'shadowing of built-in types like `${stmt.ident}` is not allowed',
			pos: stmt.pos
		)
	} else if !is_method && val is ast.FnExpr && stmt.ident == w.c_builtin_error_ident
		&& !c.is_input_from_builtin(stmt.pos.input_id) {
		code_ast.errors << w.make_error(.cat, 'shadowing of the builtin `${stmt.ident}(...)` is not allowed',
			pos:     stmt.pos
			details: w.Details{
				text: 'methods can be named `${stmt.ident}`, functions should be renamed'
			}
		)
	}
	if val is ast.FnExpr && val.is_method && val.params.len > 0 {
		c.check_method_field_shadowing(mut code_ast, stmt, val)
	}
	c.check_decl_shadowing(mut code_ast, stmt, val)
	c.check_redeclaration(mut code_ast, stmt, val)
	c.check_decl_case(mut code_ast, stmt)
	if val is ast.FnExpr {
		if !val.is_method {
			c.checker.lexical_add(stmt.ident)
		}
		c.check_expr(mut code_ast, stmt.value)
	} else {
		c.check_expr(mut code_ast, stmt.value)
		c.checker.lexical_add(stmt.ident)
	}

	decl_key := ScopeKey.from_id(stmt.scope_id)
	decl_var_opt, _ := c.facts.find_var(stmt.ident, decl_key)
	if decl_var := decl_var_opt {
		c.fit_literals_to_target(mut code_ast, stmt.value, c.facts.resolve_type(decl_var.type,
			decl_key))
	}
	c.check_decl_hint_type(mut code_ast, stmt)
	match val {
		ast.CompTimeExpr {
			if val.ident != .run {
				// any unresolved non-run CompTimeExpr in a decl value should not reach here
				// `.run` cases (both valid `::` and invalid `:=`) are handled by comptime
				code_ast.errors << w.make_error(.cat, 'CompTimeExpr should be resolved by now',
					pos: stmt.pos.extend(val.pos)
				)
			}
		}
		ast.FnExpr {
			// FnExpr body already traversed by `check_expr` above.
		}
		ast.NilExpr {
			key := ScopeKey.from_id(stmt.scope_id)
			var_opt, _ := c.facts.find_var(stmt.ident, key)
			type_unknown := if v := var_opt { v.type.is_unknown() } else { true }
			if type_unknown {
				// `var :(:/=) nil`
				if stmt.hints.has(.const) {
					code_ast.errors << w.make_error(.cat, 'declaring a variable `nil` without a type is not allowed. Use `var :&<type>: nil` instead',
						pos: stmt.pos.extend(val.pos)
					)
				} else {
					code_ast.errors << w.make_error(.cat, 'declaring a variable `nil` without a type is not allowed. Use `var :&<type>= nil` instead',
						pos: stmt.pos.extend(val.pos)
					)
				}
			}
		}
		else {}
	}
}

fn (mut c Cat) check_match(mut code_ast ast.AST, stmt ast.IfExpr) {
	// If there's an else branch, the match is always exhaustive
	if stmt.else != ast.c_nothing {
		return
	}

	// Resolve the type of the match argument to check for enum exhaustiveness
	match_expr := code_ast.expr(stmt.match_expr)
	subject_scope_id := if match_expr is ast.IdentExpr {
		match_expr.scope_id
	} else {
		code_ast.scope_id
	}
	key := ScopeKey.from_id(subject_scope_id)
	if t := c.infer_type_from_expr(code_ast, key, match_expr) {
		resolved := c.facts.resolve_type(t, key)
		if resolved is types.Enum {
			c.check_enum_match_exhaustiveness(mut code_ast, stmt, resolved)
			return
		}
	}

	// types != enum without `else` does not need to be exhaustive
	code_ast.errors << w.make_error(.cat, '`match` statement must be exhaustive; add an `else` branch',
		pos: stmt.pos
	)
}

fn (c &Cat) match_case_field_idents(code_ast &ast.AST, cond_id ast.ExprId, mut idents []string) {
	cond := code_ast.expr(cond_id)
	if cond is ast.InfixExpr {
		if cond.operator.kind == .or {
			c.match_case_field_idents(code_ast, cond.left, mut idents)
			c.match_case_field_idents(code_ast, cond.right, mut idents)
			return
		}
		right := code_ast.expr(cond.right)
		if right is ast.MemberExpr {
			idents << right.ident
		} else if right is ast.EnumValueExpr {
			idents << right.ident
		}
	}
}

fn (mut c Cat) check_enum_match_exhaustiveness(mut code_ast ast.AST, stmt ast.IfExpr, enum_type types.Enum) {
	// Collect all covered variant idents from match cases.
	mut covered := map[string]bool{}

	mut fields := []string{}
	c.match_case_field_idents(code_ast, stmt.cond, mut fields)
	for el in stmt.elseif {
		c.match_case_field_idents(code_ast, el.cond, mut fields)
	}
	for field in fields {
		covered[field] = true
	}

	// Find missing variants.
	mut missing := []string{}
	for field in enum_type.fields {
		if field.ident !in covered {
			missing << '.${field.ident}'
		}
	}

	if missing.len > 0 {
		code_ast.errors << w.make_error(.cat, '`match` statement must be exhaustive; missing variants: `${missing.join('`, `')}`',
			pos: stmt.pos
		)
	}
}

fn (c &Cat) check_if_expr_branches(mut code_ast ast.AST, expr ast.IfExpr) {
	c.check_branch_ends_with_expr(mut code_ast, expr.body, expr.pos)
	for el in expr.elseif {
		c.check_branch_ends_with_expr(mut code_ast, el.body, el.pos)
	}
	if expr.else != ast.c_nothing {
		c.check_branch_ends_with_expr(mut code_ast, expr.else, expr.pos)
	}
	if block_ends_with_expr_stmt(code_ast, expr.body) {
		return
	}
	for el in expr.elseif {
		if block_ends_with_expr_stmt(code_ast, el.body) {
			return
		}
	}
	if block_ends_with_expr_stmt(code_ast, expr.else) {
		return
	}
	code_ast.errors << w.make_error(.cat, '`if` expression must have at least one branch that produces a value',
		pos: expr.pos
	)
}

// block_ends_with_expr_stmt returns `true` if `stmt_id` is a BlockStmt and ends with an expression statement.
fn block_ends_with_expr_stmt(code_ast &ast.AST, stmt_id ast.StmtId) bool {
	if stmt_id == ast.c_nothing {
		return false
	}
	body := code_ast.stmt(stmt_id)
	if body is ast.BlockStmt && body.body.len > 0 {
		return code_ast.stmt(body.body.last()) is ast.ExprStmt
	}
	return false
}

fn (c &Cat) check_branch_ends_with_expr(mut code_ast ast.AST, body_id ast.StmtId, pos w.Pos) {
	body := code_ast.stmt(body_id)
	if body is ast.BlockStmt {
		if body.body.len == 0 {
			code_ast.errors << w.make_error(.cat, '`if` expression branch must not be empty',
				pos: pos
			)
			return
		}
		last := code_ast.stmt(body.body.last())
		if last !is ast.ExprStmt && !stmt_is_terminating(code_ast, last) {
			code_ast.errors << w.make_error(.cat, '`if` expression branch must end with an expression that produces a value',
				pos: pos
			)
		}
	}
}

// stmt_is_terminating returns `true` if `stmt` is a `return`, `break`, `continue` or a block ending with one of `return`, `break` or `continue`.
fn stmt_is_terminating(code_ast &ast.AST, stmt ast.Stmt) bool {
	if stmt is ast.ReturnStmt || stmt is ast.BreakStmt || stmt is ast.ContinueStmt {
		return true
	}
	if stmt is ast.BlockStmt {
		if stmt.body.len > 0 {
			return stmt_is_terminating(code_ast, code_ast.stmt(stmt.body.last()))
		}
	}
	return false
}

// check_union_or_struct_init checks a `<Type>{...}` literal (`in_heap_init` is `true` for `&<Type>{...}`).
fn (mut c Cat) check_union_or_struct_init(mut code_ast ast.AST, expr ast.UnionOrStructInitExpr, in_heap_init bool) {
	c.check_init_at_fields(mut code_ast, expr, in_heap_init)
	c.check_union_or_struct_init_fields(mut code_ast, expr)
	c.fit_init_field_literals(mut code_ast, expr)
	c.check_init_field_literals(mut code_ast, expr)
	c.check_init_field_aggregate_values(mut code_ast, expr)
	for kv in expr.fields {
		c.check_value_is_not_void(mut code_ast, kv.value)
	}
	for kv in expr.fields {
		if code_ast.expr(kv.key) is ast.IdentExpr {
			c.checker.touch_expr(kv.key)
		} else {
			c.check_expr(mut code_ast, kv.key)
		}
		c.check_expr(mut code_ast, kv.value)
	}
}

// init_field_type returns the resolved (declared) type of the field `kv` names in `expr`.
fn (c &Cat) init_field_type(code_ast &ast.AST, expr ast.UnionOrStructInitExpr, kv ast.KeyValueExpr) ?types.Type {
	key_expr := code_ast.expr(kv.key)
	if key_expr !is ast.IdentExpr {
		return none
	}
	field_ident := (key_expr as ast.IdentExpr).value
	scope_key := ScopeKey.from_id(expr.origin_scope_id)
	type_opt, _ := c.facts.find_type(expr.type_ident, scope_key)
	t := type_opt or { return none }
	resolved := c.facts.resolve_type(t, scope_key, alias: true)
	field_type := match resolved {
		types.Struct {
			if !resolved.has_field(field_ident) {
				return none
			}
			resolved.get_field_type(field_ident)
		}
		types.Union {
			if !resolved.has_field(field_ident) {
				return none
			}
			resolved.get_field_type(field_ident)
		}
		else {
			return none
		}
	}
	return c.facts.resolve_type(field_type, scope_key)
}

// check_init_field_literals checks if any `<Type>{...}` field value literals are out of range for the field's type.
fn (mut c Cat) check_init_field_literals(mut code_ast ast.AST, expr ast.UnionOrStructInitExpr) {
	for kv in expr.fields {
		field_type := c.init_field_type(code_ast, expr, kv) or { continue }
		c.check_literal_overflow(mut code_ast, kv.value, field_type)
	}
}

// check_init_field_aggregate_values checks for any `<Type>{<field>: <T>{...}}` aggregate value assigned to a field that contains a scalar.
fn (mut c Cat) check_init_field_aggregate_values(mut code_ast ast.AST, expr ast.UnionOrStructInitExpr) {
	scope_key := ScopeKey.from_id(expr.origin_scope_id)
	for kv in expr.fields {
		value := code_ast.expr(kv.value)
		if value !is ast.UnionOrStructInitExpr {
			continue
		}
		field_type := c.init_field_type(code_ast, expr, kv) or { continue }
		resolved := c.facts.resolve_type(field_type, scope_key, alias: true)
		if resolved.refs() > 0 || resolved is types.Struct || resolved is types.Union
			|| resolved.is_unknown() || resolved.has_poly_arg_ref() {
			// NOTE: unknown (module?) `.<...>` instance
			continue
		}
		field_ident := (code_ast.expr(kv.key) as ast.IdentExpr).value
		value_ident := (value as ast.UnionOrStructInitExpr).type_ident
		c.error_type(mut code_ast, 'cannot assign a `${value_ident}` value to field `${field_ident}` of type `${resolved.ident()}`',
			pos: value.pos_bug()
		)
	}
}

// check_callee_callable checks that `expr` can be called.
fn (mut c Cat) check_callee_callable(mut code_ast ast.AST, expr ast.CallExpr) {
	callee := code_ast.expr(expr.callee)
	if callee !is ast.IdentExpr {
		return
	}
	ident_expr := callee as ast.IdentExpr
	key := ScopeKey.from_id(expr.scope_id)
	// NOTE: only a `types.Var`, a `types.Type` callee is a `<Type>(<expr>)` cast
	obj_opt, _ := c.facts.find_object(ident_expr.value, key)
	obj := obj_opt or { return }
	if obj !is types.Var {
		return
	}
	resolved := c.facts.resolve_type(obj.type(), key, alias: true)
	if !resolved.is_value_type() {
		return
	}
	c.error_type(mut code_ast, 'cannot call `${ident_expr.value}`, it is a `${resolved.ident()}` value, not a function',
		pos: ident_expr.pos
	)
}

// check_call_arity checks call arguments
fn (mut c Cat) check_call_arity(mut code_ast ast.AST, expr ast.CallExpr, fn_type types.FnType) {
	key := ScopeKey.from_id(expr.scope_id)
	mut min := fn_type.params.len
	mut unlimited := false
	if fn_type.params.any(it.is_variadic) {
		min--
		unlimited = true
	}
	if fn_type.params.len > 0
		&& c.is_optional_trailing_param(code_ast, fn_type.params.last().type, key) {
		min--
	}
	max := fn_type.params.len
	got := expr.args.len
	if got >= min && (unlimited || got <= max) {
		return
	}
	// the receiver in `args[0]` is not, as such, a user written argument...
	callee := code_ast.expr(expr.callee)
	mut recv := 0
	if expr.is_receiver_injected {
		recv = 1
	} else if callee is ast.MemberExpr && got > 0 && expr.args[0] == callee.left {
		recv = 1
	}
	name := match callee {
		ast.IdentExpr { callee.value }
		ast.MemberExpr { callee.ident }
		else { 'fn' }
	}
	mut expects := '${min - recv}'
	if unlimited {
		expects = 'at least ${min - recv}'
	} else if max != min {
		expects = '${min - recv} to ${max - recv}'
	}
	c.error_type(mut code_ast, '`${name}` expects ${expects} argument(s), got ${got - recv}',
		pos: expr.pos
	)
}

// check_call_arg_literals appends a `.cat` error for call arguments that is a literal out of range for the parameter's type.
fn (mut c Cat) check_call_arg_literals(mut code_ast ast.AST, expr ast.CallExpr, fn_type types.FnType) {
	scope_key := ScopeKey.from_id(expr.scope_id)
	for arg_idx, arg_id in expr.args {
		if arg_idx >= fn_type.params.len {
			break
		}
		c.check_literal_overflow(mut code_ast, arg_id, c.facts.resolve_type(fn_type.params[arg_idx].type,
			scope_key))
	}
}

// check_call_arg_types checks that scalar types of `expr` call arguments can promote to the parameter's type.
fn (mut c Cat) check_call_arg_types(mut code_ast ast.AST, expr ast.CallExpr, fn_type types.FnType) {
	scope_key := ScopeKey.from_id(expr.scope_id)
	if c.skip_call_arg_types(code_ast, expr, scope_key) {
		return
	}
	mut arg_idx := 0
	if expr.is_receiver_injected {
		// the receiver in `args[0]` is not, as such, a user written argument...
		arg_idx = 1
	}
	for ; arg_idx < expr.args.len && arg_idx < fn_type.params.len; arg_idx++ {
		param := fn_type.params[arg_idx]
		if param.is_variadic {
			c.check_variadic_arg_types(mut code_ast, expr.args[arg_idx], param, scope_key)
			break
		}
		arg_id := expr.args[arg_idx]
		if arg_id == ast.c_nothing {
			continue
		}
		expected := c.facts.resolve_type(param.type, scope_key, ptr: false)
		c.check_arg_type(mut code_ast, arg_id, expected, param.ident, scope_key)
	}
}

fn (c &Cat) skip_call_arg_types(code_ast &ast.AST, expr ast.CallExpr, key ScopeKey) bool {
	callee := code_ast.expr(expr.callee)
	if callee !is ast.MemberExpr {
		return false
	}
	member := callee as ast.MemberExpr
	left := code_ast.expr(member.left)
	if left is ast.IdentExpr && c.facts.is_module_ident(left.value, key) {
		return false
	}
	left_type := c.infer_type_from_expr(code_ast, key, left) or {
		return !expr.is_receiver_injected
	}
	resolved := c.arg_base_type(left_type, key)
	if resolved is types.Array || resolved is types.Map {
		// the CAT rewrites the arguments of builtin `array`/`map` methods
		return true
	}
	if expr.is_receiver_injected || (expr.args.len > 0 && expr.args[0] == member.left) {
		return false
	}
	return !c.facts.resolve_type(left_type, key).is_fn_ptr_field(member.ident)
}

// check_variadic_arg_types checks all elements of generated fixed array for `param`.
fn (mut c Cat) check_variadic_arg_types(mut code_ast ast.AST, arg_id ast.ExprId, param types.Parameter, scope_key ScopeKey) {
	if arg_id == ast.c_nothing {
		return
	}
	bound := code_ast.expr(arg_id)
	if bound !is ast.ArrayInitExpr {
		return
	}
	ptype := param.type
	elem_type := match ptype {
		types.Array { ptype.value_type }
		types.FixedArray { ptype.value_type }
		else { ptype }
	}
	expected := c.facts.resolve_type(elem_type, scope_key, ptr: false)
	for elem_id in (bound as ast.ArrayInitExpr).exprs {
		c.check_arg_type(mut code_ast, elem_id, expected, param.ident, scope_key)
	}
}

// check_arg_type checks `arg_id`'s type can be promoted to `expected`.
fn (mut c Cat) check_arg_type(mut code_ast ast.AST, arg_id ast.ExprId, expected types.Type, param_ident string, scope_key ScopeKey) {
	if arg_id == ast.c_nothing {
		return
	}
	c.check_value_is_not_void(mut code_ast, arg_id)
	arg := code_ast.expr(arg_id)
	actual := if arg is ast.BasicLitExpr && arg.kind == .cstring {
		types.Type(types.primitive(.char)).with_refs(1)
	} else {
		c.infer_type_from_expr(code_ast, scope_key, arg) or { return }
	}
	if actual.can_be_assigned_to(expected) || actual.can_be_promoted_to(expected) {
		c.check_same_named_type(mut code_ast, actual, expected, scope_key, code_ast.expr(arg_id).pos_bug())
		return
	}
	if c.arg_type_converts(actual, expected, scope_key) {
		return
	}
	msg := 'cannot use `${actual.ident(ptr: true)}` as `${expected.ident(ptr: true)}` for parameter `${param_ident}`'
	hint := scalar_conversion_hint(actual, expected) or {
		c.string_conversion_hint(actual, expected, scope_key) or {
			c.arg_conversion_hint(actual, expected, scope_key) or { '' }
		}
	}
	c.error_type(mut code_ast, if hint == '' { msg } else { '${msg}, ${hint}' },
		pos: code_ast.expr(arg_id).pos_bug()
	)
}

// check_init_at_fields checks `@` prefixed init field keys and currently only `@allocator` in a heap init `&T{...}` is valid W.
fn (c &Cat) check_init_at_fields(mut code_ast ast.AST, expr ast.UnionOrStructInitExpr, in_heap_init bool) {
	if expr.type_ident == w.c_builtin_context_ident {
		// `context.@allocator` on the builtin `context`
		return
	}
	for kv in expr.fields {
		key := code_ast.expr(kv.key)
		if key !is ast.IdentExpr {
			continue
		}
		ident := (key as ast.IdentExpr).value
		if !ident.starts_with('@') {
			continue
		}
		if ident != w.c_at_allocator_key {
			code_ast.errors << w.make_error(.cat, 'unknown `${ident}:` init field, only `${w.c_at_allocator_key}:` is supported',
				pos: (key as ast.IdentExpr).pos
			)
		} else if !in_heap_init {
			code_ast.errors << w.make_error(.cat, '`${w.c_at_allocator_key}:` is only valid in a heap init `&${expr.type_ident}{...}`',
				pos: (key as ast.IdentExpr).pos
			)
		}
	}
}

// check_union_or_struct_init_fields checks that every field supplied in a `<Type>{...}` literal exists on the target struct or union.
fn (c &Cat) check_union_or_struct_init_fields(mut code_ast ast.AST, expr ast.UnionOrStructInitExpr) {
	type_opt, _ := c.facts.find_type(expr.type_ident, ScopeKey.from_id(expr.origin_scope_id))
	type_type := type_opt or {
		if code_ast.type == .module {
			// TODO: builtin types like `string`, ... is declared in the program's scopes merged *after* this, resulting in an "unknown type" here...
			return
		}
		code_ast.errors << w.make_error(.cat, 'unknown type `${expr.type_ident}` in struct/union literal',
			pos: expr.pos
		)
		return
	}

	for kv in expr.fields {
		key := code_ast.expr(kv.key)
		if key !is ast.IdentExpr {
			continue
		}
		ident := (key as ast.IdentExpr).value
		if ident.starts_with('@') {
			// `@` prefixed (e.g. `@allocator:`) checked in `check_init_at_fields`
			continue
		}
		if ident == w.c_spread_init_key {
			// `...<expr>` spread entries are expanded (and checked) in `fill_union_or_struct_init_defaults`
			continue
		}
		match type_type {
			types.Struct {
				if !type_type.has_field(ident) {
					code_ast.errors << w.make_error(.cat, 'unknown field `${ident}` in struct literal of type `${expr.type_ident}`',
						pos: (key as ast.IdentExpr).pos
					)
				}
			}
			types.Union {
				if !type_type.has_field(ident) {
					code_ast.errors << w.make_error(.cat, 'unknown field `${ident}` in union literal of type `${expr.type_ident}`',
						pos: (key as ast.IdentExpr).pos
					)
				}
			}
			else {}
		}
	}
}

// unwrap_amp_chain follows a chain of `&` PrefixExprs and returns the innermost expression.
fn (c &Cat) unwrap_amp_chain(code_ast ast.AST, expr_id ast.ExprId) ast.Expr {
	e := code_ast.expr(expr_id)
	if e is ast.PrefixExpr {
		if e.operator.kind == .amp {
			return c.unwrap_amp_chain(code_ast, e.right)
		}
	}
	return e
}

// check_foreign_type_sizes checks that a `@[foreign]` C type with no declared `@[size]` is used where W does not need size information.
fn (mut c Cat) check_foreign_type_sizes(mut code_ast ast.AST) {
	if c.env.backend == .c {
		// C backend use C's `sizeof`
		return
	}
	for i in 1 .. code_ast.stmts.len {
		stmt := code_ast.stmts[i]
		match stmt {
			ast.UnionOrStructDeclStmt {
				if stmt.attributes.has(w.c_attr_foreign) {
					continue
				}
				key := ScopeKey.from_id(stmt.scope_id)
				for field in stmt.fields {
					c.check_foreign_size_use(mut code_ast, field.type, key, 'field `${field.ident}` of `${stmt.ident}`',
						field.pos)
				}
			}
			ast.DeclStmt {
				value := code_ast.expr(stmt.value)
				if value is ast.FnExpr {
					key := ScopeKey.from_id(stmt.scope_id)
					for param in value.params {
						c.check_foreign_size_use(mut code_ast, param.type, key, 'parameter `${param.ident}` of `${stmt.ident}`',
							param.pos)
					}
					if return_type := value.return_type.get() {
						c.check_foreign_size_use(mut code_ast, return_type, key, 'return type of `${stmt.ident}`',
							value.pos)
					}
				}
			}
			else {}
		}
	}
	key := ScopeKey.from_id(code_ast.scope_id)
	for i in 1 .. code_ast.exprs.len {
		expr := code_ast.exprs[i]
		if expr is ast.ArrayInitExpr {
			c.check_foreign_size_use(mut code_ast, expr.type, key, 'array element type',
				expr.pos)
		} else if expr is ast.MapInitExpr {
			c.check_foreign_size_use(mut code_ast, expr.value_type, key, 'map value type',
				expr.pos)
		}
	}
}

fn (mut c Cat) check_foreign_size_use(mut code_ast ast.AST, t types.Type, key ScopeKey, what string, pos w.Pos) {
	ident := c.foreign_type_without_size(t, key) or { return }
	c.error_type(mut code_ast, '${what} needs the C size of `${ident}`. `@[${w.c_attr_foreign}]` has no `size` defined',
		pos:     pos
		details: w.Details{
			text: 'declare with `@[${w.c_attr_foreign}: <lib>; ${w.c_attr_size}: <bytes>]`, or use a reference `&${ident}` instead'
		}
	)
}

fn (mut c Cat) foreign_type_without_size(t types.Type, key ScopeKey) ?string {
	if t.is_ref() {
		return none
	}
	resolved := c.facts.resolve_type(t, key, alias: true)
	base := match resolved {
		types.Array, types.FixedArray, types.Map {
			c.facts.resolve_type(resolved.value_type, key, alias: true)
		}
		else {
			resolved
		}
	}
	if base.is_ref() {
		return none
	}
	is_foreign := match base {
		types.Struct { base.is_foreign }
		types.Union { base.is_foreign }
		else { false }
	}
	if !is_foreign {
		return none
	}
	fqi := base.fqi() or { return none }
	if fqi in c.facts.foreign_layouts {
		return none
	}
	return base.ident()
}
