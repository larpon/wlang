// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Compile time execution: `$run <call>`, the `$if` conditions and branch values that need a
// compile, and the rewrite a compile time compile needs. Ports the host's `cat/comptime.v`
// (`comptime_expr_run`, `comptime_if_eval_condition`, `comptime_eval_block_to_literal`,
// `comptime_rewrite_*`) and `cat/comptime_bake.v`.
$import mem
$import w
$import w.ast
$import w.facts
$import w.types

// comptime_walk_until_no_pending walks `run_ast` until no comptime nodes is pending resolve.
fn (c &Cat) comptime_walk_until_no_pending(code_ast &ast.Ast, run_ast &ast.Ast) {
	for walk := 0; walk < c_comptime_max_walks; walk++ {
		pending := c.facts.stats.comptime.pending()
		if pending == u16(0) {
			return
		}
		c.comptime_walk(run_ast, run_ast.body)
		if code_ast.has_errors() || c.facts.stats.comptime.pending() == pending {
			return
		}
	}
}

// comptime_expr_run runs the function in the `$run` expression `expr_id` and replaces the
// expression with its value.
// `const_ident` is `<const_ident> :: $run ...`. It can be '' for certain types of comptime execution.
// NOTE: port: returns the value's type, the host returns `(ExprId, types.Type)`
fn (c &Cat) comptime_expr_run(code_ast &ast.Ast, expr_id ast.ExprId, e ast.Expr, const_ident string) types.TypeId {
	c.facts.stats.comptime.run_expr--
	if c.facts.stats.comptime.const_expr > u16(0) {
		// make sure `@namespace.ident` are resolved
		c.comptime_const_expr(code_ast)
	}
	// Collect templates merged via `$load`/`$code` (or a taken `$if` branch)
	c.collect_poly_templates(code_ast)
	if code_ast.has_errors() {
		return 0
	}
	call_id := e.data.ct.left
	// TODO: determine return type more thoroughly
	fn_ident := c.comptime_run_callee(code_ast, call_id) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: e.pos)
		return 0
	}

	// Build *throwaway* AST with the `$run` call, compile it, run it, get the value it produces
	// TODO: the compile should probably only handle true const nodes, e.g. not `x := y`
	// Copy only declarations the callee "reaches"/"needs"/"uses".. naming is hard
	reach_body := c.comptime_reachable_body(code_ast, call_id, []ast.StmtId{}, fn_ident, const_ident) or {
		code_ast.errors << w.make_error(.cat, '(${@code.file}:${@code.line}) ${err.msg()}'@error, pos: e.pos)
		return 0
	}
	run_ast := ast.new_ast(c.allocator)
	defer {
		run_ast.free()
	}
	run_ast.kind = code_ast.kind
	run_ast.scope_id = code_ast.scope_id
	run_body := []ast.StmtId{cap: reach_body.len + 2, @allocator: run_ast.allocator}
	for _, sid in reach_body {
		run_body << run_ast.copy_stmt_from(code_ast, sid)
	}
	reach_body.free()
	trailing_expr := run_ast.copy_expr_from(code_ast, call_id)
	subset_stats := facts.Stats{}
	for _, sid in run_body {
		subset_stats.add(stats_stmt(run_ast, run_ast.stmt(sid)))
	}
	subset_stats.add(stats_expr(run_ast, run_ast.expr(trailing_expr)))
	run_body << ast_expr_stmt(run_ast, trailing_expr, e.pos)
	if c.facts.code.has_context {
		run_body.insert(0, c.make_context_init_stmt(run_ast, run_ast.scope_id))
	}
	run_ast.body.free()
	run_ast.body = run_body

	// `run_ast` is *throwaway* so we restore stats after use
	saved_stats := c.facts.stats
	c.facts.stats = subset_stats
	errors_before := code_ast.errors.len

	ar := mem.make_arena(grow: true, allocator: c.allocator)
	defer {
		ar.free()
	}
	result_type := types.TypeId(0)
	value := ComptimeValue{}
	push_context {
		context.@allocator = ar.allocator()
		result_type = c.comptime_run_prepare(run_ast, run_ast, fn_ident, e.pos)
		c.facts.stats = saved_stats
		if !run_ast.has_errors() && result_type > 0 {
			hint := ''
			$if !@d.comptime_run_compile_all {
				hint = '. NOTE: `\$run` compiles only declarations reachable from "${fn_ident}", the reachable set *may* be incomplete - rebuild W with `-d comptime_run_compile_all` to see if compiling all declarations works...'@error
			}
			value = c.comptime_exec(run_ast,
				label:        '`\$run`'
				name:         if code_ast.kind == .module { w.c_module_fn_ident } else { w.c_program_fn_ident }
				result_type:  result_type
				compile_hint: hint
				pos:          e.pos
			) or {
				code_ast.errors << w.make_error(.cat, '(${@code.file}:${@code.line}) ${err.msg()}'@error, pos: e.pos)
				ComptimeValue{}
			}
		}
	}
	for _, run_err in run_ast.errors {
		code_ast.errors << run_err
	}
	run_ast.errors.clear()
	if code_ast.errors.len > errors_before || result_type <= 0 {
		return 0
	}
	c.comptime_delete_expr(code_ast, call_id)

	lit := c.comptime_value_lit(code_ast, result_type, value, code_ast.scope_id, e.pos) or {
		free_comptime_value(value, c.allocator)
		code_ast.errors << w.make_error(.cat, '(${@code.file}:${@code.line}) compile time `\$run` function "${fn_ident}" result unsupported: ${err.msg()}'@error,
			pos: e.pos
		)
		return 0
	}
	free_comptime_value(value, c.allocator)
	code_ast.set_expr(expr_id, code_ast.expr(lit.expr))
	return lit.type
}

