// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.ast
$import w.facts
$import w.types

pub struct Checker {
	fn_depth              int
	stmt_depth            int
	inside_defer          bool
	loop_labels           []string
	current_fn_return_tid types.TypeId
	current_fn_scope_id   string
	is_in_noreturn_fn     bool // `@[noreturn]` fn body
	// Node IDs "touched" (visited) during checks. NOTE: may contain duplicates!
	touched_exprs         []int
	touched_stmts         []int
	// For tracking down truly undefined idents
	lexical               []#[string]bool // source code declared idents
	undefined_idents      #[string]bool // key: `<input_id>:<pos index>:<ident>` already registered undefined idents
	reported_casts        #[string]bool // key: `<input_id>:<pos index>` already reported (unnecessary) casts (guards against polymorphic repeats)
	reported_same_named   #[string]bool // key: `<input_id>:<pos index>` already reported same name type mismatches (rewrites revisit exprs)
	declared              #[string]string // key: `<fn scope id>`, value: `<input id>:<pos index>` of the declaration
	reported_overflows    #[string]bool // key: `<input_id>:<pos index>` already reported out-of-range literals
	reported_compares     #[string]bool // key: `<input_id>:<pos index>` already reported comparison mismatches
	reported_operands     #[string]bool // key: `<input_id>:<pos index>` already reported operand type mismatches
	after_rewrite         bool // `true` if rewrite stage has run on the AST being checked
}

// make_checker returns a fresh `Checker` state backed by `allocator`.
fn make_checker(allocator mem.Allocator) Checker {
	return Checker{
		touched_exprs:       []int{@allocator: allocator}
		touched_stmts:       []int{@allocator: allocator}
		lexical:             []#[string]bool{cap: 8, @allocator: allocator}
		undefined_idents:    #[string]bool{@allocator: allocator}
		reported_casts:      #[string]bool{@allocator: allocator}
		reported_same_named: #[string]bool{@allocator: allocator}
		declared:            #[string]string{@allocator: allocator}
		reported_overflows:  #[string]bool{@allocator: allocator}
		reported_compares:   #[string]bool{@allocator: allocator}
		reported_operands:   #[string]bool{@allocator: allocator}
	}
}

c_lexical_fn_marker :: '#fn'

fn (ch &Checker) lexical_push() {
	ch.lexical << #[string]bool{}
}

fn (ch &Checker) lexical_pop() {
	top := ch.lexical.pop()
	top.free()
}

fn (ch &Checker) lexical_add(ident string) {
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
	for i := from; i < to; i++ {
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

fn (ch &Checker) touch_expr(id ast.ExprId) {
	$if @d.dump_orphaned {
		if id != ast.c_nothing {
			ch.touched_exprs << int(id)
		}
	}
}

fn (ch &Checker) touch_stmt(id ast.StmtId) {
	$if @d.dump_orphaned {
		if id != ast.c_nothing {
			ch.touched_stmts << int(id)
		}
	}
}

@[inline]
pub fn (c Checker) is_top_level() bool {
	return c.fn_depth == 0
}

@[params]
pub struct CheckerConfig {
	after_rewrite bool = true // `true` if rewrite stage has run on the AST being checked
}

// checker runs CAT checks that can only be done *after* all `comptime` stages.
// NOTE: there should never be redundant checks run here and in the comptime checker stage.
// See also: @Cat.comptime_checker
fn (c &Cat) checker(code_ast &ast.Ast, config CheckerConfig) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat checker took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}

	c.checker_state.after_rewrite = config.after_rewrite
	c.check_declared_literals(code_ast)
	c.check_fixed_array_lengths(code_ast)
	c.checker_state.lexical_push()
	c.check_body(code_ast, code_ast.body)
	c.checker_state.lexical_pop()
}

// check_redeclaration checks that `stmt` is not already declared in same scope.
// TODO: Functions and values are checked elsewhere it should probably be joined in one place if possible
fn (c &Cat) check_redeclaration(code_ast &ast.Ast, st ast.Stmt, val ast.Expr) {
	// TODO: Some `__` prefixed idents are compiler generated currenty, that should be changed to somehting predictable, since userspace `__` prefixes should be allowed...
	if st.data.decl.ident == w.c_ignore_ident || st.data.decl.ident.starts_with('__') {
		return
	}
	if val.kind == .fn_expr {
		// NOTE: `scope_id()`. Methods with same name but with *different receivers* are ok
		key := ast.fn_scope_id(c.types_reg, code_ast.fn_data(val))
		at := c.facts.intern('${int(st.pos.input_id)}:${st.pos.index}'@(c.allocator))
		if key in c.checker_state.declared {
			first := c.checker_state.declared[key]
			if first != at {
				c.error_type(code_ast, 'redeclaration of function `${st.data.decl.ident}`${c.declared_at(code_ast, st.data.decl.ident, st.data.decl.scope_id, st.pos)} is not allowed'@error,
					pos: st.pos
				)
			}
			return
		}
		c.checker_state.declared[key] = at
		return
	}
	if c.checker_state.lexical.len > 0 && st.data.decl.ident in c.checker_state.lexical[c.checker_state.lexical.len - 1] {
		c.error_type(code_ast, 'redeclaration of `${st.data.decl.ident}`${c.declared_at(code_ast, st.data.decl.ident, st.data.decl.scope_id, st.pos)} is not allowed'@error,
			pos: st.pos
		)
	}
}

