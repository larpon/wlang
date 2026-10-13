// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The CAT: "Check And Transform"
$import mem
$import os
$import w
$import w.ast
$import w.dag
$import w.facts
$import w.infer
$import w.lexer
$import w.parser
$import w.target
$import w.token
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

c_max_bake_fixpoint_passes :: 4

pub enum FinalizeStage {
	prepare          = 1
	comptime_checker = 2
	comptime         = 4
	resolve_types    = 8
	rewrite          = 16
	option_result    = 32
	checker          = 64
	post_comptime    = 128
	remove_dead_code = 256
	sanity_checks    = 512
	all              = 1023 // every stage (V's `~FinalizeStage.zero()`)
}

// stage_has returns `true` if `stage` is set in the `stages` bit set.
// NOTE: `stages` is an `int`, not a `FinalizeStage`: a W enum rejects a cast to a value no
// variant declares, so it cannot hold a combination the way V's `@[flag]` enum does
fn stage_has(stages int, stage FinalizeStage) bool {
	return (stages & int(stage)) != 0
}

@[params]
pub struct FinalizeConfig {
	stages int = int(FinalizeStage.all)
}

@[params]
pub struct CatConfig {
	wtrace                w.Trace
	runtime_backend       w.Backend
	comptime_backend      w.Backend
	prod                  bool // `-prod` build: `assert` statements are removed
	comptime_cc           string
	comptime_exec_results &ComptimeExecResults = nil // `comptime_exec` results
	types_reg             &types.Types
	facts                 &facts.Facts
	allocator             mem.Allocator
}

pub struct RewriteState {
	in_passes              bool // `true` while `rewrite_ast_passes` (or the comptime passes) run
	is_comptime_compile    bool
	desugar_counter        int // counter to avoid collisions with e.g. temp vars written in array and map desugaring
	heap_counter           int // counter to avoid collisions with temp vars written in heap struct init desugaring
	defer_counter          int // counter to avoid collisions with the temp vars written in `defer` desugaring
	in_allocator_bootstrap bool // inside a `@[w_allocator_bootstrap]` fn body (heap desugar)
	cmp_rewritten          bool // a comparison was rewritten
	cmp_user_ops_only      bool // `true` if inside the `cmp` module and rewrite only user operator methods
	map_read_temps         #[string]string // `m[k]` read -> the temp its value was read into, per statement
	map_elem_temps         #[string]MapElemTemp // `<scope>.<temp>` -> origin map read
	map_base_sources       #[string]ast.ExprId // `<scope>.<__mbase temp>` -> copied member or index expr
	method_recv_temps      #[string]string // receiver chain (`a.b.c`) -> temp var name
	method_recv_share      bool // `true` = keep statement receiver temps
	method_recv_counter    int // avoid colliding temp vars for method receiver rewrites
}

// MapElemTemp is the map read a `__mrd_*` / `x := m[k]` temp came from.
pub struct MapElemTemp {
	map_ident string
	key_ident string
	scope_id  string
}

// ComptimeEval holds the statements a `$if` expression branch runs before its value.
pub struct ComptimeEval {
	body []ast.StmtId
}

struct ComptimeState {
	facts &facts.Facts
	calls u16
}

// Cat is the Check And Transform stage, the port of the host's `cat.Cat`.
// NOTE: port: `infer` is a field (no struct embedding), `checker_state`/`rewrite_state` can not share a method name
pub struct Cat {
	infer                      infer.Infer // the host embeds `Infer`
	wtrace                     w.Trace
	layout                     target.DataLayout
	runtime_backend            w.Backend
	comptime_backend           w.Backend
	user_op_idents             #[string]#[string]bool // key: receiver type ident -> operator lexeme -> user operator method defined
	user_str_idents            #[string]bool // receiver type idents that declare their own `str()`
	str_demanded               #[string]bool // type idents a `str()` is demanded for (gen_str.w)
	rewrite_state              RewriteState
	checker_state              Checker
	shadow_methods             #[string]bool // key: `<scope_id>.<Alias>.<method>` -> registered with `@[shadow]`
	typeof_late                bool // `$typeof(<value>)`
	typeof_deferred            #[int]bool // `$typeof(...)`
	op_method_decls            #[string]w.Pos // key: `<target scope>.<operator>` -> where it was declared
	// module `pub` access caches (access_resolve.w)
	pub_decls                  #[string]bool // key: `<mod scope>.<ident>` -> declared `pub`
	pub_scanned                #[string]bool // module scopes already scanned
	alias_exposed              #[string]string // key: `<mod scope>.<wrapped ident>` -> exposing alias ident
	alias_exposable            #[string]bool // key: `<mod scope>.<ident>` -> `@[foreign]` type a `pub alias` may expose
	// dead code removal (access_resolve.w)
	const_keys                 #[string]bool // key: `<scope_id>.<ident>` of a top level literal declaration
	const_scopes               #[string]bool // scopes holding any `const_keys` declaration
	reachable                  #[string]bool // declaration keys reachable from the program roots
	// eager poly bake (gen_bake.w): the CAT instantiates `$T` templates and `.<$T>` types into
	// concrete decls so neither backend bakes (the host's `cat/gen_bake.v` + `gen_bake_poly_type.v`)
	poly_templates             #[string]&PolyTemplate // key: template decl `<scope_id>.<ident>` -> extracted `$T` fn template
	poly_types                 #[string]&PolyType // key: decl `<scope_id>.<ident>` -> extracted `.<...>` struct/union/enum template
	poly_instances             #[string]PolyInstance // key: (mangled) instance ident (e.g. `Box_int`) -> its template fqi + args
	poly_template_idents       #[string]bool
	automagic_str_input_ids    #[int]bool
	has_method_poly_templates  bool
	import_errors              []w.WError // module `comptime_import_module` import errors
	bake_deferrals             int
	bake_deferred_error        string
	bake_deferred_pos          w.Pos
	eval                       ComptimeEval
	comptime_calls             u16
	comptime_stack             []ComptimeState
	bake_comptime              bool // `true` if baking a (throwaway) comptime (`$run`) AST
	bake_module_pending        bool // `true` if a module finalize did not bake another module's template
	baking_ast                 &ast.Ast = nil // module AST `bake_module_call_sites` is changing
	comptime_only_strs         #[string]bool // throwaway `str()`
	comptime_only_fns          #[string]bool // throwaway fn idents
	comptime_for_view_counter  int
	comptime_for_views_used    #[string]bool
	comptime_rewritten_modules #[string]bool // module aliases rewritten for a comptime compile
	const_checked_modules      #[string]bool // key: module key -> is checked by `check_const_readonly`
	const_errors               []w.WError
	dep_locals                 #[string]bool // key: fn param/local ident -> ignored as top-level dep (reference tracking)
	// the port's own state: the host reaches these through `Facts` and the `code` module
	prod                       bool // `-prod` build: `assert` statements are removed
	comptime_cc                string
	comptime_exec_results      &ComptimeExecResults
	program_ast                &ast.Ast = nil // current program AST being finalized (for defaults/copy fallbacks)
	types_reg                  &types.Types
	facts                      &facts.Facts
	allocator                  mem.Allocator
	module_dirs                []string // roots searched for `modules/<path>/<name>.w`
	module_solver              dag.Solver // the `$import` graph, for cycle detection
}