// comptime_run_prepare resolves, bakes and rewrites the throwaway `$run` tree `run_ast` and
// returns the type of the value its trailing call produces, `0` on an error (recorded).
// NOTE: port: the part of the host's `comptime_expr_run` between building `run_ast` and running it
fn (c &Cat) comptime_run_prepare(code_ast &ast.Ast, run_ast &ast.Ast, fn_ident string, pos w.Pos) types.TypeId {
	if !c.comptime_prepare_tmp_run_ast(code_ast, run_ast, '`\$run`', pos) {
		return 0
	}
	// Poly bake may have rewritten `$run` callee to a baked instance...
	// NOTE: the fn type is registered while resolving the temporary AST above
	trailing := run_ast.stmt(run_ast.body[run_ast.body.len - 1]).data.es.expr
	fn_return_type := c.infer.infer_type_from_expr(run_ast, run_ast.scope_id, trailing) or { 0 }
	// TODO: add support for more compile time known return types
	if fn_return_type <= 0 || c.types_reg.is_void(fn_return_type) {
		code_ast.errors << w.make_error(.cat, '(${@code.file}:${@code.line}) compile time `\$run` function "${fn_ident}" does not return a value'@error,
			pos: pos
		)
		return 0
	}
	return c.comptime_result_type(fn_return_type, run_ast.scope_id) or {
		code_ast.errors << w.make_error(.cat, '(${@code.file}:${@code.line}) compile time `\$run` function "${fn_ident}" returns "${c.types_reg.ident(fn_return_type)}". Only values of primitives, `string`, structs and fixed-size arrays of those are supported (no references): ${err.msg()}'@error,
			pos: pos
		)
		0
	}
}

// comptime_prepare_tmp_run_ast prepares a *throwaway* comptime AST `run_ast` for compilation.
fn (c &Cat) comptime_prepare_tmp_run_ast(code_ast &ast.Ast, run_ast &ast.Ast, label string, pos w.Pos) bool {
	// /start Poly bake process and passes (stops at `c_comptime_max_walks` (re)tries)
	c.comptime_walk_until_no_pending(code_ast, run_ast)
	if code_ast.has_errors() {
		return false
	}
	errors_before := code_ast.errors.len
	c.comptime_bake_poly(code_ast, run_ast)
	if code_ast.errors.len > errors_before {
		c.comptime_run_wrap_errors(code_ast, errors_before, 'comptime (${label}) polymorphic instantiation failed: '@error, pos)
		return false
	}
	// baked instances could have comptime nodes also ...
	c.comptime_walk_until_no_pending(code_ast, run_ast)
	if code_ast.has_errors() {
		return false
	}
	// /end Poly bake process and passes
	c.comptime_rewrite_for_compile_time_compile(run_ast, true)
	if code_ast.errors.len > errors_before {
		// NOTE: compiling an errored AST panics on un-rewritten nodes
		c.comptime_run_wrap_errors(code_ast, errors_before, 'comptime (${label}) rewrite failed: '@error, pos)
		return false
	}
	return true
}

