// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Port of the host's `cat/defer.v`.
$import w
$import w.ast
$import w.token
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

c_defer_flag_prefix :: '__w_defer_'
c_defer_ret_prefix :: '__w_defer_ret_'

struct DeferEntry {
	flag                string
	body                ast.StmtId
	is_flag_counting    bool
	captures            []DeferCapture
	is_update_capturing bool
	cursor              string
	capture             DeferCapture
}

struct DeferCapture {
	ident            string
	run_values_ident string
	run_value_ident  string
	tid              types.TypeId
	decl_scope       string
}

struct DeferLoop {
	label string
	frame int
}

pub struct DeferWalker {
	cat               &Cat
	fn_scope_id       string
	return_type       types.TypeId // 0 = none
	entries           []DeferEntry
	frame_starts      []int
	frame_scopes      []string
	frame_preambles   [][]ast.StmtId
	loops             []DeferLoop
	fn_preamble       []ast.StmtId
	returned_declared bool // `true` if `$returned` variable is declared
	emitted_bodies    #[ast.StmtId]bool // defer bodies already placed in a cleanup
}

// rewrite_defer_stmts rewrites (desugars) `defer { ... }` / `defer(fn) { ... }` statements.
fn (c &Cat) rewrite_defer_stmts(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_defer_stmts took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}
	if c.facts.stats.defer.defer_stmt == u16(0) {
		return
	}
	top_walker := c.new_defer_walker(code_ast.scope_id, 0)
	top_walker.push_frame(code_ast.scope_id)
	top_body := top_walker.rewrite_body(code_ast, code_ast.body)
	top_walker.close_function_frame(code_ast, top_body, w.Pos{})
	old_body := code_ast.body
	code_ast.body = top_walker.prepend_preamble(top_body)
	old_body.free()
	top_walker.free()

	n := code_ast.stmts.len
	for i := 1; i < n; i++ {
		stmt := code_ast.stmts[i]
		if stmt.kind != .decl {
			continue
		}
		value := code_ast.expr(stmt.data.decl.value)
		if value.kind == .fn_expr && code_ast.fn_data(value).foreign_lib == ''
			&& code_ast.fn_data(value).body != ast.c_nothing {
			c.rewrite_fn_body(code_ast, code_ast.fn_data(value).body, code_ast.fn_data(value).return_tid)
		}
	}
}

// new_defer_walker returns a walker for the fn scope `fn_scope_id`.
fn (c &Cat) new_defer_walker(fn_scope_id string, return_type types.TypeId) &DeferWalker {
	return &DeferWalker{
		cat:             c
		fn_scope_id:     fn_scope_id
		return_type:     return_type
		entries:         []DeferEntry{@allocator: c.allocator}
		frame_starts:    []int{@allocator: c.allocator}
		frame_scopes:    []string{@allocator: c.allocator}
		frame_preambles: [][]ast.StmtId{@allocator: c.allocator}
		loops:           []DeferLoop{@allocator: c.allocator}
		fn_preamble:     []ast.StmtId{@allocator: c.allocator}
		emitted_bodies:  #[ast.StmtId]bool{@allocator: c.allocator}
		@allocator:      c.allocator
	}
}

// free frees the walker, including `dw` itself.
fn (dw &DeferWalker) free() {
	dw.entries.free()
	dw.frame_starts.free()
	dw.frame_scopes.free()
	for _, preamble in dw.frame_preambles {
		preamble.free()
	}
	dw.frame_preambles.free()
	dw.loops.free()
	dw.fn_preamble.free()
	dw.emitted_bodies.free()
	dw.cat.allocator.free(dw)
}

fn (c &Cat) rewrite_fn_body(code_ast &ast.Ast, body_stmt_id ast.StmtId, return_type types.TypeId) {
	body_stmt := code_ast.stmt(body_stmt_id)
	if body_stmt.kind != .block {
		return
	}
	walker := c.new_defer_walker(body_stmt.data.block.scope_id, return_type)
	walker.push_frame(body_stmt.data.block.scope_id)
	new_body := walker.rewrite_body(code_ast, body_stmt.data.block.body)
	walker.close_function_frame(code_ast, new_body, body_stmt.pos)
	final_body := walker.prepend_preamble(new_body)
	old_body := body_stmt.data.block.body
	code_ast.set_stmt(body_stmt_id, ast.Stmt{
		kind: .block
		pos:  body_stmt.pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: body_stmt.data.block.is_scoped
				scope_id:  body_stmt.data.block.scope_id
				body:      final_body
			}
		}
	})
	old_body.free()
	walker.free()
}