// check_no_amp_init errors on specific `&Type{...}` heap instantiations in `id`.
// W only supports `&Type{...}` in *some* places to avoid implicit/hard to spot heap allocations.
fn (c &Cat) check_no_amp_init(code_ast &ast.Ast, id ast.ExprId, recurse bool) {
	if id == ast.c_nothing {
		return
	}
	e := code_ast.expr(id)
	if e.kind == .prefix {
		if e.data.prefix.operator.kind == .amp && code_ast.expr(e.data.prefix.right).kind == .struct_init {
			code_ast.errors << w.make_error(.cat, '"&" only supported on identifiers',
				pos:     e.data.prefix.operator.pos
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
	match e.kind {
		.infix {
			c.check_no_amp_init(code_ast, e.data.infix.left, recurse)
			c.check_no_amp_init(code_ast, e.data.infix.right, recurse)
		}
		.prefix {
			c.check_no_amp_init(code_ast, e.data.prefix.right, recurse)
		}
		.group {
			c.check_no_amp_init(code_ast, e.data.group.left, recurse)
		}
		.cast_expr {
			c.check_no_amp_init(code_ast, e.data.group.left, recurse)
		}
		.index {
			c.check_no_amp_init(code_ast, e.data.index.left, recurse)
			c.check_no_amp_init(code_ast, e.data.index.right, recurse)
		}
		.member {
			c.check_no_amp_init(code_ast, e.data.ident.left, recurse)
		}
		else {}
	}
}

fn (c &Cat) check_body(code_ast &ast.Ast, body []ast.StmtId) {
	for _, stmt_id in body {
		c.check_stmt(code_ast, stmt_id)
	}
}

fn (c &Cat) check_stmt(code_ast &ast.Ast, stmt_id ast.StmtId) {
	if stmt_id == ast.c_nothing {
		return
	}
	c.checker_state.touch_stmt(stmt_id)
	c.checker_state.stmt_depth = c.checker_state.stmt_depth + 1
	defer {
		c.checker_state.stmt_depth = c.checker_state.stmt_depth - 1
	}
	st := code_ast.stmt(stmt_id)
	match st.kind {
		.expr_stmt {
			c.check_expr(code_ast, st.data.es.expr)
		}
		.decl {
			c.check_decl_stmt(code_ast, st)
		}
		.block {
			if st.data.block.is_scoped {
				c.checker_state.lexical_push()
			}
			c.check_body(code_ast, st.data.block.body)
			if st.data.block.is_scoped {
				c.checker_state.lexical_pop()
			}
		}
		.for_stmt {
			c.check_no_amp_init(code_ast, st.data.for.cond, true)
			c.check_no_amp_init(code_ast, st.data.for.incr, true)
			c.check_loop_var_shadowing(code_ast, st, st.data.for.ident)
			c.check_loop_var_shadowing(code_ast, st, st.data.for.key_ident)
			c.checker_state.lexical_push()
			if st.data.for.ident != '' {
				c.checker_state.lexical_add(st.data.for.ident)
			}
			if st.data.for.key_ident != '' {
				c.checker_state.lexical_add(st.data.for.key_ident)
			}
			c.check_stmt(code_ast, st.data.for.init)
			for _, sid in st.data.for.prelude {
				c.check_stmt(code_ast, sid)
			}
			c.check_expr(code_ast, st.data.for.cond)
			c.check_expr(code_ast, st.data.for.incr)
			c.checker_state.loop_labels << st.data.for.label
			c.check_stmt(code_ast, st.data.for.stmt_body)
			c.checker_state.loop_labels.delete(int(c.checker_state.loop_labels.len) - 1)
			c.checker_state.lexical_pop()
		}
		.context_push {
			c.check_stmt(code_ast, st.data.defer.stmt_body)
		}
		.defer_stmt {
			c.check_stmt(code_ast, st.data.defer.stmt_body)
		}
		.comptime_stmt {
			code_ast.errors << w.make_error(.cat, 'CompTimeStmt should be resolved by now',
				pos: st.pos
			)
			c.check_stmt(code_ast, st.data.ct.stmt_body)
		}
		.continue_stmt {
			in_loop := scope_has_segment_prefix(st.data.scoperef.scope_id, 'for#')
			if !in_loop {
				code_ast.errors << w.make_error(.cat, '`continue` statement is not inside a loop',
					pos: st.pos
				)
			} else if st.data.scoperef.label != '' && st.data.scoperef.label !in c.checker_state.loop_labels {
				code_ast.errors << w.make_error(.cat, 'invalid label name `${st.data.scoperef.label}`'@error,
					pos: st.pos
				)
			}
		}
		.break_stmt {
			in_loop := scope_has_segment_prefix(st.data.scoperef.scope_id, 'for#')
			if !in_loop {
				code_ast.errors << w.make_error(.cat, '`break` statement is not inside a loop',
					pos: st.pos
				)
			} else if st.data.scoperef.label != '' && st.data.scoperef.label !in c.checker_state.loop_labels {
				code_ast.errors << w.make_error(.cat, 'invalid label name `${st.data.scoperef.label}`'@error,
					pos: st.pos
				)
			}
		}
		.assert_stmt {
			c.check_expr(code_ast, st.data.es.expr)
			c.check_expr(code_ast, st.data.es.message)
		}
		.print_stmt {
			c.check_expr(code_ast, st.data.print.expr)
		}
		.return_stmt {
			c.check_expr(code_ast, st.data.es.expr)
		}
		.struct_decl {
			kind := if code_ast.struct_decl_data(st).is_union {
				w.c_keyword_union_ident
			} else {
				w.c_keyword_struct_ident
			}
			c.check_type_decl_is_top_level(code_ast, kind, code_ast.struct_decl_data(st).ident, st.pos)
			for _, field in code_ast.struct_decl_data(st).struct_fields {
				if field.ident.starts_with('@') && code_ast.struct_decl_data(st).ident != w.c_builtin_context_ident {
					code_ast.errors << w.make_error(.cat, '`@` prefixed field `${field.ident}` is only allowed in the builtin `${w.c_builtin_context_ident}` struct',
						pos: field.pos
					)
				}
				c.check_expr(code_ast, field.default_id)
			}
		}
		.enum_decl {
			c.check_type_decl_is_top_level(code_ast, w.c_keyword_enum_ident, code_ast.enum_decl_data(st).ident, st.pos)
			c.checker_state.lexical_push()
			for _, field in code_ast.enum_decl_data(st).enum_fields {
				c.check_expr(code_ast, field.value_id)
				c.checker_state.lexical_add(field.ident)
			}
			c.checker_state.lexical_pop()
		}
		.alias_decl {
			c.check_type_decl_is_top_level(code_ast, w.c_keyword_alias_ident, st.data.alias_decl.ident, st.pos)
		}
		.error_stmt, .semicolon, .c_block, .import_stmt, .mark {}
	}
}

// scope_has_segment_prefix returns `true` if a dot separated segment of `scope_id` starts with
// `prefix` (the host's `scope_id.split('.').any(it.starts_with(prefix))`, allocation free).
fn scope_has_segment_prefix(scope_id string, prefix string) bool {
	start := 0
	for i := 0; i <= int(scope_id.len); i++ {
		if i == int(scope_id.len) || scope_id[i] == u8(46) {
			if i - start >= int(prefix.len) {
				same := true
				for k := 0; k < int(prefix.len); k++ {
					if scope_id[start + k] != prefix[k] {
						same = false
						break
					}
				}
				if same {
					return true
				}
			}
			start = i + 1
		}
	}
	return false
}

fn (c &Cat) check_type_decl_is_top_level(code_ast &ast.Ast, kind string, ident string, pos w.Pos) {
	if c.checker_state.stmt_depth <= 1 {
		return
	}
	code_ast.errors << w.make_error(.cat, '${kind} `${ident}` is declared inside a function or block, W only supports top-level type declarations',
		pos:     pos.with_len(int(kind.len))
		details: w.Details{
			text: 'Move the `${kind} ${ident}` declaration to the top level'
		}
	)
}

// check_cast_from_bool checks that cast value `e` is not a `bool`.
fn (c &Cat) check_cast_from_bool(code_ast &ast.Ast, e ast.Expr) {
	operand_id := e.data.group.left
	scope_id := c.expr_scope_id(code_ast, operand_id) or { code_ast.scope_id }
	t := c.infer.infer_type_from_expr(code_ast, scope_id, operand_id) or { return }
	operand := c.facts.resolve_type(t, scope_id, ptr: false, alias: true)
	rec := c.types_reg.get(operand)
	if !(rec.kind == .primitive && rec.data.prim.prim == .bool && rec.refs == 0) {
		return
	}
	key := c.facts.intern('${int(e.pos.input_id)}:${e.pos.index}'@(c.allocator))
	if key in c.checker_state.reported_casts {
		return
	}
	c.checker_state.reported_casts[key] = true
	code_ast.errors << w.make_error(.cat, 'cast from `bool` to `${c.types_reg.ident(e.data.group.tid)}` is not allowed. Use `if x { 1 } else { 0 }` instead',
		pos: e.pos
	)
}

enum OperandKind {
	boolean
	number
}

// operand_mismatch returns type of `id` if it is not a value of `kind`, or `none`.
fn (c &Cat) operand_mismatch(code_ast &ast.Ast, id ast.ExprId, kind OperandKind) ?types.TypeId {
	scope_id := c.expr_scope_id(code_ast, id) or { code_ast.scope_id }
	t := c.infer.infer_type_from_expr(code_ast, scope_id, id) or { return none }
	operand := c.facts.resolve_type(t, scope_id, ptr: false, alias: true)
	rec := c.types_reg.get(operand)
	if c.types_reg.is_unresolved(operand) || c.types_reg.is_unknown(operand) || rec.kind == .poly_param
		|| rec.kind == .poly_value {
		return none
	}
	if rec.kind == .primitive && rec.refs == 0 {
		prim := rec.data.prim.prim
		ok := match kind {
			.boolean { prim == .bool || prim == .untyped_bool }
			.number { types.prim_is_number(prim) }
		}
		if ok {
			return none
		}
	}
	return operand
}

// check_operand checks that `id` is a value of `kind`. Error is prefixed with `what`.
fn (c &Cat) check_operand(code_ast &ast.Ast, id ast.ExprId, kind OperandKind, what string, pos w.Pos) {
	operand := c.operand_mismatch(code_ast, id, kind) or { return }
	key := c.facts.intern('${int(pos.input_id)}:${pos.index}'@(c.allocator))
	if key in c.checker_state.reported_operands {
		return
	}
	c.checker_state.reported_operands[key] = true
	want := if kind == .boolean { 'a `bool`' } else { 'a number' }
	code_ast.errors << w.make_error(.cat, '${what} must be ${want}, not `${c.types_reg.ident(operand)}`'@error,
		pos: pos
	)
}

// check_if_cond checks that `if` condition `id` is a `bool`.
fn (c &Cat) check_if_cond(code_ast &ast.Ast, id ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	c.check_operand(code_ast, id, .boolean, 'the `if` condition', code_ast.expr(id).pos)
}

@[inline]
fn (c &Cat) cast_targets_bool(tid types.TypeId) bool {
	rec := c.types_reg.get(c.types_reg.with_refs(tid, 0))
	return rec.kind == .primitive && rec.data.prim.prim == .bool
}

// check_cast_constant_overflow appends a `.cat` error to AST `errors` if the cast value of a constant
// integer literal falls outside cast target's range.
fn (c &Cat) check_cast_constant_overflow(code_ast &ast.Ast, e ast.Expr, inner ast.Expr) {
	lit_value := c.integer_literal_string(code_ast, inner) or { return }
	rec := c.types_reg.get(e.data.group.tid)
	if rec.refs > 0 || rec.kind != .primitive || !types.prim_is_integer(rec.data.prim.prim) {
		return
	}
	pi := w.parse_integer_literal(lit_value, c.allocator) or { return }
	if types.prim_integer_fits(rec.data.prim.prim, pi.signed, pi.magnitude, pi.negative) {
		return
	}
	code_ast.errors << w.make_error(.cat, 'constant `${lit_value}` overflows `${c.types_reg.ident(e.data.group.tid)}`',
		pos: e.pos
	)
}

// integer_literal_string returns an integer literal's text when `expr` is a `BasicLitExpr.integer` or a negative
// prefixed integer.
// integer_literal_string returns `none` otherwise.
fn (c &Cat) integer_literal_string(code_ast &ast.Ast, expr ast.Expr) ?string {
	if expr.kind == .basic_lit {
		if expr.data.lit.lit_kind == .integer {
			return expr.data.lit.value
		}
		return none
	}
	if expr.kind == .prefix {
		if expr.data.prefix.operator.kind == .dash {
			right := code_ast.expr(expr.data.prefix.right)
			if right.kind == .basic_lit {
				if right.data.lit.lit_kind == .integer {
					return c.facts.intern('-${right.data.lit.value}'@(c.allocator))
				}
			}
		}
	}
	return none
}

fn (c &Cat) allow_taking_address_of(code_ast &ast.Ast, expr_id ast.ExprId) bool {
	id := expr_id
	for {
		e := code_ast.expr(id)
		match e.kind {
			.ident { return true }
			.member { id = e.data.ident.left }
			.index { id = e.data.index.left }
			.group { id = e.data.group.left }
			else { return false }
		}
	}
	return false
}

// fn_expr_is_poly_template returns `true` if the fn declares `$T`/`$N` polymorphic
// parameters (the compiler's `fn_expr_is_poly`; templates bake at call sites there).
fn (c &Cat) fn_expr_is_poly_template(fd &ast.FnExprData) bool {
	if fd.poly_params.len > 0 {
		return true
	}
	for _, prm in fd.params {
		if c.cat_tid_has_poly(prm.tid) {
			return true
		}
	}
	return c.cat_tid_has_poly(fd.return_tid)
}

// cat_tid_has_poly returns `true` if `tid` contains a `$T`/`$N` polymorphic parameter
// (the compiler's `tid_has_poly`).
fn (c &Cat) cat_tid_has_poly(tid types.TypeId) bool {
	if tid <= 0 {
		return false
	}
	rec := c.types_reg.get(tid)
	if rec.kind == .poly_param || rec.kind == .poly_value {
		return true
	}
	if rec.kind == .array || rec.kind == .option || rec.kind == .result {
		return c.cat_tid_has_poly(rec.data.wrap.value_type)
	}
	if rec.kind == .fixed_array {
		return c.cat_tid_has_poly(rec.data.fa.value_type)
	}
	if rec.kind == .map_type {
		return c.cat_tid_has_poly(rec.data.mp.key_type) || c.cat_tid_has_poly(rec.data.mp.value_type)
	}
	if rec.kind == .tref || rec.kind == .deferred {
		for _, pa in rec.data.named.poly_args {
			if c.cat_tid_has_poly(pa) {
				return true
			}
		}
	}
	return false
}

struct ArrayInitElemHintRetRes {
	tid               types.TypeId // the declared element type, `0` when the literal is untyped
	first_states_type bool // `true` when the first element (a cast) states the type
}

// array_init_elem_hint returns the declared element type of `e` and whether the first element
// states it (a `[u8(1), ..]` cast) - the host's `ast.array_init_elem_hint`. The port's
// `ArrayInitData.tid` already holds the element/fixed type, so the fixed and `[]T{...}` forms
// yield their element directly; an untyped `[1, 2]` returns a `0` tid and is left unchecked
// like the host (its `array_elem_tid` fallback to the first element runs in the compiler).
// NOTE: port: W has no tuples
fn (c &Cat) array_init_elem_hint(code_ast &ast.Ast, e ast.Expr) ArrayInitElemHintRetRes {
	tid := e.data.array_ini.tid
	rec := c.types_reg.get(tid)
	if rec.kind == .fixed_array {
		return ArrayInitElemHintRetRes{
			tid: rec.data.fa.value_type
		}
	}
	if !c.types_reg.is_unknown(tid) && tid > 0 {
		return ArrayInitElemHintRetRes{
			tid: tid
		}
	}
	if e.data.array_ini.exprs.len > 0 {
		first_id := e.data.array_ini.exprs[0]
		first := code_ast.expr(first_id)
		if first.kind == .cast_expr {
			return ArrayInitElemHintRetRes{
				tid:               first.data.group.tid
				first_states_type: true
			}
		}
		// untyped `[...]`: the element type defaults to the first element's type (the host's
		// `infer_array_elem_type` + `default_type`, mirrored by `infer.w`'s `array_init` case),
		// so `[100000000000, ...]` checks each element against `int`
		scope_id := c.expr_scope_id(code_ast, first_id) or { w.c_global_ident }
		inferred := c.infer.infer_type_from_expr(code_ast, scope_id, first_id) or {
			return ArrayInitElemHintRetRes{
				tid: 0
			}
		}
		return ArrayInitElemHintRetRes{
			tid: c.types_reg.default_type(inferred)
		}
	}
	return ArrayInitElemHintRetRes{
		tid: 0
	}
}

// check_literal_overflow checks that an integer literal `id` fits `tid`'s value range (the
// host's `cat/checker.v check_literal_overflow` / `literal_overflows`, fed by the per-element
// hint of `check_declared_literals`).
fn (c &Cat) check_literal_overflow(code_ast &ast.Ast, id ast.ExprId, tid types.TypeId) {
	if id == ast.c_nothing || tid <= 0 || c.cat_tid_has_poly(tid) {
		return
	}
	rec := c.types_reg.get(c.types_reg.unwrap_alias(tid))
	if rec.refs > 0 || rec.kind != .primitive || !types.prim_is_integer(rec.data.prim.prim) {
		return
	}
	lit_value := c.integer_literal_string(code_ast, code_ast.expr(id)) or { return }
	target := rec.data.prim.prim
	pi := w.parse_integer_literal(lit_value, c.allocator) or { return }
	if types.prim_integer_fits(target, pi.signed, pi.magnitude, pi.negative) {
		return
	}
	e := code_ast.expr(id)
	pos := if e.kind == .prefix {
		// underline all of `-129`, not just the `-`
		e.pos.extend(code_ast.expr(e.data.prefix.right).pos)
	} else {
		e.pos
	}
	key := c.facts.intern('${int(pos.input_id)}:${pos.index}'@(c.allocator))
	if key in c.checker_state.reported_overflows {
		return
	}
	c.checker_state.reported_overflows[key] = true
	c.error_type(code_ast, 'constant `${lit_value}` overflows `${c.types_reg.ident(tid)}`'@error,
		pos: pos
	)
}

fn (c &Cat) check_expr(code_ast &ast.Ast, expr_id ast.ExprId) {
	if expr_id == ast.c_nothing {
		return
	}
	c.checker_state.touch_expr(expr_id)
	e := code_ast.expr(expr_id)
	match e.kind {
		.prefix {
			skip_recurse := false
			if e.data.prefix.operator.kind == .amp {
				right := code_ast.expr(e.data.prefix.right)
				if right.kind == .struct_init {
					if kv := code_ast.at_allocator_field(right) {
						// leftover `@allocator:` desugar did not touch
						if c.env.backend == .vm && code_ast.kind != .module {
							// TODO: why only VM backend?
							code_ast.errors << w.make_error(.cat, '`${w.c_at_allocator_key}:` in `&${right.data.struct_ini.value}{...}` is only supported in declarations (`:=`) and assignments (`=`)',
								pos: code_ast.expr(kv.key).pos
							)
						}
						c.check_union_or_struct_init(code_ast, right, true)
						skip_recurse = true
					}
				} else if right.kind == .prefix {
					inner := c.unwrap_amp_chain(code_ast, right.data.prefix.right)
					if inner.kind == .struct_init {
						code_ast.errors << w.make_error(.cat, 'only a single `&` is allowed before a type literal',
							pos: e.pos.extend(inner.pos)
						)

						// NOTE: Skips recursion since inner .amp(s) re-fires the same error?!
						skip_recurse = true
					}
				} else if right.kind == .array_init && right.data.array_ini.is_fixed {
					// TODO: disallow: `&[<length expr>]<Type>{...}` heap allocate a fixed-size array literal?
				} else if !c.allow_taking_address_of(code_ast, e.data.prefix.right) {
					code_ast.errors << w.make_error(.cat, 'address-of operator `&` requires a variable, field or element operand. Use e.g. `&var`, `&s.field` or `&a[i]`',
						pos: e.pos.extend(right.pos)
					)
				}
			}
			errors_before := code_ast.errors.len
			if !skip_recurse {
				c.check_expr(code_ast, e.data.prefix.right)
			}

			if code_ast.errors.len == errors_before {
				if e.data.prefix.operator.kind == .not {
					c.check_operand(code_ast, e.data.prefix.right, .boolean, 'the operand of `!`', e.pos)
				} else if e.data.prefix.operator.kind == .dash {
					c.check_operand(code_ast, e.data.prefix.right, .number, 'the operand of `-`', e.pos)
				}
			}
		}
		.if_expr {
			c.check_no_amp_init(code_ast, e.data.if.cond, true)
			for _, elseif in e.data.if.elseif {
				c.check_no_amp_init(code_ast, elseif.cond, true)
			}
			is_match := e.data.if.match_expr != ast.c_nothing
			if e.data.if.is_expr && e.data.if.else_id == ast.c_nothing && !is_match {
				code_ast.errors << w.make_error(.cat, '`if` expression must have an `else` branch',
					pos: e.pos
				)
			}
			if e.data.if.is_expr {
				c.check_if_expr_branches(code_ast, e)
			}
			if is_match {
				c.check_match(code_ast, e)
			}
			c.check_expr(code_ast, e.data.if.match_expr)
			cond_errors := code_ast.errors.len
			c.check_expr(code_ast, e.data.if.cond)
			if e.data.if.match_expr == ast.c_nothing && e.data.if.unwrap_ident == '' && code_ast.errors.len == cond_errors {
				c.check_if_cond(code_ast, e.data.if.cond)
			}
			if e.data.if.unwrap_ident != '' {
				c.checker_state.lexical_push()
				c.checker_state.lexical_add(e.data.if.unwrap_ident)
				c.check_stmt(code_ast, e.data.if.body)
				c.checker_state.lexical_pop()
			} else {
				c.check_stmt(code_ast, e.data.if.body)
			}
			for _, elseif in e.data.if.elseif {
				for _, sid in elseif.prelude {
					c.check_stmt(code_ast, sid)
				}
				elseif_errors := code_ast.errors.len
				c.check_expr(code_ast, elseif.cond)
				if e.data.if.match_expr == ast.c_nothing && code_ast.errors.len == elseif_errors {
					c.check_if_cond(code_ast, elseif.cond)
				}
				c.check_stmt(code_ast, elseif.body)
			}
			c.check_stmt(code_ast, e.data.if.else_id)
		}
		.call {
			callee := code_ast.expr(e.data.call.left)
			if callee.kind == .group {
				code_ast.errors << w.make_error(.cat, 'calling a group is not allowed',
					pos: callee.pos.extend(e.pos)
				)
			}
			c.check_expr(code_ast, e.data.call.left)
			c.check_callee_callable(code_ast, e)
			container_method := callee.kind == .member && w.is_builtin_array_or_map_method(callee.data.ident.value)
			c.fit_call_arg_literals(code_ast, e)
			// NOTE: port: the walk runs over rewritten bodies, the host checks before `__push`/`__set` calls exist
			if !(container_method && code_ast.kind == .module) {
				if fn_type := c.resolve_call_fn_type(code_ast, e) {
					c.check_call_arity(code_ast, e, fn_type)
					c.check_call_arg_literals(code_ast, e, fn_type)
					c.check_call_arg_types(code_ast, e, fn_type)
				}
			}
			// NOTE: port: the port's array desugar hands `__push`/`__set`/... a `&T{...}` argument
			for _, arg_id in e.data.call.exprs {
				if !container_method {
					c.check_no_amp_init(code_ast, arg_id, false)
				}
				c.check_expr(code_ast, arg_id)
			}
			if e.data.call.or_block != ast.c_nothing {
				c.checker_state.lexical_push()
				c.checker_state.lexical_add(w.c_or_err_ident)
				c.check_stmt(code_ast, e.data.call.or_block)
				c.checker_state.lexical_pop()
			}
		}
		.cast_expr {
			// Disallow `bool(x)` and `&bool(x)`
			if !e.data.group.is_generated && c.cast_targets_bool(e.data.group.tid) {
				code_ast.errors << w.make_error(.cat, 'cast to `${c.types_reg.ident(e.data.group.tid)}` is not allowed. Use `x != 0` instead',
					pos: e.pos
				)
			} else if !e.data.group.is_generated {
				c.check_cast_from_bool(code_ast, e)
			}
			inner := code_ast.expr(e.data.group.left)
			c.check_cast_constant_overflow(code_ast, e, inner)
			c.check_expr(code_ast, e.data.group.left)
		}
		.infix {
			cur_id := expr_id
			for {
				cur := code_ast.expr(cur_id)
				if cur.kind == .infix {
					k := cur.data.infix.operator.kind
					if c.checker_state.after_rewrite && (k == .key_in || k == .not_in) {
						code_ast.errors << w.make_error(.cat, 'the `${cur.data.infix.operator.lexeme}` operator is only supported for map (`<key>, <value> ${cur.data.infix.operator.lexeme} <map>`) and array (`<value> ${cur.data.infix.operator.lexeme} <array>`) tests',
							pos: cur.pos
						)
					}
					if k == .left_shift {
						// `arr << v` push value type
						// NOTE: port: the host checks it in its array desugar, the port lowers `<<` in the compiler
						c.check_infix_array_push(code_ast, cur)
					}
					c.check_fixed_array_push(code_ast, cur)
					c.check_string_concat(code_ast, cur)
					c.check_compare_types(code_ast, cur)
					c.fit_infix_literals(code_ast, cur)
					c.check_expr(code_ast, cur.data.infix.right)
					cur_id = cur.data.infix.left
				} else {
					c.check_expr(code_ast, cur_id)
					break
				}
			}
		}
		.assign {
			c.check_assign_lvalue(code_ast, e)
			c.check_assign_to_const(code_ast, e)
			c.check_assign_types(code_ast, e)
			// `arr[i] = v` element type
			// NOTE: port: the host checks it in its array desugar, the port lowers the index assign in the compiler
			c.check_array_index_assign(code_ast, e)
			left := code_ast.expr(e.data.infix.left)

			if !(left.kind == .ident && left.data.ident.value == w.c_ignore_ident && e.data.infix.operator.kind == .assign) {
				c.check_expr(code_ast, e.data.infix.left)
			}
			c.check_expr(code_ast, e.data.infix.right)
		}
		.index {
			if c.checker_state.after_rewrite && e.data.index.or_block != ast.c_nothing {
				// `x[index] or { }` blocks should have been rewritten before the checker runs
				code_ast.errors << w.make_error(.cat, '`or { }` blocks are only supported on array and string index expressions',
					pos: e.pos
				)
			}
			c.check_fixed_array_index_bounds(code_ast, e)
			c.check_expr(code_ast, e.data.index.left)
			c.check_expr(code_ast, e.data.index.right)
		}
		.member {
			c.check_member_expr(code_ast, e)
			c.check_call_result_member(code_ast, e)
			c.check_expr(code_ast, e.data.ident.left)
		}
		.group {
			c.check_expr(code_ast, e.data.group.left)
		}
		.struct_init {
			c.check_union_or_struct_init(code_ast, e, false)
		}
		.array_init {
			for _, eid in e.data.array_ini.exprs {
				c.check_expr(code_ast, eid)
			}
			c.check_expr(code_ast, e.data.array_ini.init_id)
			c.check_expr(code_ast, e.data.array_ini.cap_id)
			c.check_expr(code_ast, e.data.array_ini.len_id)
		}
		.map_init {
			for _, kv in e.data.map_ini.kvs {
				c.check_expr(code_ast, kv.key)
				c.check_expr(code_ast, kv.value)
			}
			c.check_expr(code_ast, e.data.map_ini.alloc_id)
		}
		.fn_expr {
			c.check_fn_params_count(code_ast, e)
			c.check_fn_ref_container_params(code_ast, e)
			global_captures := []string{@allocator: context.temp_allocator}
			for _, capture in code_ast.fn_data(e).captures {
				level := c.checker_state.lexical_level(capture)
				if level >= 0 && !c.checker_state.lexical_has_fn(0, level + 1) {
					global_captures << capture
					code_ast.errors << w.make_error(.cat, 'no need to capture variable `${capture}` from global scope'@error,
						pos: e.pos
					)
				}
			}
			c.checker_state.lexical_push()
			c.checker_state.lexical_add(c_lexical_fn_marker)
			if code_ast.fn_data(e).is_anonymous {
				// `f :: fn () { f() }`
				c.checker_state.lexical_add(code_ast.fn_data(e).value)
			}
			for _, param in code_ast.fn_data(e).params {
				c.checker_state.lexical_add(param.ident)
			}
			for _, capture in code_ast.fn_data(e).captures {
				if capture !in global_captures {
					c.checker_state.lexical_add(capture)
				}
			}
			c.check_stmt(code_ast, code_ast.fn_data(e).body)
			c.checker_state.lexical_pop()
		}
		.comptime_expr {
			c.check_expr(code_ast, e.data.ct.left)
		}
		.ident {
			c.check_ident_expr(code_ast, e)
		}
		.error_expr, .nil_lit, .basic_lit, .string_inter, .context_expr, .enum_value, .comptime_const, .mark {}
		.chan_expr {
			panic('(${@code.file}:${@code.line}) unexpected ChanExpr, it should have been desugared by the parser')
		}
	}
}

// check_ident_expr checks that an ident resolves to a known "thing" (variable, function, type or module)
fn (c &Cat) check_ident_expr(code_ast &ast.Ast, expr ast.Expr) {
	if expr.data.ident.value == w.c_ignore_ident {
		report_key := c.facts.intern('${int(expr.pos.input_id)}:${expr.pos.index}:${w.c_ignore_ident}'@(c.allocator))
		if report_key !in c.checker_state.undefined_idents {
			c.checker_state.undefined_idents[report_key] = true
			code_ast.errors << w.make_error(.cat, 'cannot use `_` as a value', pos: expr.pos)
		}
		return
	}
	if code_ast.kind == .module {
		// TODO: module builtin scopes (`panic`, `join`, ...) are not merged in yet so calls to them will error
		return
	}
	value := expr.data.ident.value
	if value == w.c_ignore_ident || value.starts_with('@') || expr.data.ident.scope_id == '' {
		return
	}
	if w.is_print_ident(value) {
		// NOTE: port: the host's parser turns a print call into a `PrintStmt`, the port's keeps the call
		return
	}
	level := c.checker_state.lexical_level(value)
	if level >= 0 {
		// a local of an enclosing fn, used in a closure
		if c.checker_state.lexical_has_fn(0, level + 1)
			&& c.checker_state.lexical_has_fn(level + 1, int(c.checker_state.lexical.len)) {
			code_ast.errors << w.make_error(.cat, '`${value}` is a variable of an enclosing fn, the closure must capture it'@error,
				pos:     expr.pos
				details: w.Details{
					text: 'capture it `fn [${value}](...) { ... }`'@error
				}
			)
		}
		return
	}
	key := expr.data.ident.scope_id
	if c.facts.find_var(value, key) > 0 {
		return
	}
	// NOTE: port: the host's `find_type` answers for fns too (its scope objects *are* `types.FnType`)
	if c.facts.find_object(value, key).found() {
		return
	}
	if c.facts.is_module_ident(value, key) {
		return
	}
	report_key := c.facts.intern('${int(expr.pos.input_id)}:${expr.pos.index}:${value}'@(c.allocator))
	if report_key in c.checker_state.undefined_idents {
		return
	}
	c.checker_state.undefined_idents[report_key] = true
	code_ast.errors << w.make_error(.cat, 'undefined identifier `${value}`',
		pos: expr.pos
	)
}

// fit_infix_literals fits infix `expr` of untyped integer literal (right) into (right) integer type.
fn (c &Cat) fit_infix_literals(code_ast &ast.Ast, expr ast.Expr) {
	k := expr.data.infix.operator.kind
	if !(k == .eq || k == .ne || k == .gt || k == .lt || k == .ge || k == .le || k == .plus || k == .dash || k == .star || k == .slash || k == .mod || k == .amp || k == .pipe || k == .xor) {
		return
	}
	left_lit := code_ast.is_untyped_int_literal(expr.data.infix.left)
	if left_lit == code_ast.is_untyped_int_literal(expr.data.infix.right) {
		return
	}
	lit_id := expr.data.infix.left
	other_id := expr.data.infix.right
	if !left_lit {
		lit_id = expr.data.infix.right
		other_id = expr.data.infix.left
	}
	scope_id := c.expr_scope_id(code_ast, other_id) or { return }
	t := c.infer.infer_type_from_expr(code_ast, scope_id, other_id) or { return }
	resolved := c.facts.resolve_type(t, scope_id, ptr: false, alias: true)
	if c.types_reg.is_ref(resolved) {
		// pointer arithmetic
		return
	}
	rec := c.types_reg.get(resolved)
	if rec.kind != .primitive {
		return
	}
	prim := rec.data.prim.prim
	if !types.prim_is_integer(prim) || types.prim_is_untyped(prim) {
		return
	}
	c.check_literal_overflow(code_ast, lit_id, resolved)
	c.fit_literals_to_target(code_ast, lit_id, resolved)
}

// check_unresolved_dyn_members checks for `.$(<expr>)` left after `$for`.
fn (c &Cat) check_unresolved_dyn_members(code_ast &ast.Ast) {
	if c.facts.stats.comptime.dyn_member_expr == u16(0) {
		return
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .member && expr.data.ident.dyn_ident != ast.c_nothing {
			c.check_member_expr(code_ast, expr)
		}
	}
}

fn (c &Cat) check_member_expr(code_ast &ast.Ast, expr ast.Expr) {
	if expr.data.ident.dyn_ident != ast.c_nothing {
		code_ast.errors << w.make_error(.cat, 'dynamic member access `.\$(<expr>)` could not be resolved at compile time',
			pos:     expr.pos
			details: w.Details{
				text: '`.\$(<expr>)` is only supported inside `\$for`'
			}
		)
		return
	}
	left := code_ast.expr(expr.data.ident.left)
	ungrouped := left
	for ungrouped.kind == .group {
		ungrouped = code_ast.expr(ungrouped.data.group.left)
	}
	if ungrouped.kind == .prefix && ungrouped.data.prefix.operator.kind == .amp {
		amp_right := code_ast.expr(ungrouped.data.prefix.right)
		if amp_right.kind == .struct_init {
			code_ast.errors << w.make_error(.cat, 'Heap allocated types `&Type` requires an identifier operand',
				pos:     ungrouped.pos.extend(amp_right.pos)
				details: w.Details{
					text: 'Use an intermediate variable instead: `x :: &Type{w: 42}; x.w`'
				}
			)
		}
	}
	if left.kind == .index {
		indexed := code_ast.expr(left.data.index.left)
		if indexed.kind == .ident {
			key := expr.data.ident.scope_id
			var_tid := c.facts.find_var(indexed.data.ident.value, key)
			if var_tid > 0 {
				resolved := c.facts.resolve_type(var_tid, key, ptr: false)
				if c.types_reg.is_ref(resolved) {
					inner := c.types_reg.unwrap_alias(c.types_reg.with_refs(resolved, 0))
					inner_kind := c.types_reg.kind_of(inner)
					if inner_kind != .struct_type && inner_kind != .union_type {
						// Allows methods for pointer types (e.g. `raw[i].str()`)
						byte_type := c.types_reg.add_primitive(.u8)
						has_method := false
						scope_id := c.facts.scope_id_of(byte_type, key)
						if scope_id != '' {
							r := c.facts.find_in_scope(expr.data.ident.value, scope_id)
							if r.found() {
								has_method = c.facts.object_at(r.si, r.oi).kind == .fn_obj
							}
						}
						if !has_method {
							code_ast.errors << w.make_error(.cat, 'member access on pointer index is not supported; `${indexed.data.ident.value}[i]` returns a byte, not a struct',
								pos: expr.pos
							)
						}
					}
				}
			}
		}
	}
	c.check_enum_field_access(code_ast, expr)
}

// check_call_result_member checks that the call of `<call>.<ident>` `expr` returns a value.
fn (c &Cat) check_call_result_member(code_ast &ast.Ast, expr ast.Expr) {
	call := code_ast.expr(expr.data.ident.left)
	if call.kind != .call {
		return
	}
	fn_type := c.resolve_call_fn_type(code_ast, call) or { return }
	if c.types_reg.get(fn_type).data.fnt.return_type != types.c_tid_nothing {
		return
	}
	key := c.facts.intern('${int(expr.pos.input_id)}:${expr.pos.index}'@(c.allocator))
	if key in c.checker_state.reported_operands {
		return
	}
	c.checker_state.reported_operands[key] = true
	code_ast.errors << w.make_error(.cat, 'can not access `${expr.data.ident.value}` since `${c.facts.call_expr_fn_name(code_ast, call)}` does not return a value'@error,
		pos: expr.pos
	)
}

fn (c &Cat) check_fn_params_count(code_ast &ast.Ast, fe ast.Expr) {
	user_params := if code_ast.fn_data(fe).is_method {
		code_ast.fn_data(fe).params.len - 1
	} else {
		code_ast.fn_data(fe).params.len
	}
	if user_params <= w.c_max_fn_parameters {
		return
	}
	code_ast.errors << w.make_error(.cat, 'function `${code_ast.fn_data(fe).value}` declares ${user_params} parameters. Maximum is ${w.c_max_fn_parameters}',
		pos:     fe.pos
		details: w.Details{
			text: 'group related parameters into a struct and pass that instead'
		}
	)
}

// check_fn_ref_container_params checks that no parameter is declared `&[]T` or `&#[K]V`.
// NOTE: *declared* type is tested so aliases of arrays/maps (`&Bb` where `alias Bb = []u8`) is allowed.
fn (c &Cat) check_fn_ref_container_params(code_ast &ast.Ast, fe ast.Expr) {
	first := if code_ast.fn_data(fe).is_method { 1 } else { 0 }
	for i := first; i < code_ast.fn_data(fe).params.len; i++ {
		param := code_ast.fn_data(fe).params[i]
		rec := c.types_reg.get(param.tid)
		if rec.refs == 0 {
			continue
		}
		if rec.kind == .array {
			code_ast.errors << w.make_error(.cat, 'parameter `${param.ident}` cannot be `&[]Type`. Arrays are always passed by reference, use `[]Type` instead',
				pos: param.pos
			)
		} else if rec.kind == .map_type {
			code_ast.errors << w.make_error(.cat, 'parameter `${param.ident}` cannot be `&#[K]V`. Maps are always passed by reference, use `#[K]V` instead',
				pos: param.pos
			)
		}
	}
}

fn (c &Cat) check_decl_shadowing(code_ast &ast.Ast, st ast.Stmt, val ast.Expr) {
	// Function/method declarations are registered as types, not vars; skip.
	if val.kind == .fn_expr {
		return
	}
	parent := facts.parent_scope_id(st.data.decl.scope_id)
	if parent == '' {
		return
	}
	// NOTE: `lexical_has` is cheaper than `find_var`...
	if c.checker_state.lexical_has(st.data.decl.ident) {
		r := c.facts.find_object(st.data.decl.ident, parent)
		if r.found() && c.facts.object_at(r.si, r.oi).kind == .var_obj {
			code_ast.errors << w.make_error(.cat, 'shadowing of existing identifier `${st.data.decl.ident}`${c.declared_at(code_ast, st.data.decl.ident, c.facts.scopes[r.si].name, st.pos)} is not allowed',
				pos: st.pos
			)
			return
		}
	}
	tr := c.facts.find_object(st.data.decl.ident, parent)
	if tr.found() && c.facts.object_at(tr.si, tr.oi).kind != .var_obj
		&& !c.is_type_member_scope(c.facts.scopes[tr.si].name) {
		code_ast.errors << w.make_error(.cat, 'shadowing of existing type `${st.data.decl.ident}`${c.declared_at(code_ast, st.data.decl.ident, c.facts.scopes[tr.si].name, st.pos)} is not allowed',
			pos: st.pos
		)
	}
}

// check_loop_var_shadowing checks that the `for .. in` loop variable `ident` of `st` does not shadow an existing variable.
fn (c &Cat) check_loop_var_shadowing(code_ast &ast.Ast, st ast.Stmt, ident string) {
	if ident == '' || ident == w.c_ignore_ident || !c.checker_state.lexical_has(ident) {
		return
	}
	body := code_ast.stmt(st.data.for.stmt_body)
	if body.kind != .block {
		return
	}
	scope := facts.parent_scope_id(body.data.block.scope_id)
	if scope == '' {
		return
	}
	r := c.facts.find_object(ident, scope)
	if r.found() && c.facts.object_at(r.si, r.oi).kind == .var_obj {
		code_ast.errors << w.make_error(.cat, 'shadowing of existing identifier `${ident}`${c.declared_at(code_ast, ident, c.facts.scopes[r.si].name, st.pos)} is not allowed',
			pos: st.pos
		)
	}
}

// declared_at returns a ` (declared in <file>:<line>:<col>)` `string` for the declaration of `ident` in `scope`, or an empty `string`.
// It is helpful extra information for users to know for e.g. a shadowed ident or when `$load` and `$code` has merged declarations into the AST.
// `skip` is the position of the declaration being checked/reported.
// NOTE: declared_at is relatively expensive so only use for, for example, enriching error messages
fn (c &Cat) declared_at(code_ast &ast.Ast, ident string, scope_id string, skip w.Pos) string {
	for _, st in code_ast.stmts {
		if st.kind != .decl {
			continue
		}
		if st.data.decl.ident != ident || (scope_id != '' && st.data.decl.scope_id != scope_id) {
			continue
		}
		if st.pos.input_id == skip.input_id && st.pos.index == skip.index {
			continue
		}
		input := c.facts.get_input(st.pos.input_id) or { return '' }
		name := if input.type == .file {
			input.source.all_after_last('/', c.allocator)
		} else {
			'<memory>'
		}

		return c.facts.intern(' (declared in `${name}:${st.pos.line}:${st.pos.col}`)'@(c.allocator))
	}
	return ''
}

// is_type_member_scope returns `true` if `scope` is a struct or union's scope.
fn (c &Cat) is_type_member_scope(scope_name string) bool {
	if scope_name == '' {
		return false
	}
	parent := facts.parent_scope_id(scope_name)
	if parent == '' {
		return false
	}
	name := w.str_view(scope_name, int(parent.len) + 1, int(scope_name.len))
	tid := c.facts.find_type(name, parent)
	if tid <= 0 {
		return false
	}
	resolved := c.facts.resolve_type(tid, parent, ptr: false, alias: true)
	kind := c.types_reg.kind_of(resolved)
	return kind == .struct_type || kind == .union_type
}

// check_assign_lvalue checks that the left side of an assignment is a target that can be assigned to.
fn (c &Cat) check_assign_lvalue(code_ast &ast.Ast, e ast.Expr) {
	left := code_ast.expr(e.data.infix.left)
	match left.kind {
		.ident {}
		.member {}
		.index {}
		.context_expr {}
		.prefix {
			// `*<expr> = ...` (assign to a dereferenced pointer)
			if left.data.prefix.operator.kind != .star {
				code_ast.errors << w.make_error(.cat, 'left side of `=` can not be assigned to',
					pos: e.pos
				)
			}
		}
		else {
			code_ast.errors << w.make_error(.cat, 'left side of `=` can not be assigned to',
				pos: e.pos
			)
		}
	}
}

// check_assign_to_const checks if the assignment is not done to a constant like: `x :: 1; x = 2`.
fn (c &Cat) check_assign_to_const(code_ast &ast.Ast, e ast.Expr) {
	left := code_ast.expr(e.data.infix.left)
	if left.kind == .ident {
		if !c.is_const_var(code_ast, left.data.ident.value, left.data.ident.scope_id) {
			return
		}
		code_ast.errors << w.make_error(.cat, 'cannot assign to constant `${left.data.ident.value}` (declared with `::`)',
			pos: e.pos
		)
		return
	}
	if left.kind == .prefix && left.data.prefix.operator.kind == .star {
		inner := code_ast.expr(left.data.prefix.right)
		if inner.kind == .ident {
			if !c.is_const_var(code_ast, inner.data.ident.value, inner.data.ident.scope_id) {
				return
			}
			code_ast.errors << w.make_error(.cat, 'cannot write through `*${inner.data.ident.value}`: `${inner.data.ident.value}` is a constant pointer (declared with `::`)',
				pos: e.pos
			)
		}
	}
}

// is_const_var returns `true` if `ident` resolves to a `::` declared variable that is not a
// `$foreign` binding.
fn (c &Cat) is_const_var(code_ast &ast.Ast, ident string, scope_id string) bool {
	r := c.facts.find_object(ident, scope_id)
	if !r.found() {
		return false
	}
	obj := c.facts.object_at(r.si, r.oi)
	return obj.kind == .var_obj && obj.hints.has(.const) && obj.foreign.type == 0
}

// scalar_conversion_hint returns a hint for converting scalar `actual` to `expected`, `none`
// when either is not a scalar.
fn (c &Cat) scalar_conversion_hint(actual types.TypeId, expected types.TypeId) ?string {
	act := c.types_reg.get(c.types_reg.unwrap_alias(actual))
	exp := c.types_reg.get(c.types_reg.unwrap_alias(expected))
	if act.refs > 0 || act.kind != .primitive || exp.refs > 0 || exp.kind != .primitive {
		return none
	}
	if act.data.prim.prim == .bool || exp.data.prim.prim == .bool {
		return '`bool` does not convert to, or from, any other type'
	}
	return c.facts.intern('use an explicit `${c.types_reg.ident(expected)}(...)` cast'@(c.allocator))
}

// arg_type_converts returns `true` if `actual` implicitly converts to `expected`.
fn (c &Cat) arg_type_converts(actual types.TypeId, expected types.TypeId, key string) bool {
	act := c.arg_base_type(actual, key)
	exp := c.arg_base_type(expected, key)
	if !c.arg_type_is_checkable(act) || !c.arg_type_is_checkable(exp) {
		return true
	}
	if c.arg_types_match(act, exp, key) || c.types_reg.can_be_assigned_to(act, exp)
		|| c.types_reg.can_be_promoted_to(act, exp) {
		return true
	}
	act_refs := c.types_reg.refs(act)
	exp_refs := c.types_reg.refs(exp)
	if act_refs > 0 && exp_refs > 0 {
		if c.types_reg.is_voidptr(act) || c.types_reg.is_voidptr(exp) {
			return true
		}
		if act_refs != exp_refs {
			return false
		}
		act_base := c.types_reg.with_refs(act, 0)
		exp_base := c.types_reg.with_refs(exp, 0)
		if c.types_reg.is_c_byte(act_base) && c.types_reg.is_c_byte(exp_base) {
			return true
		}
		// `&[]T` and `&#[K]V` passed to the builtin `&array` and `&map`
		exp_rec := c.types_reg.get(exp_base)
		if exp_rec.kind == .struct_type {
			act_kind := c.types_reg.kind_of(act_base)
			return (exp_rec.data.st.ident == w.c_builtin_array_ident && act_kind == .array) || (exp_rec.data.st.ident == w.c_builtin_map_ident && act_kind == .map_type)
		}
		return false
	}
	act_rec := c.types_reg.get(act)
	exp_rec := c.types_reg.get(exp)
	if act_rec.kind == .fixed_array && exp_rec.kind == .array {
		return c.arg_types_match(act_rec.data.fa.value_type, exp_rec.data.wrap.value_type, key)
	}
	return false
}

fn (c &Cat) arg_base_type(tid types.TypeId, key string) types.TypeId {
	base := c.infer.map_concrete(tid, key)
	for c.types_reg.kind_of(base) == .alias_type {
		alias_refs := c.types_reg.refs(base)
		target := c.infer.map_concrete(c.types_reg.get(base).data.al.value_type, key)
		base = c.types_reg.with_refs(target, c.types_reg.refs(target) + alias_refs)
	}
	return base
}

// arg_types_match returns `true` if `a` and `b` are of same type *after* unwrapping aliases.
fn (c &Cat) arg_types_match(a types.TypeId, b types.TypeId, key string) bool {
	at := c.arg_base_type(a, key)
	bt := c.arg_base_type(b, key)
	ar := c.types_reg.get(at)
	br := c.types_reg.get(bt)
	if ar.refs != br.refs {
		return false
	}
	match ar.kind {
		.array {
			return br.kind == .array && c.arg_types_match(ar.data.wrap.value_type, br.data.wrap.value_type, key)
		}
		.fixed_array {
			return br.kind == .fixed_array && ar.data.fa.len == br.data.fa.len && c.arg_types_match(ar.data.fa.value_type, br.data.fa.value_type, key)
		}
		.map_type {
			return br.kind == .map_type && c.arg_types_match(ar.data.mp.key_type, br.data.mp.key_type, key) && c.arg_types_match(ar.data.mp.value_type, br.data.mp.value_type, key)
		}
		.fn_type {
			if br.kind != .fn_type || ar.data.fnt.params.len != br.data.fnt.params.len {
				return false
			}
			for i, ap in ar.data.fnt.params {
				if !c.arg_types_match(ap.tid, br.data.fnt.params[i].tid, key) {
					return false
				}
			}
			return c.arg_types_match(c.fn_return_or_void(ar.data.fnt.return_type), c.fn_return_or_void(br.data.fnt.return_type), key)
		}
		else {
			return c.types_reg.can_be_assigned_to(at, bt)
		}
	}
}

// fn_return_or_void returns `tid`, or `void` for a fn with no return type.
fn (c &Cat) fn_return_or_void(tid types.TypeId) types.TypeId {
	if tid == types.c_tid_nothing {
		return c.types_reg.tid_void()
	}
	return tid
}

@[inline]
fn (c &Cat) arg_type_is_checkable(tid types.TypeId) bool {
	return !c.types_reg.is_unresolved(tid) && !c.cat_tid_has_poly(tid) && !c.types_reg.has_deferred(tid, types.HasDeferredConfig{})
}

fn (c &Cat) arg_conversion_hint(actual types.TypeId, expected types.TypeId, key string) ?string {
	act := c.arg_base_type(actual, key)
	exp := c.arg_base_type(expected, key)
	if c.types_reg.refs(act) == 0 && c.types_reg.refs(exp) == 1
		&& c.arg_types_match(act, c.types_reg.with_refs(exp, 0), key) {
		return 'pass a reference with `&`'
	}
	exp_rec := c.types_reg.get(exp)
	if exp_rec.kind == .enum_type && exp_rec.refs == 0 {
		if p := c.types_reg.scalar_prim(act) {
			if types.prim_is_integer_kind(p) {
				return c.facts.intern('use an explicit `${exp_rec.data.en.ident}(...)` cast'@(c.allocator))
			}
		}
	}
	return none
}

fn (c &Cat) string_conversion_hint(actual types.TypeId, expected types.TypeId, key string) ?string {
	exp := c.types_reg.get(c.types_reg.unwrap_alias(c.infer.map_concrete(expected, key)))
	act_tid := c.types_reg.unwrap_alias(c.infer.map_concrete(actual, key))
	act := c.types_reg.get(act_tid)
	if exp.kind != .string_type || exp.refs > 0 || act.refs > 0 {
		return none
	}
	match act.kind {
		.struct_type {
			if c.types_reg.ident(act_tid) == w.c_builtin_ierror_ident {
				return 'use `.msg()` for the error message'
			}
			return 'use `.str()` for a string conversion'
		}
		.primitive, .union_type, .enum_type, .array, .fixed_array, .map_type {
			return 'use `.str()` for a string conversion'
		}
		else {
			return none
		}
	}
}

// check_array_push_value_type checks that `arr << <expr>` pushes a value of the array's
// element type (the host's `cat/checker.v check_array_push_value_type`, called from its array
// push desugar). Returns `true` if it reported an error.
fn (c &Cat) check_array_push_value_type(code_ast &ast.Ast, value ast.ExprId, elem_type types.TypeId, scope_id string, pos w.Pos) bool {
	actual_raw := c.infer.infer_type_from_expr(code_ast, scope_id, value) or { return false }
	// an alias is kept, like the host's `infer_type` result (`rune(<expr>)` is an alias)
	actual := c.facts.resolve_type(actual_raw, scope_id, ptr: false)
	arec := c.types_reg.get(c.types_reg.with_refs(actual, 0))
	if arec.kind == .deferred || arec.kind == .tref {
		return false
	}
	if c.types_reg.can_be_assigned_to(actual, elem_type) || c.types_reg.can_be_promoted_to(actual, elem_type) {
		return false
	}
	res_actual := c.facts.resolve_type(actual, scope_id, ptr: false, alias: true, nested: true)
	res_elem := c.facts.resolve_type(elem_type, scope_id, ptr: false, alias: true, nested: true)
	if c.types_reg.can_be_assigned_to(res_actual, res_elem) || c.types_reg.can_be_promoted_to(res_actual, res_elem) {
		return false
	}
	if hint := c.scalar_conversion_hint(actual, elem_type) {
		c.error_type(code_ast, 'cannot push a value of type `${c.types_reg.ident(actual)}` to an array of `${c.types_reg.ident(elem_type)}`, ${hint}'@error,
			pos: pos
		)
		return true
	}
	c.error_type(code_ast, 'cannot push a value of type `${c.types_reg.ident(actual)}` to an array of `${c.types_reg.ident(elem_type)}`'@error,
		pos: pos
	)
	return true
}

// check_infix_array_push resolves an `arr << v` push's element type and checks the pushed value.
// The host does this inline in its `<<` desugar (`cat/rewrite.v`): an `ident` left resolves the
// element from facts (`array_elem_type`), an `index`/`member` left infers it.
fn (c &Cat) check_infix_array_push(code_ast &ast.Ast, e ast.Expr) {
	left := code_ast.expr(e.data.infix.left)
	if left.kind == .ident {
		scope_id := left.data.ident.scope_id
		if elem_type := c.array_elem_type(left.data.ident.value, scope_id) {
			c.check_array_push_value_type(code_ast, e.data.infix.right, elem_type, scope_id, e.pos)
		}
		return
	}
	if left.kind == .index || left.kind == .member {
		scope_id := c.expr_scope_id(code_ast, e.data.infix.left) or { w.c_global_ident }
		lt := c.infer.infer_type_from_expr(code_ast, scope_id, e.data.infix.left) or { return }
		resolved := c.facts.resolve_type(lt, scope_id, ptr: false, alias: true)
		rrec := c.types_reg.get(resolved)
		if rrec.kind != .array || rrec.refs != 0 {
			return
		}
		vt := rrec.data.wrap.value_type
		erec := c.types_reg.get(c.types_reg.with_refs(vt, 0))
		if erec.kind == .deferred || erec.kind == .tref || c.cat_tid_has_poly(vt) {
			return
		}
		c.check_array_push_value_type(code_ast, e.data.infix.right, vt, scope_id, e.pos)
	}
}

// check_array_index_assign checks that `arr[i] = <expr>` has a type assignable to the array's element type.
fn (c &Cat) check_array_index_assign(code_ast &ast.Ast, e ast.Expr) {
	left := code_ast.expr(e.data.infix.left)
	if left.kind != .index {
		return
	}
	target := code_ast.expr(left.data.index.left)
	if target.kind != .ident {
		return
	}
	scope_id := target.data.ident.scope_id
	vt := c.facts.find_var(target.data.ident.value, scope_id)
	if vt <= 0 {
		return
	}
	base := c.facts.resolve_type(vt, scope_id, ptr: false, alias: true)
	brec := c.types_reg.get(base)
	if brec.kind != .array || brec.refs != 0 {
		return
	}
	expected := brec.data.wrap.value_type
	erec := c.types_reg.get(c.types_reg.with_refs(expected, 0))
	if erec.kind == .deferred || erec.kind == .tref || c.cat_tid_has_poly(expected) {
		return
	}
	actual_raw := c.infer.infer_type_from_expr(code_ast, scope_id, e.data.infix.right) or { return }
	actual := c.facts.resolve_type(actual_raw, scope_id, ptr: false, alias: true)
	arec := c.types_reg.get(c.types_reg.with_refs(actual, 0))
	if arec.kind == .deferred || arec.kind == .tref {
		return
	}
	if c.types_reg.can_be_assigned_to(actual, expected) || c.types_reg.can_be_promoted_to(actual, expected) {
		return
	}
	code_ast.errors << w.make_error(.cat, 'cannot assign value of type `${c.types_reg.ident(actual)}` to array element of type `${c.types_reg.ident(expected)}`',
		pos: e.pos
	)
}

// check_method_field_shadowing checks if a method has the same name as a field on the receiver.
fn (c &Cat) check_method_field_shadowing(code_ast &ast.Ast, st ast.Stmt, fe ast.Expr) {
	recv_tid := c.facts.resolve_type(code_ast.fn_data(fe).params[0].tid, st.data.decl.scope_id, ptr: false, alias: true)
	base := c.types_reg.with_refs(recv_tid, 0)
	rec := c.types_reg.get(base)
	shadows := if rec.kind == .struct_type || rec.kind == .union_type {
		c.type_rec_has_field(rec, st.data.decl.ident)
	} else if rec.kind == .string_type {
		st.data.decl.ident == w.c_string_str_field || st.data.decl.ident == w.c_string_len_field
	} else {
		false
	}
	if shadows {
		recv_ident := c.types_reg.ident(base)
		code_ast.errors << w.make_error(.cat, 'method `${st.data.decl.ident}` shadows the `${recv_ident}.${st.data.decl.ident}` field, shadowing a field with a method is not allowed',
			pos: st.pos
		)
	}
}

// type_rec_has_field returns `true` if struct/union record `rec` has a field named `ident`.
fn (c &Cat) type_rec_has_field(rec types.TypeRec, ident string) bool {
	for _, field in rec.data.st.fields {
		if field.ident == ident {
			return true
		}
	}
	return false
}

// check_declared_int_expr checks that a const int expression fit its declaration type.
// An unknown type hint defaults the target to `int`, like the host.
fn (c &Cat) check_declared_int_expr(code_ast &ast.Ast, st ast.Stmt) {
	if st.data.decl.value == ast.c_nothing {
		return
	}
	val := code_ast.expr(st.data.decl.value)
	if val.kind == .comptime_expr && val.data.ct.ct_ident == .run {
		return // a `$run` folds through its own machinery
	}
	target := types.Prim.int
	if !c.types_reg.is_unknown(st.data.decl.type_hint_tid) {
		if c.cat_tid_has_poly(st.data.decl.type_hint_tid) {
			return
		}
		rec := c.types_reg.get(c.types_reg.unwrap_alias(st.data.decl.type_hint_tid))
		if rec.kind != .primitive || !types.prim_is_integer(rec.data.prim.prim) {
			return
		}
		target = rec.data.prim.prim
	}
	const_value := c.eval_const_int(code_ast, st.data.decl.value) or { return }
	// Signed, so unsigned type read same bits unsigned `x :u64: 1 << 63` is `9223372036854775808`, not the negative `i64`
	unsigned := target == .u8 || target == .u16 || target == .u32 || target == .u64 || target == .usize || target == .char
	signed := const_value
	magnitude := if const_value < 0 { u64(-const_value) } else { u64(const_value) }
	negative := const_value < 0 && !unsigned
	if unsigned && const_value < 0 {
		magnitude = u64(const_value)
	}
	if types.prim_integer_fits(target, signed, magnitude, negative) {
		value_expr := code_ast.expr(st.data.decl.value)
		if target == .int || (const_value < 0 && !unsigned) || value_expr.kind == .basic_lit {
			return
		}
		code_ast.set_expr(st.data.decl.value, ast.Expr{
			kind: .basic_lit
			pos:  value_expr.pos
			data: ast.ExprData{
				lit: ast.BasicLitData{
					lit_kind: .integer
					value:    if unsigned { '${magnitude}'@(code_ast.allocator) } else { '${const_value}'@(code_ast.allocator) }
				}
			}
		})
		return
	}
	value_expr := code_ast.expr(st.data.decl.value)
	pos := value_expr.pos
	reported_key := c.facts.intern('${int(pos.input_id)}:${pos.index}'@(c.allocator))
	if reported_key in c.checker_state.reported_overflows {
		return
	}
	c.checker_state.reported_overflows[reported_key] = true
	lit_value := c.integer_literal_string(code_ast, value_expr) or {
		c.facts.intern('${const_value}'@(c.allocator))
	}

	// CAT temp (`__arr_init_<n>`)
	c.error_type(code_ast, 'constant `${lit_value}` overflows `${types.prim_name(target)}`'@error,
		pos:     pos
		details: w.Details{
			text: if st.data.decl.ident.starts_with('__') {
				'Use a value that fits `${types.prim_name(target)}`'@error
			} else {
				'Use a type hint, e.g. `${st.data.decl.ident} :i64: ...` or cast the value'@error
			}
		}
	)
}

fn (c &Cat) check_enum_match_exhaustiveness(code_ast &ast.Ast, e ast.Expr, enum_tid types.TypeId) {
	// Collect all covered variant idents from match cases.
	covered := #[string]bool{@allocator: c.allocator}
	fields := []string{@allocator: c.allocator}
	defer {
		covered.free()
		fields.free()
	}
	c.match_case_field_idents(code_ast, e.data.if.cond, fields)
	for _, el in e.data.if.elseif {
		c.match_case_field_idents(code_ast, el.cond, fields)
	}
	for _, field in fields {
		covered[field] = true
	}

	// Find missing variants.
	rec := c.types_reg.get(enum_tid)
	missing := []string{@allocator: c.allocator}
	for _, f in rec.data.en.enum_fields {
		if f.ident !in covered {
			missing << c.facts.intern('.${f.ident}'@(c.allocator))
		}
	}
	if missing.len > 0 {
		joined := missing.join('`, `', c.allocator)
		c.error_type(code_ast, '`match` statement must be exhaustive; missing variants: `${joined}`'@error,
			pos: e.pos
		)
	}
	missing.free()
}

// check_match checks that an else-less `match` is exhaustive (the host's `cat/checker.v
// check_match`). An enum subject must cover every variant; any other resolved subject must
// have an `else`. NOTE: unlike the host, an *unresolved* subject is skipped, not errored - the
// port's CAT-time `infer` is not complete enough to fall through to the else-branch error safely.
fn (c &Cat) check_match(code_ast &ast.Ast, e ast.Expr) {
	if e.data.if.match_expr == ast.c_nothing || e.data.if.else_id != ast.c_nothing {
		return
	}
	match_expr := code_ast.expr(e.data.if.match_expr)
	subject_scope := if match_expr.kind == .ident {
		match_expr.data.ident.scope_id
	} else {
		w.c_global_ident
	}
	t := c.infer.infer_type_from_expr(code_ast, subject_scope, e.data.if.match_expr) or {
		return
	}
	resolved := c.facts.resolve_type(t, subject_scope, ptr: false, alias: true)
	rec := c.types_reg.get(resolved)
	if rec.kind == .enum_type && rec.refs == 0 {
		c.check_enum_match_exhaustiveness(code_ast, e, resolved)
		return
	}
	if rec.kind == .deferred || rec.kind == .tref || c.types_reg.is_unknown(resolved) {
		return
	}
	c.error_type(code_ast, '`match` statement must be exhaustive; add an `else` branch'@error,
		pos: e.pos
	)
}

fn (c &Cat) is_string_operand(code_ast &ast.Ast, scope_id string, expr_id ast.ExprId) bool {
	t := c.infer.infer_type_from_expr(code_ast, scope_id, expr_id) or { return false }
	resolved := c.facts.resolve_type(t, scope_id, ptr: false, alias: true)
	rec := c.types_reg.get(resolved)
	if rec.refs > 0 {
		return false
	}
	base := c.types_reg.unwrap_alias(resolved)
	return c.types_reg.kind_of(base) == .string_type
}

// check_fixed_array_push checks for disallowed `fa << x` on a fixed-size array.
fn (c &Cat) check_fixed_array_push(code_ast &ast.Ast, e ast.Expr) {
	if e.data.infix.operator.kind != .left_shift {
		return
	}
	scope_id := c.expr_scope_id(code_ast, e.data.infix.left) or { w.c_global_ident }
	t := c.infer.infer_type_from_expr(code_ast, scope_id, e.data.infix.left) or { return }
	resolved := c.facts.resolve_type(t, scope_id, ptr: false, alias: true)
	if c.types_reg.get(resolved).refs > 0 || c.types_reg.kind_of(c.types_reg.unwrap_alias(resolved)) != .fixed_array {
		return
	}
	c.error_type(code_ast, 'cannot `<<` (push) to fixed-size array of type `${c.types_reg.ident(resolved)}`'@error,
		pos: e.pos
	)
}

// check_string_concat checks for disallowed `'mon' + 'key'` (string interpolation should be
// used instead) - the host's `cat/checker.v check_string_concat`.
fn (c &Cat) check_string_concat(code_ast &ast.Ast, e ast.Expr) {
	if e.data.infix.operator.kind != .plus {
		return
	}
	scope_id := c.expr_scope_id(code_ast, e.data.infix.left) or {
		c.expr_scope_id(code_ast, e.data.infix.right) or { w.c_global_ident }
	}

	// A `string` on *either* side of the infix operator is concatenation (`'a' + 1` or `'a' + 'b'`)
	if !c.is_string_operand(code_ast, scope_id, e.data.infix.left)
		&& !c.is_string_operand(code_ast, scope_id, e.data.infix.right) {
		return
	}
	d := '$' // W captures a literal `${` as interpolation, so inject the `$` via a value
	c.error_type(code_ast, 'string concatenation with `+` is not allowed. Use string interpolation instead via `"${d}{x}${d}{y}"`'@error,
		pos: e.pos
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
	unchecked
}

// cmp_group returns the `CmpGroup` of `id`.
fn (c &Cat) cmp_group(id types.TypeId) CmpGroup {
	rec := c.types_reg.get(id)
	if rec.kind == .nil_type {
		return .nil_ptr
	}
	if rec.refs > 0 {
		return .pointer
	}
	u := c.types_reg.get(c.types_reg.unwrap_alias(id))
	return match u.kind {
		.primitive {
			if u.data.prim.prim == .bool || u.data.prim.prim == .untyped_bool {
				CmpGroup.boolean
			} else if u.data.prim.prim == .unknown {
				CmpGroup.unchecked
			} else {
				CmpGroup.number
			}
		}
		.rune_type { CmpGroup.number }
		.string_type { CmpGroup.str }
		.enum_type { CmpGroup.enumeration }
		.fn_type { CmpGroup.function }
		.struct_type, .union_type, .array, .fixed_array, .map_type { CmpGroup.aggregate }
		else { CmpGroup.unchecked }
	}
}

// cmp_groups_match returns `true` if operands of group `a` and `b` compare to each other.
fn cmp_groups_match(a CmpGroup, b CmpGroup) bool {
	if a == b {
		return true
	}
	if a == .nil_ptr {
		return b == .pointer || b == .function
	}
	if b == .nil_ptr {
		return a == .pointer || a == .function
	}
	return false
}

// is_untyped_float returns `true` if `id` is an untyped float constant.
@[inline]
fn (c &Cat) is_untyped_float(id types.TypeId) bool {
	rec := c.types_reg.get(id)
	return rec.kind == .primitive && rec.data.prim.prim == .untyped_float
}

// check_compare_types checks that the operands of a comparison compare to each other.
fn (c &Cat) check_compare_types(code_ast &ast.Ast, e ast.Expr) {
	if !e.data.infix.operator.kind.is_cmp_operator() {
		return
	}
	left_id := e.data.infix.left
	right_id := e.data.infix.right
	scope_id := c.expr_scope_id(code_ast, left_id) or {
		c.expr_scope_id(code_ast, right_id) or { w.c_global_ident }
	}
	lt := c.infer.infer_type_from_expr(code_ast, scope_id, left_id) or { return }
	rt := c.infer.infer_type_from_expr(code_ast, scope_id, right_id) or { return }
	left := c.facts.resolve_type(lt, scope_id, ptr: false, alias: true)
	right := c.facts.resolve_type(rt, scope_id, ptr: false, alias: true)
	if c.types_reg.is_unresolved(left) || c.types_reg.is_unresolved(right) {
		return
	}
	lg := c.cmp_group(left)
	rg := c.cmp_group(right)
	if lg == .unchecked || rg == .unchecked || lg == .aggregate {
		return
	}
	op := e.data.infix.operator.lexeme
	mismatch := !cmp_groups_match(lg, rg)
	if !mismatch && lg == .enumeration {
		lf := c.types_reg.fqi(c.types_reg.unwrap_alias(left)) or { '' }
		rf := c.types_reg.fqi(c.types_reg.unwrap_alias(right)) or { '' }
		mismatch = lf != rf
	}
	if !mismatch && lg == .pointer && rg == .pointer && !c.types_reg.is_voidptr(left) && !c.types_reg.is_voidptr(right) {
		mismatch = c.types_reg.ident(left) != c.types_reg.ident(right)
	}
	msg := ''
	details := ''
	if mismatch {
		msg = '`${c.types_reg.ident(left)}` does not compare to `${c.types_reg.ident(right)}`'@error
		details = 'both operands of `${op}` must be of the same type'@error
	} else if lg == .boolean && op != '==' && op != '!=' {
		msg = '`${op}` is not defined for `bool`'@error
	} else if lg == .number && c.is_untyped_float(left) != c.is_untyped_float(right) {
		lit_id := if c.is_untyped_float(left) { left_id } else { right_id }
		other := if c.is_untyped_float(left) { right } else { left }
		other_rec := c.types_reg.get(other)
		if other_rec.kind != .primitive || !types.prim_is_integer(other_rec.data.prim.prim) {
			return
		}
		lit := code_ast.expr(lit_id)
		if lit.kind != .basic_lit {
			return
		}
		value := lit.data.lit.value
		if value.f64() == f64(i64(value.f64())) {
			return
		}
		msg = 'float constant `${value}` does not compare to `${c.types_reg.ident(other)}`'@error
		details = 'an integer only compares to integer constants'@error
	} else {
		return
	}
	key := c.facts.intern('${int(e.pos.input_id)}:${e.pos.index}'@(c.allocator))
	if key in c.checker_state.reported_compares {
		return
	}
	c.checker_state.reported_compares[key] = true
	c.error_type(code_ast, msg,
		pos:     e.pos
		details: w.Details{
			text: details
		}
	)
}

// check_enum_field_accesses checks every member access of `code_ast` with `check_enum_field_access`.
fn (c &Cat) check_enum_field_accesses(code_ast &ast.Ast) {
	n := code_ast.exprs.len
	for i := 1; i < n; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .member {
			c.check_enum_field_access(code_ast, expr)
		}
	}
}

// check_enum_field_access errors when member `e` accesses a field on an enum type and that
// field is not declared on the enum.
// Handles `EnumName.field` and `module.EnumName.field` via the port's `resolve_enum_member_access`.
fn (c &Cat) check_enum_field_access(code_ast &ast.Ast, e ast.Expr) {
	access := c.infer.resolve_enum_member_access(code_ast, e, e.data.ident.scope_id) or {
		return
	}
	if !c.types_reg.has_field(access.enum_tid, e.data.ident.value) {
		c.error_type(code_ast, 'enum `${access.label}` has no field `.${e.data.ident.value}`'@error,
			pos: e.pos
		)
	}
}

// check_value_is_not_void checks that `id` is not a void function call (`fn f()`, `fn f() !`, `fn f() ?`).
fn (c &Cat) check_value_is_not_void(code_ast &ast.Ast, id ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	e := code_ast.expr(id)
	if e.kind != .call {
		return
	}
	if e.data.call.is_spawn {
		// `spawn f()` is a `thread` value, also if `f` returns no value
		return
	}
	fn_type := c.resolve_call_fn_type(code_ast, e) or { return }
	ret := c.types_reg.get(fn_type).data.fnt.return_type
	if ret != 0 {
		scope_id := e.data.call.scope_id
		resolved := c.facts.resolve_type(ret, scope_id, ptr: false, alias: true)
		rrec := c.types_reg.get(resolved)
		value_type := if rrec.kind == .result || rrec.kind == .option {
			c.facts.resolve_type(rrec.data.wrap.value_type, scope_id, ptr: false, alias: true)
		} else {
			resolved
		}
		if !c.types_reg.is_void(value_type) {
			return
		}
	}
	callee := code_ast.expr(e.data.call.left)
	name := if callee.kind == .ident || callee.kind == .member { callee.data.ident.value } else { 'the call' }
	code_ast.errors << w.make_error(.cat, '`${name}()` returns no value and can not be used as a value', pos: e.pos)
}

fn (c &Cat) check_decl_stmt(code_ast &ast.Ast, st ast.Stmt) {
	val := code_ast.expr(st.data.decl.value)
	c.check_value_is_not_void(code_ast, st.data.decl.value)
	// Disallow shadowing builtin types.
	// A variable with the same name as primitive or builting type (`u8`, `f64`, `array`, `string`, ...) is disallowed.
	is_method := if val.kind == .fn_expr { code_ast.fn_data(val).is_method } else { false }
	// allow module fn named as builtin types (e.g. `rand.int()`)
	is_module_fn := val.kind == .fn_expr && code_ast.kind == .module
	if !is_method && !is_module_fn && w.is_builtin_type_ident(st.data.decl.ident) {
		code_ast.errors << w.make_error(.cat, 'shadowing of built-in types like `${st.data.decl.ident}` is not allowed',
			pos: st.pos
		)
	} else if !is_method && val.kind == .fn_expr && st.data.decl.ident == w.c_builtin_error_ident
		&& !c.is_input_from_builtin(int(st.pos.input_id)) {
		code_ast.errors << w.make_error(.cat, 'shadowing of the builtin `${st.data.decl.ident}(...)` is not allowed',
			pos:     st.pos
			details: w.Details{
				text: 'methods can be named `${st.data.decl.ident}`, functions should be renamed'
			}
		)
	}
	if val.kind == .fn_expr && code_ast.fn_data(val).is_method && code_ast.fn_data(val).params.len > 0 {
		c.check_method_field_shadowing(code_ast, st, val)
	}
	c.check_decl_shadowing(code_ast, st, val)
	c.check_redeclaration(code_ast, st, val)
	c.check_decl_case(code_ast, st)
	if val.kind == .fn_expr {
		if !code_ast.fn_data(val).is_method {
			c.checker_state.lexical_add(st.data.decl.ident)
		}
		c.check_expr(code_ast, st.data.decl.value)
	} else {
		c.check_expr(code_ast, st.data.decl.value)
		c.checker_state.lexical_add(st.data.decl.ident)
	}

	decl_key := st.data.decl.scope_id
	decl_var_tid := c.facts.find_var(st.data.decl.ident, decl_key)
	if decl_var_tid > 0 {
		c.fit_literals_to_target(code_ast, st.data.decl.value, c.facts.resolve_type(decl_var_tid, decl_key, ptr: false))
	}
	c.check_decl_hint_type(code_ast, st)
	match val.kind {
		.comptime_expr {
			if val.data.ct.ct_ident != .run {
				// any unresolved non-run CompTimeExpr in a decl value should not reach here
				// `.run` cases (both valid `::` and invalid `:=`) are handled by comptime
				code_ast.errors << w.make_error(.cat, 'CompTimeExpr should be resolved by now',
					pos: st.pos.extend(val.pos)
				)
			}
		}
		.fn_expr {
			// FnExpr body already traversed by `check_expr` above.
		}
		.nil_lit {
			type_unknown := if decl_var_tid > 0 { c.types_reg.is_unknown(decl_var_tid) } else { true }
			if type_unknown {
				// `var :(:/=) nil`
				if st.data.decl.hints.has(.const) {
					code_ast.errors << w.make_error(.cat, 'declaring a variable `nil` without a type is not allowed. Use `var :&<type>: nil` instead',
						pos: st.pos.extend(val.pos)
					)
				} else {
					code_ast.errors << w.make_error(.cat, 'declaring a variable `nil` without a type is not allowed. Use `var :&<type>= nil` instead',
						pos: st.pos.extend(val.pos)
					)
				}
			}
		}
		else {}
	}
}

fn (c &Cat) check_if_expr_branches(code_ast &ast.Ast, e ast.Expr) {
	c.check_branch_ends_with_expr(code_ast, e.data.if.body, e.pos)
	for _, el in e.data.if.elseif {
		c.check_branch_ends_with_expr(code_ast, el.body, el.pos)
	}
	if e.data.if.else_id != ast.c_nothing {
		c.check_branch_ends_with_expr(code_ast, e.data.if.else_id, e.pos)
	}
	if block_ends_with_expr_stmt(code_ast, e.data.if.body) {
		return
	}
	for _, el in e.data.if.elseif {
		if block_ends_with_expr_stmt(code_ast, el.body) {
			return
		}
	}
	if block_ends_with_expr_stmt(code_ast, e.data.if.else_id) {
		return
	}
	code_ast.errors << w.make_error(.cat, '`if` expression must have at least one branch that produces a value',
		pos: e.pos
	)
}

// block_ends_with_expr_stmt returns `true` if `stmt_id` is a BlockStmt and ends with an expression statement.
fn block_ends_with_expr_stmt(code_ast &ast.Ast, stmt_id ast.StmtId) bool {
	if stmt_id == ast.c_nothing {
		return false
	}
	body := code_ast.stmt(stmt_id)
	if body.kind == .block && body.data.block.body.len > 0 {
		last := body.data.block.body[body.data.block.body.len - 1]
		return code_ast.stmt(last).kind == .expr_stmt
	}
	return false
}

fn (c &Cat) check_branch_ends_with_expr(code_ast &ast.Ast, body_id ast.StmtId, pos w.Pos) {
	body := code_ast.stmt(body_id)
	if body.kind == .block {
		if body.data.block.body.len == 0 {
			code_ast.errors << w.make_error(.cat, '`if` expression branch must not be empty',
				pos: pos
			)
			return
		}
		last_id := body.data.block.body[body.data.block.body.len - 1]
		last := code_ast.stmt(last_id)
		if last.kind != .expr_stmt && !stmt_is_terminating(code_ast, last) {
			code_ast.errors << w.make_error(.cat, '`if` expression branch must end with an expression that produces a value',
				pos: pos
			)
		}
	}
}

// stmt_is_terminating returns `true` if `stmt` is a `return`, `break`, `continue` or a block ending with one of `return`, `break` or `continue`.
fn stmt_is_terminating(code_ast &ast.Ast, st ast.Stmt) bool {
	if st.kind == .return_stmt || st.kind == .break_stmt || st.kind == .continue_stmt {
		return true
	}
	if st.kind == .block {
		if st.data.block.body.len > 0 {
			last_id := st.data.block.body[st.data.block.body.len - 1]
			return stmt_is_terminating(code_ast, code_ast.stmt(last_id))
		}
	}
	return false
}

// check_union_or_struct_init checks a `<Type>{...}` literal (`in_heap_init` is `true` for `&<Type>{...}`).
fn (c &Cat) check_union_or_struct_init(code_ast &ast.Ast, e ast.Expr, in_heap_init bool) {
	c.check_init_at_fields(code_ast, e, in_heap_init)
	c.check_union_or_struct_init_fields(code_ast, e)
	c.fit_init_field_literals(code_ast, e)
	c.check_init_field_literals(code_ast, e)
	c.check_init_field_aggregate_values(code_ast, e)
	for _, kv in e.data.struct_ini.kvs {
		c.check_value_is_not_void(code_ast, kv.value)
	}
	for _, kv in e.data.struct_ini.kvs {
		if code_ast.expr(kv.key).kind == .ident {
			c.checker_state.touch_expr(kv.key)
		} else {
			c.check_expr(code_ast, kv.key)
		}
		c.check_expr(code_ast, kv.value)
	}
}

fn (c &Cat) check_init_at_fields(code_ast &ast.Ast, e ast.Expr, in_heap_init bool) {
	if e.data.struct_ini.value == w.c_builtin_context_ident {
		// `context.@allocator` on the builtin `context`
		return
	}
	for _, kv in e.data.struct_ini.kvs {
		key := code_ast.expr(kv.key)
		if key.kind != .ident {
			continue
		}
		ident := key.data.ident.value
		if !ident.starts_with('@') {
			continue
		}
		if ident != w.c_at_allocator_key {
			code_ast.errors << w.make_error(.cat, 'unknown `${ident}:` init field, only `${w.c_at_allocator_key}:` is supported',
				pos: key.pos
			)
		} else if !in_heap_init {
			code_ast.errors << w.make_error(.cat, '`${w.c_at_allocator_key}:` is only valid in a heap init `&${e.data.struct_ini.value}{...}`',
				pos: key.pos
			)
		}
	}
}

// init_type_ref returns the scope object of an init's type ident, or "not found".
fn (c &Cat) init_type_ref(e ast.Expr) facts.ObjRef {
	origin := e.data.struct_ini.origin_scope_id
	r := c.facts.find_object(e.data.struct_ini.value, origin)
	if !r.found() || c.facts.object_at(r.si, r.oi).kind != .type_obj {
		return facts.ObjRef{}
	}
	return r
}

// check_union_or_struct_init_fields checks that every field supplied in a `<Type>{...}` literal exists on the target struct or union.
fn (c &Cat) check_union_or_struct_init_fields(code_ast &ast.Ast, e ast.Expr) {
	r := c.init_type_ref(e)
	if !r.found() {
		if code_ast.kind == .module {
			// TODO: builtin types like `string`, ... is declared in the program's scopes merged *after* this, resulting in an "unknown type" here...
			return
		}
		code_ast.errors << w.make_error(.cat, 'unknown type `${e.data.struct_ini.value}` in struct/union literal'@error,
			pos: e.pos
		)
		return
	}
	tid := c.facts.object_at(r.si, r.oi).tid
	if tid <= 0 {
		return
	}
	resolved := c.facts.resolve_type(tid, c.facts.scopes[r.si].name, ptr: false, alias: true)
	rec := c.types_reg.get(resolved)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return
	}
	for _, kv in e.data.struct_ini.kvs {
		key := code_ast.expr(kv.key)
		if key.kind != .ident {
			continue
		}
		ident := key.data.ident.value
		if ident.starts_with('@') {
			// `@` prefixed (e.g. `@allocator:`) checked in `check_init_at_fields`
			continue
		}
		if ident == w.c_spread_init_key {
			// `...<expr>` spread entries are expanded (and checked) in `fill_union_or_struct_init_defaults`
			continue
		}
		if !c.type_rec_has_field(rec, ident) {
			literal_kind := if rec.kind == .union_type { 'union' } else { 'struct' }
			code_ast.errors << w.make_error(.cat, 'unknown field `${ident}` in ${literal_kind} literal of type `${e.data.struct_ini.value}`',
				pos: key.pos
			)
		}
	}
}

// unwrap_amp_chain follows a chain of `&` PrefixExprs and returns the innermost expression.
fn (c &Cat) unwrap_amp_chain(code_ast &ast.Ast, expr_id ast.ExprId) ast.Expr {
	e := code_ast.expr(expr_id)
	if e.kind == .prefix {
		if e.data.prefix.operator.kind == .amp {
			return c.unwrap_amp_chain(code_ast, e.data.prefix.right)
		}
	}
	return e
}

// check_declared_literals checks all literals are the type the init or decl says they are.
// See also: `check_unnecessary_cast`
// See also: `check_literal_overflow`
fn (c &Cat) check_declared_literals(code_ast &ast.Ast) {
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .array_init {
			hint := c.array_init_elem_hint(code_ast, expr)
			for j, entry in expr.data.array_ini.exprs {
				if j == 0 && hint.first_states_type {
					continue
				}
				c.check_declared_literal(code_ast, entry, hint.tid)
			}
			c.check_declared_literal(code_ast, expr.data.array_ini.init_id, hint.tid)
		} else if expr.kind == .map_init {
			kv_hint := ast.map_init_kv_hint(code_ast, expr)
			for j, kv in expr.data.map_ini.kvs {
				// first pair determines key/value types
				if j == 0 {
					continue
				}
				c.check_declared_literal(code_ast, kv.key, kv_hint.key)
				c.check_declared_literal(code_ast, kv.value, kv_hint.value)
			}
		}
	}
	for i := 1; i < code_ast.stmts.len; i++ {
		st := code_ast.stmts[i]
		// `x :<type>: ..` / `x :<type>= ..` states the type of its value
		if st.kind == .decl {
			// NOTE: port: every CAT desugar temp (`__` prefix) has a type hint, the host's array init temps are skipped
			if !st.data.decl.ident.starts_with(c_tmp_arr_init_prefix) && !st.data.decl.ident.starts_with('__') {
				c.check_declared_literal(code_ast, st.data.decl.value, st.data.decl.type_hint_tid)
			}
			c.check_declared_int_expr(code_ast, st)
		}
	}
}

fn (c &Cat) check_declared_literal(code_ast &ast.Ast, id ast.ExprId, hint types.TypeId) {
	c.check_unnecessary_cast(code_ast, id, hint)
	c.check_literal_overflow(code_ast, id, hint)
}

// check_unnecessary_cast appends a `.cat` error to AST `errors` if the cast `id` if `hint` a (declaration) `hint` is already provided.
// NOTE: one `wlang fmt` would remove...
fn (c &Cat) check_unnecessary_cast(code_ast &ast.Ast, id ast.ExprId, hint types.TypeId) {
	operand := ast.redundant_cast_operand(code_ast, c.types_reg, id, hint) or { return }
	cast := code_ast.expr(id)
	if c.literal_overflows(code_ast, operand, cast.data.group.tid) {
		// let `check_literal_overflow` error on it
		return
	}
	key := c.facts.intern('${int(cast.pos.input_id)}:${cast.pos.index}'@(c.allocator))
	if key in c.checker_state.reported_casts {
		return
	}
	c.checker_state.reported_casts[key] = true
	code_ast.errors << w.make_error(.cat, 'unnecessary `${c.types_reg.ident(cast.data.group.tid)}` cast, run `wlang fmt` to remove it',
		pos: cast.pos
	)
}

// literal_overflows returns `true` if `id` is out of bounds for `t` type range, `false` otherwise.
fn (c &Cat) literal_overflows(code_ast &ast.Ast, id ast.ExprId, t types.TypeId) bool {
	if id == ast.c_nothing || t <= 0 {
		return false
	}
	target := c.types_reg.native_scalar_prim(t) or { return false }
	if !types.prim_is_integer(target) {
		return false
	}
	lit_value := c.integer_literal_string(code_ast, code_ast.expr(id)) or { return false }
	pi := w.parse_integer_literal(lit_value, c.allocator) or { return false }
	return !types.prim_integer_fits(target, pi.signed, pi.magnitude, pi.negative)
}

// check_module_shadowing checks that no declared identifier shadows a module name.
fn (c &Cat) check_module_shadowing(code_ast &ast.Ast) {
	own := code_ast.module_ident()
	imports := #[string][]int{@allocator: c.allocator}
	defer {
		for _, ids in imports {
			ids.free()
		}
		imports.free()
	}
	for i := 1; i < code_ast.stmts.len; i++ {
		stmt := code_ast.stmts[i]
		if stmt.kind == .import_stmt {
			alias_name := stmt.data.import.alias_name
			if alias_name !in imports {
				imports[alias_name] = []int{@allocator: c.allocator}
			}
			ids := imports[alias_name]
			if !int_arr_has(ids, int(stmt.pos.input_id)) {
				ids << int(stmt.pos.input_id)
			}
			imports[alias_name] = ids
		}
	}
	if own == '' && imports.len == 0 {
		return
	}
	for i := 1; i < code_ast.stmts.len; i++ {
		st := code_ast.stmts[i]
		match st.kind {
			.decl {
				val := code_ast.expr(st.data.decl.value)
				if val.kind == .fn_expr && code_ast.fn_data(val).is_method {
					continue
				}
				what := if val.kind == .fn_expr { 'function' } else { 'variable' }
				c.check_module_ident_shadowing(code_ast, st.data.decl.ident, st.pos, what, own, imports)
			}
			.struct_decl {
				what := if code_ast.struct_decl_data(st).is_union { 'union' } else { 'struct' }
				c.check_module_ident_shadowing(code_ast, code_ast.struct_decl_data(st).ident, st.pos, what, own, imports)
			}
			.enum_decl {
				c.check_module_ident_shadowing(code_ast, code_ast.enum_decl_data(st).ident, st.pos, 'enum', own, imports)
			}
			.alias_decl {
				c.check_module_ident_shadowing(code_ast, st.data.alias_decl.ident, st.pos, 'alias', own, imports)
			}
			.for_stmt {
				c.check_module_ident_shadowing(code_ast, st.data.for.ident, st.pos, 'loop variable', own, imports)
				c.check_module_ident_shadowing(code_ast, st.data.for.key_ident, st.pos, 'loop variable', own, imports)
			}
			else {}
		}
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		e := code_ast.exprs[i]
		if e.kind == .fn_expr {
			for j, param in code_ast.fn_data(e).params {
				what := if code_ast.fn_data(e).is_method && j == 0 { 'receiver' } else { 'parameter' }
				c.check_module_ident_shadowing(code_ast, param.ident, param.pos, what, own, imports)
			}
		}
	}
}

// check_module_ident_shadowing checks that `ident` is not the name of the module it is declared in.
fn (c &Cat) check_module_ident_shadowing(code_ast &ast.Ast, ident string, pos w.Pos, what string, own string, imports #[string][]int) {
	if ident == '' || ident == w.c_ignore_ident || ident.starts_with('__') {
		return
	}
	if ident == own {
		code_ast.errors << w.make_error(.cat, 'shadowing of module `${ident}` is not allowed',
			pos:     pos
			details: w.Details{
				text: '${w.article(what)} ${what} and the module it is declared in can not share the same name `${ident}`, rename the ${what}'@error
			}
		)
		return
	}
	if ident !in imports || !int_arr_has(imports[ident], int(pos.input_id)) {
		return
	}
	code_ast.errors << w.make_error(.cat, 'shadowing of imported module `${ident}` is not allowed',
		pos:     pos
		details: w.Details{
			text: '${w.article(what)} ${what} and an imported module can not share the same name `${ident}`, rename the ${what}'@error
		}
	)
}

// check_same_named_type checks that `actual` also *declares* as `expected`.
fn (c &Cat) check_same_named_type(code_ast &ast.Ast, actual types.TypeId, expected types.TypeId, key string, pos w.Pos) {
	exp_fqi := c.types_reg.fqi(c.infer.map_concrete(expected, key)) or { return }
	act_fqi := c.types_reg.fqi(c.infer.map_concrete(actual, key)) or { return }
	if act_fqi != exp_fqi {
		reported_key := c.facts.intern('${int(pos.input_id)}:${pos.index}'@(c.allocator))
		if reported_key in c.checker_state.reported_same_named {
			return
		}
		c.checker_state.reported_same_named[reported_key] = true
		code_ast.errors << w.make_error(.cat, '`${act_fqi}` is not `${exp_fqi}`',
			pos:     pos
			details: w.Details{
				text: 'both types are named `${c.types_reg.ident(expected)}` but they are declared in different modules'@error
			}
		)
	}
}

// check_decl_hint_type checks `x :<type>: <expr>`.
fn (c &Cat) check_decl_hint_type(code_ast &ast.Ast, st ast.Stmt) {
	if st.data.decl.value == ast.c_nothing || c.types_reg.is_unknown(st.data.decl.type_hint_tid)
		|| st.data.decl.foreign_lib != '' {
		return
	}
	decl_key := st.data.decl.scope_id
	expected := c.facts.resolve_type(st.data.decl.type_hint_tid, decl_key, ptr: false)
	actual := c.infer.infer_type_from_expr(code_ast, decl_key, st.data.decl.value) or { return }
	if c.types_reg.can_be_assigned_to(actual, expected) || c.types_reg.can_be_promoted_to(actual, expected) {
		c.check_same_named_type(code_ast, actual, expected, decl_key, code_ast.expr(st.data.decl.value).pos)
		return
	}
	if hint := c.scalar_conversion_hint(actual, expected) {
		c.error_type(code_ast, 'cannot use a value of type `${c.types_reg.ident(actual)}` to declare `${st.data.decl.ident}` of type `${c.types_reg.ident(expected)}`, ${hint}'@error,
			pos: code_ast.expr(st.data.decl.value).pos
		)
		return
	}
	// `a :Foo= Bar{}`
	act := c.infer.map_concrete(actual, decl_key)
	exp := c.infer.map_concrete(expected, decl_key)
	act_kind := c.types_reg.get(act).kind
	exp_kind := c.types_reg.get(exp).kind
	if (act_kind == .struct_type || act_kind == .union_type) && (exp_kind == .struct_type || exp_kind == .union_type) {
		act_fqi := c.types_reg.fqi(act) or { return }
		exp_fqi := c.types_reg.fqi(exp) or { return }
		if act_fqi != exp_fqi || c.types_reg.refs(act) != c.types_reg.refs(exp) {
			c.error_type(code_ast, 'cannot use a value of type `${c.source_type_ident(act)}` to declare `${st.data.decl.ident}` of type `${c.source_type_ident(exp)}`'@error,
				pos: code_ast.expr(st.data.decl.value).pos
			)
		}
		return
	}
	// `a :int= 'x'`, `b :Foo= 1`
	if c.types_reg.is_untyped(actual) && (exp_kind == .primitive || exp_kind == .rune_type) {
		return
	}
	if !c.types_reg.is_value_type(act, containers: false) || !c.types_reg.is_value_type(exp, containers: false)
		|| c.types_reg.can_be_assigned_to(act, exp) || c.types_reg.can_be_promoted_to(act, exp) {
		return
	}
	msg := 'cannot use a value of type `${c.source_type_ident(act)}` to declare `${st.data.decl.ident}` of type `${c.source_type_ident(exp)}`'@temp
	if hint := c.string_conversion_hint(act, exp, decl_key) {
		msg = '${msg}, ${hint}'@temp
	}
	c.error_type(code_ast, msg.clone(context.error_allocator), pos: code_ast.expr(st.data.decl.value).pos)
}

// source_type_ident returns the ident of `tid` as written in source code.
fn (c &Cat) source_type_ident(tid types.TypeId) string {
	refs := '&'.repeat(c.types_reg.refs(tid), context.temp_allocator)
	base := c.types_reg.with_refs(tid, 0)
	base_ident := c.types_reg.ident(base)
	inst := c.decls.poly_instances[c.types_reg.bare_ident(base)] or { return '${refs}${base_ident}'@temp }
	parts := []string{cap: inst.args.len, @allocator: context.temp_allocator}
	for _, arg in inst.args {
		parts << c.source_type_ident(arg)
	}
	args := parts.join(', ', context.temp_allocator)
	if c.is_chan_type(base) && inst.args.len == 1 {
		return '${refs}chan ${args}'@temp
	}
	return '${refs}${inst.template_ident}.<${args}>'@temp
}

// check_container_decl_hint checks the literal of `x :[]T= [...]` and `x :#[K]V= #{...}` against the type hint.
fn (c &Cat) check_container_decl_hint(code_ast &ast.Ast, st ast.Stmt) {
	value := code_ast.expr(st.data.decl.value)
	if value.kind != .array_init && value.kind != .map_init {
		return
	}
	key := st.data.decl.scope_id
	expected := c.facts.resolve_type(c.infer.resolve_type(st.data.decl.type_hint_tid, key), key, alias: true, nested: true)
	exp_kind := c.types_reg.kind_of(expected)
	if c.types_reg.refs(expected) > 0 || (exp_kind != .array && exp_kind != .map_type) {
		return
	}
	inferred := c.infer.infer_type_from_expr(code_ast, key, st.data.decl.value) or { return }
	literal := c.facts.resolve_type(c.infer.resolve_type(inferred, key), key, alias: true, nested: true)
	if c.types_reg.has_deferred(literal) || c.untyped_fits(literal, expected, key) {
		return
	}
	c.error_type(code_ast, 'cannot use a value of type `${c.source_type_ident(c.types_reg.default_type(literal))}` to declare `${st.data.decl.ident}` of type `${c.source_type_ident(expected)}`'@error,
		pos: value.pos
	)
}

// check_assign_types checks that the right side of an assignment fit the target's type.
fn (c &Cat) check_assign_types(code_ast &ast.Ast, expr ast.Expr) {
	if expr.data.infix.left == ast.c_nothing || expr.data.infix.right == ast.c_nothing {
		return
	}
	left := code_ast.expr(expr.data.infix.left)
	if left.kind == .index {
		// NOTE: `arr[i] = <expr>` is checked by `check_array_index_assign` *before* desugaring...
		return
	}
	c.check_value_is_not_void(code_ast, expr.data.infix.right)
	expected := c.infer_type(code_ast, expr.data.infix.left) or { return }
	c.fit_literals_to_target(code_ast, expr.data.infix.right, expected)
	actual := c.infer_type(code_ast, expr.data.infix.right) or { return }
	if c.types_reg.can_be_assigned_to(actual, expected) || c.types_reg.can_be_promoted_to(actual, expected) {
		c.check_same_named_type(code_ast, actual, expected, code_ast.scope_id, code_ast.expr(expr.data.infix.right).pos)
		return
	}
	hint := c.scalar_conversion_hint(actual, expected) or { return }
	c.error_type(code_ast, 'cannot assign value of type `${c.types_reg.ident(actual)}` to a target of type `${c.types_reg.ident(expected)}`, ${hint}'@error,
		pos: code_ast.expr(expr.data.infix.right).pos
	)
}

// match_case_field_idents adds the enum-variant idents a match case `cond_id` covers to
// `idents`. A case is `subject == .variant`, and several values per case are joined with `||`.
fn (c &Cat) match_case_field_idents(code_ast &ast.Ast, cond_id ast.ExprId, idents []string) {
	cond := code_ast.expr(cond_id)
	if cond.kind == .infix {
		if cond.data.infix.operator.kind == .or {
			c.match_case_field_idents(code_ast, cond.data.infix.left, idents)
			c.match_case_field_idents(code_ast, cond.data.infix.right, idents)
			return
		}
		right := code_ast.expr(cond.data.infix.right)
		if right.kind == .member || right.kind == .enum_value {
			idents << right.data.ident.value
		}
	}
}

// init_field_type returns the resolved (declared) type of the field `kv` names in `expr`.
fn (c &Cat) init_field_type(code_ast &ast.Ast, expr ast.Expr, kv ast.KeyValue) ?types.TypeId {
	key_expr := code_ast.expr(kv.key)
	if key_expr.kind != .ident {
		return none
	}
	field_ident := key_expr.data.ident.value
	scope_key := expr.data.struct_ini.origin_scope_id
	t := c.facts.find_type(expr.data.struct_ini.value, scope_key)
	if t <= 0 {
		return none
	}
	resolved := c.facts.resolve_type(t, scope_key, ptr: false, alias: true)
	rec := c.types_reg.get(resolved)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return none
	}
	if !c.type_rec_has_field(rec, field_ident) {
		return none
	}
	return c.facts.resolve_type(c.types_reg.field_type(resolved, field_ident), scope_key, ptr: false)
}

