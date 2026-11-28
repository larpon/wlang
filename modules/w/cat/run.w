// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import hash.fnv1a
$import os
$import strconv
$import term.message
$import w
$import w.ast
$import w.bytecode
$import w.cgen
$import w.facts
$import w.jit
$import w.target
$import w.types
$import w.vm

$if @d.time_cat || @d.time_all {
	$import time
}

// Run is a `$run` expression waiting to be executed.
pub struct Run {
	unit     &Unit = nil
	expr     ast.ExprId
	key      string // declaration key of `$run` call
	decl_key string // key of declaration containing `$run` poly fn instance has own
}

// has_run_const returns `true` if `id` uses a `::` constant set by `$run`.
fn (c &Cat) has_run_const(unit &Unit, scope_id string, id ast.ExprId) bool {
	a := unit.code_ast
	e := a.expr(id)
	match e.kind {
		.ident {
			const_id := c.comptime_const_value(unit, e.data.ident.value) or { return false }
			const_expr := unit.code_ast.expr(const_id)
			return const_expr.kind == .comptime_expr && const_expr.data.ct.ct_ident == .run
		}
		.group {
			return c.has_run_const(unit, scope_id, e.data.group.left)
		}
		.infix {
			has_left_run :: c.has_run_const(unit, scope_id, e.data.infix.left)
			has_right_run :: c.has_run_const(unit, scope_id, e.data.infix.right)
			return has_left_run || has_right_run
		}
		.string_inter {
			has_run := false
			for part_id in a.sinter_data(e).exprs {
				if c.has_run_const(unit, scope_id, part_id) {
					has_run = true
				}
			}
			return has_run
		}
		else {
			return false
		}
	}
}

// run_comptime_const runs the `$run` of top-level constant `ident` if its value `const_id` is not known yet.
fn (c &Cat) run_comptime_const(unit &Unit, ident string, const_id ast.ExprId) ! {
	const_unit := if ident in unit.comptime_consts { unit } else { c.program }
	if !c.is_run_expr(const_unit, const_id) {
		return
	}
	if !c.is_values_declared {
		c.is_decl_delayed = true
		return error('`\$run` constant `${ident}` is used before all declarations are known'@error)
	}
	sym := c.lookup_top(const_unit, ident) or { return error('unknown `\$run` constant `${ident}`'@error) }
	if sym.key in c.running_const_keys {
		return error('`\$run` constant `${ident}` depends on its own value'@error)
	}
	c.running_const_keys[sym.key] = true
	saved :: c.fn_ctx
	had_errors :: c.has_errors
	c.layout = c.facts.data_layout()
	c.require_root(sym)
	c.check_queued_decls()
	c.rewrite_pending()
	c.prepare_entry()
	c.check_queued_decls()
	c.rewrite_pending()
	c.fn_ctx = saved
	if had_errors || !c.has_errors {
		c.run_comptime()
		c.fn_ctx = saved
	}
	c.running_const_keys.delete(sym.key)
	if c.is_run_expr(const_unit, const_id) {
		return error('`\$run` constant `${ident}` has no value'@error)
	}
}

// is_run_expr returns `true` if `id` of `unit` is a `$run` expression.
fn (c &Cat) is_run_expr(unit &Unit, id ast.ExprId) bool {
	e := unit.code_ast.expr(id)
	return e.kind == .comptime_expr && e.data.ct.ct_ident == .run
}

// make_comptime_value_run_call runs fn call `id` of compile time code like a `$if` condition on the VM and returns its value.
fn (c &Cat) make_comptime_value_run_call(unit &Unit, id ast.ExprId) !ComptimeValue {
	if c.fn_ctx.unit != unit {
		return error('unsupported compile time call'@error)
	}
	a := unit.code_ast

	for child_id in a.child_exprs(id, c.allocator) {
		c.inline_comptime_locals(a, child_id)!
	}
	e := a.expr(id)
	call :: a.make_expr(e)
	a.set_expr(id, ast.Expr{
		kind: .comptime_expr
		pos:  e.pos
		data: ast.ExprData{ct: ast.ComptimeExprData{ct_ident: .run, left: call}}
	})
	saved :: c.fn_ctx
	first_run :: int(c.comptime_runs.len)
	tid :: c.check_expr(id, 0)
	if tid <= 0 || c.has_errors {
		return error('unsupported compile time call'@error)
	}
	c.layout = c.facts.data_layout()
	c.check_queued_decls()
	c.rewrite_pending()
	c.prepare_entry()
	c.check_queued_decls()
	c.rewrite_pending()
	c.fn_ctx = saved
	// only `$run`s of this call (others might still be checked). Currently the VM run them without building and starting a program
	saved_backend :: c.comptime_backend
	c.comptime_backend = if saved_backend == .jit { .jit } else { .vm }
	for run_index := first_run; run_index < int(c.comptime_runs.len) && !c.has_errors; run_index++ {
		c.run_in_order(run_index)
	}
	c.comptime_backend = saved_backend
	c.fn_ctx = saved
	if c.has_errors {
		return error('compile time call failed'@error)
	}
	return c.make_comptime_value_eval(unit, unit.scope_id, id, true)
}