fn (dw &DeferWalker) push_frame(scope_id string) {
	dw.frame_starts << dw.entries.len
	dw.frame_scopes << scope_id
	dw.frame_preambles << []ast.StmtId{@allocator: dw.cat.allocator}
}

// close_frame closes and drops the current frame.
fn (dw &DeferWalker) close_frame(code_ast &ast.Ast, body []ast.StmtId, pos w.Pos) {
	start := dw.frame_starts[dw.frame_starts.len - 1]
	for i := dw.entries.len - 1; i >= start; i-- {
		body << dw.make_cleanup(code_ast, dw.entries[i], pos)
	}
	dw.pop_frame()
}

fn (dw &DeferWalker) pop_frame() {
	start := dw.frame_starts[dw.frame_starts.len - 1]
	for dw.entries.len > start {
		_ = dw.entries.pop()
	}
	_ = dw.frame_starts.pop()
	_ = dw.frame_scopes.pop()
	dw.frame_preambles.pop().free()
}

fn (dw &DeferWalker) rewrite_body(code_ast &ast.Ast, body []ast.StmtId) []ast.StmtId {
	out := []ast.StmtId{cap: body.len, @allocator: code_ast.allocator}
	for _, stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		if stmt.kind != .defer_stmt {
			dw.walk_stmt_exprs(code_ast, stmt_id)
		}
		if stmt.kind == .defer_stmt {
			dw.register_defer(code_ast, stmt, out)
			continue
		}
		if stmt.kind == .return_stmt {
			out << dw.expand_return(code_ast, stmt_id, stmt)
			continue
		}
		if stmt.kind == .block {
			dw.rewrite_scoped_block(code_ast, stmt_id, stmt)
			out << stmt_id
			continue
		}
		if stmt.kind == .for_stmt {
			dw.loops << DeferLoop{
				label: stmt.data.for.label
				frame: dw.frame_starts.len
			}
			dw.rewrite_branch(code_ast, stmt.data.for.stmt_body)
			_ = dw.loops.pop()
			out << stmt_id
			continue
		}
		if stmt.kind == .break_stmt || stmt.kind == .continue_stmt {
			out << dw.expand_loop_exit(code_ast, stmt_id, stmt.data.scoperef.label, stmt.pos)
			continue
		}
		if stmt.kind == .context_push {
			dw.rewrite_branch(code_ast, stmt.data.defer.stmt_body)
			out << stmt_id
			continue
		}
		out << stmt_id
	}
	return out
}

// walk_stmt_exprs walks the expressions of `stmt_id` and rewrites any `or { }` block or `!`.
fn (dw &DeferWalker) walk_stmt_exprs(code_ast &ast.Ast, stmt_id ast.StmtId) {
	if stmt_id == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	if stmt.kind == .decl {
		dw.walk_expr(code_ast, stmt.data.decl.value)
		return
	}
	if stmt.kind == .expr_stmt || stmt.kind == .return_stmt || stmt.kind == .print_stmt {
		dw.walk_expr(code_ast, stmt.data.es.expr)
		return
	}
	if stmt.kind == .assert_stmt {
		dw.walk_expr(code_ast, stmt.data.es.expr)
		dw.walk_expr(code_ast, stmt.data.es.message)
		return
	}
	if stmt.kind == .for_stmt {
		dw.walk_stmt_exprs(code_ast, stmt.data.for.init)
		dw.walk_expr(code_ast, stmt.data.for.cond)
		dw.walk_expr(code_ast, stmt.data.for.incr)
	}
}