// check_init_field_literals checks if any `<Type>{...}` field value literals are out of range for the field's type.
fn (c &Cat) check_init_field_literals(code_ast &ast.Ast, expr ast.Expr) {
	for _, kv in expr.data.struct_ini.kvs {
		field_type := c.init_field_type(code_ast, expr, kv) or { continue }
		c.check_literal_overflow(code_ast, kv.value, field_type)
	}
}

// check_init_field_aggregate_values checks for any `<Type>{<field>: <T>{...}}` aggregate value assigned to a field that contains a scalar.
fn (c &Cat) check_init_field_aggregate_values(code_ast &ast.Ast, expr ast.Expr) {
	scope_key := expr.data.struct_ini.origin_scope_id
	for _, kv in expr.data.struct_ini.kvs {
		value := code_ast.expr(kv.value)
		if value.kind != .struct_init {
			continue
		}
		field_type := c.init_field_type(code_ast, expr, kv) or { continue }
		resolved := c.facts.resolve_type(field_type, scope_key, ptr: false, alias: true)
		rkind := c.types_reg.kind_of(resolved)
		if c.types_reg.refs(resolved) > 0 || rkind == .struct_type || rkind == .union_type || c.types_reg.is_unknown(resolved)
			|| c.bake_has_poly_arg_ref(code_ast, resolved) {
			// NOTE: unknown (module?) `.<...>` instance
			continue
		}
		field_ident := code_ast.expr(kv.key).data.ident.value
		value_ident := value.data.struct_ini.value
		c.error_type(code_ast, 'cannot assign a `${value_ident}` value to field `${field_ident}` of type `${c.types_reg.ident(resolved)}`'@error,
			pos: value.pos
		)
	}
}