pub fn make(config CatConfig) Cat {
	assert config.types_reg != nil
	assert config.facts != nil
	c := Cat{
		wtrace:                     config.wtrace
		layout:                     target.for_target(config.facts.target_os(), config.facts.target_arch())
		runtime_backend:            config.runtime_backend
		comptime_backend:           config.comptime_backend
		prod:                       config.prod
		comptime_cc:                config.comptime_cc
		comptime_exec_results:      config.comptime_exec_results
		types_reg:                  config.types_reg
		facts:                      config.facts
		allocator:                  config.allocator
		module_dirs:                []string{cap: 2, @allocator: config.allocator}
		module_solver:              dag.make(config.allocator)
		infer:                      infer.make_infer(config.facts, config.types_reg)
		user_op_idents:             #[string]#[string]bool{@allocator: config.allocator}
		user_str_idents:            #[string]bool{@allocator: config.allocator}
		comptime_only_strs:         #[string]bool{@allocator: config.allocator}
		comptime_stack:             []ComptimeState{@allocator: config.allocator}
		comptime_only_fns:          #[string]bool{@allocator: config.allocator}
		comptime_for_views_used:    #[string]bool{@allocator: config.allocator}
		comptime_rewritten_modules: #[string]bool{@allocator: config.allocator}
		const_checked_modules:      #[string]bool{@allocator: config.allocator}
		const_errors:               []w.WError{@allocator: config.allocator}
		str_demanded:               #[string]bool{@allocator: config.allocator}
		checker_state:              make_checker(config.allocator)
		rewrite_state:              RewriteState{
			map_read_temps:    #[string]string{@allocator: config.allocator}
			map_elem_temps:    #[string]MapElemTemp{@allocator: config.allocator}
			map_base_sources:  #[string]ast.ExprId{@allocator: config.allocator}
			method_recv_temps: #[string]string{@allocator: config.allocator}
		}
		shadow_methods:             #[string]bool{@allocator: config.allocator}
		typeof_deferred:            #[int]bool{@allocator: config.allocator}
		op_method_decls:            #[string]w.Pos{@allocator: config.allocator}
		pub_decls:                  #[string]bool{@allocator: config.allocator}
		pub_scanned:                #[string]bool{@allocator: config.allocator}
		alias_exposed:              #[string]string{@allocator: config.allocator}
		alias_exposable:            #[string]bool{@allocator: config.allocator}
		const_keys:                 #[string]bool{@allocator: config.allocator}
		const_scopes:               #[string]bool{@allocator: config.allocator}
		reachable:                  #[string]bool{@allocator: config.allocator}
		poly_templates:             #[string]&PolyTemplate{@allocator: config.allocator}
		poly_types:                 #[string]&PolyType{@allocator: config.allocator}
		poly_instances:             #[string]PolyInstance{@allocator: config.allocator}
		poly_template_idents:       #[string]bool{@allocator: config.allocator}
		automagic_str_input_ids:    #[int]bool{@allocator: config.allocator}
		import_errors:              []w.WError{@allocator: config.allocator}
		eval:                       ComptimeEval{
			body: []ast.StmtId{@allocator: config.allocator}
		}
		dep_locals:                 #[string]bool{@allocator: config.allocator}
	}

	c.module_dirs << 'modules'
	// `<root>/modules` of a compiler at `<root>/cmd/wlang`, so it also works outside the repository root
	exe := os.executable(config.allocator)
	cmd_dir := os.dir(exe, config.allocator)
	root := os.dir(cmd_dir, config.allocator)
	c.module_dirs << os.join_path(root, 'modules', config.allocator)
	config.allocator.free(exe.str)
	config.allocator.free(cmd_dir.str)
	config.allocator.free(root.str)
	return c
}

// free frees the CAT's own resources (not the shared AST/types/facts).
pub fn (c &Cat) free() {
	c.comptime_stack.free()
	for _, operators in c.user_op_idents {
		operators.free()
	}
	c.user_op_idents.free()
	c.user_str_idents.free()
	c.comptime_only_strs.free()
	c.comptime_only_fns.free()
	c.comptime_for_views_used.free()
	c.comptime_rewritten_modules.free()
	c.const_checked_modules.free()
	c.const_errors.free()
	c.str_demanded.free()
	c.free_checker_state()
	c.shadow_methods.free()
	c.typeof_deferred.free()
	c.layout.foreign.free()
	c.op_method_decls.free()
	c.rewrite_state.map_read_temps.free()
	c.rewrite_state.map_elem_temps.free()
	c.rewrite_state.map_base_sources.free()
	c.rewrite_state.method_recv_temps.free()
	c.pub_decls.free()
	c.pub_scanned.free()
	c.alias_exposed.free()
	c.alias_exposable.free()
	c.const_keys.free()
	c.const_scopes.free()
	c.reachable.free()
	for _, inst in c.poly_instances {
		inst.args.free()
	}
	c.poly_instances.free()
	for _, tmpl in c.poly_templates {
		tmpl.src.free()
		tmpl.baked.free()
		c.allocator.free(tmpl)
	}
	c.poly_templates.free()
	for _, pt in c.poly_types {
		pt.src.free()
		pt.baked.free()
		c.allocator.free(pt)
	}
	c.poly_types.free()
	c.poly_template_idents.free()
	c.automagic_str_input_ids.free()
	c.import_errors.free()
	c.module_solver.free()
	c.eval.body.free()
	c.dep_locals.free()
	if c.module_dirs.len > 1 {
		// entry 0 is a literal, entry 1 the allocated `<root>/modules`
		// TODO: unclutter/simplify this
		c.allocator.free(c.module_dirs[1].str)
	}
	c.module_dirs.free()
}

// free_checker_state frees the checker's own buffers.
fn (c &Cat) free_checker_state() {
	c.checker_state.touched_exprs.free()
	c.checker_state.touched_stmts.free()
	for _, frame in c.checker_state.lexical {
		frame.free()
	}
	c.checker_state.lexical.free()
	c.checker_state.declared.free()
	c.checker_state.undefined_idents.free()
	c.checker_state.reported_casts.free()
	c.checker_state.reported_same_named.free()
	c.checker_state.reported_overflows.free()
	c.checker_state.reported_compares.free()
}

// cat_error records a cat stage error.
// TODO: not named `error` a method named `error` makes `error('...')` call in the same module lose the builtin's filled-in defaults
fn (c &Cat) cat_error(code_ast &ast.Ast, msg string, pos w.Pos) {
	code_ast.errors << w.WError{area: .cat, text: msg, pos: pos}
}