// walk_expr walks `expr_id` recursively and rewrites any `or { }` block or `!`.
fn (dw &DeferWalker) walk_expr(code_ast &ast.Ast, expr_id ast.ExprId) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	if expr.kind == .call {
		dw.walk_expr(code_ast, expr.data.call.left)
		for _, arg in expr.data.call.exprs {
			dw.walk_expr(code_ast, arg)
		}
		if expr.data.call.or_block != ast.c_nothing {
			dw.rewrite_branch(code_ast, expr.data.call.or_block)
		} else if expr.data.call.propagate {
			dw.desugar_propagate_call(code_ast, expr_id, expr)
		}
		return
	}
	if expr.kind == .infix || expr.kind == .assign {
		dw.walk_expr(code_ast, expr.data.infix.left)
		dw.walk_expr(code_ast, expr.data.infix.right)
		return
	}
	if expr.kind == .prefix {
		dw.walk_expr(code_ast, expr.data.prefix.right)
		return
	}
	if expr.kind == .index {
		dw.walk_expr(code_ast, expr.data.index.left)
		dw.walk_expr(code_ast, expr.data.index.right)
		if expr.data.index.or_block != ast.c_nothing {
			dw.rewrite_branch(code_ast, expr.data.index.or_block)
		}
		return
	}
	if expr.kind == .member {
		dw.walk_expr(code_ast, expr.data.ident.left)
		return
	}
	if expr.kind == .group || expr.kind == .cast_expr {
		dw.walk_expr(code_ast, expr.data.group.left)
		return
	}
	if expr.kind == .array_init {
		for _, e in expr.data.array_ini.exprs {
			dw.walk_expr(code_ast, e)
		}
		dw.walk_expr(code_ast, expr.data.array_ini.init_id)
		dw.walk_expr(code_ast, expr.data.array_ini.cap_id)
		dw.walk_expr(code_ast, expr.data.array_ini.len_id)
		dw.walk_expr(code_ast, expr.data.array_ini.alloc_id)
		return
	}
	if expr.kind == .map_init {
		for _, kv in expr.data.map_ini.kvs {
			dw.walk_expr(code_ast, kv.key)
			dw.walk_expr(code_ast, kv.value)
		}
		dw.walk_expr(code_ast, expr.data.map_ini.alloc_id)
		return
	}
	if expr.kind == .struct_init {
		for _, f in expr.data.struct_ini.kvs {
			dw.walk_expr(code_ast, f.value)
		}
		return
	}
	if expr.kind == .string_inter {
		for _, e in code_ast.sinter_data(expr).exprs {
			dw.walk_expr(code_ast, e)
		}
		return
	}
	if expr.kind == .if_expr {
		dw.walk_expr(code_ast, expr.data.if.match_expr)
		dw.walk_expr(code_ast, expr.data.if.cond)
		dw.rewrite_if_expr(code_ast, expr)
	}
}

// desugar_propagate_call desugars `f()!` into `f() or { <cleanups> return err }`.
fn (dw &DeferWalker) desugar_propagate_call(code_ast &ast.Ast, expr_id ast.ExprId, call ast.Expr) {
	if dw.entries.len == 0 {
		return
	}
	ort := dw.cat.call_option_result(code_ast, call) or { return }
	block_body := []ast.StmtId{cap: 4, @allocator: code_ast.allocator}
	dw.append_all_cleanups(code_ast, block_body, call.pos)
	reraise := if dw.cat.types_reg.kind_of(ort) == .option {
		code_ast.make_expr(ast.Expr{
			kind:    .nil_lit
			pos:     call.pos
			is_none: true
		})
	} else {
		ast_ident(code_ast, w.c_or_err_ident, dw.fn_scope_id, call.pos)
	}
	block_body << code_ast.make_stmt(ast.Stmt{
		kind: .return_stmt
		pos:  call.pos
		data: ast.StmtData{
			es: ast.ExprStmtData{expr: reraise}
		}
	})
	or_block := code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  call.pos
		data: ast.StmtData{
			block: ast.BlockData{is_scoped: false, scope_id: dw.fn_scope_id, body: block_body}
		}
	})
	code_ast.set_expr(expr_id, ast.Expr{
		kind: .call
		pos:  call.pos
		data: ast.ExprData{
			call: ast.CallData{
				left:       call.data.call.left
				scope_id:   call.data.call.scope_id
				or_block:   or_block
				propagate:  false
				is_spawn:   call.data.call.is_spawn
				thread_tid: call.data.call.thread_tid
				exprs:      call.data.call.exprs
				poly_args:  call.data.call.poly_args
			}
		}
	})
}

fn (dw &DeferWalker) register_defer(code_ast &ast.Ast, stmt ast.Stmt, out []ast.StmtId) {
	flag_ident := dw.cat.facts.intern('${c_defer_flag_prefix}${dw.cat.temp_id(code_ast)}'@(dw.cat.allocator))

	dw.cat.facts.stats.defer.defer_stmt--

	if stmt.data.defer.defer_fn_mode {
		captures := dw.defer_captures(code_ast, flag_ident, stmt.data.defer.stmt_body)
		if dw.loops.len > 0 || captures.len > 0 {
			dw.register_counted_defer(code_ast, stmt, flag_ident, captures, out)
			return
		}
	}
	dw.register_bool_var(flag_ident)

	if stmt.data.defer.defer_fn_mode {
		// a `defer(fn)` cleanup belongs to the function frame, which is frame 0 - it goes in
		// at the end of that frame, and every frame after it starts one entry later
		at := if dw.frame_starts.len > 1 {
			dw.frame_starts[1]
		} else {
			dw.entries.len
		}
		dw.entries.insert(at, DeferEntry{
			flag: flag_ident
			body: stmt.data.defer.stmt_body
		})
		dw.shift_frame_starts()
		dw.fn_preamble << dw.make_flag_decl(code_ast, flag_ident, stmt.pos)
	} else {
		dw.entries << DeferEntry{
			flag: flag_ident
			body: stmt.data.defer.stmt_body
		}
		out << dw.make_flag_decl(code_ast, flag_ident, stmt.pos)
	}
	out << dw.make_flag_set_true(code_ast, flag_ident, stmt.pos)
	if stmt.data.defer.uses_returned {
		dw.declare_returned_var(code_ast, stmt.pos)
	}
}