// check_callee_callable checks that `expr` can be called.
fn (c &Cat) check_callee_callable(code_ast &ast.Ast, expr ast.Expr) {
	callee := code_ast.expr(expr.data.call.left)
	if callee.kind != .ident {
		return
	}
	key := expr.data.call.scope_id
	// NOTE: only a `types.Var`, a `types.Type` callee is a `<Type>(<expr>)` cast
	r := c.facts.find_object(callee.data.ident.value, key)
	if !r.found() {
		return
	}
	obj := c.facts.object_at(r.si, r.oi)
	if obj.kind != .var_obj {
		return
	}
	resolved := c.facts.resolve_type(obj.tid, key, ptr: false, alias: true)
	if !c.types_reg.is_value_type(resolved) {
		return
	}
	c.error_type(code_ast, 'cannot call `${callee.data.ident.value}`, it is a `${c.types_reg.ident(resolved)}` value, not a function'@error,
		pos: callee.pos
	)
}

// check_call_arity checks call arguments
fn (c &Cat) check_call_arity(code_ast &ast.Ast, expr ast.Expr, fn_type types.TypeId) {
	key := expr.data.call.scope_id
	params := c.types_reg.get(fn_type).data.fnt.params
	min := params.len
	unlimited := false
	for _, p in params {
		if p.is_variadic {
			unlimited = true
			break
		}
	}
	if unlimited {
		min--
	}
	if params.len > 0 && c.is_optional_trailing_param(code_ast, params[params.len - 1].tid, key) {
		min--
	}
	max := params.len
	got := expr.data.call.exprs.len
	if got >= min && (unlimited || got <= max) {
		return
	}
	// the receiver in `args[0]` is not, as such, a user written argument...
	callee := code_ast.expr(expr.data.call.left)
	recv := 0
	if expr.data.call.is_receiver_injected {
		recv = 1
	}
	name := if callee.kind == .ident || callee.kind == .member { callee.data.ident.value } else { 'fn' }
	expects := '${min - recv}'@(c.allocator)
	if unlimited {
		expects = 'at least ${min - recv}'@(c.allocator)
	} else if max != min {
		expects = '${min - recv} to ${max - recv}'@(c.allocator)
	}
	c.error_type(code_ast, '`${name}` expects ${expects} argument(s), got ${got - recv}'@error,
		pos: expr.pos
	)
}

