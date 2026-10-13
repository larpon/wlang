// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The CAT: "Check And Transform"
module cat

import w
import w.ast
import w.dag
import w.facts as _ { Facts, ScopeKey, Stats, join_scope_id }
import w.infer as _ { Infer }
import w.types
import w.target

$if time_cat ? || time_all ? {
	import time
}

@[flag]
pub enum FinalizeStage {
	prepare
	comptime_checker
	comptime
	resolve_types
	rewrite
	option_result
	checker
	post_comptime
	remove_dead_code
	sanity_checks
}

@[params]
pub struct FinalizeConfig {
pub:
	stages FinalizeStage = ~FinalizeStage.zero()
}

@[params]
pub struct CatConfig {
pub:
	wtrace                w.Trace
	facts                 &Facts
	runtime_backend       w.Backend
	comptime_backend      w.Backend
	prod                  bool
	comptime_cc           string
	comptime_exec_results &ComptimeExecResults = unsafe { nil } // `comptime_exec` results
}

const c_max_bake_fixpoint_passes = 4

struct ComptimeState {
	facts &Facts
	calls u16
}

// ComptimeEval holds data for dynamic evaluation one block of W code.
pub struct ComptimeEval {
pub mut:
	body []ast.StmtId
}

pub struct Cat {
	Infer
mut:
	wtrace                    w.Trace
	comptime_calls            u16
	comptime_stack            []ComptimeState
	module_solver             dag.Solver // accumulates imports for cycle detection. Not saved/restored in ComptimeState intentionally.
	pre_parsed                map[string]PreParsedFile
	import_errors             []w.WError // module `comptime_import` import errors
	checker                   Checker
	eval                      ComptimeEval
	layout                    target.DataLayout
	runtime_backend           w.Backend
	comptime_backend          w.Backend
	prod                      bool
	comptime_cc               string
	comptime_exec_results     &ComptimeExecResults = unsafe { nil }
	reachable                 map[string]bool            // key: decl `<scope_id>.<ident>` -> reachable from a root (reference tracking)
	const_keys                map[string]bool            // key: decl `<scope_id>.<ident>` -> is a constant (reference tracking)
	const_scopes              map[string]bool            // scope ids declaring at least one constant
	dep_locals                map[string]bool            // key: fn param/local ident -> ignored as top-level dep (reference tracking)
	user_str_idents           map[string]bool            // key: receiver type ident -> magic `str` method defined in user code
	user_op_idents            map[string]map[string]bool // key: receiver type ident -> operator lexeme -> user operator method defined
	str_demanded              map[string]bool            // key: type ident -> module `str()` is generated for key
	pub_decls                 map[string]bool            // key: decl `<scope_id>.<ident>` -> is_pub (`$foreign` always `false`)
	alias_exposable           map[string]bool            // key: `<scope_id>.<ident>` of a type allowed to be aliased via `pub alias`
	alias_exposed             map[string]string          // key: `<scope_id>.<ident>` -> `pub alias` exposing it
	pub_scanned               map[string]bool            // key: module scope_id -> top level decls already scanned
	op_method_decls           map[string]w.Pos           // key: `<scope_id>.<Type>.<operator>` -> first decl position
	shadow_methods            map[string]bool            // key: `<scope_id>.<Alias>.<method>` -> registered with `@[shadow]`
	poly_templates            map[string]PolyTemplate    // key: template decl `<scope_id>.<ident>` -> extracted `$T` fn template
	poly_template_idents      map[string]bool            // key: template fn ident -> `$T` template with that fn ident exists
	automagic_str_input_ids   map[w.InputId]bool
	has_method_poly_templates bool                    // some `$T` template is a method
	typeof_late               bool                    // `$typeof(<value>)`
	typeof_deferred           map[int]bool            // `$typeof(...)`
	poly_types                map[string]PolyType     // key: decl `<scope_id>.<ident>` -> extracted `.<...>` struct/union/enum template
	poly_instances            map[string]PolyInstance // key: (mangled) instance ident (e.g. `Box_int`) -> its template fqi + args
	//
	bake_deferrals      int // calls bake pass skipped over
	bake_deferred_error string
	bake_deferred_pos   w.Pos
	bake_comptime       bool // `true` if baking a (throwaway) comptime (`$run`) AST
	bake_module_pending bool // `true` if a module finalize did not bake another module's template... *sigh*
	//
	comptime_only_strs map[string]bool // key: receiver type ident
	comptime_only_fns  map[string]bool // key: generated fn ident
	//
	comptime_for_view_counter int
	comptime_for_views_used   map[string]bool
	//
	comptime_rewritten_modules map[string]bool // key: module alias -> already rewritten during comptime (`$run`/`$if`) compile(s)
	const_checked_modules      map[string]bool // key: module alias -> is checked by `check_const_readonly`
	const_errors               []w.WError
	rewrite                    RewriteState
	//
	program_ast &ast.AST = unsafe { nil } // current program AST being finalized (for defaults/copy fallbacks)
	baking_ast  &ast.AST = unsafe { nil } // module AST `bake_module_call_sites` is changing (`c.facts.modules` holds a stale copy of it)
}

