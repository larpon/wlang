// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.facts
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

pub struct Work {
	sym Sym
}

pub enum LocalKind {
	variable
	parameter
	receiver
	capture
}

// Local represents a local variable being checked
pub struct Local {
	ident          string
	decl_scope_id  string
	tid            types.TypeId
	is_const       bool
	is_variadic    bool // `...T` parameter
	kind           LocalKind
	is_ref_capture bool // `fn [&x] () {}`
	pos            w.Pos
	comptime_value ast.ExprId // value of `::` constant
}

// FnCtx is the state of the fn / initializer being checked.
pub struct FnCtx {
	unit           &Unit = nil
	is_in_const    bool
	fn_name        string
	is_test        bool // top level `test_` fn of _test.w file
	key            string // key of declaration being checked
	return_tid     types.TypeId
	locals         []Local
	outer_locals   []Local // locals of fns around a fn literal (visible only if captured)
	is_noreturn    bool
	labels         []string // labels of loops around the code being checked
	loop_depth     int
	is_in_defer    bool
	scope_id       string // scope of the code being rewritten
	pre_stmts      []ast.StmtId // statements rewritten statement needs first
	post_stmts     []ast.StmtId // statements after declaration of a global
	target_ident   string // global being initialized
	target_expr    ast.ExprId
	discarded_expr ast.ExprId // expression of expression statement being checked, its value is not used
}

// TODO: rename to queue_for_check or similar
// use_decl queues declaration `sym` for checking.
fn (c &Cat) use_decl(sym Sym) {
	if sym.key == '' {
		return
	}
	c.add_use_edge(sym.key)
	if sym.key in c.checked {
		return
	}
	c.checked[sym.key] = true
	c.checked_list << sym
	c.check_queue << Work{
		sym: sym
	}
}

fn (c &Cat) add_use_edge(key string) {
	from :: c.fn_ctx.key
	if from == '' || from == key {
		return
	}
	if from !in c.use_edges {
		c.use_edges[from] = []string{cap: 4, @allocator: c.allocator}
	}
	c.use_edges[from] << key
}

fn (c &Cat) check_program() {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			c.trace_time('check', sw.elapsed().nanoseconds())
		}
	}
	unit := c.program
	a := unit.code_ast
	// program declarations are always checked, so all their errors show up
	for _, sym in unit.syms {
		if (sym.kind == .function && !sym.is_poly) || sym.kind == .variable {
			c.require_root(sym)
		}
	}
	for _, sym in c.methods {
		if sym.unit == unit && !sym.is_poly {
			c.require_root(sym)
		}
	}
	c.check_queued_decls()
	c.check_project_modules()
	// top-level statements of a script
	c.fn_ctx = c.make_fn_ctx(unit, w.c_main_fn_ident, c.program_key, 0)
	for i := c.builtin_stmt_count; i < int(a.body.len); i++ {
		sid := a.body[i]
		stmt_kind :: a.stmt_kind(sid)
		if stmt_kind == .decl || stmt_kind == .struct_decl || stmt_kind == .enum_decl || stmt_kind == .alias_decl {
			continue
		}
		c.check_stmt(sid)
	}
	c.check_queued_decls()
}

// check_project_modules checks all fns and methods of modules imported by path (`$import './mod'`).
fn (c &Cat) check_project_modules() {
	saved :: c.fn_ctx.key
	c.fn_ctx.key = '<project>'
	for unit in c.units {
		if unit.is_program || unit.key !in c.import_positions || !c.import_positions[unit.key].is_file_path {
			continue
		}
		for _, sym in unit.syms {
			if sym.kind == .function && !sym.is_poly {
				c.use_decl(sym)
			}
		}
		for _, sym in c.methods {
			if sym.unit == unit && !sym.is_poly {
				c.use_decl(sym)
			}
		}
	}
	c.check_queued_decls()
	c.fn_ctx.key = saved
}

// require_root queues `sym` as a reachability root.
fn (c &Cat) require_root(sym Sym) {
	saved :: c.fn_ctx.key
	c.fn_ctx.key = ''
	c.use_decl(sym)
	c.fn_ctx.key = saved
}

// check_queued_decls checks queued declarations until none are left.
fn (c &Cat) check_queued_decls() {
	for c.check_queue.len > 0 {
		queued :: c.check_queue.pop()
		c.check_decl(queued.sym)
	}
}

fn (c &Cat) make_fn_ctx(unit &Unit, fn_name string, key string, return_tid types.TypeId) FnCtx {
	return FnCtx{
		unit:       unit
		fn_name:    fn_name
		key:        key
		return_tid: return_tid
		locals:     []Local{cap: 16, @allocator: c.allocator}
		labels:     []string{@allocator: c.allocator}
	}
}

// check_decl checks fn body or initializer of `sym`.
fn (c &Cat) check_decl(sym Sym) {
	c.checking_keys[sym.key] = true
	match sym.kind {
		.function { c.check_fn(sym) }
		.variable { c.type_of_global(sym) }
		else {}
	}
	c.checking_keys.delete(sym.key)
}