// finalize finalizes `code_ast` by checking various AST constructs and making various transformations
// to the AST e.g. transformations of `ast.CompTime*` nodes to `ast.*LitExpr`.
pub fn (c &Cat) finalize(code_ast &ast.Ast, config FinalizeConfig) {
	if code_ast.kind == .program {
		c.program_ast = code_ast
		defer(fn) {
			c.program_ast = nil
		}
	}
	c.wtrace = c.wtrace.bump_level()
	$if @d.time_cat || @d.time_all {
		sw_total := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat finalize took ${sw_total.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}
	if c.prod {
		c.remove_asserts(code_ast)
	}

	if stage_has(config.stages, .prepare) {
		c.prepare(code_ast)
		if code_ast.has_errors() {
			return
		}
	}

	if stage_has(config.stages, .comptime_checker) {
		c.comptime_checker(code_ast)
		if code_ast.has_errors() {
			return
		}
	}

	if stage_has(config.stages, .comptime) {
		// `$typeof(T).has_eq` in comptime
		c.collect_user_op_methods(code_ast)
		c.comptime(code_ast)
		if code_ast.has_errors() {
			return
		}
		c.comptime_marked_string_inters_to_lits(code_ast)
	}

	if stage_has(config.stages, .resolve_types) {
		c.collect_poly_templates(code_ast)
		if code_ast.has_errors() {
			return
		}
		c.check_unresolved_dyn_members(code_ast)
		if code_ast.has_errors() {
			return
		}
		c.check_variadic_readonly(code_ast)
		if code_ast.has_errors() {
			return
		}
		c.resolve_fixed_array_sizes(code_ast, false)
		// NOTE: *after* `resolve_fixed_array_sizes` ... *sigh*
		c.rewrite_fixed_array_inits(code_ast)
		if code_ast.has_errors() {
			return
		}
		c.resolve_types(code_ast)
		if code_ast.has_errors() {
			return
		}
		// NOTE: *after* `resolve_types` so the generators see resolved types
		c.rewrite_asserts(code_ast)
		c.generate_auto_methods(code_ast)
		if code_ast.has_errors() {
			return
		}
		// TODO: this sucks... ONLY called to pick up decls generated in generate_auto_methods...
		c.resolve_types(code_ast)
		if code_ast.has_errors() {
			return
		}
		ast_nodes := code_ast.exprs.len + code_ast.stmts.len + c.poly_instances.len
		baked := c.bake_poly_calls(code_ast)
		if code_ast.has_errors() {
			return
		}
		// NOTE: leave these TODO comments to document how much we want to avoid this...
		// TODO: currently we need to iterate these passes several times to resolve baked `.<...>` instances and
		// `Thread` types that can be deeply nested or in modules because bake process can make new locals... Not sure how to tackle this...
		// TODO: this sucks... also called to pick up decls generated in generate_auto_methods...
		// TODO: FFS fix this cat-and-mouse chase crap at some point (`cmp.eq` can be emitted in baking before here ...)
		prev_nodes := ast_nodes
		for pass := 0; pass < c_max_bake_fixpoint_passes; pass++ {
			if !baked && code_ast.exprs.len + code_ast.stmts.len + c.poly_instances.len == prev_nodes
				&& !(pass == 0 && c.facts.code.has_spawn) {
				break
			}
			prev_nodes = code_ast.exprs.len + code_ast.stmts.len + c.poly_instances.len
			c.resolve_types(code_ast)
			if code_ast.has_errors() {
				return
			}
			c.rewrite_asserts(code_ast)
			c.generate_auto_methods(code_ast)
			if code_ast.has_errors() {
				return
			}
			c.resolve_types(code_ast)
			if code_ast.has_errors() {
				return
			}
			baked = c.bake_poly_calls(code_ast)
			if code_ast.has_errors() {
				return
			}
		}
		if c.typeof_deferred.len > 0 {
			// `$typeof(<value>)` left by `comptime`
			c.facts.stats.comptime.typeof_expr += u16(c.typeof_deferred.len)
			c.typeof_deferred.clear()
			c.typeof_late = true
			c.comptime_walk(code_ast, code_ast.body)
			c.typeof_late = false
			if code_ast.has_errors() {
				return
			}
			// `x := $typeof(<value>)` should have a type now...
			c.resolve_types(code_ast)
			if code_ast.has_errors() {
				return
			}
		}
		c.rewrite_asserts(code_ast, unresolved: true)
		c.pad_poly_fixed_array_inits(code_ast)
		c.check_unresolved_types(code_ast)
		if code_ast.has_errors() {
			return
		}
		c.check_symbol_access(code_ast)
		if code_ast.has_errors() {
			return
		}
		// TODO: fix this mess, it should work always??
		if code_ast.kind == .module && code_ast.scope_id != w.c_global_ident {
			c.facts.solver.reset_traversal()
			ordered := c.facts.solver.resolve(allow_cyclic: true) or { panic(err.msg()) }
			c.reorder_body_by_deps(code_ast, ordered)
		}
	}

	if stage_has(config.stages, .rewrite) {
		c.check_const_readonly(code_ast, code_ast.errors)
		for mk, _ in c.facts.modules {
			c.check_module_const_readonly(mk)
		}
		for _, e in c.const_errors {
			code_ast.errors << e
		}
		c.const_errors.clear()
		if code_ast.has_errors() {
			return
		}
		c.rewrite(code_ast)
		if code_ast.has_errors() {
			return
		}
	}

	if stage_has(config.stages, .post_comptime) {
		c.post_comptime(code_ast, config)
		if code_ast.has_errors() {
			return
		}
	}

	if stage_has(config.stages, .option_result) {
		c.check_option_result(code_ast)
		if code_ast.has_errors() {
			return
		}
	}

	if stage_has(config.stages, .checker) {
		// reset the checker state from the comptime run
		c.free_checker_state()
		c.checker_state = make_checker(c.allocator)
		c.checker(code_ast, after_rewrite: stage_has(config.stages, .rewrite))
		if code_ast.has_errors() {
			return
		}
		c.check_foreign_type_sizes(code_ast)
		if code_ast.has_errors() {
			return
		}
	}

	if stage_has(config.stages, .option_result) {
		// NOTE: after checker so types in `or { }` should be inferred at this point
		c.check_or_block_values(code_ast)
		if code_ast.has_errors() {
			return
		}
	}

	if stage_has(config.stages, .remove_dead_code) {
		c.compute_reachable(code_ast)
		c.remove_unreachable_decls(code_ast)
		c.reachable.free()
		c.reachable = #[string]bool{@allocator: c.allocator}
	}

	$if !@build.prod {
		// TODO:add no_sanity_checks to see if there's a test speed up
		if stage_has(config.stages, .sanity_checks) {
			c.sanity_checks(code_ast)
			c.sanity_check_c_ffi_flags(code_ast)
		}
	}
	c.wtrace = c.wtrace.unbump_level()
}

// module_scope_id returns the scope of merged module `mk`: `global` for the builtin module,
// `global.<alias>` for the others.
fn (c &Cat) module_scope_id(mk string) string {
	alias_name := c.facts.modules[mk].alias_name
	if alias_name == '' {
		return w.c_global_ident
	}
	return c.facts.intern('${w.c_global_ident}.${alias_name}'@(c.allocator))
}

// module_ast returns the `ast.Ast` of merged module `mk`.
fn (c &Cat) module_ast(mk string) &ast.Ast {
	return c.facts.modules[mk].code_ast
}

// move_module_errors moves the errors of module tree `mod_ast` to `code_ast`.
// NOTE: port: the host's repeated "module errors are program errors" blocks
fn (c &Cat) move_module_errors(mod_ast &ast.Ast, code_ast &ast.Ast) {
	if mod_ast.errors.len > 0 {
		// module errors are program errors
		for _, module_err in mod_ast.errors {
			code_ast.errors << module_err
		}
		mod_ast.errors.clear()
	}
}

// module_stats_key returns the `facts.ast_stats` key of merged module `mk`.
fn (c &Cat) module_stats_key(mk string) string {
	alias_name := c.facts.modules[mk].alias_name
	return if alias_name == '' { w.c_builtin_ident } else { alias_name }
}

// module_stats_push makes the stats of merged module `mk` the current ones and returns the
// current ones.
fn (c &Cat) module_stats_push(mk string) facts.Stats {
	saved := c.facts.stats
	key := c.module_stats_key(mk)
	c.facts.stats = if key in c.facts.ast_stats { c.facts.ast_stats[key] } else { facts.Stats{} }
	return saved
}

// module_stats_pop stores the current stats as merged module `mk`'s and makes `saved` current.
fn (c &Cat) module_stats_pop(mk string, saved facts.Stats) {
	c.facts.ast_stats[c.module_stats_key(mk)] = c.facts.stats
	c.facts.stats = saved
}

// comptime_finalize_module finalizes an imported module's AST with its own `module_facts`.
// The module's errors stay on its tree, `comptime_import_module` reports them.
fn (c &Cat) comptime_finalize_module(mod_ast &ast.Ast, module_facts &facts.Facts) {
	c.push_comptime_state()
	c.facts = module_facts
	c.infer.facts = module_facts
	c.finalize(mod_ast,
		stages: int(FinalizeStage.prepare) | int(FinalizeStage.comptime) | int(FinalizeStage.resolve_types) | int(FinalizeStage.option_result) | int(FinalizeStage.checker)
	)
	if !mod_ast.has_errors() {
		// TODO: should rewrite stages be controllable like the major stages?
		// Rewrite enum value shorthand (.field -> Type.field) without running the
		// full rewrite stage (... | .rewrite) which filters unused functions.
		c.rewrite_enum_value_exprs(mod_ast)
		// NOTE: the `.checker` stage above ran before the shorthands became `Enum.field` accesses
		c.check_enum_field_accesses(mod_ast)
	}
	c.pop_comptime_state()
}

fn (c &Cat) push_comptime_state() {
	c.comptime_stack << ComptimeState{
		facts: c.facts
		calls: c.comptime_calls
	}
}

fn (c &Cat) pop_comptime_state() {
	state := c.comptime_stack.pop()
	c.facts = state.facts
	// NOTE: port: `Infer` is a field, the host embeds it
	c.infer.facts = state.facts
	c.comptime_calls = state.calls
}

// post_comptime (re)resolves the access table of the program and every merged module.
pub fn (c &Cat) post_comptime(code_ast &ast.Ast, config FinalizeConfig) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat post_comptime took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}

	// TODO: does not do what it should yet... The idea is to remove unused functions that where only used at compile time
	c.facts.access_table.free_scope(code_ast.scope_id)
	c.const_keys.clear()
	c.const_scopes.clear()
	c.resolve_access(code_ast)

	// (re)resolve every module access table under its own (final) scope
	mod_aliases := c.facts.module_aliases(c.allocator)
	defer {
		mod_aliases.free()
	}
	for _, mk in mod_aliases {
		if c.module_ast(mk).body.len == 0 {
			continue
		}
		mod_ast := c.module_ast(mk)
		c.facts.access_table.free_scope(mod_ast.scope_id)
		c.const_keys.clear()
		c.const_scopes.clear()
		c.resolve_access(mod_ast)
		c.move_module_errors(mod_ast, code_ast)
	}
	_ = config
}