// check_call_arg_literals appends a `.cat` error for call arguments that is a literal out of range for the parameter's type.
fn (c &Cat) check_call_arg_literals(code_ast &ast.Ast, expr ast.Expr, fn_type types.TypeId) {
	scope_key := expr.data.call.scope_id
	params := c.types_reg.get(fn_type).data.fnt.params
	for i, arg_id in expr.data.call.exprs {
		arg_idx := i
		if arg_idx >= params.len {
			break
		}
		c.check_literal_overflow(code_ast, arg_id, c.facts.resolve_type(params[arg_idx].tid, scope_key, ptr: false))
	}
}

// check_call_arg_types checks that scalar types of `expr` call arguments can promote to the parameter's type.
fn (c &Cat) check_call_arg_types(code_ast &ast.Ast, expr ast.Expr, fn_type types.TypeId) {
	scope_key := expr.data.call.scope_id
	if c.skip_call_arg_types(code_ast, expr, scope_key) {
		return
	}
	params := c.types_reg.get(fn_type).data.fnt.params
	arg_idx := 0
	if expr.data.call.is_receiver_injected {
		// the receiver in `args[0]` is not, as such, a user written argument...
		arg_idx = 1
	}
	for arg_idx < expr.data.call.exprs.len && arg_idx < params.len {
		param := params[arg_idx]
		if param.is_variadic {
			c.check_variadic_arg_types(code_ast, expr.data.call.exprs[arg_idx], param, scope_key)
			break
		}
		arg_id := expr.data.call.exprs[arg_idx]
		arg_idx++
		if arg_id == ast.c_nothing {
			continue
		}
		expected := c.facts.resolve_type(param.tid, scope_key, ptr: false)
		c.check_arg_type(code_ast, arg_id, expected, param.ident, scope_key)
	}
}