// inline_comptime_locals replaces locals in expression `id` with copies of their compile time values.
fn (c &Cat) inline_comptime_locals(a &ast.Ast, id ast.ExprId) ! {
	e :: a.expr(id)
	if e.kind == .ident {
		local_index :: c.find_local(e.data.ident.value)
		if local_index < 0 {
			return
		}
		value_id :: c.fn_ctx.locals[local_index].comptime_value
		if value_id == ast.c_nothing {
			return error('`${e.data.ident.value}` is not known at compile time, declare it with `::`'@error)
		}
		a.set_expr(id, a.expr(a.copy_expr(value_id)))
		c.inline_comptime_locals(a, id)!
		return
	}
	for child_id in a.child_exprs(id, c.allocator) {
		c.inline_comptime_locals(a, child_id)!
	}
}

// run_comptime executes all `$run` calls not executed yet.
fn (c &Cat) run_comptime() {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			c.trace_time('run_comptime', sw.elapsed().nanoseconds())
		}
	}
	for c.executed_run_count < int(c.comptime_runs.len) {
		run_index := c.executed_run_count
		c.executed_run_count++
		c.run_in_order(run_index)
		if c.has_errors {
			return
		}
	}
}

// run_in_order executes `$run` call `run_index` after `$run` constants used by its code.
fn (c &Cat) run_in_order(run_index int) {
	if run_index in c.finished_run_indexes {
		return
	}
	c.finished_run_indexes[run_index] = true
	live :: c.reachable_from(c.comptime_runs[run_index].key)
	for j := 0; j < int(c.comptime_runs.len); j++ {
		if j !in c.finished_run_indexes {
			const_key := c.run_const_key(c.comptime_runs[j])
			if const_key != '' && const_key in live {
				c.run_in_order(j)
				if c.has_errors {
					return
				}
			}
		}
	}
	$if @d.time_cat || @d.time_all {
		sw_run := time.new_stopwatch()
		c.run_exec(c.comptime_runs[run_index])
		c.trace_time('run_exec', sw_run.elapsed().nanoseconds())
	} $else {
		c.run_exec(c.comptime_runs[run_index])
	}
}

// run_const_key returns key of top-level constant initialized by `run`, or `''`.
fn (c &Cat) run_const_key(run Run) string {
	unit :: run.unit
	for ident, value_id in unit.comptime_consts {
		if value_id == run.expr && ident in unit.syms {
			return unit.syms[ident].key
		}
	}
	return ''
}