// defer_captures returns the nested scope variables the `defer(fn)` body `body_id` use.
fn (dw &DeferWalker) defer_captures(code_ast &ast.Ast, flag_ident string, body_id ast.StmtId) []DeferCapture {
	al := dw.cat.allocator
	body_scope := dw.stmt_scope_id(code_ast, body_id)
	idents := []ast.ExprId{@allocator: al}
	code_ast.collect_idents_in_stmt(body_id, idents)
	captures := []DeferCapture{@allocator: al}
	for _, id in idents {
		ident := code_ast.expr(id).data.ident
		r := dw.cat.facts.find_object(ident.value, ident.scope_id)
		if !r.found() {
			continue
		}
		obj := dw.cat.facts.object_at(r.si, r.oi)
		if obj.kind != .var_obj || obj.tid <= 0 {
			continue
		}
		decl_scope := dw.cat.facts.scopes[r.si].name
		if !decl_scope.starts_with('${dw.fn_scope_id}.'@temp) || decl_scope == body_scope
			|| decl_scope.starts_with('${body_scope}.'@temp) {
			continue
		}
		ci := dw.capture_index(captures, ident.value, decl_scope)
		if ci < 0 {
			captures << DeferCapture{
				ident:            ident.value
				run_values_ident: dw.cat.facts.intern('${flag_ident}_${ident.value}'@(al))
				run_value_ident:  dw.cat.facts.intern('${flag_ident}_${ident.value}_v'@(al))
				tid:              obj.tid
				decl_scope:       decl_scope
			}
			ci = captures.len - 1
		}
		renamed := code_ast.expr(id) // NOTE: W does not allow shadowing `ident`
		renamed.data.ident.value = captures[ci].run_value_ident
		code_ast.set_expr(id, renamed)
	}
	idents.free()
	return captures
}

// capture_index returns the index of `ident` of `decl_scope` in `captures`, or `-1`.
fn (dw &DeferWalker) capture_index(captures []DeferCapture, ident string, decl_scope string) int {
	for i, c in captures {
		if c.ident == ident && c.decl_scope == decl_scope {
			return i
		}
	}
	return -1
}

// stmt_scope_id returns the scope of `id`.
fn (dw &DeferWalker) stmt_scope_id(code_ast &ast.Ast, id ast.StmtId) string {
	st := code_ast.stmt(id)
	return if st.kind == .block { st.data.block.scope_id } else { dw.fn_scope_id }
}

fn (dw &DeferWalker) register_counted_defer(code_ast &ast.Ast, stmt ast.Stmt, flag_ident string, captures []DeferCapture, out []ast.StmtId) {
	pos := stmt.pos
	int_tid := dw.cat.types_reg.add_primitive(.int)
	dw.cat.upsert_var(dw.fn_scope_id, flag_ident, int_tid) or { panic('(${@code.file}:${@code.line}) ${err.msg()}') }
	dw.fn_preamble << ast_decl_typed(code_ast, flag_ident, ast_literal(code_ast, .integer, '0', pos), int_tid, dw.fn_scope_id, pos)
	body_scope := dw.stmt_scope_id(code_ast, stmt.data.defer.stmt_body)
	site_scope := body_scope.all_before_last('.')
	for _, capture in captures {
		run_values_tid := dw.cat.types_reg.add_array(capture.tid)
		dw.cat.upsert_var(dw.fn_scope_id, capture.run_values_ident, run_values_tid) or {
			panic('(${@code.file}:${@code.line}) ${err.msg()}')
		}
		dw.cat.upsert_var(dw.fn_scope_id, capture.run_value_ident, capture.tid) or {
			panic('(${@code.file}:${@code.line}) ${err.msg()}')
		}
		init := code_ast.make_expr(ast.Expr{
			kind: .array_init
			pos:  pos
			data: ast.ExprData{
				// NOTE: `ArrayInitData.tid` is the element type
				array_ini: ast.ArrayInitData{
					tid: capture.tid
				}
			}
		})
		dw.fn_preamble << dw.counted_stmt(code_ast, ast_decl(code_ast, capture.run_values_ident, init, dw.fn_scope_id, pos))
		push := ast_infix(code_ast, ast_ident(code_ast, capture.run_values_ident, dw.fn_scope_id, pos), token.make(.left_shift, '<<', pos), ast_ident(code_ast, capture.ident, site_scope, pos), pos)
		out << dw.counted_stmt(code_ast, ast_expr_stmt(code_ast, push, pos))
	}
	out << ast_increment(code_ast, flag_ident, dw.fn_scope_id, pos)
	for _, capture in captures {
		dw.register_capture_update(code_ast, flag_ident, capture, pos)
	}
	// NOTE: `defer(fn)` cleanup happens in function frame (see `register_defer`)
	at := if dw.frame_starts.len > 1 {
		dw.frame_starts[1]
	} else {
		dw.entries.len
	}
	dw.entries.insert(at, DeferEntry{
		flag:             flag_ident
		body:             stmt.data.defer.stmt_body
		is_flag_counting: true
		captures:         captures
	})
	dw.shift_frame_starts()
	if stmt.data.defer.uses_returned {
		dw.declare_returned_var(code_ast, pos)
	}
}