fn (c &Cat) skip_call_arg_types(code_ast &ast.Ast, expr ast.Expr, key string) bool {
	callee := code_ast.expr(expr.data.call.left)
	if callee.kind != .member {
		return false
	}
	left_id := callee.data.ident.left
	left := code_ast.expr(left_id)
	if left.kind == .ident && c.facts.is_module_ident(left.data.ident.value, left.data.ident.scope_id) {
		return false
	}
	left_type := c.infer.infer_type_from_expr(code_ast, key, left_id) or { return !expr.data.call.is_receiver_injected }
	kind := c.types_reg.kind_of(c.arg_base_type(left_type, key))
	if kind == .array || kind == .map_type {
		// the CAT rewrites the arguments of builtin `array`/`map` methods
		return true
	}
	args := expr.data.call.exprs
	if expr.data.call.is_receiver_injected || (args.len > 0 && args[0] == left_id) {
		return false
	}
	return !c.infer.is_fn_ptr_field(left_type, callee.data.ident.value, key)
}

// check_variadic_arg_types checks all elements of generated fixed array for `param`.
fn (c &Cat) check_variadic_arg_types(code_ast &ast.Ast, arg_id ast.ExprId, param types.ParamRec, scope_key string) {
	if arg_id == ast.c_nothing {
		return
	}
	bound := code_ast.expr(arg_id)
	if bound.kind != .array_init {
		return
	}
	prec := c.types_reg.get(param.tid)
	elem_type := if prec.kind == .array {
		prec.data.wrap.value_type
	} else if prec.kind == .fixed_array {
		prec.data.fa.value_type
	} else {
		param.tid
	}
	expected := c.facts.resolve_type(elem_type, scope_key, ptr: false)
	for _, elem_id in bound.data.array_ini.exprs {
		c.check_arg_type(code_ast, elem_id, expected, param.ident, scope_key)
	}
}