// comptime_run_wrap_errors replaces the errors from `errors_before` on with one error: `prefix`
// followed by the text of the first.
// NOTE: port: the host records the wrapped error on the caller's tree, `comptime_run_prepare` only has the `$run` tree
fn (c &Cat) comptime_run_wrap_errors(code_ast &ast.Ast, errors_before int, prefix string, pos w.Pos) {
	text := '(${@code.file}:${@code.line}) ${prefix}${code_ast.errors[errors_before].text}'@(c.allocator)
	for code_ast.errors.len > errors_before {
		code_ast.errors.delete(code_ast.errors.len - 1)
	}
	code_ast.errors << w.make_error(.cat, text, pos: pos)
}

// comptime_run_callee returns the name of the fn a `$run`'s call names.
// NOTE: port: infers the type of the trailing call, the host also returns the scope to look it up in
fn (c &Cat) comptime_run_callee(code_ast &ast.Ast, call_id ast.ExprId) !string {
	call := code_ast.expr(call_id)
	if call.kind != .call {
		return error('(${@code.file}:${@code.line}) unsupported compile time `\$run` expression: "${ast.expr_kind_name(call.kind)}"'@error)
	}
	callee := code_ast.expr(call.data.call.left)
	if callee.kind == .ident {
		return callee.data.ident.value
	}
	if callee.kind == .member {
		left := code_ast.expr(callee.data.ident.left)
		if left.kind == .ident {
			module_ident := left.data.ident.value
			if c.facts.is_module_ident(module_ident, left.data.ident.scope_id) {
				return callee.data.ident.value
			}
			return error('(${@code.file}:${@code.line}) module "${module_ident}" not found for compile time `\$run` call "${module_ident}.${callee.data.ident.value}"'@error)
		}
		return error('(${@code.file}:${@code.line}) unsupported compile time `\$run` callee: left side of MemberExpr is "${ast.expr_kind_name(left.kind)}", expected an identifier'@error)
	}
	return error('(${@code.file}:${@code.line}) unsupported compile time `\$run` callee type: "${ast.expr_kind_name(callee.kind)}"'@error)
}

// comptime_run_cond_eval compiles and runs `$if` condition `cond_id` with the program (or module) body `code_ast`.
fn (c &Cat) comptime_run_cond_eval(code_ast &ast.Ast, cond_id ast.ExprId, pos w.Pos, config ComptimeExecConfig) !ComptimeValue {
	// compile to a *throwaway* AST (like `$run`) rewrites should not touch `code_ast`
	reach_body := c.comptime_reachable_body(code_ast, cond_id, c.eval.body, '', '')!
	run_ast := ast.new_ast(c.allocator)
	defer {
		run_ast.free()
	}
	run_ast.kind = code_ast.kind
	run_ast.scope_id = code_ast.scope_id
	run_body := []ast.StmtId{cap: reach_body.len + c.eval.body.len + 2, @allocator: run_ast.allocator}
	for _, sid in reach_body {
		run_body << run_ast.copy_stmt_from(code_ast, sid)
	}
	reach_body.free()
	for _, sid in c.eval.body {
		run_body << run_ast.copy_stmt_from(code_ast, sid)
	}
	cond_copy := run_ast.copy_expr_from(code_ast, cond_id)
	subset_stats := facts.Stats{}
	for _, sid in run_body {
		subset_stats.add(stats_stmt(run_ast, run_ast.stmt(sid)))
	}
	subset_stats.add(stats_expr(run_ast, run_ast.expr(cond_copy)))
	run_body << ast_expr_stmt(run_ast, cond_copy, pos)
	if c.facts.code.has_context {
		run_body.insert(0, c.make_context_init_stmt(run_ast, run_ast.scope_id))
	}
	run_ast.body.free()
	run_ast.body = run_body

	// `run_ast` is *throwaway* so we restore stats after use
	saved_stats := c.facts.stats
	c.facts.stats = subset_stats

	ar := mem.make_arena(grow: true, allocator: c.allocator)
	defer {
		ar.free()
	}
	prepared := false
	value := ComptimeValue{}
	exec_error := ''
	push_context {
		context.@allocator = ar.allocator()
		prepared = c.comptime_prepare_tmp_run_ast(run_ast, run_ast, '`\$if` condition', pos)
		c.facts.stats = saved_stats
		if prepared {
			value = c.comptime_exec(run_ast, ComptimeExecConfig{
				...config
				pos: pos
			}) or {
				exec_error = err.msg().clone(context.error_allocator)
				ComptimeValue{}
			}
		}
	}
	if !prepared {
		msg := run_ast.errors[0].text.clone(context.error_allocator)
		run_ast.errors.clear()
		return error(msg)
	}
	if exec_error != '' {
		return error(exec_error)
	}
	return value
}