fn (dw &DeferWalker) register_capture_update(code_ast &ast.Ast, flag_ident string, capture DeferCapture, pos w.Pos) {
	fi := dw.frame_scopes.len - 1
	for fi > 0 && dw.frame_scopes[fi] != capture.decl_scope {
		fi--
	}
	if fi == 0 {
		panic('(${@code.file}:${@code.line}) no frame for the scope "${capture.decl_scope}" of `${capture.ident}`')
	}
	cursor := dw.cat.facts.intern('${capture.run_values_ident}_from'@(dw.cat.allocator))
	int_tid := dw.cat.types_reg.add_primitive(.int)
	dw.cat.upsert_var(capture.decl_scope, cursor, int_tid) or { panic('(${@code.file}:${@code.line}) ${err.msg()}') }
	dw.frame_preambles[fi] << ast_decl_typed(code_ast, cursor, ast_ident(code_ast, flag_ident, dw.fn_scope_id, pos), int_tid, capture.decl_scope, pos)

	// update at the end of frame `fi`
	at := if fi + 1 < dw.frame_starts.len { dw.frame_starts[fi + 1] } else { dw.entries.len }
	dw.entries.insert(at, DeferEntry{
		flag:                flag_ident
		is_update_capturing: true
		cursor:              cursor
		capture:             capture
	})
	for i := fi + 1; i < dw.frame_starts.len; i++ {
		dw.frame_starts[i] = dw.frame_starts[i] + 1
	}
}

// counted_stmt is for adding sugar nodes of generated `id`s.
fn (dw &DeferWalker) counted_stmt(code_ast &ast.Ast, id ast.StmtId) ast.StmtId {
	dw.cat.facts.stats.add(stats_stmt(code_ast, code_ast.stmt(id)))
	return id
}

// shift_frame_starts moves every frame start but the outermost one up, after a `defer(fn)`
// entry was inserted at the front of the function frame.
fn (dw &DeferWalker) shift_frame_starts() {
	for i := 1; i < dw.frame_starts.len; i++ {
		dw.frame_starts[i] = dw.frame_starts[i] + 1
	}
}

// declare_returned_var declares the `$returned` variable in the function preamble.
fn (dw &DeferWalker) declare_returned_var(code_ast &ast.Ast, pos w.Pos) {
	if dw.returned_declared {
		return
	}
	if dw.return_type <= 0 {
		code_ast.errors << w.make_error(.cat, '`\$returned` is only allowed in `defer` blocks of functions that return a value',
			pos: pos
		)
		return
	}

	dw.returned_declared = true
	default_expr := dw.cat.make_type_default_expr(code_ast, dw.return_type, dw.fn_scope_id)
	dw.fn_preamble << ast_decl_typed(code_ast, w.c_defer_returned_ident, default_expr, dw.return_type, dw.fn_scope_id, pos)
	dw.cat.upsert_var(dw.fn_scope_id, w.c_defer_returned_ident, dw.return_type) or {}
}