struct MapElemTemp {
	map_ident string
	key_ident string // (converted) key temp
	scope_id  string
}

struct RewriteState {
mut:
	in_passes              bool
	is_comptime_compile    bool
	map_elem_temps         map[string]MapElemTemp // `<scope_id>.<temp>` -> map read
	map_base_sources       map[string]ast.ExprId  // `<scope_id>.<__mbase temp>` -> copied member or index expr
	map_read_temps         map[string]string      // statement `m[k]` read -> temp var name
	method_recv_temps      map[string]string      // receiver chain (`a.b.c`) -> temp var name
	method_recv_share      bool                   // `true` = keep statement receiver temps
	method_recv_counter    int                    // avoid colliding temp vars for method receiver rewrites
	desugar_counter        int                    // counter to avoid collisions with e.g. temp vars written in array and map desugaring
	heap_counter           int                    // counter to avoid collisions with temp vars written in heap struct init desugaring
	defer_counter          int                    // counter to avoid collisions with the temp vars written in `defer` desugaring
	in_allocator_bootstrap bool                   // inside a `@[w_allocator_bootstrap]` fn body (heap desugar)
	cmp_rewritten          bool                   // a comparison was rewritten
	cmp_user_ops_only      bool                   // `true` if inside the `cmp` module and rewrite only user operator methods
}

fn (mut c Cat) push_comptime_state() {
	c.comptime_stack << ComptimeState{
		facts: c.facts
		calls: c.comptime_calls
	}
}

fn (mut c Cat) module_stats_push(alias string) Stats {
	saved := c.facts.stats
	c.facts.stats = c.facts.ast_stats[alias]
	return saved
}

fn (mut c Cat) module_stats_pop(alias string, saved Stats) {
	c.facts.ast_stats[alias] = c.facts.stats
	c.facts.stats = saved
}

fn (mut c Cat) pop_comptime_state() {
	state := c.comptime_stack.pop()
	c.facts = state.facts
	c.comptime_calls = state.calls
}

// merge_and_restore_key merges `src` into `c.facts` and resets `c.facts.key`.
fn (mut c Cat) merge_and_restore_key(src &Facts) ! {
	saved_outer_key := c.facts.key
	c.facts.merge(src, add_stats: false)!
	c.facts.default_key()
	if saved_outer_key.components() >= 1 {
		c.facts.key = saved_outer_key
	}
}

pub fn make(config CatConfig) Cat {
	comptime_backend := config.comptime_backend
	return Cat{
		Infer:                 Infer{
			facts: config.facts
		}
		wtrace:                config.wtrace
		layout:                target.for_target(config.facts.target_os(), config.facts.target_arch())
		runtime_backend:       config.runtime_backend
		comptime_backend:      comptime_backend
		prod:                  config.prod
		comptime_cc:           config.comptime_cc
		comptime_exec_results: config.comptime_exec_results
	}
}

pub fn (mut c Cat) free() {
	unsafe {
		c.reachable.free()
		c.const_keys.free()
		c.const_scopes.free()
		c.dep_locals.free()
		c.comptime_stack.free()
		c.eval.body.free()
		c.checker.touched_exprs.free()
		c.checker.touched_stmts.free()
		c.checker.undefined_idents.free()
		for mut lexical_scope in c.checker.lexical {
			lexical_scope.free()
		}
		c.checker.lexical.free()
		c.checker.reported_casts.free()
		c.checker.reported_overflows.free()
		c.checker.reported_compares.free()
		c.checker.reported_same_named.free()
		c.checker.declared.free()
		c.user_str_idents.free()
		c.comptime_only_strs.free()
		c.comptime_only_fns.free()
		c.str_demanded.free()
		c.comptime_rewritten_modules.free()
		c.const_checked_modules.free()
		c.const_errors.free()
		for _, mut operators in c.user_op_idents {
			operators.free()
		}
		c.user_op_idents.free()
		c.pub_decls.free()
		c.pub_scanned.free()
		c.op_method_decls.free()
		for _, mut template in c.poly_templates {
			template.baked.free()
			template.src.free()
		}
		c.poly_templates.free()
		for _, mut poly_type in c.poly_types {
			poly_type.baked.free()
			poly_type.poly_params.free()
			poly_type.src.free()
		}
		c.poly_types.free()
		for _, mut instance in c.poly_instances {
			instance.args.free()
		}
		c.poly_instances.free()
		c.rewrite.map_elem_temps.free()
		c.rewrite.map_base_sources.free()
		c.rewrite.map_read_temps.free()
		c.rewrite.method_recv_temps.free()
		// NOTE: `pre_parsed` values hold ASTs and `&Facts` shared with `facts.modules`, only the map itself is ours
		c.pre_parsed.free()
	}
	c.module_solver.free()
}