// run_exec executes `$run` call of `run` and replaces it with its result.
fn (c &Cat) run_exec(run Run) {
	run_unit := run.unit
	a := run_unit.code_ast
	e :: a.expr(run.expr)
	call := e.data.ct.left
	tid := run_unit.types.get(call)
	issue :: if c.type_ref_count(tid) > 0 {
		'a reference to "${c.type_source_name(c.ts.with_refs(tid, c.type_ref_count(tid) - 1))}"'@(c.allocator)
	} else {
		c.type_run_issue(tid)
	}
	if issue != '' {
		reason :: ': ${issue}'@(c.allocator)
		c.error('(${@code.file}:${@code.line}) compile time `\$run` function "${c.run_fn_name(run_unit, call)}" returns "${c.type_source_name(tid)}". Only values of primitives, `string`, structs and fixed-size arrays of those are supported (no references)${reason}'@error, e.pos)
		return
	}
	results := c.comptime_exec_results
	result_key :: if results != nil { c.run_result_key(e.pos, run.decl_key) } else { '' }
	if results != nil && results.is_reuse {
		for result in results.values {
			if result.key == result_key {
				c.run_reuse(run, tid, result.value, e.pos)
				return
			}
		}
	}
	// call is compiled as is, with arguments rewritten and struct defaults filled in
	saved_rewrite_ctx :: c.fn_ctx
	c.fn_ctx = c.make_fn_ctx(run_unit, '', run.key, 0)
	c.fn_ctx.pre_stmts = []ast.StmtId{@allocator: c.fn_ctx.unit.code_ast.allocator}
	c.rewrite_expr(call)
	call_pre_stmts := c.fn_ctx.pre_stmts
	c.fn_ctx = saved_rewrite_ctx
	// rewritten call can use more decls, like `__new_array` of an array literal
	c.check_queued_decls()
	c.rewrite_pending()
	live := c.reachable_from(run.key)
	// code run by `$run` can not use constant initialized by `$run`
	for from, tos in c.use_edges {
		if from != run.key && from in live && run.key in tos {
			c.error('(${@code.file}:${@code.line}) compile time `\$run` function "${c.run_fn_name(run_unit, call)}" depend on constant "${facts.last_scope_segment(from)}" it produces'@error, e.pos)
			return
		}
	}
	for live_key, _ in c.reachable_from_except(c.entry_key, c.main_key()) {
		live[live_key] = true
	}
	saved := []SavedBody{cap: int(c.units.len), @allocator: c.allocator}
	for unit in c.units {
		saved << SavedBody{
			unit: unit
			body: unit.code_ast.body
		}
	}
	saved_builtin_end :: c.builtin_stmt_count
	// call initializes `$run` constant of a module and program returns the constant
	return_id := call
	saved_run := a.expr(run.expr)
	name := ''
	if !run_unit.is_program {
		for ident, value_id in run_unit.comptime_consts {
			if value_id == run.expr && ident in run_unit.syms {
				name = ident
			}
		}
	}
	hidden_body := []ast.StmtId{}
	if name == '' && !run_unit.is_program {
		name = '__w_run_${int(run.expr)}'@(c.allocator)
		key :: c.facts.intern('${run_unit.scope_id}.${name}'@(c.facts.allocator))
		hidden_sid := a.make_stmt(ast.Stmt{
			kind: .decl
			pos:  e.pos
			data: ast.StmtData{
				decl: ast.DeclData{
					ident:    name
					scope_id: run_unit.scope_id
					value:    run.expr
				}
			}
		})
		run_unit.syms[name] = Sym{
			kind:          .variable
			tid:           tid
			unit:          run_unit
			stmt:          hidden_sid
			expr:          run.expr
			decl_scope_id: run_unit.scope_id
			key:           key
			pos:           e.pos
		}
		run_unit.comptime_consts[name] = run.expr
		c.insert_object(run_unit.scope_id, facts.ObjectRec{kind: .var_obj, ident: name, tid: tid})
		hidden_body = []ast.StmtId{cap: a.body.len + 1, @allocator: c.allocator}
		for sid in a.body {
			hidden_body << sid
		}
		hidden_body << hidden_sid
		a.body = hidden_body
	}
	defer(fn) {
		if hidden_body.len > 0 {
			run_unit.syms.delete(name)
			run_unit.comptime_consts.delete(name)
			c.facts.remove_from_scope(run_unit.scope_id, name)
		}
	}
	if name != '' {
		live[run_unit.syms[name].key] = true
		a.set_expr(run.expr, a.expr(call))
		saved_ctx := c.fn_ctx
		c.fn_ctx = c.make_fn_ctx(c.program, '', run.key, 0)
		return_id = c.make_member(c.make_ident(run_unit.key, c.program.scope_id, 0, e.pos), name, c.program.scope_id, tid, e.pos)
		c.fn_ctx = saved_ctx
	}
	// temporaries of the call go before it, in global init of the constant or before `return <call>`
	program_pre_stmts := []ast.StmtId{@allocator: c.allocator}
	const_sid := ast.c_nothing
	if name != '' {
		const_sid = run_unit.syms[name].stmt
		if call_pre_stmts.len > 0 {
			if int(const_sid) in run_unit.global_init_temps {
				panic('(${@code.file}:${@code.line}) unexpected temporaries of `\$run` constant "${name}"')
			}
			run_unit.global_init_temps[int(const_sid)] = call_pre_stmts
		}
	} else if run_unit.is_program {
		program_pre_stmts = call_pre_stmts
	}
	for unit in c.units {
		c.run_body(unit, live, program_pre_stmts, return_id, e.pos)
	}
	if name != '' && call_pre_stmts.len > 0 {
		run_unit.global_init_temps.delete(int(const_sid))
	}
	value := c.run_program(tid, c.run_fn_name(run_unit, call), e.pos) or {
		c.error('compile time `\$run` failed: ${err.msg()}'@error, e.pos)
		restore_bodies(saved)
		c.builtin_stmt_count = saved_builtin_end
		a.set_expr(run.expr, saved_run)
		return
	}
	restore_bodies(saved)
	c.builtin_stmt_count = saved_builtin_end
	saved_ctx :: c.fn_ctx
	c.fn_ctx = c.make_fn_ctx(run_unit, '', run.key, 0)
	lit := c.make_mem_literal(value, tid, e.pos) or {
		c.fn_ctx = saved_ctx
		c.error('compile time `\$run` result of type `${c.type_source_name(tid)}` can not be used'@error, e.pos)
		return
	}

	if results != nil && !results.is_reuse {
		literal_fmt := ast.Fmt{
			types_reg: c.ts
			allocator: results.allocator
		}
		results.values << ComptimeRunResult{
			key:   result_key
			value: c.run_literal_source(&literal_fmt, a, lit, run_unit.scope_id)
		}
	}
	a.move_expr(lit, run.expr)
	c.set_type(run.expr, tid)
	// program uses the value instead of code computing it
	c.use_edges.delete(run.key)
	if a.expr_kind(run.expr) == .struct_init || a.expr_kind(run.expr) == .array_init {
		c.fn_ctx.pre_stmts = []ast.StmtId{@allocator: c.fn_ctx.unit.code_ast.allocator}
		c.rewrite_expr(run.expr)
		if c.fn_ctx.pre_stmts.len > 0 {
			panic('(${@code.file}:${@code.line}) unexpected temporaries of `\$run` result literal')
		}
	}
	c.fn_ctx = saved_ctx
}