fn (dw &DeferWalker) expand_return(code_ast &ast.Ast, stmt_id ast.StmtId, stmt ast.Stmt) ast.StmtId {
	if dw.entries.len == 0 {
		return stmt_id
	}

	block_body := []ast.StmtId{cap: 4, @allocator: code_ast.allocator}
	return_expr := stmt.data.es.expr
	is_kind_return := false
	if stmt.data.es.expr != ast.c_nothing {
		rexpr := code_ast.expr(stmt.data.es.expr)
		is_kind_return = (rexpr.kind == .nil_lit && rexpr.is_none) || code_ast.is_error_call(rexpr) || (rexpr.kind == .ident && rexpr.data.ident.value == w.c_or_err_ident)
	}
	if stmt.data.es.expr != ast.c_nothing && !is_kind_return {
		if dw.returned_declared {
			// assigns return value to the `$returned` variable so defer bodies can get to it
			left := ast_ident(code_ast, w.c_defer_returned_ident, dw.fn_scope_id, stmt.pos)
			block_body << ast_expr_stmt(code_ast, ast_assign(code_ast, left, stmt.data.es.expr, stmt.pos), stmt.pos)
			return_expr = ast_ident(code_ast, w.c_defer_returned_ident, dw.fn_scope_id, stmt.pos)
		} else {
			tmp_ident := dw.cat.facts.intern('${c_defer_ret_prefix}${dw.cat.temp_id(code_ast)}'@(dw.cat.allocator))
			dw.register_unknown_var(tmp_ident)
			block_body << ast_decl(code_ast, tmp_ident, stmt.data.es.expr, dw.fn_scope_id, stmt.pos)
			return_expr = ast_ident(code_ast, tmp_ident, dw.fn_scope_id, stmt.pos)
		}
	}
	if stmt.data.es.expr != ast.c_nothing {
		rexpr := code_ast.expr(stmt.data.es.expr)
		if code_ast.is_error_call(rexpr) && rexpr.data.call.exprs.len > 0 {
			// evaluate `msg` in `return error(msg)` before defer
			tmp_ident := dw.cat.facts.intern('${c_defer_ret_prefix}${dw.cat.temp_id(code_ast)}'@(dw.cat.allocator))
			string_tid := dw.cat.types_reg.tid_string()
			dw.cat.upsert_var(dw.fn_scope_id, tmp_ident, string_tid) or {
				panic('(${@code.file}:${@code.line}) ${err.msg()}'@error)
			}
			block_body << ast_decl_typed(code_ast, tmp_ident, rexpr.data.call.exprs[0], string_tid, dw.fn_scope_id, stmt.pos)
			args := rexpr.data.call.exprs.clone(code_ast.allocator)
			args[0] = ast_ident(code_ast, tmp_ident, dw.fn_scope_id, stmt.pos)
			rexpr.data.call.exprs = args
			code_ast.set_expr(stmt.data.es.expr, rexpr)
		}
	}

	dw.append_all_cleanups(code_ast, block_body, stmt.pos)

	block_body << code_ast.make_stmt(ast.Stmt{
		kind: .return_stmt
		pos:  stmt.pos
		data: ast.StmtData{
			es: ast.ExprStmtData{expr: return_expr}
		}
	})

	return code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  stmt.pos
		data: ast.StmtData{
			block: ast.BlockData{is_scoped: false, scope_id: dw.fn_scope_id, body: block_body}
		}
	})
}

// expand_loop_exit returns the `break` / `continue` `stmt_id` *after* frame cleanups.
fn (dw &DeferWalker) expand_loop_exit(code_ast &ast.Ast, stmt_id ast.StmtId, label string, pos w.Pos) ast.StmtId {
	frame := -1
	for i := dw.loops.len - 1; i >= 0; i-- {
		if label == '' || dw.loops[i].label == label {
			frame = dw.loops[i].frame
			break
		}
	}
	if frame < 0 || frame >= dw.frame_starts.len || dw.frame_starts[frame] >= dw.entries.len {
		return stmt_id
	}
	block_body := []ast.StmtId{cap: 4, @allocator: code_ast.allocator}
	for i := dw.entries.len - 1; i >= dw.frame_starts[frame]; i-- {
		block_body << dw.make_cleanup(code_ast, dw.entries[i], pos)
	}
	block_body << stmt_id
	return code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{is_scoped: false, scope_id: dw.fn_scope_id, body: block_body}
		}
	})
}

fn (dw &DeferWalker) rewrite_scoped_block(code_ast &ast.Ast, stmt_id ast.StmtId, block ast.Stmt) {
	dw.push_frame(block.data.block.scope_id)
	inner := dw.rewrite_body(code_ast, block.data.block.body)
	preamble := dw.frame_preambles[dw.frame_preambles.len - 1].clone(code_ast.allocator)
	dw.close_frame(code_ast, inner, block.pos)
	if preamble.len > 0 {
		for _, id in inner {
			preamble << id
		}
		inner.free()
		inner = preamble
	} else {
		preamble.free()
	}
	old_body := block.data.block.body
	code_ast.set_stmt(stmt_id, ast.Stmt{
		kind: .block
		pos:  block.pos
		data: ast.StmtData{
			block: ast.BlockData{
				is_scoped: block.data.block.is_scoped
				scope_id:  block.data.block.scope_id
				body:      inner
			}
		}
	})
	old_body.free()
}