// finalize finalizes `code_ast` by checking various AST constructs and making various transformations
// to the AST e.g. transformations of `ast.CompTime*` nodes to `ast.*LitExpr`.
// finalize expects `code_ast` to be a full AST.
// NOTE: it is strongly adviced that programmers handle any `code_ast.errors` after calling this method
pub fn (mut c Cat) finalize(mut code_ast ast.AST, config FinalizeConfig) ! {
	assert c.facts != unsafe { nil }
	if code_ast.type == .program {
		c.program_ast = unsafe { &code_ast }
		defer(fn) {
			c.program_ast = unsafe { nil }
		}
	}
	$if trace_facts ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} stages ${config.stages}')
	}
	c.wtrace = c.wtrace.bump_level()
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
	}

	if c.prod {
		c.remove_asserts(mut code_ast)
	}

	if config.stages.has(.prepare) {
		c.prepare(mut code_ast, config)!
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.comptime_checker) {
		c.comptime_checker(mut code_ast)!
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.comptime) {
		// `$typeof(T).has_eq` in comptime
		c.collect_user_op_methods(code_ast)
		c.comptime(mut code_ast)!
		if code_ast.has_errors() {
			return
		}
		c.comptime_marked_string_inters_to_lits(mut code_ast)
	}

	if config.stages.has(.resolve_types) {
		c.collect_poly_templates(mut code_ast)
		if code_ast.has_errors() {
			return
		}
		c.check_unresolved_dyn_members(mut code_ast)
		if code_ast.has_errors() {
			return
		}
		c.check_variadic_readonly(mut code_ast)
		if code_ast.has_errors() {
			return
		}
		c.resolve_fixed_array_sizes(mut code_ast)
		// NOTE: *after* `resolve_fixed_array_sizes` ... *sigh*
		c.rewrite_fixed_array_inits(mut code_ast)
		if code_ast.has_errors() {
			return
		}
		c.resolve_types(mut code_ast)!
		if code_ast.has_errors() {
			return
		}
		// NOTE: *after* `resolve_types` so the generators see resolved types
		c.rewrite_asserts(mut code_ast)
		c.generate_auto_methods(mut code_ast) or {
			panic('(${@FILE_LINE}) generating auto methods failed: ${err.msg()}')
		}
		// TODO: this sucks... ONLY called to pick up decls generated in generate_auto_methods...
		c.resolve_types(mut code_ast)!
		if code_ast.has_errors() {
			return
		}
		ast_nodes := code_ast.node_count() + c.poly_instances.len
		mut baked := c.bake_poly_calls(mut code_ast)!
		if code_ast.has_errors() {
			return
		}
		// NOTE: leave these TODO comments to document how much we want to avoid this...
		// TODO: currently we need to iterate these passes several times to resolve baked `.<...>` instances and
		// `Thread` types that can be deeply nested or in modules because bake process can make new locals... Not sure how to tackle this...
		// TODO: this sucks... also called to pick up decls generated in generate_auto_methods...
		// TODO: FFS fix this cat-and-mouse chase crap at some point (`cmp.eq` can be emitted in baking before here ...)
		mut prev_nodes := ast_nodes
		for pass := 0; pass < c_max_bake_fixpoint_passes; pass++ {
			if !baked && code_ast.node_count() + c.poly_instances.len == prev_nodes && !(pass == 0
				&& c.facts.code.has_spawn) {
				break
			}
			prev_nodes = code_ast.node_count() + c.poly_instances.len

			c.resolve_types(mut code_ast)!
			if code_ast.has_errors() {
				return
			}
			c.rewrite_asserts(mut code_ast)
			c.generate_auto_methods(mut code_ast) or {
				panic('(${@FILE_LINE}) generating auto methods for baked types failed: ${err.msg()}')
			}

			c.resolve_types(mut code_ast)!
			if code_ast.has_errors() {
				return
			}
			baked = c.bake_poly_calls(mut code_ast)!
			if code_ast.has_errors() {
				return
			}
		}
		if c.typeof_deferred.len > 0 {
			// `$typeof(<value>)` left by `comptime`
			c.facts.stats.comptime.typeof_expr += u16(c.typeof_deferred.len)
			c.typeof_deferred.clear()
			c.typeof_late = true
			c.comptime_walk(mut code_ast)!
			c.typeof_late = false
			// `x := $typeof(<value>)` should have a type now...
			c.resolve_types(mut code_ast)!
		}
		c.rewrite_asserts(mut code_ast, unresolved: true)
		c.pad_poly_fixed_array_inits(mut code_ast)
		c.check_unresolved_types(mut code_ast)
		if code_ast.has_errors() {
			return
		}
		c.check_symbol_access(mut code_ast)
		if code_ast.has_errors() {
			return
		}
		// TODO: fix this mess, it should work always??
		if code_ast.type == .module && code_ast.scope_id != w.c_global_ident {
			c.facts.solver.reset_traversal()
			ordered := c.facts.solver.resolve(allow_cyclic: true) or {
				panic('(${@FILE_LINE}) ${err}')
			}
			c.reorder_body_by_deps(mut code_ast, ordered)
		}
	}

	if config.stages.has(.rewrite) {
		c.check_const_readonly(code_ast, mut code_ast.errors)
		for mod_alias, mod_ast in c.facts.modules {
			c.check_module_const_readonly(mod_ast, mod_alias)
		}
		code_ast.errors << c.const_errors
		c.const_errors.clear()
		if code_ast.has_errors() {
			return
		}
		c.rewrite(mut code_ast, config)
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.post_comptime) {
		c.post_comptime(mut code_ast, config)
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.option_result) {
		c.check_option_result(mut code_ast)
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.checker) {
		c.checker = Checker{} // reset the checker state from the comptime run
		c.checker(mut code_ast, after_rewrite: config.stages.has(.rewrite))!
		if code_ast.has_errors() {
			return
		}
		c.check_foreign_type_sizes(mut code_ast)
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.option_result) {
		// NOTE: after checker so types in `or { }` should be inferred at this point
		c.check_or_block_values(mut code_ast)
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.remove_dead_code) {
		c.compute_reachable(code_ast)
		c.remove_unreachable_decls(mut code_ast)
		unsafe { c.reachable.free() }
		c.reachable = map[string]bool{}
	}

	// $if dump_final ? {
	// 	eprintln('> cat final ${code_ast.type} AST:')
	// 	code_ast.dump()
	// }

	$if !prod { // TODO:add no_sanity_checks to see if there's a test speed up
		if config.stages.has(.sanity_checks) {
			c.sanity_checks(code_ast)!
			c.sanity_check_c_ffi_flags(mut code_ast)
		}
	}
	c.wtrace = c.wtrace.unbump_level()
	$if trace_facts ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} done stages ${config.stages}')
	}
}