fn (c &Cat) fill_union_or_struct_init_defaults(code_ast &ast.Ast) {
	// OPTIMIZE: the faster this method can go the better... it is called in many places...
	for i := ast.ExprId(1); i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .struct_init {
			continue
		}
		if expr.data.struct_ini.poly_args.len > 0 {
			// the init is filled once it names its instance
			// NOTE: port: the host's `find_type` never answers for a `.<$T>` type template the parser registers
			continue
		}
		r := c.facts.find_object(expr.data.struct_ini.value, expr.data.struct_ini.origin_scope_id)
		if !r.found() || c.facts.object_at(r.si, r.oi).kind != .type_obj {
			continue
		}
		scope_name := c.facts.scopes[r.si].name
		type_type := c.facts.resolve_type(c.facts.object_at(r.si, r.oi).tid, scope_name, ptr: false)
		trec := c.types_reg.get(type_type)
		if trec.kind == .struct_type && trec.refs == 0 {
			if trec.data.st.is_foreign {
				continue
			}
			fqi := c.facts.intern('${scope_name}.${expr.data.struct_ini.value}'@(c.allocator))
			sie := expr
			spread_id := ast.c_nothing
			if spread_kv := code_ast.spread_field(sie) {
				spread_src := code_ast.expr(spread_kv.value)
				if spread_src.kind == .ident || spread_src.kind == .member {
					spread_id = spread_kv.value
				} else {
					code_ast.errors << w.make_error(.cat, '`...` spread source must be a variable or a field',
						pos: code_ast.expr(spread_kv.value).pos
					)
				}
				sie = code_ast.delete_spread_field(sie)
			}
			for _, field in trec.data.st.fields {
				if !code_ast.has_field(sie, field.ident) {
					if spread_id != ast.c_nothing {
						left := code_ast.copy_expr(spread_id)
						spread_expr := code_ast.expr(spread_id)
						src_scope_id := if spread_expr.kind == .ident || spread_expr.kind == .member {
							spread_expr.data.ident.scope_id
						} else {
							code_ast.scope_id
						}
						member_id := ast_member(code_ast, left, field.ident, src_scope_id, spread_expr.pos)
						sie = add_init_field(code_ast, expr, sie, field.ident, fqi, member_id)
						continue
					}
					resolved_field := types.TypeField{
						ident:        field.ident
						tid:          c.facts.resolve_type(field.tid, scope_name, ptr: false, alias: true)
						default_expr: field.default_expr
					}
					if field.default_expr == 0 && !c.default_fillable(resolved_field.tid) {
						// NOTE: port: an unresolved field type is left to the backends, which fill in its zero value
						continue
					}
					default_id := c.struct_field_default_value(code_ast, expr.data.struct_ini.value, scope_name, resolved_field)
					sie = add_init_field(code_ast, expr, sie, field.ident, fqi, default_id)
				}
			}
			code_ast.set_expr(i, sie)
		} else if trec.kind == .union_type && trec.refs == 0 {
			// For unions, only fill with first field's default if no fields provided
			sie := expr
			if spread_kv := code_ast.spread_field(sie) {
				code_ast.errors << w.make_error(.cat, '`...` spread is not supported in union inits',
					pos: code_ast.expr(spread_kv.value).pos
				)
				sie = code_ast.delete_spread_field(sie)
			}
			if sie.data.struct_ini.kvs.len == 0 && trec.data.st.fields.len > 0 {
				fqi := c.facts.intern('${scope_name}.${expr.data.struct_ini.value}'@(c.allocator))
				field := trec.data.st.fields[0]
				resolved_field := types.TypeField{
					ident:        field.ident
					tid:          c.facts.resolve_type(field.tid, scope_name, ptr: false, alias: true)
					default_expr: field.default_expr
				}
				if field.default_expr != 0 || c.default_fillable(resolved_field.tid) {
					default_id := c.struct_field_default_value(code_ast, expr.data.struct_ini.value, scope_name, resolved_field)
					sie = add_init_field(code_ast, expr, sie, field.ident, fqi, default_id)
				}
			}
			code_ast.set_expr(i, sie)
		}
	}
}

// add_init_field returns `sie` with the `ident` field added and frees the fields of `sie` if
// they are an interim copy (not the fields of `orig`).
fn add_init_field(code_ast &ast.Ast, orig ast.Expr, sie ast.Expr, ident string, fqi string, value ast.ExprId) ast.Expr {
	out := code_ast.add_field(sie, ident, fqi, value)
	kvs := sie.data.struct_ini.kvs
	if kvs.data != orig.data.struct_ini.kvs.data {
		kvs.free()
	}
	return out
}

// default_fillable returns `true` if `make_type_default_expr` can build the default value of `tid`.
fn (c &Cat) default_fillable(tid types.TypeId) bool {
	if tid <= 0 || c.types_reg.is_ref(tid) {
		return tid > 0
	}
	rec := c.types_reg.get(tid)
	if rec.kind == .fixed_array {
		if c.types_reg.kind_of(rec.data.fa.value_type) == .deferred {
			// a `[N]Box.<T>` pads after the bake (`pad_poly_fixed_array_inits`)
			return false
		}
		return c.default_fillable(rec.data.fa.value_type)
	}
	if rec.kind == .alias_type {
		return c.default_fillable(rec.data.al.value_type)
	}
	if rec.kind == .deferred && rec.data.named.poly_args.len > 0 {
		// an unbaked polymorphic instance (`make_type_default_expr`'s host branch)
		lookup := if rec.data.named.scope_id != '' { rec.data.named.scope_id } else { w.c_global_ident }
		if _ := c.bake_find_poly_type(rec.data.named.ident, lookup) {
			return true
		}
		return false
	}
	return rec.kind != .tref && rec.kind != .deferred && rec.kind != .poly_param && rec.kind != .poly_value && rec.kind != .err && !c.types_reg.is_unknown(tid)
}

// stats_add_desugar_node increments desugar stats counter for `id`.
// Useful to track when CAT creates (or copies) a node that is expected to be rewritten.
fn (c &Cat) stats_add_desugar_node(code_ast &ast.Ast, id ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(id)
	match expr.kind {
		.array_init {
			if !expr.data.array_ini.is_fixed {
				c.facts.stats.desugar.array_init_expr++
			}
		}
		.map_init {
			c.facts.stats.desugar.map_init_expr++
		}
		.string_inter {
			c.facts.stats.desugar.string_inter_expr++
		}
		.enum_value {
			c.facts.stats.desugar.enum_value_expr++
		}
		.index {
			if expr.data.index.or_block != ast.c_nothing {
				c.facts.stats.desugar.index_or_expr++
			}
		}
		.infix {
			if expr.data.infix.operator.kind == .key_in || expr.data.infix.operator.kind == .not_in {
				c.facts.stats.desugar.in_expr++
			}
		}
		else {}
	}
}

fn (c &Cat) struct_field_default_value(code_ast &ast.Ast, struct_ident string, struct_scope string, field types.TypeField) ast.ExprId {
	if field.default_expr == 0 {
		return c.make_type_default_expr(code_ast, field.tid, struct_scope)
	}
	src_ast := c.struct_decl_ast(struct_ident, struct_scope)
	if src_ast != nil && src_ast != code_ast {
		copy_id := code_ast.copy_expr_from(src_ast, field.default_expr)
		if !c.rewrite_state.in_passes {
			c.stats_add_desugar_node(code_ast, copy_id)
		}
		return copy_id
	}
	if expr_contains_comptime(code_ast, field.default_expr) {
		return field.default_expr
	}
	copy_id := code_ast.copy_expr(field.default_expr)
	if !c.rewrite_state.in_passes {
		c.stats_add_desugar_node(code_ast, copy_id)
	}
	return copy_id
}

// struct_decl_ast returns the AST declaring struct `struct_ident` in `struct_scope`
fn (c &Cat) struct_decl_ast(struct_ident string, struct_scope string) &ast.Ast {
	for _, m in c.facts.modules {
		for _, sid in m.code_ast.body {
			st := m.code_ast.stmt(sid)
			if st.kind == .struct_decl && st.data.struct_decl.ident == struct_ident
				&& st.data.struct_decl.scope_id == struct_scope {
				return m.code_ast
			}
		}
	}
	if c.program_ast != nil {
		for _, sid in c.program_ast.body {
			st := c.program_ast.stmt(sid)
			if st.kind == .struct_decl && st.data.struct_decl.ident == struct_ident
				&& st.data.struct_decl.scope_id == struct_scope {
				return c.program_ast
			}
		}
	}
	return nil
}

fn expr_contains_comptime(code_ast &ast.Ast, id ast.ExprId) bool {
	if id == ast.c_nothing {
		return false
	}
	expr := code_ast.expr(id)
	return match expr.kind {
		.comptime_expr, .comptime_const {
			true
		}
		.infix, .assign {
			expr_contains_comptime(code_ast, expr.data.infix.left) || expr_contains_comptime(code_ast, expr.data.infix.right)
		}
		.prefix {
			expr_contains_comptime(code_ast, expr.data.prefix.right)
		}
		.call {
			found := expr_contains_comptime(code_ast, expr.data.call.left)
			for _, arg in expr.data.call.exprs {
				found = found || expr_contains_comptime(code_ast, arg)
			}
			found
		}
		.index {
			expr_contains_comptime(code_ast, expr.data.index.left) || expr_contains_comptime(code_ast, expr.data.index.right)
		}
		.member {
			expr_contains_comptime(code_ast, expr.data.ident.left)
		}
		.group, .cast_expr {
			expr_contains_comptime(code_ast, expr.data.group.left)
		}
		.struct_init {
			found := false
			for _, kv in expr.data.struct_ini.kvs {
				found = found || expr_contains_comptime(code_ast, kv.value)
			}
			found
		}
		.array_init {
			found := expr_contains_comptime(code_ast, expr.data.array_ini.init_id) || expr_contains_comptime(code_ast, expr.data.array_ini.cap_id) || expr_contains_comptime(code_ast, expr.data.array_ini.len_id)
			for _, e in expr.data.array_ini.exprs {
				found = found || expr_contains_comptime(code_ast, e)
			}
			found
		}
		.string_inter {
			found := expr_contains_comptime(code_ast, expr.data.sinter.at_expr)
			for _, e in expr.data.sinter.exprs {
				found = found || expr_contains_comptime(code_ast, e)
			}
			found
		}
		else {
			false
		}
	}
}