// comptime_run_block_eval compiles and runs `c.eval.body` followed by `result_expr` with the
// program (or module) body `code_ast` points at, the compile half of the host's
// `comptime_eval_block_to_literal`.
fn (c &Cat) comptime_run_block_eval(code_ast &ast.Ast, result_expr ast.ExprId, pos w.Pos, config ComptimeExecConfig) !ComptimeValue {
	orig_body := code_ast.body
	run_body := []ast.StmtId{cap: code_ast.body.len + c.eval.body.len + 1, @allocator: code_ast.allocator}
	for _, stmt_id in code_ast.body {
		s := code_ast.stmt(stmt_id)
		if s.kind == .assert_stmt {
			continue
		}
		if s.kind == .decl && s.data.decl.ident == w.c_main_fn_ident {
			continue
		}
		run_body << stmt_id
	}
	for _, body_stmt_id in c.eval.body {
		run_body << body_stmt_id
	}
	run_body << ast_expr_stmt(code_ast, result_expr, pos)
	code_ast.body = run_body
	defer {
		code_ast.body = orig_body
		run_body.free()
	}
	errors_before := code_ast.errors.len
	c.comptime_rewrite_for_compile_time_compile(code_ast, false)
	if code_ast.errors.len > errors_before {
		msg := code_ast.errors[errors_before].text
		for code_ast.errors.len > errors_before {
			code_ast.errors.delete(code_ast.errors.len - 1)
		}
		return error(msg)
	}
	return c.comptime_exec(code_ast, ComptimeExecConfig{
		...config
		pos: pos
	})!
}

// comptime_rewrite_module rewrites an imported module for a comptime compile.
fn (c &Cat) comptime_rewrite_module(code_ast &ast.Ast, mk string) {
	saved_stats := c.module_stats_push(mk)
	mod_ast := c.module_ast(mk)
	saved_in_passes := c.rewrite_state.in_passes
	saved_comptime_compile := c.rewrite_state.is_comptime_compile
	c.rewrite_state.in_passes = true
	c.rewrite_state.is_comptime_compile = true
	c.resolve_builtin_types(mod_ast)
	c.check_module_const_readonly(mk)
	c.rewrite_ast_passes(mod_ast)
	// NOTE: the module is rewritten in place, `rewrite` must not run the passes over it again
	c.facts.stats.rewrites++
	c.rewrite_state.in_passes = saved_in_passes
	c.rewrite_state.is_comptime_compile = saved_comptime_compile
	c.move_module_errors(mod_ast, code_ast)
	c.module_stats_pop(mk, saved_stats)
}