// remove_asserts removes `assert` statements in `code_ast` with a `;` *except* for any in `_test.w` files.
fn (mut c Cat) remove_asserts(mut code_ast ast.AST) {
	for id in 0 .. code_ast.stmts.len {
		stmt := code_ast.stmts[id]
		if stmt is ast.AssertStmt && stmt.report == .exit {
			c.comptime_delete_expr(mut code_ast, stmt.expr)
			c.comptime_delete_expr(mut code_ast, stmt.message)
			code_ast.set_stmt(ast.StmtId(id), ast.SemicolonStmt{
				pos: stmt.pos
			})
		}
	}
}

fn (mut c Cat) sort_top_level_orders(mut code_ast ast.AST) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if c.facts.code.has_fn_main {
		_ := c.facts.scopes[code_ast.scope_id] or {
			panic('(${@FILE_LINE}) failed looking up scope "${code_ast.scope_id}"')
		}
		// dump(ast_scopes)
	} else {
		if code_ast.type == .module {
			_ := c.facts.scopes[code_ast.scope_id] or {
				panic('(${@FILE_LINE}) failed looking up scope "${code_ast.scope_id}"')
			}
		}
	}

	// For checking cyclic `$run`
	mut cyclic_run_consts := []string{}
	for stmt_id in code_ast.body {
		tl_stmt := code_ast.stmt(stmt_id)
		if tl_stmt is ast.DeclStmt {
			value := code_ast.expr(tl_stmt.value)
			if value is ast.CompTimeExpr && value.ident == .run {
				fqi := '${tl_stmt.scope_id}.${tl_stmt.ident}'
				if c.facts.solver.in_cycle(fqi) {
					cyclic_run_consts << fqi
				}
			}
		}
	}
	c.facts.solver.reset_traversal()
	// Use `allow_cyclic: true` to allow for mutually recursive fns/methods
	mut top_level_ordered := c.facts.solver.resolve(
		allow_cyclic: true
		visit_first:  cyclic_run_consts
	) or { panic(err) }
	$if dump_top_level_order ? {
		eprintln('> facts cat ${@FN} order of resolved dependencies:')
		// dump(c.facts.solver)
		for fqi in top_level_ordered {
			eprintln('> * ${fqi}')
		}
	}
	if c.facts.code.has_fn_main {
		mut new_top_level := []ast.StmtId{cap: code_ast.body.len}
		// `$import`/`$load`/`$code` keep modules and symbols that comptime `$run` _may_ depend on
		for j := 0; j < code_ast.body.len; {
			tl_stmt := code_ast.stmt(code_ast.body[j])
			if tl_stmt is ast.CompTimeStmt && tl_stmt.ident in [.import, .load, .code]! {
				new_top_level << code_ast.body[j]
				code_ast.body.delete(j)
			} else {
				j++
			}
		}
		// Optimization: index declarations by `<scope_id>.<ident>` so each resolved dependency is a map get instead of a body scan
		mut by_key := map[string][]int{}
		mut taken := []bool{len: code_ast.body.len}
		defer {
			unsafe {
				by_key.free()
				taken.free()
			}
		}
		for j, stmt_id in code_ast.body {
			tl_stmt := code_ast.stmt(stmt_id)
			match tl_stmt {
				ast.DeclStmt {
					value := code_ast.expr(tl_stmt.value)
					if value is ast.FnExpr && value.is_method && value.params.len > 0
						&& value.params[0].type !is types.Primitive {
						// keyed like its `<scope>.<Type>.<method>` node, same named methods of other types differ
						by_key['${tl_stmt.scope_id}.${value.params[0].type.ident(ptr: false)}.${tl_stmt.ident}'] << j
					} else {
						by_key[join_scope_id(tl_stmt.scope_id, tl_stmt.ident)] << j
					}
				}
				ast.UnionOrStructDeclStmt, ast.EnumDeclStmt, ast.AliasDeclStmt {
					by_key[join_scope_id(tl_stmt.scope_id, tl_stmt.ident)] << j
				}
				else {}
			}
		}
		mut main_decl_stmt_id := ast.StmtId(ast.c_nothing)
		for _, fqi in top_level_ordered {
			fqi_scope_key := ScopeKey.from_id(fqi)
			module_id := fqi_scope_key.module_id()
			ident := fqi.all_after_last('.')
			key := join_scope_id(module_id, ident)
			for j in by_key[fqi] or { by_key[key] or { continue } } {
				if taken[j] {
					continue
				}
				stmt_id := code_ast.body[j]
				tl_stmt := code_ast.stmt(stmt_id)
				if tl_stmt is ast.DeclStmt && ident == w.c_main_fn_ident {
					taken[j] = true
					main_decl_stmt_id = stmt_id
					break
				}
				taken[j] = true
				new_top_level << stmt_id
				break
			}
			unsafe { key.free() }
		}

		for j, stmt_id in code_ast.body {
			if !taken[j] {
				new_top_level << stmt_id
			}
		}
		if code_ast.type == .program {
			new_top_level << main_decl_stmt_id
		}
		unsafe {
			code_ast.body.free()
		}
		code_ast.body = new_top_level
	}
}