// run_result_key returns the `ComptimeExecResults` key of the `$run` at `pos` in the declaration `decl_key`.
// run_result_key is useful to use as key in a result cache.
fn (c &Cat) run_result_key(pos w.Pos, decl_key string) string {
	path :: if input := c.facts.get_input(pos.input_id) { input.source } else { '' }
	return '${path}:${pos.line}:${pos.col}:${decl_key}'@(c.comptime_exec_results.allocator)
}

// run_literal_source returns the source of the `$run` result literal `lit`. Structs declared in `unit_scope_id`
// are written without their module, like in the source of the unit.
fn (c &Cat) run_literal_source(literal_fmt &ast.Fmt, a &ast.Ast, lit ast.ExprId, unit_scope_id string) string {
	changed := []ast.ExprId{@allocator: c.allocator}
	todo := [lit]
	for todo.len > 0 {
		id := todo.pop()
		e := a.expr_ref(id)
		if e.kind == .struct_init {
			if e.data.struct_ini.origin_scope_id == unit_scope_id {
				e.data.struct_ini.origin_scope_id = ''
				changed << id
			}
			for field_init in e.data.struct_ini.kvs {
				todo << field_init.value
			}
		} else if e.kind == .array_init {
			for elem in e.data.array_ini.exprs {
				todo << elem
			}
		}
	}
	source :: literal_fmt.expr(a, lit)
	for id in changed {
		a.expr_ref(id).data.struct_ini.origin_scope_id = unit_scope_id
	}
	return source
}

// run_reuse replaces the `$run` of `run` with a literal `value`.
// NOTE: layout may differ in code built for a target that does not run on the host VM (e.g. `wasm32`) :(
fn (c &Cat) run_reuse(run Run, tid types.TypeId, value string, pos w.Pos) {
	saved_ctx :: c.fn_ctx
	c.fn_ctx = c.make_fn_ctx(run.unit, '', run.key, 0)
	lit := c.parse_expr_source(value, pos) or {
		c.fn_ctx = saved_ctx
		c.error('compile time `\$run` result `${value}` of host pass is not one expression'@error, pos)
		return
	}
	a := run.unit.code_ast
	a.move_expr(lit, run.expr)
	c.check_expr(run.expr, tid)
	c.use_edges.delete(run.key)
	c.fn_ctx.pre_stmts = []ast.StmtId{@allocator: a.allocator}
	c.rewrite_expr(run.expr)
	if c.fn_ctx.pre_stmts.len > 0 {
		panic('(${@code.file}:${@code.line}) unexpected temporaries of `\$run` result literal')
	}
	c.fn_ctx = saved_ctx
}

struct SavedBody {
	unit &Unit = nil
	body []ast.StmtId
}

fn restore_bodies(saved []SavedBody) {
	for saved_body in saved {
		saved_body.unit.code_ast.body.free()
		saved_body.unit.code_ast.body = saved_body.body
	}
}

// run_fn_name returns name of fn called by `$run` call `call`, or `?`.
fn (c &Cat) run_fn_name(unit &Unit, call ast.ExprId) string {
	a := unit.code_ast
	e :: a.expr(call)
	if e.kind == .call {
		callee :: a.expr(e.data.call.left)
		if callee.kind == .ident || callee.kind == .member {
			return callee.data.ident.value
		}
	}
	return '?'
}