// check_fn checks body of fn `sym`.
fn (c &Cat) check_fn(sym Sym) {
	unit := sym.unit
	a := unit.code_ast
	fn_data := a.fn_data(a.expr(sym.expr))
	if fn_data.body == ast.c_nothing {
		return
	}
	saved :: c.fn_ctx
	saved_env :: c.poly_env
	c.poly_env = if sym.key in c.instance_envs { c.instance_envs[sym.key] } else { &PolyEnv(nil) }
	defer {
		c.poly_env = saved_env
	}
	c.fn_ctx = c.make_fn_ctx(unit, fn_data.value, sym.key, fn_data.return_tid)
	c.fn_ctx.is_test = unit.is_program && c.facts.code.is_test && !fn_data.is_method && fn_data.value.starts_with('test_')
	// a fn declared in a top-level `$if` keeps the scope of its body there
	body_scope := a.stmt(fn_data.body).data.block.scope_id
	if body_scope == '' {
		body_scope = sym.key
	}
	for i, param in fn_data.params {
		c.declare_local(param.ident, param.tid, body_scope, param.pos, false, if fn_data.is_method && i == 0 { .receiver } else { .parameter })
		if param.is_variadic && c.fn_ctx.locals.len > 0 && c.fn_ctx.locals[c.fn_ctx.locals.len - 1].ident == param.ident {
			c.fn_ctx.locals[c.fn_ctx.locals.len - 1].is_variadic = true
		}
	}
	c.fn_ctx.is_noreturn = fn_data.attributes.has(w.c_attr_noreturn)
	if fn_data.value == '__program_args' && unit == c.builtin {
		c.set_program_args(fn_data.body)
	}
	if fn_data.value != w.c_main_fn_ident {
		for cap in fn_data.captures {
			c.error('no need to capture variable `${cap.ident}` from global scope'@error, a.expr(sym.expr).pos)
		}
	}
	c.check_block(fn_data.body)
	// poly instances of the body adds fn data to the AST so that can move `fn_data`...
	fn_data = a.fn_data(a.expr(sym.expr))
	if c.fn_ctx.is_noreturn {
		c.check_noreturn_end(fn_data.body)
	} else if fn_data.foreign_lib == '' && fn_data.return_tid > 0
		&& !c.is_void(c.type_of_option_value(fn_data.return_tid)) {
		c.check_return_end(fn_data.value, fn_data.body, fn_data.return_tid, a.expr(sym.expr).pos)
	}
	c.fn_ctx.locals.free()
	c.fn_ctx = saved
}

// type_of_global returns the type of global `sym`.
fn (c &Cat) type_of_global(sym Sym) types.TypeId {
	unit := sym.unit
	cur := unit.syms[c.sym_ident(sym)]
	if cur.key in c.typed_globals || (cur.tid > 0 && (cur.expr == ast.c_nothing || c.is_ffi_lib_sym(cur))) {
		// NOTE: a global whose initializer failed get no type so its errors show up once
		return cur.tid
	}
	if cur.key in c.typing_globals {
		if !c.is_cycle_reported {
			c.is_cycle_reported = true
			// error is at first declared global of the cycle
			pos := cur.pos
			for _, other_pos in c.typing_pos {
				if other_pos.input_id == pos.input_id && other_pos.index < pos.index {
					pos = other_pos
				}
			}
			c.cycle_error(cur.decl_scope_id, pos)
		}
		return 0
	}
	c.typing_globals[cur.key] = true
	c.typing_pos[cur.key] = cur.pos
	saved :: c.fn_ctx
	c.fn_ctx = c.make_fn_ctx(unit, '', cur.key, 0)
	a := unit.code_ast
	decl := a.stmt(cur.stmt).data.decl
	tid := cur.tid
	if decl.value != ast.c_nothing && tid == 0 && a.expr_kind(decl.value) == .nil_lit {
		hint :: if decl.hints.has(.const) { ':&<type>: nil' } else { ':&<type>= nil' }
		c.error('declaring a variable `nil` without a type is not allowed. Use `var ${hint}` instead'@error, a.stmt(cur.stmt).pos)
	} else if decl.value != ast.c_nothing && !decl.hints.has(.const) && a.expr_kind(decl.value) == .comptime_expr
		&& a.expr(decl.value).data.ct.ct_ident == .run {
		decl_pos := a.stmt(cur.stmt).pos
		c.error('can not assign compile time value to runtime variable, use `::` for declaring constants'@error, decl_pos.with_len(a.expr(a.expr(decl.value).data.ct.left).pos.index - decl_pos.index + 2))
	}
	if decl.value != ast.c_nothing {
		value_tid := c.check_expr(decl.value, tid)
		if tid > 0 {
			c.check_value_type(decl.value, value_tid, tid, 'declare `${decl.ident}`'@(c.allocator))
		} else {
			tid = c.to_concrete_type(decl.value, value_tid)
		}
	}
	c.fn_ctx.locals.free()
	c.fn_ctx = saved
	c.typing_pos.delete(cur.key)
	c.typing_globals.delete(cur.key)
	c.typed_globals[cur.key] = true
	cur.tid = tid
	unit.syms[c.sym_ident(sym)] = cur
	if tid > 0 && !c.is_untyped(tid) && decl.foreign_lib == '' {
		a.stmt_ref(cur.stmt).data.decl.type_hint_tid = tid
	}
	if decl.foreign_lib == '' {
		obj := facts.ObjectRec{kind: .var_obj, ident: decl.ident, tid: tid, hints: decl.hints}
		if !c.facts.update(decl.scope_id, obj) && !c.facts.insert(decl.scope_id, obj) {
			panic('(${@code.file}:${@code.line}) unexpected failed insert of global `${decl.ident}`')
		}
	}
	return tid
}