fn (c &Cat) reorder_body_by_deps(mut mod_ast ast.AST, ordered []string) {
	mut new_body := []ast.StmtId{cap: mod_ast.body.len}
	mut placed := map[int]bool{}
	for fqi in ordered {
		for stmt_id in mod_ast.body {
			if int(stmt_id) in placed {
				continue
			}
			if c.decl_stmt_key(mod_ast, stmt_id) == fqi {
				new_body << stmt_id
				placed[int(stmt_id)] = true
				break
			}
		}
	}
	for stmt_id in mod_ast.body {
		if int(stmt_id) !in placed {
			new_body << stmt_id
		}
	}
	unsafe { mod_ast.body.free() }
	mod_ast.body = new_body
}

fn (c &Cat) decl_stmt_key(mod_ast &ast.AST, stmt_id ast.StmtId) string {
	stmt := mod_ast.stmt(stmt_id)
	return match stmt {
		ast.DeclStmt { '${stmt.scope_id}.${stmt.ident}' }
		ast.UnionOrStructDeclStmt { '${stmt.scope_id}.${stmt.ident}' }
		ast.EnumDeclStmt { '${stmt.scope_id}.${stmt.ident}' }
		ast.AliasDeclStmt { '${stmt.scope_id}.${stmt.ident}' }
		else { '' }
	}
}

// include_builtin implicitly includes the `builtin` module needed for W's builtin types and data structures.
pub fn (mut c Cat) include_builtin() ! {
	$if trace_facts ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN}')
		defer(fn) { eprintln('${c.wtrace.indent('<')} cat ${@FN}') }
	}
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}
	// implicitly `$import builtin` - uses a temporary AST for node allocation
	mut tmp_ast := ast.AST{}
	tmp_ast.init_pools()
	import_stmt_id := tmp_ast.make_stmt(ast.ImportStmt{
		path:  w.c_builtin_ident
		alias: w.c_builtin_ident
	})

	c.facts.stats.comptime.import_stmt++
	c.comptime_import(mut tmp_ast, ast.CompTimeStmt{
		ident:    .import
		stmt:     import_stmt_id
		scope_id: '${w.c_unused_scope_id} (include_builtin)'
	})!
}