// type_run_issue returns reason a `$run` result of type `tid` can not become a literal, or `''`.
fn (c &Cat) type_run_issue(tid types.TypeId) string {
	allocator := c.allocator
	if tid <= 0 {
		return 'no type'
	}
	if c.type_ref_count(tid) > 0 {
		return '(${@code.file}:${@code.line}) a reference to "${c.type_source_name(c.ts.with_refs(tid, c.type_ref_count(tid) - 1))}"'@(allocator)
	}
	if c.is_string(tid) || c.type_prim(tid) != .unknown || c.type_kind(tid) == .rune_type {
		return ''
	}
	rec :: c.ts.get(c.type_of_unaliased(tid))
	if rec.kind == .fixed_array {
		inner := c.type_run_issue(rec.data.fa.value_type)
		if inner == '' {
			return ''
		}
		return '(${@code.file}:${@code.line}) element type of "${c.type_source_name(tid)}": ${inner}'@(allocator)
	}
	if rec.kind == .struct_type && !rec.data.st.is_foreign {
		for field in rec.data.st.fields {
			inner :: c.type_run_issue(field.tid)
			if inner != '' {
				return '(${@code.file}:${@code.line}) field "${c.type_source_name(tid)}.${field.ident}": ${inner}'@(allocator)
			}
		}
		return ''
	}
	return '(${@code.file}:${@code.line}) "${c.type_source_name(tid)}" is not a primitive, `string`, struct or fixed-size array'@(allocator)
}

// reachable_from returns declaration keys reachable from `key`.
fn (c &Cat) reachable_from(key string) #[string]bool {
	return c.reachable_from_except(key, '')
}

// reachable_from_except is `reachable_from` without going through `skip`.
fn (c &Cat) reachable_from_except(key string, skip string) #[string]bool {
	seen := #[string]bool{@allocator: c.allocator}
	todo := []string{cap: 16, @allocator: c.allocator}
	todo << key
	for todo.len > 0 {
		cur_key := todo.pop()
		if cur_key in seen || cur_key == skip {
			continue
		}
		seen[cur_key] = true
		if cur_key in c.use_edges {
			for to in c.use_edges[cur_key] {
				if to !in seen {
					todo << to
				}
			}
		}
	}
	return seen
}

// main_key returns key of `main` fn of program, or `''`.
fn (c &Cat) main_key() string {
	if w.c_main_fn_ident in c.program.syms {
		return c.program.syms[w.c_main_fn_ident].key
	}
	return ''
}

// run_body sets body of `unit` to declarations reached by a `$run` call.
fn (c &Cat) run_body(unit &Unit, live #[string]bool, pre_stmts []ast.StmtId, call ast.ExprId, pos w.Pos) {
	a := unit.code_ast
	out := []ast.StmtId{cap: 64, @allocator: c.allocator}
	builtin_end := 0
	for i, sid in a.body {
		if unit.is_program && i == c.builtin_stmt_count {
			builtin_end = int(out.len)
		}
		kind :: a.stmt_kind(sid)
		if kind == .struct_decl && a.struct_decl_data(a.stmt(sid)).poly_params.len > 0 {
			// poly struct templates are baked into instances
			continue
		}
		if kind == .struct_decl || kind == .enum_decl || kind == .alias_decl {
			out << sid
			continue
		}
		c.add_live_decls(unit, live, sid, &out)
	}
	ordered := c.order_by_deps(a, out, builtin_end)
	out.free()
	if unit.is_program {
		c.builtin_stmt_count = builtin_end
		for entry_sid in c.entry_pre {
			ordered << entry_sid
		}
		for pre_sid in pre_stmts {
			ordered << pre_sid
		}
		// NOTE: a `$run` of a module runs while fn of that module is current
		ordered << a.make_stmt(ast.Stmt{
			kind: .return_stmt
			pos:  pos
			data: ast.StmtData{es: ast.ExprStmtData{expr: call}}
		})
	}
	a.body = ordered
}

// add_live_decls appends declaration `sid` of `unit` in `live` with its global init statements to `out`, or those of
// an unscoped block `sid`, like script globals after a top level `defer`.
fn (c &Cat) add_live_decls(unit &Unit, live #[string]bool, sid ast.StmtId, out &[]ast.StmtId) {
	a := unit.code_ast
	st :: a.stmt(sid)
	if st.kind == .block && !st.data.block.is_scoped {
		for inner_sid in st.data.block.body {
			c.add_live_decls(unit, live, inner_sid, out)
		}
		return
	}
	if st.kind != .decl || c.decl_key(a, sid) !in live {
		return
	}
	if int(sid) in unit.global_init_temps {
		for pre_sid in unit.global_init_temps[int(sid)] {
			out << pre_sid
		}
	}
	out << sid
	if int(sid) in unit.global_init_stmts {
		for init_sid in unit.global_init_stmts[int(sid)] {
			out << init_sid
		}
	}
}