// check_arg_type checks `arg_id`'s type can be promoted to `expected`.
fn (c &Cat) check_arg_type(code_ast &ast.Ast, arg_id ast.ExprId, expected types.TypeId, param_ident string, scope_key string) {
	if arg_id == ast.c_nothing {
		return
	}
	c.check_value_is_not_void(code_ast, arg_id)
	arg := code_ast.expr(arg_id)
	actual := if arg.kind == .basic_lit && arg.data.lit.lit_kind == .cstring {
		c.types_reg.with_refs(c.types_reg.add_primitive(.char), 1)
	} else {
		c.infer.infer_type_from_expr(code_ast, scope_key, arg_id) or { return }
	}
	if c.types_reg.can_be_assigned_to(actual, expected) || c.types_reg.can_be_promoted_to(actual, expected) {
		c.check_same_named_type(code_ast, actual, expected, scope_key, arg.pos)
		return
	}
	if c.arg_type_converts(actual, expected, scope_key) {
		return
	}
	hint := c.scalar_conversion_hint(actual, expected) or {
		c.string_conversion_hint(actual, expected, scope_key) or {
			c.arg_conversion_hint(actual, expected, scope_key) or { '' }
		}
	}
	if hint == '' {
		c.error_type(code_ast, 'cannot use `${c.types_reg.ident(actual)}` as `${c.types_reg.ident(expected)}` for parameter `${param_ident}`'@error,
			pos: arg.pos
		)
		return
	}
	c.error_type(code_ast, 'cannot use `${c.types_reg.ident(actual)}` as `${c.types_reg.ident(expected)}` for parameter `${param_ident}`, ${hint}'@error,
		pos: arg.pos
	)
}