// sym_ident returns the identifier of `sym`.
fn (c &Cat) sym_ident(sym Sym) string {
	return facts.last_scope_segment(sym.key)
}

// declare_local adds local `ident` of scope `scope_id` to the fn being checked and to `facts`.
fn (c &Cat) declare_local(ident string, tid types.TypeId, scope_id string, pos w.Pos, is_const bool, kind LocalKind) {
	c.declare_local_hinted(ident, tid, scope_id, pos, is_const, kind, .zero)
}

// declare_local_hinted adds local `ident` declared with `hints`, like `declare_local`.
fn (c &Cat) declare_local_hinted(ident string, tid types.TypeId, scope_id string, pos w.Pos, is_const bool, kind LocalKind, hints w.Hints) {
	if ident == w.c_ignore_ident || ident == '' {
		return
	}
	if kind != .capture && ident != w.c_or_err_ident {
		c.check_local_name(ident, scope_id, pos, kind)
	}
	c.fn_ctx.locals << Local{
		ident:         ident
		decl_scope_id: scope_id
		tid:           tid
		is_const:      is_const
		kind:          kind
		pos:           pos
	}

	// NOTE: idents of locals are owned by the trees or interned
	obj := facts.ObjectRec{kind: .var_obj, ident: ident, tid: tid, hints: hints}
	if !c.facts.insert_owned(scope_id, obj) && !c.facts.update(scope_id, obj) {
		panic('(${@code.file}:${@code.line}) unexpected failed update of local `${ident}`')
	}
}

// find_local returns the index of local `ident`, or -1 if there is none.
fn (c &Cat) find_local(ident string) int {
	for i := int(c.fn_ctx.locals.len) - 1; i >= 0; i-- {
		if c.fn_ctx.locals[i].ident == ident {
			return i
		}
	}
	return -1
}

// check_block checks block statement `sid` with its own locals.
fn (c &Cat) check_block(sid ast.StmtId) {
	a := c.fn_ctx.unit.code_ast
	mark := c.fn_ctx.locals.len
	st :: a.stmt(sid)
	if st.kind == .block {
		for s in st.data.block.body {
			c.check_stmt(s)
		}
	} else {
		c.check_stmt(sid)
	}
	c.fn_ctx.locals.trim(int(mark))
}