fn (dw &DeferWalker) rewrite_branch(code_ast &ast.Ast, branch_stmt_id ast.StmtId) {
	if branch_stmt_id == ast.c_nothing {
		return
	}
	branch_stmt := code_ast.stmt(branch_stmt_id)
	if branch_stmt.kind != .block {
		return
	}
	dw.rewrite_scoped_block(code_ast, branch_stmt_id, branch_stmt)
}

fn (dw &DeferWalker) rewrite_if_expr(code_ast &ast.Ast, expr ast.Expr) {
	dw.rewrite_branch(code_ast, expr.data.if.body)
	for _, elseif in expr.data.if.elseif {
		dw.rewrite_branch(code_ast, elseif.body)
	}
	if expr.data.if.else_id != ast.c_nothing {
		dw.rewrite_branch(code_ast, expr.data.if.else_id)
	}
}

fn (dw &DeferWalker) append_all_cleanups(code_ast &ast.Ast, body []ast.StmtId, pos w.Pos) {
	for i := dw.entries.len - 1; i >= 0; i-- {
		body << dw.make_cleanup(code_ast, dw.entries[i], pos)
	}
}

fn (dw &DeferWalker) close_function_frame(code_ast &ast.Ast, body []ast.StmtId, pos w.Pos) {
	if body.len > 0 && ends_with_return(code_ast, body[body.len - 1]) {
		dw.pop_frame()
		return
	}
	dw.close_frame(code_ast, body, pos)
}

// ends_with_return returns `true` if `id` is a `return` or a block ending in one (a `return` from `expand_return`).
fn ends_with_return(code_ast &ast.Ast, id ast.StmtId) bool {
	st := code_ast.stmt(id)
	if st.kind == .return_stmt {
		return true
	}
	if st.kind == .block && st.data.block.body.len > 0 {
		return ends_with_return(code_ast, st.data.block.body[st.data.block.body.len - 1])
	}
	return false
}

fn (dw &DeferWalker) prepend_preamble(body []ast.StmtId) []ast.StmtId {
	if dw.fn_preamble.len == 0 {
		return body
	}
	combined := []ast.StmtId{cap: dw.fn_preamble.len + body.len, @allocator: body.allocator}
	for _, id in dw.fn_preamble {
		combined << id
	}
	for _, id in body {
		combined << id
	}
	body.free()
	return combined
}

fn (dw &DeferWalker) make_flag_decl(code_ast &ast.Ast, ident string, pos w.Pos) ast.StmtId {
	value := ast_literal(code_ast, .bool, 'false', pos)
	return ast_decl_typed(code_ast, ident, value, dw.cat.types_reg.add_primitive(.bool), dw.fn_scope_id, pos)
}

fn (dw &DeferWalker) make_flag_set_true(code_ast &ast.Ast, ident string, pos w.Pos) ast.StmtId {
	left := ast_ident(code_ast, ident, dw.fn_scope_id, pos)
	right := ast_literal(code_ast, .bool, 'true', pos)
	return ast_expr_stmt(code_ast, ast_assign(code_ast, left, right, pos), pos)
}

// make_cleanup returns the cleanup of `entry`.
fn (dw &DeferWalker) make_cleanup(code_ast &ast.Ast, entry DeferEntry, pos w.Pos) ast.StmtId {
	if entry.is_update_capturing {
		return dw.make_capture_update(code_ast, entry, pos)
	}
	if !entry.is_flag_counting {
		return dw.make_cleanup_if(code_ast, entry.flag, entry.body, pos)
	}
	al := code_ast.allocator
	// NOTE: one run of the body per count, each run reads its values from the `run_values_ident` arrays
	body_id := dw.cleanup_body(code_ast, entry.body)
	run := []ast.StmtId{cap: entry.captures.len + 1, @allocator: al}
	for _, capture in entry.captures {
		value := ast_index(code_ast, ast_ident(code_ast, capture.run_values_ident, dw.fn_scope_id, pos), ast_ident(code_ast, entry.flag, dw.fn_scope_id, pos), pos)
		run << dw.counted_stmt(code_ast, ast_decl_typed(code_ast, capture.run_value_ident, value, capture.tid, dw.fn_scope_id, pos))
	}
	run << body_id
	run_block := code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{is_scoped: true, scope_id: dw.stmt_scope_id(code_ast, entry.body), body: run}
		}
	})
	loop_body := []ast.StmtId{cap: 2, @allocator: al}
	loop_body << ast_decrement(code_ast, entry.flag, dw.fn_scope_id, pos)
	loop_body << run_block
	loop_block := code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{is_scoped: false, scope_id: dw.fn_scope_id, body: loop_body}
		}
	})
	cond := ast_infix(code_ast, ast_ident(code_ast, entry.flag, dw.fn_scope_id, pos), token.make(.gt, '>', pos), ast_literal(code_ast, .integer, '0', pos), pos)
	cleanup := []ast.StmtId{cap: entry.captures.len + 1, @allocator: al}
	cleanup << code_ast.make_stmt(ast.Stmt{
		kind: .for_stmt
		pos:  pos
		data: ast.StmtData{
			for: ast.ForData{
				cond:      cond
				stmt_body: loop_block
				style:     .while
			}
		}
	})
	for _, capture in entry.captures {
		cleanup << dw.counted_stmt(code_ast, ast_expr_stmt(code_ast, ast_method_call(code_ast, capture.run_values_ident, 'free', []ast.ExprId{}, dw.fn_scope_id, pos), pos))
	}
	return code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{is_scoped: false, scope_id: dw.fn_scope_id, body: cleanup}
		}
	})
}