// prepare prepares the CAT with data needed in later stages
fn (mut c Cat) prepare(mut code_ast ast.AST, config FinalizeConfig) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
	}

	// if code_ast.type == .module && code_ast.modules.len > 0 {
	// 	code_ast.error('(${@FILE_LINE}) ${code_ast.type} "${code_ast.scope_id}" can not have sub-modules (YET?), only "${w.c_main_fn_scope}" can')
	// }

	// Polymorphic templates is collected before any other stage (their bodies are "special")...
	c.collect_poly_templates(mut code_ast)
	if code_ast.has_errors() {
		return
	}

	mut pos_main := w.Pos{}
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		if stmt is ast.DeclStmt {
			value := code_ast.expr(stmt.value)
			if value is ast.FnExpr {
				fn_expr := value
				if code_ast.type != .program && fn_expr.ident == w.c_main_fn_ident {
					code_ast.error('(${@FILE_LINE}) ${code_ast.type} "${code_ast.scope_id}" can not define a main function, only "${w.c_main_fn_scope}" can',
						pos: fn_expr.pos
					)
				}
				if fn_expr.scope_id() == w.c_main_fn_scope_id {
					node := fn_expr
					ident := node.ident
					if c.facts.code.has_fn_main {
						code_ast.error('(${@FILE_LINE}) function "${ident}" can only be declared once in a program',
							pos: pos_main
						)
					}
					if node.captures.len > 0 {
						code_ast.error('(${@FILE_LINE}) function "${ident}" can not be a closure and may thus not capture variables',
							pos: node.pos
						)
					}
					if node.params.len > 0 {
						code_ast.error('(${@FILE_LINE}) function "${ident}" can not take parameters',
							pos: node.pos
						)
					}
					pos_main = node.pos
					c.facts.code.has_fn_main = true
				}
			}
		}
		c.track_top_level_deps(code_ast, stmt_id)
	}
	if code_ast.has_errors() {
		return
	}

	// TODO: lives here, since moving it later `.comptime_checker` stage will resurface the panic crash this fixes... :(
	c.check_module_shadowing(mut code_ast)
	if code_ast.has_errors() {
		return
	}

	// Resolve any `[<const>]T` lengths, that can be reolved, first
	c.resolve_fixed_array_sizes(mut code_ast, types_only: true)

	// Register top-level types, before compile time runs
	c.resolve_types_in(mut code_ast, code_ast.body, ScopeKey.from_id(code_ast.scope_id))!
	if code_ast.has_errors() {
		return
	}

	// TODO: make it `inject_implicit_imports`... more will likely come...
	c.inject_async_import(mut code_ast)
	c.inject_test_import(mut code_ast)
	if code_ast.has_errors() {
		return
	}

	$if trace_facts ? {
		if c.facts.code.has_fn_main {
			eprintln('> facts AST "${code_ast.scope_id}" (${code_ast.type}) has main function')
		} else {
			eprintln('> facts AST "${code_ast.scope_id}" (${code_ast.type}) has NO main function')
		}
		if c.facts.code.has_context {
			eprintln('> facts AST "${code_ast.scope_id}" (${code_ast.type}) uses context')
		} else {
			eprintln('> facts AST "${code_ast.scope_id}" (${code_ast.type}) does NOT use context')
		}
	}
}

fn (mut c Cat) track_top_level_deps(code_ast &ast.AST, stmt_id ast.StmtId) {
	stmt := code_ast.stmt(stmt_id)
	c.dep_locals.clear() // Reset for each top-level declaration (see `collect_decl_deps_expr`)
	match stmt {
		ast.DeclStmt {
			value := code_ast.expr(stmt.value)
			if value is ast.FnExpr {
				fn_expr := value
				if !fn_expr.is_method {
					caller_fqi := '${stmt.scope_id}.${stmt.ident}'
					c.facts.solver.add_once(caller_fqi, [])
					for parameter in fn_expr.params {
						c.dep_locals[parameter.ident] = true
					}
					c.collect_decl_deps_stmt(code_ast, fn_expr.body, caller_fqi, stmt.scope_id)
				} else if fn_expr.params.len > 0 && fn_expr.params[0].type !is types.Primitive {
					type_fqi := '${stmt.scope_id}.${fn_expr.params[0].type.ident(ptr: false)}'
					method_fqi := '${type_fqi}.${stmt.ident}'
					c.facts.solver.add_once(type_fqi, [method_fqi])
					for parameter in fn_expr.params {
						c.dep_locals[parameter.ident] = true
					}
					c.collect_decl_deps_stmt(code_ast, fn_expr.body, method_fqi, stmt.scope_id)
				}
				for parameter in fn_expr.params {
					if parameter.type !is types.Primitive {
						type_fqi := '${stmt.scope_id}.${parameter.type.ident(ptr: false)}'
						c.facts.solver.add_once('${type_fqi}.${stmt.ident}', [
							type_fqi,
						])
					}
				}
			} else {
				caller_fqi := '${stmt.scope_id}.${stmt.ident}'
				c.facts.solver.add_once(caller_fqi, [])
				c.collect_decl_deps_expr(code_ast, stmt.value, caller_fqi, stmt.scope_id)
			}
		}
		ast.UnionOrStructDeclStmt {
			caller_fqi := '${stmt.scope_id}.${stmt.ident}'
			c.facts.solver.add_once(caller_fqi, [])
			for field in stmt.fields {
				c.collect_decl_deps_type(code_ast, field.type, caller_fqi, stmt.scope_id)
				c.collect_decl_deps_expr(code_ast, field.default, caller_fqi, stmt.scope_id)
			}
		}
		ast.EnumDeclStmt {
			caller_fqi := '${stmt.scope_id}.${stmt.ident}'
			c.facts.solver.add_once(caller_fqi, [])
			for field in stmt.fields {
				c.collect_decl_deps_expr(code_ast, field.value, caller_fqi, stmt.scope_id)
			}
		}
		ast.AliasDeclStmt {
			c.facts.solver.add_once('${stmt.scope_id}.${stmt.ident}', [])
		}
		else {}
	}
}