// include_builtin merges `modules/builtin` at global scope (implicitly `$import builtin`).
pub fn (c &Cat) include_builtin() ! {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat include_builtin took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}

	// uses a temporary AST for the errors
	tmp_ast := ast.new_ast(c.allocator)
	defer {
		tmp_ast.free()
	}
	c.import_module(tmp_ast, '', 'builtin', '', w.Pos{})
	if tmp_ast.has_errors() {
		return error(tmp_ast.errors[0].text)
	}
}

// trace prints a `-d trace_comptime` trace line.
pub fn (c &Cat) trace(pre string, fn_name string) {
	$if @d.trace_comptime {
		eprintln('${c.wtrace.indent(pre)} ${fn_name}')
	}
}

// sort_top_level_orders sorts the top level declarations of a program with a `main` fn by their
// dependencies, so a declaration's value is initialized before the declarations that read it.
fn (c &Cat) sort_top_level_orders(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat sort_top_level_orders took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}

	// For checking cyclic `$run`
	cyclic_run_consts := []string{@allocator: c.allocator}
	for _, stmt_id in code_ast.body {
		tl_stmt := code_ast.stmt(stmt_id)
		if tl_stmt.kind != .decl {
			continue
		}
		value := code_ast.expr(tl_stmt.data.decl.value)
		if value.kind == .comptime_expr && value.data.ct.ct_ident == .run {
			fqi := '${tl_stmt.data.decl.scope_id}.${tl_stmt.data.decl.ident}'@(c.allocator)
			if c.facts.solver.in_cycle(fqi) {
				cyclic_run_consts << fqi
			} else {
				c.allocator.free(fqi.str)
			}
		}
	}
	c.facts.solver.reset_traversal()
	// Use `allow_cyclic: true` to allow for mutually recursive fns/methods
	top_level_ordered := c.facts.solver.resolve(allow_cyclic: true, visit_first: cyclic_run_consts) or {
		panic(err.msg())
	}
	for _, fqi in cyclic_run_consts {
		c.allocator.free(fqi.str)
	}
	cyclic_run_consts.free()
	if !c.facts.code.has_fn_main {
		return
	}
	new_top_level := []ast.StmtId{cap: code_ast.body.len, @allocator: c.allocator}
	// `$import`/`$load`/`$code` keep modules and symbols that comptime `$run` _may_ depend on
	j := 0
	for j < code_ast.body.len {
		tl_stmt := code_ast.stmt(code_ast.body[j])
		ct_ident :ast.CompileTimeIdent: if tl_stmt.kind == .comptime_stmt { tl_stmt.data.ct.ct_ident } else { .if }
		if tl_stmt.kind == .comptime_stmt && (ct_ident == .import || ct_ident == .load || ct_ident == .code) {
			new_top_level << code_ast.body[j]
			code_ast.body.delete(j)
		} else {
			j++
		}
	}
	// Optimization: index declarations by `<scope_id>.<ident>` so each resolved dependency is a map get instead of a body scan
	by_key := #[string][]int{@allocator: c.allocator}
	taken := []bool{len: code_ast.body.len, @allocator: c.allocator}
	defer {
		for key, list in by_key {
			list.free()
			c.allocator.free(key.str)
		}
		by_key.free()
		taken.free()
	}
	for j, stmt_id in code_ast.body {
		key := c.sort_key(code_ast, stmt_id)
		if key == '' {
			continue
		}
		if key in by_key {
			list := by_key[key]
			list << j
			by_key[key] = list
			c.allocator.free(key.str)
		} else {
			list := []int{cap: 1, @allocator: c.allocator}
			list << j
			by_key[key] = list
		}
	}
	main_decl_stmt_id := ast.c_nothing
	for _, fqi in top_level_ordered {
		module_id := c.scope_module_id(fqi)
		ident := fqi.all_after_last('.', c.allocator)
		key := if fqi in by_key { fqi.clone(c.allocator) } else { '${module_id}.${ident}'@(c.allocator) }
		if key in by_key {
			for _, j in by_key[key] {
				if taken[j] {
					continue
				}
				stmt_id := code_ast.body[j]
				tl_stmt := code_ast.stmt(stmt_id)
				if tl_stmt.kind == .decl && ident == w.c_main_fn_ident {
					taken[j] = true
					main_decl_stmt_id = stmt_id
					break
				}
				taken[j] = true
				new_top_level << stmt_id
				break
			}
		}
		c.allocator.free(key.str)
		c.allocator.free(ident.str)
	}

	for j, stmt_id in code_ast.body {
		if !taken[j] {
			new_top_level << stmt_id
		}
	}
	if main_decl_stmt_id != ast.c_nothing {
		new_top_level << main_decl_stmt_id
	}
	code_ast.body.free()
	code_ast.body = new_top_level
}

// scope_module_id returns the module scope id `scope_id` is in, `global.<alias>` for a merged
// module and `global.main` for the program, the host's `ScopeKey.module_id`: `scope_id` up to its
// second `.`. The result is a view into `scope_id`.
fn (c &Cat) scope_module_id(scope_id string) string {
	dots := 0
	for i := 0; i < int(scope_id.len); i++ {
		if scope_id[i] == u8(46) {
			dots++
			if dots == 2 {
				return string{str: scope_id.str, len: u32(i)}
			}
		}
	}
	return scope_id
}

// reorder_body_by_deps orders the top level statements of `code_ast.body` by `ordered`.
// NOTE: the host scans the body for every resolved id, the port indexes the body by key first -
// the placement is the same, the first unplaced statement of a key takes it.
fn (c &Cat) reorder_body_by_deps(code_ast &ast.Ast, ordered []string) {
	body := code_ast.body
	new_body := []ast.StmtId{cap: body.len, @allocator: c.allocator}
	placed := #[ast.StmtId]bool{@allocator: c.allocator}
	by_key := #[string][]ast.StmtId{@allocator: c.allocator}
	for _, stmt_id in body {
		key := c.decl_stmt_key(code_ast, stmt_id)
		if key == '' {
			continue
		}
		if key in by_key {
			list := by_key[key]
			list << stmt_id
			by_key[key] = list
			c.allocator.free(key.str)
		} else {
			list := []ast.StmtId{cap: 1, @allocator: c.allocator}
			list << stmt_id
			by_key[key] = list
		}
	}
	for _, fqi in ordered {
		if fqi !in by_key {
			continue
		}
		for _, stmt_id in by_key[fqi] {
			if stmt_id in placed {
				continue
			}
			new_body << stmt_id
			placed[stmt_id] = true
			break
		}
	}
	for _, stmt_id in body {
		if stmt_id !in placed {
			new_body << stmt_id
		}
	}
	for key, list in by_key {
		list.free()
		c.allocator.free(key.str)
	}
	by_key.free()
	placed.free()
	body.free()
	code_ast.body = new_body
}

// sort_key returns the `sort_top_level_orders` key of `stmt_id`, `decl_stmt_key` or `<scope>.<Type>.<method>` for methods.
fn (c &Cat) sort_key(code_ast &ast.Ast, stmt_id ast.StmtId) string {
	stmt := code_ast.stmt(stmt_id)
	if stmt.kind == .decl {
		value := code_ast.expr(stmt.data.decl.value)
		if value.kind == .fn_expr && value.data.fn_.is_method && value.data.fn_.params.len > 0 {
			recv_tid := value.data.fn_.params[0].tid
			if c.types_reg.kind_of(recv_tid) != .primitive {
				return '${stmt.data.decl.scope_id}.${c.types_reg.bare_ident(recv_tid)}.${stmt.data.decl.ident}'@(c.allocator)
			}
		}
	}
	return c.decl_stmt_key(code_ast, stmt_id)
}

// decl_stmt_key returns `<scope_id>.<ident>` of a declaration statement, or `''`
fn (c &Cat) decl_stmt_key(code_ast &ast.Ast, stmt_id ast.StmtId) string {
	stmt := code_ast.stmt(stmt_id)
	return match stmt.kind {
		.decl { '${stmt.data.decl.scope_id}.${stmt.data.decl.ident}'@(c.allocator) }
		.struct_decl { '${stmt.data.struct_decl.scope_id}.${stmt.data.struct_decl.ident}'@(c.allocator) }
		.enum_decl { '${stmt.data.enum_decl.scope_id}.${stmt.data.enum_decl.ident}'@(c.allocator) }
		.alias_decl { '${stmt.data.alias_decl.scope_id}.${stmt.data.alias_decl.ident}'@(c.allocator) }
		else { '' }
	}
}