// check_foreign_type_sizes checks that a `@[foreign]` C type with no declared `@[size]` is used where W does not need size information.
fn (c &Cat) check_foreign_type_sizes(code_ast &ast.Ast) {
	if c.env.backend == .c {
		// C backend use C's `sizeof`
		return
	}
	for i := 1; i < code_ast.stmts.len; i++ {
		st := code_ast.stmts[i]
		match st.kind {
			.struct_decl {
				if code_ast.struct_decl_data(st).attributes.has(w.c_attr_foreign) {
					continue
				}
				key := code_ast.struct_decl_data(st).scope_id
				for _, field in code_ast.struct_decl_data(st).struct_fields {
					c.check_foreign_size_use(code_ast, field.tid, key, 'field `${field.ident}` of `${code_ast.struct_decl_data(st).ident}`'@error, field.pos)
				}
			}
			.decl {
				value := code_ast.expr(st.data.decl.value)
				if value.kind == .fn_expr {
					key := st.data.decl.scope_id
					for _, param in code_ast.fn_data(value).params {
						c.check_foreign_size_use(code_ast, param.tid, key, 'parameter `${param.ident}` of `${st.data.decl.ident}`'@error, param.pos)
					}
					if code_ast.fn_data(value).return_tid > 0 {
						c.check_foreign_size_use(code_ast, code_ast.fn_data(value).return_tid, key, 'return type of `${st.data.decl.ident}`'@error, value.pos)
					}
				}
			}
			else {}
		}
	}
	key := code_ast.scope_id
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr.kind == .array_init {
			c.check_foreign_size_use(code_ast, expr.data.array_ini.tid, key, 'array element type', expr.pos)
		} else if expr.kind == .map_init {
			c.check_foreign_size_use(code_ast, expr.data.map_ini.value_tid, key, 'map value type', expr.pos)
		}
	}
}

fn (c &Cat) check_foreign_size_use(code_ast &ast.Ast, t types.TypeId, key string, what string, pos w.Pos) {
	ident := c.foreign_type_without_size(code_ast, t, key) or { return }
	c.error_type(code_ast, '${what} needs the C size of `${ident}`. `@[${w.c_attr_foreign}]` has no `size` defined'@error,
		pos:     pos
		details: w.Details{
			text: 'declare with `@[${w.c_attr_foreign}: <lib>; ${w.c_attr_size}: <bytes>]`, or use a reference `&${ident}` instead'@error
		}
	)
}

fn (c &Cat) foreign_type_without_size(code_ast &ast.Ast, t types.TypeId, key string) ?string {
	if t <= 0 || c.types_reg.is_ref(t) {
		return none
	}
	resolved := c.facts.resolve_type(t, key, ptr: false, alias: true)
	rrec := c.types_reg.get(resolved)
	base := if rrec.kind == .array || rrec.kind == .option || rrec.kind == .result {
		c.facts.resolve_type(rrec.data.wrap.value_type, key, ptr: false, alias: true)
	} else if rrec.kind == .fixed_array {
		c.facts.resolve_type(rrec.data.fa.value_type, key, ptr: false, alias: true)
	} else if rrec.kind == .map_type {
		c.facts.resolve_type(rrec.data.mp.value_type, key, ptr: false, alias: true)
	} else {
		resolved
	}
	if c.types_reg.is_ref(base) {
		return none
	}
	brec := c.types_reg.get(base)
	if brec.kind != .struct_type && brec.kind != .union_type {
		return none
	}
	// NOTE: the host reads `types.Struct.is_foreign`, the port's `StructData` carries no such flag
	decl := c.find_struct_decl(code_ast, base) or { return none }
	if !decl.attributes.has(w.c_attr_foreign) {
		return none
	}
	fqi := c.types_reg.fqi(base) or { return none }
	if fqi in c.facts.foreign_layouts {
		return none
	}
	return brec.data.st.ident
}