// run_program runs program with `$run` bodies on comptime backend and return result of type `tid` in native layout.
// NOTE: failed C runs fall back to the VM!
fn (c &Cat) run_program(tid types.TypeId, fn_name string, pos w.Pos) !&u8 {
	if c.comptime_backend == .jit {
		return c.run_jit_result(tid)
	}
	if c.comptime_backend == .c {
		bin := c.build_run_c(tid) or {
			message.eprintln(.notice, 'compile time `\$run` of "${fn_name}" is not built with C, falling back to VM comptime backend: ${err.msg()}'@temp)
			''
		}
		if bin != '' {
			return c.run_c(bin, tid)
		}
	}
	return c.run_vm_result(tid, pos)
}

// build_run_c transpiles program with `$run` bodies to C and returns path of its binary.
fn (c &Cat) build_run_c(tid types.TypeId) !string {
	allocator := c.allocator
	for unit in c.units {
		unit.code_ast.expr_types = unit.types.tids
	}
	res := cgen.transpile(c.program.code_ast, c.facts, comptime_result: cgen.ComptimeResult{type: tid}, allocator: allocator)
	defer {
		res.free(allocator)
	}
	toolchain := '${c.comptime_cc}\n${c.comptime_flags}'@(allocator)
	hash :: fnv1a.sum64_string(res.source) ^ fnv1a.sum64_string(toolchain)
	return cgen.build(res,
		base:      'w_comptime_${hash.hex(allocator)}'@(allocator)
		cc:        c.comptime_cc
		flags:     c.comptime_flags
		reuse:     true
		allocator: allocator
	)
}

// run_c runs `$run` binary `bin` and returns its result of type `tid` in native layout.
fn (c &Cat) run_c(bin string, tid types.TypeId) !&u8 {
	allocator := c.allocator
	result_path := os.join_path(os.w_tmp_dir(allocator), 'w_comptime_result_${os.getpid()}.txt'@(allocator), allocator)
	exit_code :: os.system('${os.quoted_path(bin, allocator)} ${os.quoted_path(result_path, allocator)}'@(allocator), allocator)
	if exit_code != 0 {
		os.rm(result_path, allocator) or {}
		return error('the compile time program exited with code ${exit_code}'@error)
	}
	data :: os.read_file(result_path, allocator)!
	os.rm(result_path, allocator) or {}
	result := &u8(allocator.alloc(u64(c.type_layout_size(tid))))
	reader := RunResultReader{
		data: data
	}
	c.read_run_result(&reader, result, tid)!
	if reader.pos != int(data.len) {
		return error('compile time program wrote more than its result'@error)
	}
	return result
}

struct RunResultReader {
	data string
	pos  int
}

fn (r &RunResultReader) read_text(kind u8, end u8) !string {
	if r.pos >= int(r.data.len) || r.data[r.pos] != kind {
		return error('unexpected compile time program result at byte ${r.pos}, expected `${kind.ascii_str()}`'@error)
	}
	start := r.pos + 1
	stop := start
	for stop < int(r.data.len) && r.data[stop] != end {
		stop++
	}
	if stop >= int(r.data.len) {
		return error('compile time program result ends early'@error)
	}
	r.pos = stop + 1
	return w.str_view(r.data, start, stop)
}

fn (c &Cat) read_run_result(reader &RunResultReader, ptr &u8, tid types.TypeId) ! {
	if c.is_string(tid) {
		len :: int(strconv.common_parse_uint(reader.read_text(`s`, `:`)!, 10, 32, true, true)!)
		end := reader.pos + len
		if end >= int(reader.data.len) || reader.data[end] != `\n` {
			return error('compile time program result string ends early'@error)
		}
		string_ptr := &string(ptr)
		*string_ptr = w.str_view(reader.data, reader.pos, end)
		reader.pos = end + 1
		return
	}
	prim := c.type_prim(tid)
	if prim != .unknown {
		text := reader.read_text(`p`, `\n`)!
		value := bytecode.Value{}
		if prim.is_signed_integer() {
			value = bytecode.value_of(strconv.common_parse_int(text, 10, 64, true, true)!)
		} else {
			bits := strconv.common_parse_uint(text, 10, 64, true, true)!
			if prim == .bool {
				value = bytecode.value_of(bits != 0)
			} else if prim.is_float_kind() {
				value = bytecode.value_of(*&f64(&bits))
			} else {
				value = bytecode.value_of(bits)
			}
		}
		bytecode.write_native_primitive(ptr, prim, value)
		return
	}
	rec :: c.ts.get(c.type_of_unaliased(tid))
	count := int(strconv.common_parse_uint(reader.read_text(`n`, `\n`)!, 10, 32, true, true)!)
	if rec.kind == .fixed_array && count == rec.data.fa.len {
		stride := c.type_layout_size(rec.data.fa.value_type)
		for i := 0; i < count; i++ {
			c.read_run_result(reader, ptr + i * stride, rec.data.fa.value_type)!
		}
		return
	}
	if rec.kind == .struct_type && count == int(rec.data.st.fields.len) {
		offsets :: c.layout.field_offsets(c.ts, rec.data.st.fields, c.allocator)
		for i, field in rec.data.st.fields {
			c.read_run_result(reader, ptr + offsets[i], field.tid)!
		}
		return
	}
	return error('compile time program result of "${c.type_source_name(tid)}" has ${count} items'@error)
}