fn (c &Cat) check_stmt(sid ast.StmtId) {
	unit :: c.fn_ctx.unit
	a := unit.code_ast
	st := a.stmt(sid)
	match st.kind {
		.block {
			if st.data.block.is_scoped {
				c.check_block(sid)
			} else {
				for s in st.data.block.body {
					c.check_stmt(s)
				}
			}
		}
		.expr_stmt {
			c.check_expr_stmt(st)
		}
		.decl {
			c.check_decl_stmt(sid, st)
		}
		.return_stmt {
			if c.return_if_to_branches(sid, st) {
				c.check_stmt(sid)
			} else {
				c.check_return_stmt(st)
			}
		}
		.for_stmt {
			c.check_for_stmt(sid, st)
		}
		.break_stmt, .continue_stmt {
			usage :: if st.kind == .break_stmt { 'break' } else { 'continue' }
			if c.fn_ctx.is_in_defer && c.fn_ctx.loop_depth == 0 {
				c.error('`${usage}` statement is not allowed in `defer` statements'@error, st.pos)
			} else if c.fn_ctx.loop_depth == 0 {
				c.error('`${usage}` statement is not inside a loop'@error, st.pos)
			} else if st.data.scoperef.label != '' && st.data.scoperef.label !in c.fn_ctx.labels {
				c.error('invalid label name `${st.data.scoperef.label}`'@error, st.pos)
			}
		}
		.assert_stmt {
			if c.build_env.prod && st.data.es.report == .exit {
				// `-prod` removes asserts, they are not checked either
				a.set_stmt(sid, ast.Stmt{kind: .semicolon, pos: st.pos})
				return
			}
			cond_tid := c.check_expr(st.data.es.expr, c.ts.add_primitive(.bool))
			if !c.is_bool(cond_tid) {
				c.error('the `assert` condition must be a `bool`, not `${c.type_source_name(cond_tid)}`'@error, a.expr(st.data.es.expr).pos)
			}
			if st.data.es.message != ast.c_nothing {
				c.check_expr(st.data.es.message, c.ts.tid_string())
			}
		}
		.print_stmt {
			c.check_expr(st.data.print.expr, 0)
		}
		.comptime_stmt {
			c.resolve_comptime_stmt(sid, st)
		}
		.defer_stmt {
			saved :: c.fn_ctx.is_in_defer
			c.fn_ctx.is_in_defer = true
			saved_loop_depth :: c.fn_ctx.loop_depth
			c.fn_ctx.loop_depth = 0
			mark := c.fn_ctx.locals.len
			if st.data.defer.uses_returned {
				returned_tid :: c.type_of_returned()
				if returned_tid <= 0 {
					c.error('`\$returned` is only allowed in `defer` blocks of functions that return a value'@error, st.pos)
				}
				c.fn_ctx.locals << Local{
					ident: w.c_defer_returned_ident
					tid:   returned_tid
					pos:   st.pos
				}
				defer_scope_id := a.stmt(st.data.defer.stmt_body).data.block.scope_id
				returned_obj := facts.ObjectRec{kind: .var_obj, ident: w.c_defer_returned_ident, tid: returned_tid}
				if !c.facts.insert(defer_scope_id, returned_obj) && !c.facts.update(defer_scope_id, returned_obj) {
					panic('(${@code.file}:${@code.line}) unexpected failed update of `${w.c_defer_returned_ident}`')
				}
			}
			c.check_block(st.data.defer.stmt_body)
			c.fn_ctx.locals.trim(int(mark))
			c.fn_ctx.loop_depth = saved_loop_depth
			c.fn_ctx.is_in_defer = saved
		}
		.context_push {
			c.mark_context_used()
			c.check_block(st.data.defer.stmt_body)
		}
		.struct_decl, .enum_decl, .alias_decl {
			kind := c.decl_kind_name(sid)
			c.error_details('${kind} is declared inside a function or block, W only supports top-level type declarations'@error, st.pos.with_len(int(kind.index_u8(` `))), 'Move the `${kind.replace('`', '', c.allocator)}` declaration to the top level'@(c.allocator))
		}
		.c_block {
			// a `$c` block in a fn body or in a `$if` resolved while checking
			c.add_c_block_flags(st)
			a.set_stmt(sid, ast.Stmt{kind: .semicolon, pos: st.pos})
		}
		.semicolon, .mark {}
		.import_stmt {
			c.error('`\$import` is only allowed at the top level'@error, st.pos)
		}
		.error_stmt {}
	}
}

// decl_kind_name returns kind and name of type declaration `sid` for errors, e.g. `struct \`Inner\``.
fn (c &Cat) decl_kind_name(sid ast.StmtId) string {
	a := c.fn_ctx.unit.code_ast
	st := a.stmt(sid)
	return match st.kind {
		.struct_decl {
			struct_data :: a.struct_decl_data(st)
			if struct_data.is_union {
				'union `${struct_data.ident}`'@(c.allocator)
			} else {
				'struct `${struct_data.ident}`'@(c.allocator)
			}
		}
		.enum_decl { 'enum `${a.enum_decl_data(st).ident}`'@(c.allocator) }
		else { 'alias `${st.data.alias_decl.ident}`'@(c.allocator) }
	}
}

// resolve_comptime_stmt resolves a `$if`/`$load`/`$println`/... inside a fn.
fn (c &Cat) resolve_comptime_stmt(sid ast.StmtId, st ast.Stmt) {
	unit := c.fn_ctx.unit
	a := unit.code_ast
	comptime_data :: st.data.ct
	match comptime_data.ct_ident {
		.if {
			if_id := a.stmt(comptime_data.stmt_body).data.es.expr
			taken := c.comptime_if_branch(unit, comptime_data.scope_id, if_id) or {
				a.set_stmt(sid, ast.Stmt{kind: .semicolon, pos: st.pos})
				a.delete_comptime_if(if_id, ast.c_nothing)
				return
			}
			a.delete_comptime_if(if_id, taken)
			taken_st := a.stmt(taken)
			if taken_st.kind == .block {
				taken_st.data.block.is_scoped = false
			}
			a.set_stmt(sid, taken_st)
			c.check_stmt(sid)
		}
		.load, .code {
			loaded :: c.load_source(unit, comptime_data.scope_id, a.stmt(comptime_data.stmt_body).data.es.expr, comptime_data.ct_ident) or {
				c.error(err.msg(), st.pos)
				return
			}
			a.set_stmt(sid, ast.Stmt{
				kind: .block
				pos:  st.pos
				data: ast.StmtData{
					block: ast.BlockData{
						body:      loaded
						is_scoped: false
						scope_id:  comptime_data.scope_id
					}
				}
			})
			c.check_stmt(sid)
		}
		.println, .print, .eprintln, .eprint, .error {
			c.comptime_print(unit, comptime_data.scope_id, comptime_data.ct_ident, a.stmt(comptime_data.stmt_body).data.es.expr, st.pos)
			a.delete_stmt(comptime_data.stmt_body)
			a.set_stmt(sid, ast.Stmt{kind: .semicolon, pos: st.pos})
		}
		.for {
			c.comptime_for(sid, st)
		}
		else {
			c.error('unsupported compile time statement `\$${ast.ct_ident_name(comptime_data.ct_ident)}`'@error, st.pos)
		}
	}
}

fn (c &Cat) check_expr_stmt(st ast.Stmt) {
	a := c.fn_ctx.unit.code_ast
	id := st.data.es.expr
	e := a.expr(id)
	if e.kind == .if_expr {
		c.check_if_expr(id, 0, false)
		return
	}
	c.fn_ctx.discarded_expr = id
	tid := c.check_expr(id, 0)
	c.fn_ctx.discarded_expr = ast.c_nothing
	if e.kind == .call && c.is_option_or_result(tid) && e.data.call.or_block == ast.c_nothing
		&& e.data.call.propagate == .none {
		c.unhandled_option_error(tid, e.pos)
	}
}

// check_decl_stmt checks `x := v`, `x :: v` and `x :T= v` inside a fn.
fn (c &Cat) check_decl_stmt(sid ast.StmtId, st ast.Stmt) {
	unit := c.fn_ctx.unit
	a := unit.code_ast
	decl := st.data.decl
	if decl.value != ast.c_nothing && a.expr_kind(decl.value) == .fn_expr {
		fn_data := a.fn_data(a.expr(decl.value))
		if fn_data.is_anonymous && decl.hints.has(.const) && decl.type_hint_tid == 0 && fn_data.captures.len == 0 {
			// `f :: fn (...) { ... }` is nested fn `f`, which may call itself
			fn_data.value = decl.ident
			fn_data.is_anonymous = false
		}
		if !fn_data.is_anonymous {
			c.check_nested_fn(sid, decl.value)
			return
		}
	}
	if decl.value != ast.c_nothing && !decl.hints.has(.const) && a.expr_kind(decl.value) == .comptime_expr
		&& a.expr(decl.value).data.ct.ct_ident == .run {
		c.error('can not assign compile time value to runtime variable, use `::` for declaring constants'@error, st.pos.with_len(a.expr(a.expr(decl.value).data.ct.left).pos.index - st.pos.index + 2))
		return
	}
	hint := types.TypeId(0)
	if decl.type_hint_tid > 0 {
		hint = c.type_resolve_in(decl.type_hint_tid, decl.scope_id, st.pos, 'type', ' for `${decl.ident}`'@(c.allocator))
		a.stmt_ref(sid).data.decl.type_hint_tid = hint
	}
	tid := hint
	if decl.value != ast.c_nothing {
		value_tid := c.check_expr(decl.value, hint)
		if c.is_void(value_tid) && !c.is_option_or_result(value_tid) {
			// expression without type already has an error
			if value_tid > 0 || c.is_fn_type_call(decl.value) {
				c.error('`${c.expr_source_snippet(decl.value)}` returns no value and can not be used as a value'@error, a.expr(decl.value).pos)
			}
			value_tid = c.ts.tid_unknown()
		}
		value_expr :: a.expr(decl.value)
		if c.is_option_or_result(value_tid) {
			if value_expr.kind == .call
				&& (value_expr.data.call.or_block != ast.c_nothing || value_expr.data.call.propagate != .none) {
				value_tid = c.type_of_option_value(value_tid)
			} else if value_expr.kind == .call {
				c.unhandled_option_error(value_tid, value_expr.pos)
				value_tid = c.type_of_option_value(value_tid)
			}
		}
		if hint > 0 {
			c.check_value_type(decl.value, value_tid, hint, 'declare `${decl.ident}`'@(c.allocator))
		} else {
			if c.ts.is_nil(value_tid) {
				c.error('declaring a variable `nil` without a type is not allowed. Use `var :&<type>: nil` instead'@error, value_expr.pos)
			}
			if c.type_prim(value_tid) == .untyped_int {
				value :: c.make_comptime_value_eval(unit, decl.scope_id, decl.value, false) or { ComptimeValue{} }
				if value.kind == .int && (value.int_value > 2147483647 || value.int_value < -2147483648) {
					lit :: if value_expr.kind == .basic_lit { value_expr.data.lit.value } else { '${value.int_value}'@(c.allocator) }
					c.error_details('constant `${lit}` overflows `int`'@error, value_expr.pos, 'Use a type hint, e.g. `${decl.ident} :i64: ...` or cast the value'@(c.allocator))
				}
			}
			tid = c.to_concrete_type(decl.value, value_tid)
		}
	}
	if tid > 0 && decl.ident != w.c_ignore_ident && !c.is_untyped(tid) {
		a.stmt_ref(sid).data.decl.type_hint_tid = tid
	}
	c.declare_local_hinted(decl.ident, tid, decl.scope_id, st.pos, decl.hints.has(.const), .variable, decl.hints)
	if decl.hints.has(.const) && decl.value != ast.c_nothing && decl.ident != w.c_ignore_ident && c.fn_ctx.locals.len > 0 {
		c.fn_ctx.locals[int(c.fn_ctx.locals.len) - 1].comptime_value = decl.value
	}
}

// check_nested_fn checks fn declaration `fn_expr` inside a fn body.
fn (c &Cat) check_nested_fn(sid ast.StmtId, fn_expr ast.ExprId) {
	unit := c.fn_ctx.unit
	a := unit.code_ast
	fn_data := a.fn_data(a.expr(fn_expr))
	tid := c.fn_type(unit, fn_data, a.stmt(sid).pos)
	c.declare_local(fn_data.value, tid, fn_data.scope_id, a.stmt(sid).pos, true, .variable)
	if !c.facts.update(fn_data.scope_id, facts.ObjectRec{kind: .fn_obj, ident: fn_data.value, tid: tid}) {
		panic('(${@code.file}:${@code.line}) unexpected missing nested fn `${fn_data.value}`')
	}
	c.set_type(fn_expr, tid)
	c.check_fn_literal_body(fn_data)
}

// check_fn_literal_body checks body of an anonymous or nested fn literal in its own context.
fn (c &Cat) check_fn_literal_body(fn_data &ast.FnExprData) {
	if fn_data.body == ast.c_nothing {
		return
	}
	unit := c.fn_ctx.unit
	saved :: c.fn_ctx
	body_scope_id := ast.fn_scope_id(c.ts, fn_data)
	c.fn_ctx = c.make_fn_ctx(unit, fn_data.value, saved.key, fn_data.return_tid)
	outer := []Local{cap: int(saved.locals.len + saved.outer_locals.len), @allocator: c.allocator}
	for local in saved.outer_locals {
		outer << local
	}
	for local in saved.locals {
		outer << local
	}
	c.fn_ctx.outer_locals = outer
	if fn_data.captures.len > 0 && c.target_os() == w.c_os_ios {
		c.check_closure_on_ios(fn_data, unit.code_ast.stmt(fn_data.body).pos)
	}
	if !fn_data.is_anonymous && fn_data.value != '' {
		// a nested fn calls itself by its name
		c.declare_local(fn_data.value, c.fn_type(unit, fn_data, unit.code_ast.stmt(fn_data.body).pos), body_scope_id, unit.code_ast.stmt(fn_data.body).pos, true, .capture)
	}
	for param in fn_data.params {
		c.declare_local(param.ident, param.tid, body_scope_id, param.pos, false, .parameter)
	}
	for capture in fn_data.captures {
		cap := capture.ident
		capture_index := -1
		for j := int(saved.locals.len) - 1; j >= 0; j-- {
			if saved.locals[j].ident == cap {
				capture_index = j
				break
			}
		}
		if capture_index < 0 {
			c.error('no need to capture variable `${cap}` from global scope'@error, unit.code_ast.stmt(fn_data.body).pos)
			continue
		}
		if capture.by_ref {
			c.facts.addr_taken[cap] = true
			outer_local := saved.locals[capture_index]
			if outer_local.is_const {
				c.error('constant `${cap}` can not be captured by reference'@error, unit.code_ast.stmt(fn_data.body).pos)
			} else if outer_local.kind == .capture && !outer_local.is_ref_capture {
				c.error_details('`${cap}` is captured by value in the enclosing closure and can not be captured by reference'@error, unit.code_ast.stmt(fn_data.body).pos, 'capture it by reference in the enclosing closure too `fn [&${cap}](...) { ... }`'@(c.allocator))
			}
		}
		c.declare_local(cap, saved.locals[capture_index].tid, body_scope_id, saved.locals[capture_index].pos, false, .capture)
		if capture.by_ref {
			c.fn_ctx.locals[c.fn_ctx.locals.len - 1].is_ref_capture = true
		}
	}
	c.check_block(fn_data.body)
	c.fn_ctx.locals.free()
	c.fn_ctx = saved
}

// check_closure_on_ios checks `fn_data` is not a closure that does capturing.
// iOS forbids executable memory of C thunks ... *sigh*
fn (c &Cat) check_closure_on_ios(fn_data &ast.FnExprData, pos w.Pos) {
	closure := if fn_data.is_anonymous || fn_data.value == '' { 'anonymous fn' } else { 'fn `${fn_data.value}`'@(c.allocator) }
	msg := '${closure} captures `${fn_data.captures[0].ident}`. Capturing closures on iOS is not currently possible due to Apple security politics'@error
	c.error_details(msg, pos, 'Use normal functions or non-capturing closures instead')
}

// set_program_args sets the return value of builtin `__program_args()` to the `\n` separated CLI arguments
// of define `-d __w_args`.
fn (c &Cat) set_program_args(body ast.StmtId) {
	args := c.build_env.define(w.c_program_args_define) or { return }
	a := c.fn_ctx.unit.code_ast
	for sid in a.stmt(body).data.block.body {
		if a.stmt_kind(sid) == .return_stmt {
			args_expr :: c.make_string(args, a.stmt(sid).pos)
			a.stmt_ref(sid).data.es.expr = args_expr
		}
	}
}

// return_if_to_branches rewrites `return if c { a } else { b }` to `if c { return a } else { return b }` in a fn
// returning an option or result, so each value is wrapped on its own. Returns `true` if it rewrote `sid`.
fn (c &Cat) return_if_to_branches(sid ast.StmtId, st ast.Stmt) bool {
	a := c.fn_ctx.unit.code_ast
	if_id := st.data.es.expr
	if if_id == ast.c_nothing || a.expr_kind(if_id) != .if_expr || c.fn_ctx.return_tid <= 0
		|| !c.is_option_or_result(c.fn_ctx.return_tid) {
		return false
	}
	if_data := a.expr(if_id).data.if
	if if_data.else_id == ast.c_nothing && if_data.match_expr == ast.c_nothing {
		return false
	}
	c.returns_in_if(if_id)
	a.set_stmt(sid, ast.Stmt{
		kind: .expr_stmt
		pos:  st.pos
		data: ast.StmtData{es: ast.ExprStmtData{expr: if_id}}
	})
	return true
}

// returns_in_if turns the last value of all branches of `if` expression `if_id` into a `return`.
fn (c &Cat) returns_in_if(if_id ast.ExprId) {
	a := c.fn_ctx.unit.code_ast
	a.expr_ref(if_id).data.if.is_expr = false
	if_data :: a.expr(if_id).data.if
	c.return_last(if_data.body)
	for else_if in if_data.elseif {
		c.return_last(else_if.body)
	}
	c.return_last(if_data.else_id)
}

// return_last turns the last expression of block `sid` into a `return`.
fn (c &Cat) return_last(sid ast.StmtId) {
	a := c.fn_ctx.unit.code_ast
	if sid == ast.c_nothing || a.stmt_kind(sid) != .block {
		return
	}
	body :: a.stmt(sid).data.block.body
	if body.len == 0 {
		return
	}
	last := body[body.len - 1]
	last_stmt :: a.stmt(last)
	if last_stmt.kind != .expr_stmt {
		return
	}
	value := last_stmt.data.es.expr
	value_expr :: a.expr(value)
	if value_expr.kind == .if_expr
		&& (value_expr.data.if.else_id != ast.c_nothing || value_expr.data.if.match_expr != ast.c_nothing) {
		c.returns_in_if(value)
		return
	}
	a.set_stmt(last, ast.Stmt{
		kind: .return_stmt
		pos:  last_stmt.pos
		data: ast.StmtData{es: ast.ExprStmtData{expr: value}}
	})
}

// check_return_stmt checks a `return` against the return type of its fn.
fn (c &Cat) check_return_stmt(st ast.Stmt) {
	a := c.fn_ctx.unit.code_ast
	return_tid := c.fn_ctx.return_tid
	if c.fn_ctx.is_noreturn {
		c.error('`@[noreturn]` functions cannot use `return` statements'@error, st.pos)
		return
	}
	id := st.data.es.expr
	if id == ast.c_nothing {
		if return_tid > 0 && !c.is_option_or_result(return_tid) && !c.is_void(return_tid) {
			c.error('missing return value, the function returns `${c.type_source_name(return_tid)}`'@error, st.pos)
		}
		return
	}
	e := a.expr(id)
	if e.kind == .nil_lit && e.is_none {
		if return_tid <= 0 || c.ts.kind_of(return_tid) != .option {
			c.error('returning `none` requires the enclosing function to return an option (`?T`)'@error, e.pos)
		}
		return
	}
	if a.is_error_call(e) {
		c.check_expr(id, 0)
		if return_tid <= 0 || c.ts.kind_of(return_tid) != .result {
			c.error('returning `error(...)` requires the enclosing function to return a result (`!T`)'@error, e.pos)
		}
		return
	}
	expected_type := c.type_of_option_value(return_tid)
	if e.kind == .if_expr {
		c.check_if_expr(id, return_tid, true)
		c.set_type(id, return_tid)
		return
	}
	tid := c.check_expr(id, expected_type)
	if c.is_option_or_result(tid) && e.kind == .call && e.data.call.or_block == ast.c_nothing
		&& e.data.call.propagate == .none {
		// `return f()` forwards the option/result of `f`
		if return_tid <= 0 || c.ts.kind_of(return_tid) != c.ts.kind_of(tid) {
			c.unhandled_option_error(tid, e.pos)
		}
		return
	}
	if return_tid <= 0 || c.is_void(return_tid) {
		if !c.is_void(tid) {
			c.error('unexpected return value, `${c.fn_ctx.fn_name}` does not return a value'@error, e.pos)
		}
		return
	}
	if c.ts.kind_of(return_tid) == .result && c.type_of_unaliased(tid) == c.type_of_builtin(w.c_builtin_ierror_ident) {
		// an `IError` value returned from a `!T` fn is its error
		return
	}
	c.check_return_value(id, tid, expected_type)
}

// check_for_stmt checks a `for` statement of any loop form.
fn (c &Cat) check_for_stmt(sid ast.StmtId, st ast.Stmt) {
	unit :: c.fn_ctx.unit
	a := unit.code_ast
	for_data := st.data.for
	mark := c.fn_ctx.locals.len
	body_scope := if for_data.stmt_body != ast.c_nothing { a.stmt(for_data.stmt_body).data.block.scope_id } else { '' }
	match for_data.style {
		.for, .while {
			if for_data.init != ast.c_nothing {
				c.check_stmt(for_data.init)
			}
			for prelude_sid in for_data.prelude {
				c.check_stmt(prelude_sid)
			}
			if for_data.cond != ast.c_nothing {
				tid := c.check_expr(for_data.cond, c.ts.add_primitive(.bool))
				if !c.is_bool(tid) {
					c.error('the `for` condition must be a `bool`, not `${c.type_source_name(tid)}`'@error, a.expr(for_data.cond).pos)
				}
			}
			if for_data.incr != ast.c_nothing {
				c.check_expr(for_data.incr, 0)
			}
		}
		.for_in_range {
			start_tid := c.check_expr(for_data.cond, 0)
			end_tid := c.check_expr(for_data.incr, start_tid)
			tid := c.to_concrete_type(for_data.cond, start_tid)
			if c.is_untyped(start_tid) && !c.is_untyped(end_tid) {
				tid = c.to_concrete_type(for_data.incr, end_tid)
				c.convert_type(for_data.cond, start_tid, tid)
			} else {
				c.convert_type(for_data.incr, end_tid, tid)
			}
			if tid > 0 && !c.is_integer(tid) {
				c.error('range bounds must be integers, not `${c.type_source_name(tid)}`'@error, a.expr(for_data.cond).pos)
			}
			c.declare_local(for_data.ident, tid, body_scope, st.pos, false, .variable)
		}
		.for_in_array {
			iter_tid := c.check_expr(for_data.cond, 0)
			c.declare_for_in_vars(for_data, iter_tid, body_scope, st.pos)
		}
	}
	c.fn_ctx.loop_depth++
	if for_data.label != '' {
		c.fn_ctx.labels << for_data.label
	}
	c.check_block(for_data.stmt_body)
	if for_data.label != '' {
		c.fn_ctx.labels.delete(c.fn_ctx.labels.len - 1)
	}
	c.fn_ctx.loop_depth--
	c.fn_ctx.locals.trim(int(mark))
}

// declare_for_in_vars declares the key and value variables of `for k, v in x`.
fn (c &Cat) declare_for_in_vars(for_data ast.ForData, iter_tid types.TypeId, scope_id string, pos w.Pos) {
	tid := c.type_of_unaliased(c.ts.with_refs(iter_tid, 0))
	kind :: c.ts.kind_of(tid)
	int_tid := c.ts.add_primitive(.int)
	match kind {
		.map_type {
			map_rec :: c.ts.get(tid)
			if for_data.key_ident == '' {
				c.error('(${@code.file}:${@code.line}) map iteration requires both a key and a value variable: `for k, v in m {}`. Use `_` for unused ones'@error, pos)
			}
			a := c.fn_ctx.unit.code_ast
			for ident in [2]string{for_data.key_ident, for_data.ident} {
				if ident != '' && ident != w.c_ignore_ident
					&& a.stmt_lookup_ident(for_data.stmt_body, ident, ast.LookupIdentConfig{}) == ast.c_nothing {
					c.error('(${@code.file}:${@code.line}) `${ident}` is unused in the map loop body. Use `_` instead'@error, pos)
				}
			}
			c.declare_local(for_data.key_ident, map_rec.data.mp.key_type, scope_id, pos, false, .variable)
			c.declare_local(for_data.ident, map_rec.data.mp.value_type, scope_id, pos, false, .variable)
		}
		.array, .fixed_array, .string_type, .struct_type {
			elem_tid := c.type_of_elem(tid)
			if elem_tid <= 0 {
				c.error('cannot iterate over a value of type `${c.type_source_name(iter_tid)}`'@error, pos)
				return
			}
			if for_data.key_ident != '' {
				c.declare_local(for_data.key_ident, int_tid, scope_id, pos, false, .variable)
			}
			c.declare_local(for_data.ident, elem_tid, scope_id, pos, false, .variable)
		}
		else {
			c.error('cannot iterate over a value of type `${c.type_source_name(iter_tid)}`'@error, pos)
		}
	}
}

// mark_context_used marks `context` as used by the program.
@[inline]
fn (c &Cat) mark_context_used() {
	c.facts.code.has_context = true
}

// is_void returns `true` for no type, `void` and `?void`/`!void` values.
fn (c &Cat) is_void(tid types.TypeId) bool {
	if tid <= 0 {
		return true
	}
	return c.ts.is_void(tid)
}