pub fn (mut c Cat) post_comptime(mut code_ast ast.AST, config FinalizeConfig) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
	}

	// TODO: does not do what it should yet... The idea is to remove unused functions that where only used at compile time
	mut facts := c.facts

	$if trace_facts ? {
		eprintln('> facts === POST COMPILE TIME *BEFORE* (${code_ast.type} "${code_ast.scope_id}") ===')
		calls := facts.calls()
		if calls.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, usage in calls {
			assert usage.ct_calls == 0
			if usage.references == 1 && usage.rt_calls == 0 && usage.ct_calls == 0 {
				eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
					usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime) **TODO: UNUSED, COULD BE REMOVED FROM AST**')
			} else {
				eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
					usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime)')
			}
		}
	}

	facts.access_table.free_scope(code_ast.scope_id)
	c.const_keys = map[string]bool{}
	c.const_scopes = map[string]bool{}
	c.resolve_access(mut code_ast)

	// (re)resolve every module access table under its own (final) scope
	for mod_alias in c.facts.modules.keys() {
		mut mod_ast := c.facts.modules[mod_alias] or { continue }
		if mod_ast.body.len == 0 {
			continue
		}
		c.facts.access_table.free_scope(mod_ast.scope_id)
		c.const_keys = map[string]bool{}
		c.const_scopes = map[string]bool{}
		c.resolve_access(mut mod_ast)
		if mod_ast.errors.len > 0 {
			// module errors are program errors
			code_ast.errors << mod_ast.errors
			mod_ast.errors = []
		}
		c.facts.modules[mod_alias] = mod_ast
	}

	$if trace_facts ? {
		eprintln('> facts === POST COMPILE TIME *AFTER* (${code_ast.type} "${code_ast.scope_id}") ===')
		calls_after := facts.calls()
		if calls_after.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, usage in calls_after {
			assert usage.ct_calls == 0
			eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
				usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime)')
		}
	}
}

fn (mut c Cat) fill_union_or_struct_init_defaults(mut code_ast ast.AST) {
	// OPTIMIZE: the faster this method can go the better... it is called in many places...
	mut facts := c.facts
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.UnionOrStructInitExpr {
			// NOTE: is this needed?
			// if expr.type_ident == w.c_deferred_struct_type_ident {
			// 	continue
			// }
			type_opt, scope := facts.find_type(expr.type_ident, ScopeKey.from_id(expr.origin_scope_id))
			if type_type := type_opt {
				if type_type is types.Struct {
					if type_type.is_foreign {
						continue
					}
					fqi := '${scope.name}.${expr.type_ident}'
					mut sie := expr
					mut spread_id := ast.ExprId(ast.c_nothing)
					if spread_kv := sie.spread_field(code_ast) {
						spread_src := code_ast.expr(spread_kv.value)
						if spread_src is ast.IdentExpr || spread_src is ast.MemberExpr {
							spread_id = spread_kv.value
						} else {
							code_ast.errors << w.make_error(.cat, '`...` spread source must be a variable or a field',
								pos: code_ast.expr(spread_kv.value).pos_bug()
							)
						}
						sie.delete_spread_field(mut code_ast)
					}
					for field in type_type.fields {
						if !sie.has_field(code_ast, field.ident) {
							if spread_id != ast.c_nothing {
								left := code_ast.copy_expr_from(&code_ast, spread_id)
								spread_expr := code_ast.expr(spread_id)
								src_scope_id := match spread_expr {
									ast.IdentExpr, ast.MemberExpr { spread_expr.scope_id }
									else { code_ast.scope_id }
								}
								member_id := code_ast.make_expr(ast.MemberExpr{
									pos:      spread_expr.pos_bug()
									left:     left
									ident:    field.ident
									scope_id: src_scope_id
								})
								sie.add_field(mut code_ast, field.ident, fqi, member_id)
								continue
							}
							resolved_field := types.Field{
								ident:        field.ident
								type:         facts.resolve_type(field.type, ScopeKey.from_id(scope.name),
									ptr:   false
									alias: true
								)
								default_expr: field.default_expr
							}
							default_id := c.struct_field_default_value(mut code_ast, expr.type_ident,
								scope.name, resolved_field)
							sie.add_field(mut code_ast, field.ident, fqi, default_id)
						}
					}
					code_ast.set_expr(ast.ExprId(u32(i)), sie)
				} else if type_type is types.Union {
					// For unions, only fill with first field's default if no fields provided
					mut sie := expr
					if spread_kv := sie.spread_field(code_ast) {
						code_ast.errors << w.make_error(.cat, '`...` spread is not supported in union inits',
							pos: code_ast.expr(spread_kv.value).pos_bug()
						)
						sie.delete_spread_field(mut code_ast)
					}
					if sie.fields.len == 0 && type_type.fields.len > 0 {
						fqi := '${scope.name}.${expr.type_ident}'
						field := type_type.fields[0]
						resolved_field := types.Field{
							ident:        field.ident
							type:         facts.resolve_type(field.type, ScopeKey.from_id(scope.name),
								ptr:   false
								alias: true
							)
							default_expr: field.default_expr
						}
						default_id := c.struct_field_default_value(mut code_ast, expr.type_ident,
							scope.name, resolved_field)
						sie.add_field(mut code_ast, field.ident, fqi, default_id)
					}
					code_ast.set_expr(ast.ExprId(u32(i)), sie)
				}
			}
		}
	}
}