// run_jit_result runs the program with `$run` bodies via `jit` backend. It returns the result of type `tid` in *native* layout.
fn (c &Cat) run_jit_result(tid types.TypeId) !&u8 {
	for unit in c.units {
		unit.code_ast.expr_types = unit.types.tids
	}
	saved_backend :: c.build_env.backend
	c.build_env.backend = .jit
	defer {
		c.build_env.backend = saved_backend
	}
	return jit.run_comptime(c.program.code_ast, c.facts, tid, allocator: c.allocator)
}

// run_vm_result runs program with `$run` bodies on the VM and returns its result of type `tid` in *native* layout.
fn (c &Cat) run_vm_result(tid types.TypeId, pos w.Pos) !&u8 {
	value := c.run_vm(pos)!
	prim := c.type_prim(tid)
	if prim == .unknown {
		return &u8(usize(value.addr()))
	}
	result := &u8(c.allocator.alloc(8))
	bytecode.write_native_primitive(result, prim, value)
	return result
}

// run_vm compiles program with `$run` bodies, runs it and returns its result.
fn (c &Cat) run_vm(pos w.Pos) !bytecode.Value {
	allocator := c.allocator
	saved_backend :: c.build_env.backend
	c.build_env.backend = .vm
	defer {
		c.build_env.backend = saved_backend
	}
	memory :: vm.new_memory(c.ts, allocator)
	filter := &vm.CompileFilter{
		decls:      #[string][]bool{@allocator: allocator}
		skipped:    #[int]bool{@allocator: allocator}
		@allocator: allocator
	}
	for unit in c.units {
		if unit.is_program {
			continue
		}
		keep := []bool{len: int(unit.code_ast.stmts.len), @allocator: allocator}
		for sid in unit.code_ast.body {
			keep[int(sid)] = true
		}
		filter.decls[unit.key] = keep
	}
	compiler := vm.make_compiler(vm.CompilerConfig{
		wtrace:         c.wtrace
		facts:          c.facts
		memory:         memory
		mode:           .comptime
		compile_filter: filter
		types_reg:      c.ts
		allocator:      allocator
	})
	compiler.init(.script)
	compiler.compile(c.program.code_ast)!
	if compiler.errors.len > 0 {
		return error(compiler.errors[0].text)
	}
	closure := bytecode.Closure{
		fun: bytecode.Fn{
			arity:          0
			chunk:          compiler.chunk()
			name:           w.c_program_fn_ident
			num_locals:     compiler.get_peak_symbol_definitions()
			uses_context:   compiler.uses_context()
			data_size:      compiler.frame_data_size()
			context_offset: compiler.frame_context_offset()
		}
	}
	machine := vm.make(vm.Config{
		wtrace:                     c.wtrace
		facts:                      c.facts
		memory:                     memory
		types_reg:                  c.ts
		leave_stack_on_last_return: true
		allocator:                  allocator
	})
	machine.init()
	machine.stack_push(machine.closure_value(closure))
	machine.call(&closure, 0)!
	result :: machine.execute()!
	if result == .runtime_error || result == .compile_error {
		return error('the compile time code did not finish (${result})'@error)
	}
	return machine.stack_top()
}

// make_prim_literal makes literal of primitive type `prim` from `bits`.
fn (c &Cat) make_prim_literal(prim types.Prim, bits u64, tid types.TypeId, pos w.Pos) ast.ExprId {
	a :: c.fn_ctx.unit.code_ast
	match prim {
		.bool {
			return c.make_bool(bits != 0, pos)
		}
		.f32 {
			raw_bits := u32(bits)
			float_value := *&f32(&raw_bits)
			return c.make_float_literal(f64(float_value), prim, tid, pos)
		}
		.f64 {
			raw_bits := bits
			float_value := *&f64(&raw_bits)
			return c.make_float_literal(float_value, prim, tid, pos)
		}
		.i8, .i16, .i32, .int, .i64, .isize {
			// the VM runs on the host, its value is sign extended from the host size of `prim`
			unused_bits := u64(64 - target.host().prim_size(prim) * 8)
			value := i64(bits << unused_bits) >> unused_bits
			return c.make_cast(c.make_int(value, prim, pos), tid, pos)
		}
		else {
			text :: '${bits}'@(a.allocator)
			literal_id := c.make_expr(ast.Expr{
				kind: .basic_lit
				pos:  pos
				data: ast.ExprData{
					lit: ast.BasicLitData{
						lit_kind: .integer
						value:    text
						raw:      text
						lit_type: if prim == .unknown { .u32 } else { prim }
					}
				}
			}, tid)
			return c.make_cast(literal_id, tid, pos)
		}
	}
}