// track_top_level_deps records the dependencies of top level statement `stmt_id` in `facts.solver`.
fn (c &Cat) track_top_level_deps(code_ast &ast.Ast, stmt_id ast.StmtId) {
	stmt := code_ast.stmt(stmt_id)
	c.dep_locals.clear() // Reset for each top-level declaration (see `collect_decl_deps_expr`)
	no_deps := []string{@allocator: c.allocator}
	defer {
		no_deps.free()
	}
	if stmt.kind == .decl {
		value := code_ast.expr(stmt.data.decl.value)
		caller_fqi := '${stmt.data.decl.scope_id}.${stmt.data.decl.ident}'@(c.allocator)
		defer {
			c.allocator.free(caller_fqi.str)
		}
		if value.kind == .fn_expr {
			fn_expr := value
			if !fn_expr.data.fn_.is_method {
				c.facts.solver.add_once(caller_fqi, no_deps)
				for _, parameter in fn_expr.data.fn_.params {
					c.dep_locals[parameter.ident] = true
				}
				c.collect_decl_deps_stmt(code_ast, fn_expr.data.fn_.body, caller_fqi, stmt.data.decl.scope_id)
			} else if fn_expr.data.fn_.params.len > 0 && c.types_reg.kind_of(fn_expr.data.fn_.params[0].tid) != .primitive {
				recv_tid := fn_expr.data.fn_.params[0].tid
				type_fqi := '${stmt.data.decl.scope_id}.${c.types_reg.bare_ident(recv_tid)}'@(c.allocator)
				method_fqi := '${type_fqi}.${stmt.data.decl.ident}'@(c.allocator)
				c.solver_add_dep(type_fqi, method_fqi)
				for _, parameter in fn_expr.data.fn_.params {
					c.dep_locals[parameter.ident] = true
				}
				c.collect_decl_deps_stmt(code_ast, fn_expr.data.fn_.body, method_fqi, stmt.data.decl.scope_id)
				c.allocator.free(method_fqi.str)
				c.allocator.free(type_fqi.str)
			}
			for _, parameter in fn_expr.data.fn_.params {
				if c.types_reg.kind_of(parameter.tid) != .primitive {
					type_fqi := '${stmt.data.decl.scope_id}.${c.types_reg.bare_ident(parameter.tid)}'@(c.allocator)
					method_fqi := '${type_fqi}.${stmt.data.decl.ident}'@(c.allocator)
					c.solver_add_dep(method_fqi, type_fqi)
					c.allocator.free(method_fqi.str)
					c.allocator.free(type_fqi.str)
				}
			}
		} else {
			c.facts.solver.add_once(caller_fqi, no_deps)
			c.collect_decl_deps_expr(code_ast, stmt.data.decl.value, caller_fqi, stmt.data.decl.scope_id)
		}
		return
	}
	if stmt.kind == .struct_decl {
		caller_fqi := '${stmt.data.struct_decl.scope_id}.${stmt.data.struct_decl.ident}'@(c.allocator)
		c.facts.solver.add_once(caller_fqi, no_deps)
		for _, field in stmt.data.struct_decl.struct_fields {
			c.collect_decl_deps_type(code_ast, field.tid, caller_fqi, stmt.data.struct_decl.scope_id)
			c.collect_decl_deps_expr(code_ast, field.default_id, caller_fqi, stmt.data.struct_decl.scope_id)
		}
		c.allocator.free(caller_fqi.str)
		return
	}
	if stmt.kind == .enum_decl {
		caller_fqi := '${stmt.data.enum_decl.scope_id}.${stmt.data.enum_decl.ident}'@(c.allocator)
		c.facts.solver.add_once(caller_fqi, no_deps)
		for _, field in stmt.data.enum_decl.enum_fields {
			c.collect_decl_deps_expr(code_ast, field.value_id, caller_fqi, stmt.data.enum_decl.scope_id)
		}
		c.allocator.free(caller_fqi.str)
		return
	}
	if stmt.kind == .alias_decl {
		caller_fqi := '${stmt.data.alias_decl.scope_id}.${stmt.data.alias_decl.ident}'@(c.allocator)
		c.facts.solver.add_once(caller_fqi, no_deps)
		c.allocator.free(caller_fqi.str)
	}
}

// solver_add_dep adds the single dependency `callee_fqi` to `caller_fqi` in `facts.solver`.
// NOTE: port: the host passes an array literal (`[callee_fqi]`), W builds and frees one here.
fn (c &Cat) solver_add_dep(caller_fqi string, callee_fqi string) {
	deps := []string{cap: 1, @allocator: c.allocator}
	deps << callee_fqi
	c.facts.solver.add_once(caller_fqi, deps)
	deps.free()
}

// remove_asserts removes `assert` statements in `code_ast` with a `;` *except* for any in `_test.w` files.
fn (c &Cat) remove_asserts(code_ast &ast.Ast) {
	for id := ast.StmtId(0); id < code_ast.stmts.len; id++ {
		st := code_ast.stmts[id]
		if st.kind == .assert_stmt && st.data.es.report == .exit {
			c.comptime_delete_expr(code_ast, st.data.es.expr)
			c.comptime_delete_expr(code_ast, st.data.es.message)
			code_ast.set_stmt(id, ast.Stmt{
				kind: .semicolon
				pos:  st.pos
			})
		}
	}
}