fn (dw &DeferWalker) make_capture_update(code_ast &ast.Ast, entry DeferEntry, pos w.Pos) ast.StmtId {
	scope_id := entry.capture.decl_scope
	slot := ast_index(code_ast, ast_ident(code_ast, entry.capture.run_values_ident, dw.fn_scope_id, pos), ast_ident(code_ast, entry.cursor, scope_id, pos), pos)
	set := dw.counted_stmt(code_ast, ast_expr_stmt(code_ast, ast_assign(code_ast, slot, ast_ident(code_ast, entry.capture.ident, scope_id, pos), pos), pos))
	next := ast_increment(code_ast, entry.cursor, scope_id, pos)
	cond := ast_infix(code_ast, ast_ident(code_ast, entry.cursor, scope_id, pos), token.make(.lt, '<', pos), ast_ident(code_ast, entry.flag, dw.fn_scope_id, pos), pos)
	body := []ast.StmtId{cap: 2, @allocator: code_ast.allocator}
	body << set
	body << next
	loop_block := code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  pos
		data: ast.StmtData{
			block: ast.BlockData{is_scoped: false, scope_id: scope_id, body: body}
		}
	})
	return code_ast.make_stmt(ast.Stmt{
		kind: .for_stmt
		pos:  pos
		data: ast.StmtData{
			for: ast.ForData{
				cond:      cond
				stmt_body: loop_block
				style:     .while
			}
		}
	})
}

fn (dw &DeferWalker) make_cleanup_if(code_ast &ast.Ast, flag_ident string, body_stmt_id ast.StmtId, pos w.Pos) ast.StmtId {
	cond := ast_ident(code_ast, flag_ident, dw.fn_scope_id, pos)
	if_expr := code_ast.make_expr(ast.Expr{
		kind: .if_expr
		pos:  pos
		data: ast.ExprData{
			if: ast.IfExprData{
				is_expr:    false
				match_expr: ast.c_nothing
				cond:       cond
				body:       dw.cleanup_body(code_ast, body_stmt_id)
				else_id:    ast.c_nothing
			}
		}
	})
	return ast_expr_stmt(code_ast, if_expr, pos)
}

// cleanup_body returns the defer body `body_stmt_id` for one cleanup: the body itself the first
// time, a copy for every other exit path. Each exit runs the body, and the later rewrites
// (e.g. the `arr.pop()` desugar) rewrite nodes in place, so no two cleanups may share one.
fn (dw &DeferWalker) cleanup_body(code_ast &ast.Ast, body_stmt_id ast.StmtId) ast.StmtId {
	if body_stmt_id !in dw.emitted_bodies {
		dw.emitted_bodies[body_stmt_id] = true
		return body_stmt_id
	}
	copy_id := code_ast.copy_stmt(body_stmt_id)
	// Account for the sugar nodes the copy brought along
	dw.cat.facts.stats.add(stats_stmt(code_ast, code_ast.stmt(copy_id)))
	return copy_id
}

fn (dw &DeferWalker) register_bool_var(ident string) {
	dw.cat.upsert_var(dw.fn_scope_id, ident, dw.cat.types_reg.add_primitive(.bool)) or {}
}

fn (dw &DeferWalker) register_unknown_var(ident string) {
	dw.cat.upsert_var(dw.fn_scope_id, ident, dw.cat.types_reg.tid_unknown()) or {}
}