// make_float_literal makes float literal `value`, NaN is `0.0 / 0.0` and infinity is `1.0 / 0.0` or `-1.0 / 0.0`.
fn (c &Cat) make_float_literal(value f64, prim types.Prim, tid types.TypeId, pos w.Pos) ast.ExprId {
	a :: c.fn_ctx.unit.code_ast
	if value - value != 0.0 {
		numerator := if value != value {
			'0.0'
		} else if value > 0.0 {
			'1.0'
		} else {
			'-1.0'
		}
		quotient := c.make_infix(.slash, '/', c.make_float_text(numerator, prim, tid, pos), c.make_float_text('0.0', prim, tid, pos), tid, pos)
		return c.make_cast(quotient, tid, pos)
	}
	text := value.str(a.allocator)
	if !text.contains('.') && !text.contains('e') {
		text = '${text}.0'@(a.allocator)
	}
	return c.make_cast(c.make_float_text(text, prim, tid, pos), tid, pos)
}

// make_float_text makes float literal of source `text`.
fn (c &Cat) make_float_text(text string, prim types.Prim, tid types.TypeId, pos w.Pos) ast.ExprId {
	return c.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  pos
		data: ast.ExprData{lit: ast.BasicLitData{lit_kind: .float, value: text, raw: text, lit_type: prim}}
	}, tid)
}

// make_mem_literal makes literal of value of type `tid` stored at `ptr`, or returns `none`.
fn (c &Cat) make_mem_literal(ptr &u8, tid types.TypeId, pos w.Pos) ?ast.ExprId {
	a := c.fn_ctx.unit.code_ast
	if c.is_string(tid) {
		str := *&string(ptr)
		return c.make_string(str.clone(a.allocator), pos)
	}
	prim := c.type_prim(tid)
	if prim != .unknown || c.type_kind(tid) == .rune_type {
		if prim == .unknown {
			prim = .u32
		}
		size :: c.type_layout_size(tid)
		bits := u64(0)
		match size {
			1 { bits = u64(*ptr) }
			2 { bits = u64(*&u16(ptr)) }
			4 { bits = u64(*&u32(ptr)) }
			else { bits = *&u64(ptr) }
		}
		if prim.is_signed_integer() {
			bits = match size {
				1 { u64(i64(i8(u8(bits)))) }
				2 { u64(i64(i16(u16(bits)))) }
				4 { u64(i64(i32(u32(bits)))) }
				else { bits }
			}
		}
		return c.make_prim_literal(prim, bits, tid, pos)
	}
	unaliased := c.type_of_unaliased(tid)
	rec :: c.ts.get(unaliased)
	if rec.kind == .fixed_array {
		elem_tid := rec.data.fa.value_type
		stride := c.type_layout_size(elem_tid)
		exprs := []ast.ExprId{cap: rec.data.fa.len, @allocator: a.allocator}
		for i := 0; i < rec.data.fa.len; i++ {
			exprs << c.make_mem_literal(ptr + i * stride, elem_tid, pos)?
		}
		return c.make_expr(ast.Expr{
			kind: .array_init
			pos:  pos
			data: ast.ExprData{
				array_ini: ast.ArrayInitData{
					tid:      unaliased
					exprs:    exprs
					is_fixed: true
					len_id:   c.make_int(rec.data.fa.len, .int, pos)
				}
			}
		}, tid)
	}
	if rec.kind == .struct_type {
		offsets :: c.layout.field_offsets(c.ts, rec.data.st.fields, c.allocator)
		key_values := []ast.KeyValue{cap: int(rec.data.st.fields.len), @allocator: a.allocator}
		for i, field in rec.data.st.fields {
			field_id := c.make_mem_literal(ptr + offsets[i], field.tid, pos)?
			key_values << ast.gen_string_key_value_expr(a, field.ident, c.cur_scope(), field_id)
		}
		return c.make_expr(ast.Expr{
			kind: .struct_init
			pos:  pos
			data: ast.ExprData{
				struct_ini: ast.StructInitData{value: rec.data.st.ident, origin_scope_id: rec.data.st.scope_id, kvs: key_values}
			}
		}, tid)
	}
	return none
}