// stats_add_desugar_node increments desugar stats counter for `id`.
// Useful to track when CAT creates (or copies) a node that is expected to be rewritten.
fn (mut c Cat) stats_add_desugar_node(code_ast &ast.AST, id ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(id)
	match expr {
		ast.ArrayInitExpr {
			if !expr.is_fixed {
				c.facts.stats.desugar.array_init_expr++
			}
		}
		ast.MapInitExpr {
			c.facts.stats.desugar.map_init_expr++
		}
		ast.StringInterLitExpr {
			c.facts.stats.desugar.string_inter_expr++
		}
		ast.EnumValueExpr {
			c.facts.stats.desugar.enum_value_expr++
		}
		ast.IndexExpr {
			if expr.or_block != ast.c_nothing {
				c.facts.stats.desugar.index_or_expr++
			}
		}
		ast.InfixExpr {
			if expr.operator.kind in [.key_in, .not_in]! {
				c.facts.stats.desugar.in_expr++
			}
		}
		else {}
	}
}

fn (mut c Cat) struct_field_default_value(mut code_ast ast.AST, struct_ident string, struct_scope string, field types.Field) ast.ExprId {
	if field.default_expr == 0 {
		return c.make_type_default_expr(mut code_ast, field.type, struct_scope)
	}
	mut src_ast := ast.AST{}
	mut found := false
	for alias in c.facts.modules.keys() {
		m := c.facts.modules[alias] or { continue }
		for sid in m.body {
			s := m.stmt(sid)
			if s is ast.UnionOrStructDeclStmt && s.ident == struct_ident
				&& s.scope_id == struct_scope {
				src_ast = m
				found = true
				break
			}
		}
		if found {
			break
		}
	}
	// The struct may be declared in the program while the init is in a module (baked polymorphic fns)
	if !found && c.program_ast != unsafe { nil } && c.program_ast.scope_id != code_ast.scope_id {
		p_ast := c.program_ast
		for sid in p_ast.body {
			s := p_ast.stmt(sid)
			if s is ast.UnionOrStructDeclStmt && s.ident == struct_ident
				&& s.scope_id == struct_scope {
				src_ast = *p_ast
				found = true
				break
			}
		}
	}
	if found && src_ast.scope_id != code_ast.scope_id {
		copy_id := code_ast.copy_expr_from(&src_ast, ast.ExprId(field.default_expr))
		if !c.rewrite.in_passes {
			c.stats_add_desugar_node(&code_ast, copy_id)
		}
		return copy_id
	}
	if expr_contains_comptime(code_ast, ast.ExprId(field.default_expr)) {
		return ast.ExprId(field.default_expr)
	}
	copy_id := code_ast.copy_expr_from(&code_ast, ast.ExprId(field.default_expr))
	if !c.rewrite.in_passes {
		c.stats_add_desugar_node(&code_ast, copy_id)
	}
	return copy_id
}

fn expr_contains_comptime(code_ast &ast.AST, id ast.ExprId) bool {
	if id == ast.c_nothing {
		return false
	}
	expr := code_ast.expr(id)
	return match expr {
		ast.CompTimeExpr, ast.CompTimeConstExpr {
			true
		}
		ast.InfixExpr, ast.AssignExpr {
			expr_contains_comptime(code_ast, expr.left)
				|| expr_contains_comptime(code_ast, expr.right)
		}
		ast.PrefixExpr {
			expr_contains_comptime(code_ast, expr.right)
		}
		ast.CallExpr {
			mut found := expr_contains_comptime(code_ast, expr.callee)
			for arg in expr.args {
				found = found || expr_contains_comptime(code_ast, arg)
			}
			found
		}
		ast.IndexExpr {
			expr_contains_comptime(code_ast, expr.left)
				|| expr_contains_comptime(code_ast, expr.index)
		}
		ast.MemberExpr {
			expr_contains_comptime(code_ast, expr.left)
		}
		ast.GroupExpr {
			expr_contains_comptime(code_ast, expr.expr)
		}
		ast.CastExpr {
			expr_contains_comptime(code_ast, expr.expr)
		}
		ast.UnionOrStructInitExpr {
			mut found := false
			for kv in expr.fields {
				found = found || expr_contains_comptime(code_ast, kv.value)
			}
			found
		}
		ast.ArrayInitExpr {
			mut found := expr_contains_comptime(code_ast, expr.init)
				|| expr_contains_comptime(code_ast, expr.cap)
				|| expr_contains_comptime(code_ast, expr.len)
			for e in expr.exprs {
				found = found || expr_contains_comptime(code_ast, e)
			}
			found
		}
		ast.StringInterLitExpr {
			mut found := expr_contains_comptime(code_ast, expr.at_expr)
			for e in expr.expr_ids {
				found = found || expr_contains_comptime(code_ast, e)
			}
			found
		}
		else {
			false
		}
	}
}

@[params; if trace_parser ?]
struct TraceOptions {
	custom string
}

@[if trace_comptime ?]
pub fn (mut c Cat) trace(pre string, fn_name string, opts TraceOptions) {
	prefix := c.wtrace.indent(pre)
	custom := if opts.custom != '' { ' ${opts.custom}' } else { '' }
	eprintln('${prefix} ${fn_name}${custom}')
}