// prepare prepares the CAT with data needed in later stages
fn (c &Cat) prepare(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat prepare took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.kind} "${code_ast.scope_id}")')
		}
	}

	// Polymorphic templates is collected before any other stage (their bodies are "special")...
	c.collect_poly_templates(code_ast)
	if code_ast.has_errors() {
		return
	}

	pos_main := w.Pos{}
	for _, stmt_id in code_ast.body {
		st := code_ast.stmt(stmt_id)
		if st.kind == .decl && st.data.decl.value != ast.c_nothing {
			fe := code_ast.expr(st.data.decl.value)
			if fe.kind == .fn_expr {
				if code_ast.kind != .program && !fe.data.fn_.is_method && fe.data.fn_.value == w.c_main_fn_ident {
					code_ast.errors << w.make_error(.cat, '(${@code.file}:${@code.line}) module "${code_ast.scope_id}" can not define a main function, only "${w.c_main_fn_scope}" can'@error,
						pos: fe.pos
					)
				}
				// `fn_expr.scope_id() == w.c_main_fn_scope_id`
				if !fe.data.fn_.is_method && fe.data.fn_.scope_id == w.c_main_fn_scope && fe.data.fn_.value == w.c_main_fn_ident {
					ident := fe.data.fn_.value
					if c.facts.code.has_fn_main {
						code_ast.errors << w.make_error(.cat, '(${@code.file}:${@code.line}) function "${ident}" can only be declared once in a program'@error,
							pos: pos_main
						)
					}
					if fe.data.fn_.captures.len > 0 {
						code_ast.errors << w.make_error(.cat, '(${@code.file}:${@code.line}) function "${ident}" can not be a closure and may thus not capture variables'@error,
							pos: fe.pos
						)
					}
					if fe.data.fn_.params.len > 0 {
						code_ast.errors << w.make_error(.cat, '(${@code.file}:${@code.line}) function "${ident}" can not take parameters'@error,
							pos: fe.pos
						)
					}
					pos_main = fe.pos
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
	c.check_module_shadowing(code_ast)
	if code_ast.has_errors() {
		return
	}
	// Resolve any `[<const>]T` lengths, that can be reolved, first
	c.resolve_fixed_array_sizes(code_ast, true)

	// Register top-level types, before compile time runs
	c.resolve_types_in(code_ast, code_ast.body, code_ast.scope_id)
	if code_ast.has_errors() {
		return
	}

	// TODO: make it `inject_implicit_imports`... more will likely come...
	c.inject_async_import(code_ast)
	c.inject_test_import(code_ast)
}

enum LoadOrCode {
	load // $load '<file path>'
	code // $code '<source string>'
}

// comptime_load_code returns the `ast.Stmt` nodes parsed from a `$load` file or a `$code`
// source string (see `merge_loaded`).
fn (c &Cat) comptime_load_code(code_ast &ast.Ast, st ast.Stmt, variant LoadOrCode) []ast.StmtId {
	source_file := c.input_source_file(st.pos.input_id)
	inner := code_ast.stmt(st.data.ct.stmt_body)
	src_expr := code_ast.expr(inner.data.es.expr)
	if src_expr.kind != .basic_lit || src_expr.data.lit.lit_kind != .string
		|| !src_expr.data.lit.hints.has(.compile_time_const) {
		directive := if variant == .load { '\$load' } else { '\$code' }
		c.cat_error(code_ast, '`${directive}` argument is not a constant string'@error, st.pos)
		return []int{@allocator: c.allocator}
	}

	// $code <...>
	if variant == .code {
		return c.lex_parse_and_merge(code_ast, w.Input{source: src_expr.data.lit.value, type: .code},
			reset_key:       c.facts.cur_scope_id()
			label:           '`\$code`'
			filter_comptime: true
		)
	}

	// $load <...>
	code_file_path := resolve_load_path(src_expr.data.lit.value, source_file, c.allocator) or {
		c.cat_error(code_ast, 'Expected to find file "${src_expr.data.lit.value}" for `\$load` statement'@error, st.pos)
		return []int{@allocator: c.allocator}
	}
	label := '`\$load` "${code_file_path}"'@(c.allocator)
	loaded := c.lex_parse_and_merge(code_ast, w.Input{source: code_file_path, type: .file},
		reset_key:       c.facts.cur_scope_id()
		label:           label
		filter_comptime: true
	)
	c.allocator.free(code_file_path.str)
	c.allocator.free(label.str)
	return loaded
}

// merge_loaded returns the statements `parsed` of a `$load`/`$code` that stay in the tree: an
// `$import` merges its module and a `$system_library`/`$library` declaration registers its
// library, both leave the statement list. The type names of what stays are registered.
// NOTE: port: the host's `lex_parse_and_merge(.., filter_comptime: true)` tail
fn (c &Cat) merge_loaded(code_ast &ast.Ast, parsed []ast.StmtId) []ast.StmtId {
	result := []ast.StmtId{cap: parsed.len, @allocator: c.allocator}
	for _, sid in parsed {
		merged_stmt := code_ast.stmt(sid)
		if merged_stmt.kind == .comptime_stmt && merged_stmt.data.ct.ct_ident == .import {
			c.comptime_import(code_ast, merged_stmt)
			code_ast.delete_stmt(sid)
			if code_ast.has_errors() {
				break
			}
			continue
		}
		if merged_stmt.kind == .decl && merged_stmt.data.decl.value != ast.c_nothing {
			merged_value := code_ast.expr(merged_stmt.data.decl.value)
			if merged_value.kind == .comptime_expr {
				if merged_value.data.ct.ct_ident == .system_library {
					c.facts.stats.comptime.system_library_expr--
					c.register_ffi_lib_decl(code_ast, merged_stmt, merged_value, false) or {
						c.cat_error(code_ast, err.msg(), merged_stmt.pos)
						break
					}
					continue
				} else if merged_value.data.ct.ct_ident == .library {
					c.facts.stats.comptime.library_expr--
					c.register_ffi_lib_decl(code_ast, merged_stmt, merged_value, true) or {
						c.cat_error(code_ast, err.msg(), merged_stmt.pos)
						break
					}
					continue
				}
			}
		}
		result << sid
	}
	parsed.free()
	c.resolve_types_top_level(code_ast, result)
	return result
}

// input_source_file returns the path of the file input `input_id` is, `''` for source code.
// NOTE: port: the host reads it inline from `c.facts.get_input(stmt.pos.input_id)`
fn (c &Cat) input_source_file(input_id w.InputId) string {
	if input := c.facts.get_input(input_id) {
		if input.type == .file {
			return input.source
		}
	}
	return ''
}

// is_merged returns `true` if module `alias_name` is merged (or being merged).
fn (c &Cat) is_merged(alias_name string) bool {
	key := if alias_name == '' { w.c_builtin_ident } else { alias_name }
	return key in c.facts.modules && c.facts.modules[key].alias_name == alias_name
}

// comptime_import merges the module an `$import` statement names.
fn (c &Cat) comptime_import(code_ast &ast.Ast, st ast.Stmt) {
	c.facts.stats.comptime.import_stmt--
	imp := code_ast.stmt(st.data.ct.stmt_body)
	alias_name := imp.data.import_.alias_name

	// `is_referenced` is registered by the parser when `alias` is referenced in the file that also declared the import
	if !imp.data.import_.is_referenced && alias_name != w.c_builtin_ident {
		c.cat_error(code_ast, 'unused import "${imp.data.import_.path}"'@error, imp.pos)
		return
	}

	// Detect cyclic $import using the module dependency graph.
	// 'builtin' is excluded: include_builtin injects $import builtin into every module,
	// so sub-modules of builtin (e.g. mem) will always reference it - not a user cycle.
	if alias_name != w.c_builtin_ident {
		// NOTE: port: the importer is the tree being processed, the host's `c.facts.key.module_id()`
		deps := []string{cap: 1, @allocator: context.@allocator}
		dep := '${w.c_global_ident}.${alias_name}'
		deps << dep
		c.module_solver.add_once(code_ast.scope_id, deps)
		context.@allocator.free(dep.str)
		deps.free()
		c.module_solver.reset_traversal()
		c.module_solver.resolve() or {
			c.cat_error(code_ast, 'cyclic \$import: ${err.msg()}'@error, st.pos)
			return
		}
	}

	// already handled under this alias
	if c.is_merged(alias_name) {
		return
	}

	path := imp.data.import_.path
	if path == '' {
		c.cat_error(code_ast, 'could not read the `\$import` module path', st.pos)
		return
	}
	c.import_module(code_ast, alias_name, path, c.input_source_file(st.pos.input_id), st.pos)
}

// pos_file_line_col returns `<file>:<line>:<col>` of `pos`.
fn (c &Cat) pos_file_line_col(pos w.Pos) string {
	if input := c.facts.get_input(pos.input_id) {
		if input.type == .file {
			name := os.file_name(input.source, c.allocator)
			out := '${name}:${pos.line}:${pos.col}'@(c.allocator)
			c.allocator.free(name.str)
			return out
		}
	}
	return '<memory>:${pos.line}:${pos.col}'@(c.allocator)
}

// import_module imports module `path` under `alias_name` and reports its errors on `code_ast` (the host's
// `comptime_import`).
fn (c &Cat) import_module(code_ast &ast.Ast, alias_name string, path string, source_file string, pos w.Pos) {
	c.comptime_import_module(code_ast, alias_name, path, source_file, pos)
	if c.import_errors.len == 0 {
		return
	}
	// reported in the module source
	note := 'the module is imported by `\$import \'${path}\'` at ${c.pos_file_line_col(pos)}'@(c.allocator)
	for _, module_err in c.import_errors {
		code_ast.errors << w.WError{
			area:    module_err.area
			origin:  module_err.origin
			text:    module_err.text
			pos:     module_err.pos
			details: w.Details{
				text: if module_err.details.text == '' {
					note
				} else {
					'${module_err.details.text}\n${note}'@(c.allocator)
				}
			}
		}
	}
	c.import_errors.clear()
}

// comptime_import_module lexes and parses module `path` into a `Facts` of its own, finalizes it and merges
// it into `c.facts` under `alias_name`. Module errors go to `c.import_errors`.
fn (c &Cat) comptime_import_module(code_ast &ast.Ast, alias_name string, path string, source_file string, pos w.Pos) {
	// Resolve the module file path
	module_file := resolve_import_path(path, source_file, c.module_dirs, c.allocator) or {
		c.cat_error(code_ast, 'could not resolve path for `\$import` "${path}"'@error, pos)
		return
	}
	input := w.Input{
		source: module_file
		type:   .file
	}
	input_id := c.facts.register_input(input)
	buffered := input.to(.buffer_u8, c.allocator) or {
		c.allocator.free(module_file.str)
		c.cat_error(code_ast, err.msg(), pos)
		return
	}
	c.allocator.free(module_file.str)
	is_builtin := alias_name == ''
	module_key := if is_builtin { w.c_builtin_ident } else { alias_name }
	mod_ast := ast.new_ast(c.allocator)
	mod_ast.kind = .module
	mod_scope := if is_builtin {
		w.c_global_ident
	} else {
		c.facts.intern('${w.c_global_ident}.${alias_name}'@(c.allocator))
	}
	mod_ast.scope_id = mod_scope
	// the tree owns the module source buffer: idents/lexemes are views into it
	src_buf := mod_ast.own_buf(buffered.buffer_u8)
	lx := lexer.make(buffer: src_buf, input_id: input_id, wtrace: c.wtrace.bump_level(), allocator: c.allocator)
	toks := lx.lex_all()
	if lx.errors.len > 0 {
		// reported by `import_module` in the module source
		for _, lex_err in lx.errors {
			c.import_errors << lex_err
		}
		lx.free()
		toks.free()
		return
	}
	lx.free()

	mf := facts.new_module_facts(c.facts)
	mf.copy_inputs_from(c.facts)
	for k, m in c.facts.modules {
		mf.modules[k] = m
	}
	for k, st in c.facts.ast_stats {
		mf.ast_stats[k] = st
	}
	for k, v in c.facts.defines {
		mf.defines[k] = v
	}
	c.transfer_scopes(mf)
	mf.module_key(module_key)
	if is_builtin {
		// pop so the facts.key becomes just `global` (builtin types is stored in global)
		mf.key.pop()
	}
	// Register a placeholder before finalization to break cyclic imports.
	placeholder := ast.new_ast(c.allocator)
	placeholder.kind = .module
	mf.modules[module_key] = facts.ModuleAst{
		alias_name: alias_name
		code_ast:   placeholder
	}

	pr := parser.make(
		wtrace:    c.wtrace.bump_level()
		tokens:    toks
		code_ast:  mod_ast
		types_reg: c.types_reg
		facts:     mf
		allocator: c.allocator
	)
	pr.parse()
	mod_ast.scope_id = mod_scope
	for _, parse_err in pr.errors {
		// reported by `import_module` in the module source
		c.import_errors << parse_err
	}
	pr.free()
	// the tree copies every string it keeps, lexemes die with the tokens
	token.free_lexemes(toks, src_buf, c.allocator)
	toks.free()
	if c.import_errors.len > 0 {
		mf.free()
		return
	}

	c.comptime_finalize_module(mod_ast, mf)
	if mod_ast.has_errors() {
		// reported by `import_module` in the module source
		for _, module_err in mod_ast.errors {
			c.import_errors << module_err
		}
		mod_ast.errors.clear()
		c.facts.copy_inputs_from(mf)
		mf.free()
		return
	}

	c.merge_and_restore_key(mf)
	c.facts.merge_modules(mf, module_key)
	if !(module_key in c.facts.ast_stats) {
		c.facts.ast_stats[module_key] = mf.stats
	}
	mf.free()
	c.facts.modules[module_key] = facts.ModuleAst{
		alias_name: alias_name
		code_ast:   mod_ast
	}
}

// transfer_scopes copies the scopes a module `Facts` `to` needs from `c.facts`: every merged
// module's and those of the builtin declarations.
fn (c &Cat) transfer_scopes(to &facts.Facts) {
	roots := #[string]bool{@allocator: c.allocator}
	defer {
		roots.free()
	}
	for mk, _ in c.facts.modules {
		roots[c.facts.intern('${w.c_global_ident}.${mk}'@(c.allocator))] = true
	}
	if w.c_builtin_ident in c.facts.modules {
		// Collect all top level `global.<ident>` scopes (roots?) of every builtin declaration.
		// It is to ensure that builtin fn/method bodies can still compile if using the `to` facts...
		builtin_ast := c.facts.modules[w.c_builtin_ident].code_ast
		for _, sid in builtin_ast.body {
			st := builtin_ast.stmt(sid)
			type_ident := match st.kind {
				.decl {
					value := builtin_ast.expr(st.data.decl.value)
					if value.kind == .fn_expr {
						fn_scope := ast.fn_scope_id(c.types_reg, value)
						if value.data.fn_.is_method {
							// Builtin *methods* (e.g. `u8.hex`, `int.str`, etc.) are in `global.<recv>.<method>` scopes and the FnType in the `global.<recv>` parent scope
							roots[facts.parent_scope_id(fn_scope)] = true
						} else {
							roots[fn_scope] = true
							to.transfer_object(c.facts, value.data.fn_.scope_id, st.data.decl.ident)
						}
					}
					''
				}
				.struct_decl {
					st.data.struct_decl.ident
				}
				.enum_decl {
					st.data.enum_decl.ident
				}
				.alias_decl {
					st.data.alias_decl.ident
				}
				else {
					''
				}
			}

			// Also transfer builtin type declarations (`string`, `array`, `map`, `context`, aliases, enums)
			if type_ident != '' {
				to.transfer_object(c.facts, w.c_global_ident, type_ident)
				roots[c.facts.intern('${w.c_global_ident}.${type_ident}'@(c.allocator))] = true
			}
		}
	}
	for _, sc in c.facts.scopes {
		if scope_id_root(sc.name) in roots {
			to.transfer_scope(c.facts, sc.name)
		}
	}
}

// scope_id_root returns the first two segments (`global.<ident>`) of `scope_id`.
fn scope_id_root(scope_id string) string {
	dots := 0
	for i := 0; i < int(scope_id.len); i++ {
		if scope_id[i] == `.` {
			dots++
			if dots == 2 {
				return w.str_view(scope_id, 0, i)
			}
		}
	}
	return scope_id
}

// merge_and_restore_key merges `src` into `c.facts` and resets `c.facts.key`.
fn (c &Cat) merge_and_restore_key(src &facts.Facts) {
	saved_outer_key := c.facts.key.clone(c.allocator)
	c.facts.merge(src, add_stats: false)
	c.facts.default_key()
	if saved_outer_key.len >= 1 {
		c.facts.key.free()
		c.facts.key = saved_outer_key
		c.facts.key_dirty = true
	} else {
		saved_outer_key.free()
	}
}

@[params]
struct LexParseMergeOpts {
	reset_key       string // the scope the source is parsed in
	label           string // used in e.g. error messages
	copy_facts      bool
	filter_comptime bool
}

// lex_parse_and_merge lexes + parses the W source in `input` and merges the resulting statements into `code_ast`.
// lex_parse_and_merge returns the merged statement ids.
// Used by: `$load`, `$code` and also, currently, the logic for `str()` methods.
fn (c &Cat) lex_parse_and_merge(code_ast &ast.Ast, input w.Input, opts LexParseMergeOpts) []ast.StmtId {
	buffered := input.to(.buffer_u8, c.allocator) or {
		c.cat_error(code_ast, '${opts.label}: ${err.msg()}'@error, w.Pos{})
		return []int{@allocator: c.allocator}
	}

	input_id := c.facts.register_input(input)
	// the tree owns the merged source buffer: idents/lexemes are views into it
	src_buf := code_ast.own_buf(buffered.buffer_u8)
	lx := lexer.make(buffer: src_buf, input_id: input_id, wtrace: c.wtrace.bump_level(), allocator: c.allocator)
	toks := lx.lex_all()
	if lx.errors.len > 0 {
		first := lx.errors[0]
		c.cat_error(code_ast, '${opts.label}: ${first.text}'@error, first.pos)
		return []int{@allocator: c.allocator}
	}
	lx.free()
	// NOTE: port: with `copy_facts` the host shares every `&Scope`, the port parses into `c.facts`
	pf := if opts.copy_facts { c.facts } else { facts.new_module_facts(c.facts) }
	saved_key := c.facts.key.clone(c.allocator)
	if !opts.copy_facts {
		pf.copy_inputs_from(c.facts) // so registered `input` is included in fresh facts
	}
	pf.set_key(opts.reset_key)
	// the parser appends to the shared `code_ast.body`; take the appended tail
	saved_body := code_ast.body
	saved_scope := code_ast.scope_id
	code_ast.body = []ast.StmtId{cap: 32, @allocator: c.allocator}
	pr := parser.make(
		wtrace:    c.wtrace.bump_level()
		tokens:    toks
		code_ast:  code_ast
		types_reg: c.types_reg
		facts:     pf
		allocator: c.allocator
	)
	pr.parse()
	parsed := code_ast.body
	code_ast.body = saved_body
	code_ast.scope_id = saved_scope
	if opts.copy_facts {
		c.facts.key.free()
		c.facts.key = saved_key
		c.facts.key_dirty = true
	} else {
		saved_key.free()
		c.facts.merge(pf)
		pf.free()
	}
	if pr.errors.len > 0 {
		first := pr.errors[0]
		c.cat_error(code_ast, '${opts.label}: ${first.text}'@error, first.pos)
	}
	pr.free()
	// the tree copies every string it keeps, lexemes die with the tokens
	token.free_lexemes(toks, src_buf, c.allocator)
	toks.free()
	if opts.filter_comptime {
		return c.merge_loaded(code_ast, parsed)
	}
	return parsed
}

$load './access_resolve.w'
$load './pre_parse.w'
$load './ast_build.w'
$load './checker.w'
$load './option_result.w'
$load './comptime_checker.w'
$load './fixed_array.w'
$load './sanity.w'
$load './types.w'
$load './gen_typeinfo.w'
$load './comptime.w'
$load './gen_auto.w'
$load './gen_str.w'
$load './spawn.w'
$load './chan.w'
$load './rewrite_cmp.w'
$load './gen_enum_cast.w'
$load './rewrite.w'
$load './defer.w'
$load './rewrite_in_array.w'
$load './rewrite_map.w'
$load './comptime_exec.w'
$load './comptime_reach.w'
$load './comptime_run.w'
$load './rewrite_index_or.w'
$load './resolve.w'
$load './promote.w'
$load './gen_bake.w'
$load './assert.w'
$load './gen_bake_poly_type.w'