// comptime_rewrite_passes runs the rewrite passes a comptime compile needs on `code_ast`.
fn (c &Cat) comptime_rewrite_passes(code_ast &ast.Ast) {
	// NOTE: this block can not use `rewrite_ast_passes` because `comptime_eval_block_to_literal` calls this with the *real* program AST rather than a clone :(
	// So list list needs to keep the same order as `rewrite_ast_passes`...
	saved_in_passes := c.rewrite_state.in_passes
	saved_comptime_compile := c.rewrite_state.is_comptime_compile
	c.rewrite_state.in_passes = true
	c.rewrite_state.is_comptime_compile = true
	c.rewrite_enum_value_exprs(code_ast)
	c.rewrite_index_or_exprs(code_ast)
	c.rewrite_fixed_array_indexes(code_ast)
	c.rewrite_in_array_exprs(code_ast)
	c.rewrite_alias_calls(code_ast)
	c.rewrite_option_result_returns(code_ast)
	c.rewrite_defer_stmts(code_ast)
	c.rewrite_array_exprs(code_ast)
	c.rewrite_map_exprs(code_ast)
	c.rewrite_heap_struct_inits(code_ast)
	c.rewrite_state.in_passes = saved_in_passes
	c.rewrite_state.is_comptime_compile = saved_comptime_compile
}

// comptime_resolve_types resolves the types of a *throwaway* comptime AST.
fn (c &Cat) comptime_resolve_types(code_ast &ast.Ast) {
	c.resolve_fixed_array_sizes(code_ast, false)
	c.rewrite_fixed_array_inits(code_ast)
	// TODO: this should only run once - but it needs twice currently :(
	// It is likely because of missing top-level ordering when this runs
	c.resolve_types_in(code_ast, code_ast.body, code_ast.scope_id)
	if code_ast.has_errors() {
		return
	}
	c.resolve_types_in(code_ast, code_ast.body, code_ast.scope_id)
	if code_ast.has_errors() {
		return
	}
	c.resolve_builtin_types(code_ast)
}

// comptime_rewrite_for_compile_time_compile rewrites the modules and resolves the types of the temporary `code_ast`
// used for `$run`/`$if` compiles.
fn (c &Cat) comptime_rewrite_for_compile_time_compile(code_ast &ast.Ast, own_ast bool) {
	c.comptime_resolve_types(code_ast)
	if code_ast.has_errors() {
		return
	}
	if own_ast {
		c.rewrite_asserts(code_ast, unresolved: true)
	}

	if own_ast {
		enum_casts := c.comptime_generate_enum_cast_fns(code_ast)
		if enum_casts.len > 0 {
			c.resolve_types_in(code_ast, enum_casts, code_ast.scope_id)
			c.resolve_builtin_types(code_ast)
		}
		enum_casts.free()
		// `rewrite_string_inter` need implicit `.str()` methods.
		generated := c.generate_str_methods_for_comptime(code_ast)
		if generated.len > 0 {
			// NOTE: as opposed to `comptime_resolve_types`, this should not need to be run twice..,
			c.resolve_types_in(code_ast, generated, code_ast.scope_id)
			c.resolve_builtin_types(code_ast)
		}
		generated.free()
	}
	if code_ast.has_errors() {
		return
	}

	c.resolve_spawn_types(code_ast)
	if code_ast.has_errors() {
		return
	}

	rewritten := []string{cap: c.facts.modules.len, @allocator: c.allocator}
	defer {
		rewritten.free()
	}
	mod_aliases := c.facts.module_aliases(c.allocator)
	defer {
		mod_aliases.free()
	}
	for _, mk in mod_aliases {
		key := c.module_stats_key(mk)
		if key in c.comptime_rewritten_modules {
			if key in c.facts.ast_stats && c.facts.ast_stats[key].pending_rewrite() == u16(0) {
				continue
			}
		}
		if c.module_ast(mk).body.len == 0 {
			continue
		}
		c.comptime_rewrite_module(code_ast, mk)
		c.comptime_rewritten_modules[key] = true
		rewritten << mk
	}

	c.comptime_rewrite_passes(code_ast)

	// run with comptime rewrite state *restored*
	c.rewrite_method_receivers(code_ast)
	c.rewrite_string_inter(code_ast)
	if own_ast {
		c.rewrite_print_calls(code_ast)
	}

	unchanged := []string{cap: c.facts.modules.len, @allocator: c.allocator}
	for mk, _ in c.facts.modules {
		if mk !in rewritten && c.module_scope_id(mk) != code_ast.scope_id {
			unchanged << c.module_scope_id(mk)
		}
	}
	c.facts.access_table.keep_only(unchanged)
	unchanged.free()
	c.const_keys.clear()
	c.const_scopes.clear()
	c.resolve_access(code_ast)

	// NOTE: builtin is NOT skipped here (unlike at runtime)
	for _, mk in rewritten {
		if c.module_ast(mk).body.len == 0 {
			continue
		}
		mod_ast := c.module_ast(mk)
		c.resolve_access(mod_ast)
		c.move_module_errors(mod_ast, code_ast)
	}
}

// ComptimeBakeState holds what `comptime_bake_rollback` restores after a comptime (`$run`) bake.
struct ComptimeBakeState {
	run_scope_id        string
	fn_caches           #[string]#[string]string
	type_caches         #[string]#[string]string
	known_instances     #[string]bool
	module_body_lengths #[string]int
}

// comptime_bake_poly bakes polymorphic fn and type instances on a temporary/*throwaway* comptime (`$run`) AST.
// It is basically one big temporary *do-then-undo* operation...
fn (c &Cat) comptime_bake_poly(code_ast &ast.Ast, run_ast &ast.Ast) {
	if c.decls.poly_templates.len == 0 && c.decls.poly_types.len == 0 {
		return
	}
	state := ComptimeBakeState{
		run_scope_id:        run_ast.scope_id
		fn_caches:           #[string]#[string]string{@allocator: c.allocator}
		type_caches:         #[string]#[string]string{@allocator: c.allocator}
		known_instances:     #[string]bool{@allocator: c.allocator}
		module_body_lengths: #[string]int{@allocator: c.allocator}
	}
	for fqi, tmpl in c.decls.poly_templates {
		if tmpl.origin_id == run_ast.scope_id {
			state.fn_caches[fqi] = c.clone_bake_cache(tmpl.baked)
		}
	}
	for fqi, pt in c.decls.poly_types {
		if pt.origin_id == run_ast.scope_id {
			state.type_caches[fqi] = c.clone_bake_cache(pt.baked)
		}
	}
	for mangled, _ in c.decls.poly_instances {
		state.known_instances[mangled] = true
	}
	for mk, _ in c.facts.modules {
		state.module_body_lengths[mk] = c.module_ast(mk).body.len
	}
	saved_bake_comptime := c.bake_comptime
	c.bake_comptime = true
	defer {
		c.bake_comptime = saved_bake_comptime
		c.comptime_bake_rollback(state)
	}

	c.comptime_resolve_types(run_ast)
	if code_ast.has_errors() {
		return
	}
	_ := c.bake_poly_calls(code_ast)
}

// clone_bake_cache returns a copy of the instantiation cache `baked`.
fn (c &Cat) clone_bake_cache(baked #[string]string) #[string]string {
	out := #[string]string{@allocator: c.allocator}
	for key, mangled in baked {
		out[key] = mangled
	}
	return out
}

// comptime_bake_rollback rolls back (restores/undoes) the bake pipeline may have changed at comptime (`$run`).
fn (c &Cat) comptime_bake_rollback(state ComptimeBakeState) {
	for fqi, cache in state.fn_caches {
		tmpl := c.decls.poly_templates[fqi] or { continue }
		tmpl.baked.free()
		tmpl.baked = cache
	}
	for fqi, cache in state.type_caches {
		pt := c.decls.poly_types[fqi] or { continue }
		pt.baked.free()
		pt.baked = cache
	}
	dropped := []string{@allocator: c.allocator}
	for mangled, inst in c.decls.poly_instances {
		if mangled in state.known_instances {
			continue
		}
		fqi := '${inst.scope_id}.${inst.template_ident}' // scratch
		if pt := c.decls.poly_types[fqi] {
			if pt.origin_id == state.run_scope_id {
				dropped << mangled
			}
		}
		context.@allocator.free(fqi.str)
	}
	for _, mangled in dropped {
		inst := c.decls.poly_instances[mangled]
		inst.args.free()
		c.mi_delete_poly_instance(mangled)
	}
	for mk, len_before in state.module_body_lengths {
		if c.module_ast(mk).body.len != len_before {
			c.comptime_rewritten_modules.delete(c.module_stats_key(mk))
		}
	}
	dropped.free()
	state.fn_caches.free()
	state.type_caches.free()
	state.known_instances.free()
	state.module_body_lengths.free()
}
