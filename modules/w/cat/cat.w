// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.ast
$import w.cc
$import w.facts
$import w.target
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

$load './assign.w'
$load './ast_gen.w'
$load './check.w'
$load './check_call.w'
$load './check_expr.w'
$load './comptime.w'
$load './declare.w'
$load './gen_str.w'
$load './defer.w'
$load './load.w'
$load './rewrite.w'
$load './poly.w'
$load './prune.w'
$load './checks.w'
$load './run.w'
$load './typeinfo.w'
$load './types.w'
$load './last_pass.w'

pub enum FinalizeStage {
	prepare          = 1 // builtin, `$load`/`$code`, `$import`s, top-level `$if`
	resolve_types    = 4 // declarations and their types
	checker          = 8 // fn bodies and initializers
	rewrite          = 16 // rewriting to the forms the backends compile
	remove_dead_code = 32
	all              = 61
}

@[params]
pub struct FinalizeConfig {
	stages       int = int(FinalizeStage.all)
	keep_pub_fns bool // `true` keep all `pub fn`s of program (useful for -shared)
}

@[params]
pub struct CatConfig {
	wtrace                w.Trace
	comptime_backend      w.Backend
	comptime_cc           string
	comptime_flags        cc.Flags // user flags of `comptime_cc`
	comptime_exec_results &ComptimeExecResults = nil
	collect_meta          bool // collect `Cat.meta`
	types_reg             &types.Types
	facts                 &facts.Facts
	allocator             mem.Allocator
}

// Unit represents an AST tree the CAT works on (program or module)
pub struct Unit {
	code_ast          &ast.Ast = nil
	key               string // module key, `''` == program
	scope_id          string // `global.main` or `global.<key>`
	syms              #[string]Sym // top-level declarations
	comptime_consts   #[string]ast.ExprId // top-level `::` constants
	comptime_vars     #[string]ast.ExprId // initial values of top-level `:=` variables
	types             &TypeTable = nil // types of all checked expressions
	rewritten_exprs   &BitSet = nil // rewritten expressions (tree nodes can be shared)
	is_program        bool
	global_init_stmts #[int][]ast.StmtId
	global_init_temps #[int][]ast.StmtId
	ffi_libs          #[string]FFILib
	container_calls   &BitSet = nil // builtin `array`/`map` methods calls
	print_args        &BitSet = nil // arguments of `println` and similar fns, converted with `.str()`
	comptime_if_stmts #[int]bool
}

pub struct RewriteState {
	is_cmp_rewritten bool // ?true? if comparison / eq was rewritten
}

// Cat checks and transforms a parsed program + modules into AST code backends compile
pub struct Cat {
	wtrace                w.Trace
	facts                 &facts.Facts = nil
	ts                    &types.Types = nil
	build_env             &w.BuildEnv = nil
	keep_pub_fns          bool
	comptime_backend      w.Backend
	comptime_cc           string
	comptime_flags        cc.Flags
	comptime_exec_results &ComptimeExecResults = nil
	allocator             mem.Allocator // allocator of `arena`
	parent_allocator      mem.Allocator // allocator the CAT was made with, contains `arena`
	arena                 &mem.Arena = nil
	is_in_run_call        bool
	run_key_count         int // count of `$run` reachability keys made
	type_scope_cache      []string // `type_scope` results by type
	declared_types_by_tid []types.TypeId // `type_of_declaration` results by type, 0 if not known yet
	lex_time_ns           i64 // time spent lexing with `-d time_cat`
	parse_time_ns         i64 // time spent parsing with `-d time_cat`
	// load
	w_root                string // W root, contains `modules/`
	units                 []&Unit // modules in dependency order, the program last
	unit_index_by_key     #[string]int // module key -> index in `units`
	loading_keys          #[string]bool // keys of modules being loaded, to find import cycles
	failed_module_keys    #[string]bool
	import_positions      #[string]ImportPos // module key -> its first `$import`
	input_scopes          #[w.InputId]string // parsed input -> scope of its declarations
	input_imports         #[w.InputId]#[string]bool // parsed input -> module aliases it `$import`s
	recursive_structs     #[types.TypeId]bool // structs with an error for containing themselves
	unknown_type_usage    string = 'type' // usage in `unknown <usage> \`T\`` errors
	array_literal_depth   int // nesting depth of array literals being checked
	is_ptr_elem_target    bool // target of the assignment being checked is a pointer element
	template_instances    #[string]int // fn template key -> instance count
	modify_fn_numbers     #[string]int // `n` of `__w_modify_<n>` of template fn keys, see `declare_modify_fn`
	modify_fn_count       int
	modify_binds          #[int][]ModifyBind // `T = <type>` statements of `__w_modify_<n>`
	heap_init_literal     ast.ExprId // struct literal of the `&T{...}` being checked
	is_cycle_reported     bool // a dependency cycle of globals has an error, one is enough
	file_imports          []FileImport
	typing_pos            #[string]w.Pos // keys of globals being checked -> their declaration positions
	single_letter_types   []SingleLetterType
	overflow_pos          w.Pos // error position for constants that do not fit, e.g. a cast, if set
	typeinfo_self         types.TypeId // struct of the field `TypeInfo` being made, references to it get no `elem`
	typeinfo_size_tids    []types.TypeId // types of the `size` fields of `TypeInfo`
	comptime_block_locals #[string]ast.ExprId // values of locals of a `$if` branch run at compile time
	delayed_decls         []DelayedDecl
	declaring_decls       []DelayedDecl
	running_const_keys    #[string]bool
	checking_keys         #[string]bool // keys of declarations being checked
	rewrite_later         []Sym // checked declarations to rewrite after their checking ends
	unknown_type_suffix   string // appended to `unknown type` errors, e.g. ` for \`x\``
	program               &Unit = nil
	is_builtin_loaded     bool
	builtin_stmt_count    int // index of the first program body statement after the builtin prelude
	added_fns             #[int]bool // fn declarations added by the CAT, e.g. instances and generated methods
	builtin_types         &ast.Ast = nil // type declarations of the prelude, module `builtin`
	module_files          #[string]string // module key -> file
	meta                  w.ProgramMetaData // collected meta data if `collect_meta == true`
	collect_meta          bool
	// declarations visible everywhere, the builtin prelude in scope `global`
	globals               #[string]Sym
	builtin               &Unit = nil // prelude unit in scope `global`, it shares the program tree
	program_key           string // reachability root key of top-level program code
	entry_key             string // reachability key of the program entry, e.g. context init and `main()`
	// declare
	resolved_parser_types #[int]types.TypeId // type id from the parser -> declared type
	resolved_enums        #[int]bool // enums whose values are computed
	resolved_aliases      #[int]bool // aliases whose targets are set
	cur_enum_fields       []types.EnumField // values of the enum being computed so far
	declared_types_by_key #[string]types.TypeId // `type_identity_key` -> declared type
	alias_scope           #[int]string // declared alias type -> its declaration scope
	refreshed_upto        int
	// check
	methods               #[string]Sym // `<type scope>.<method>` -> method
	method_cache          #[u64]Sym // unit, receiver type and name id -> method found
	method_misses         #[u64]bool // `find_method` lookups without a method
	name_ids              #[string]int
	check_queue           []Work // decls waiting to be checked
	checked               #[string]bool // decl keys checked or queued
	checked_list          []Sym // decls in the order they were queued
	added_c_blocks        []w.Pos // source positions of the `$c` blocks in `facts.c_flags`
	use_edges             #[string][]string // decl key -> keys of decls it uses
	typed_globals         #[string]bool
	typing_globals        #[string]bool
	comptime_runs         []Run
	finished_run_indexes  #[int]bool // indexes in `comptime_runs` of `$run` calls that ran
	executed_run_count    int // count of executed `comptime_runs`
	fn_ctx                FnCtx
	// rewrite
	layout                target.DataLayout
	rewritten_upto        int // `checked_list` is rewritten up to here
	rewritten_keys        #[string]bool
	entry_pre             []ast.StmtId // program statements before its own code, e.g. context init
	entry_post            []ast.StmtId // program statements after its own code, e.g. `main()` and arena frees
	// poly
	poly_env              &PolyEnv = nil // bindings of the instance being checked or rewritten
	fn_instances          #[string]Sym // template key + bindings -> fn instance
	instance_envs         #[string]&PolyEnv // fn instance key -> its bindings
	type_instances        #[string]types.TypeId // template key + bindings -> struct instance
	struct_instances      #[int]PolyStructInstance // struct instance -> its template and bindings
	poly_methods          #[string]Sym // `<template struct key>.<method>` -> template method
	poly_recv_methods     #[string]Sym // `$T` receiver methods by name
	comptime_for_items    []ComptimeForItem // `$for` items of the copies being checked
	gen_strs              #[string]Sym // type key -> its generated `str()`
	gen_str_keys          #[string]bool // decl keys of generated `str()` methods
	defer_scopes          []DeferScope
	fn_defers             []ast.StmtId
	defer_fn_decls        []ast.StmtId // fn level declarations of `defer(fn)` captures
	loop_vars             #[string]types.TypeId // loop variables of the loop body walked next
	tmp_count             int
	rewrite_state         RewriteState
	has_errors            bool
	is_values_declared    bool // all units went through `declare_values`, so `$foreign` libraries are known
	is_decl_delayed       bool // a type of the declaration being declared needs a `$run` constant
}

// make returns a CAT made with `config`.
pub fn make(config CatConfig) Cat {
	parent := __pick_allocator(config.allocator, context.@allocator)
	// data of the CAT is in an arena that `free()` releases at once
	arena := mem.new.<mem.Arena>(parent)
	*arena = mem.make_arena(cap: 1048576, grow: true, allocator: parent, label: 'w-cat-arena')
	allocator :: arena.allocator()
	return Cat{
		parent_allocator:      parent
		arena:                 arena
		wtrace:                config.wtrace
		facts:                 config.facts
		ts:                    config.types_reg
		build_env:             config.facts.env
		comptime_backend:      config.comptime_backend
		comptime_cc:           config.comptime_cc
		comptime_flags:        config.comptime_flags
		comptime_exec_results: config.comptime_exec_results
		collect_meta:          config.collect_meta
		allocator:             allocator
		units:                 []&Unit{@allocator: allocator}
		finished_run_indexes:  #[int]bool{@allocator: allocator}
		type_scope_cache:      []string{@allocator: allocator}
		declared_types_by_tid: []types.TypeId{@allocator: allocator}
		unit_index_by_key:     #[string]int{@allocator: allocator}
		loading_keys:          #[string]bool{@allocator: allocator}
		failed_module_keys:    #[string]bool{@allocator: allocator}
		import_positions:      #[string]ImportPos{@allocator: allocator}
		input_scopes:          #[w.InputId]string{@allocator: allocator}
		input_imports:         #[w.InputId]#[string]bool{@allocator: allocator}
		recursive_structs:     #[types.TypeId]bool{@allocator: allocator}
		template_instances:    #[string]int{@allocator: allocator}
		comptime_block_locals: #[string]ast.ExprId{@allocator: allocator}
		single_letter_types:   []SingleLetterType{@allocator: allocator}
		typing_pos:            #[string]w.Pos{@allocator: allocator}
		file_imports:          []FileImport{@allocator: allocator}
		delayed_decls:         []DelayedDecl{@allocator: allocator}
		declaring_decls:       []DelayedDecl{@allocator: allocator}
		running_const_keys:    #[string]bool{@allocator: allocator}
		checking_keys:         #[string]bool{@allocator: allocator}
		rewrite_later:         []Sym{@allocator: allocator}
		module_files:          #[string]string{@allocator: allocator}
		meta:                  w.ProgramMetaData{
			modules: []string{@allocator: allocator}
		}
		globals:               #[string]Sym{@allocator: allocator}
		methods:               #[string]Sym{@allocator: allocator}
		method_cache:          #[u64]Sym{@allocator: allocator}
		method_misses:         #[u64]bool{@allocator: allocator}
		name_ids:              #[string]int{@allocator: allocator}
		check_queue:           []Work{@allocator: allocator}
		checked:               #[string]bool{@allocator: allocator}
		checked_list:          []Sym{@allocator: allocator}
		added_c_blocks:        []w.Pos{@allocator: allocator}
		use_edges:             #[string][]string{@allocator: allocator}
		typed_globals:         #[string]bool{@allocator: allocator}
		typing_globals:        #[string]bool{@allocator: allocator}
		resolved_parser_types: #[int]types.TypeId{@allocator: allocator}
		declared_types_by_key: #[string]types.TypeId{@allocator: allocator}
		resolved_enums:        #[int]bool{@allocator: allocator}
		resolved_aliases:      #[int]bool{@allocator: allocator}
		alias_scope:           #[int]string{@allocator: allocator}
		comptime_runs:         []Run{@allocator: allocator}
		rewritten_keys:        #[string]bool{@allocator: allocator}
		loop_vars:             #[string]types.TypeId{@allocator: allocator}
		added_fns:             #[int]bool{@allocator: allocator}
		fn_instances:          #[string]Sym{@allocator: allocator}
		gen_strs:              #[string]Sym{@allocator: allocator}
		gen_str_keys:          #[string]bool{@allocator: allocator}
		comptime_for_items:    []ComptimeForItem{@allocator: allocator}
		typeinfo_size_tids:    []types.TypeId{@allocator: allocator}
		instance_envs:         #[string]&PolyEnv{@allocator: allocator}
		type_instances:        #[string]types.TypeId{@allocator: allocator}
		struct_instances:      #[int]PolyStructInstance{@allocator: allocator}
		poly_methods:          #[string]Sym{@allocator: allocator}
		poly_recv_methods:     #[string]Sym{@allocator: allocator}
		program_key:           'global.main'
		entry_key:             '<entry>'
	}
}

pub fn (c &Cat) free() {
	if c.arena == nil {
		return
	}
	c.arena.free()
	c.parent_allocator.free(c.arena)
	c.arena = nil
}

$if @d.time_cat || @d.time_all {
	fn (c &Cat) trace_time(stage string, ns i64) {
		eprintln('${c.wtrace.indent('**')} cat ${stage} took ${ns / 1000}us')
	}
}

// finalize finalizes `code_ast` by checks and transforms.
pub fn (c &Cat) finalize(code_ast &ast.Ast, config FinalizeConfig) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			c.trace_time('finalize', sw.elapsed().nanoseconds())
		}
	}
	c.program = c.new_unit(code_ast, '', code_ast.scope_id)
	c.program.is_program = true
	c.builtin = &Unit{
		// TODO: use struct spread ... here?
		@allocator:        c.allocator
		code_ast:          code_ast
		scope_id:          w.c_global_ident
		syms:              #[string]Sym{@allocator: c.allocator}
		ffi_libs:          #[string]FFILib{@allocator: c.allocator}
		comptime_consts:   c.program.comptime_consts
		comptime_vars:     c.program.comptime_vars
		global_init_stmts: c.program.global_init_stmts
		global_init_temps: c.program.global_init_temps
		types:             c.program.types
		rewritten_exprs:   c.program.rewritten_exprs
		container_calls:   c.program.container_calls
		print_args:        c.program.print_args
	}
	stages := config.stages
	c.keep_pub_fns = config.keep_pub_fns
	if has_stage(stages, .prepare) {
		c.load_program() or {
			c.error(err.msg(), w.Pos{})
		}
		if c.has_errors {
			return
		}
	}
	c.units << c.program
	if has_stage(stages, .resolve_types) {
		c.declare_all()
		c.check_top_level_decls()
		if c.has_errors {
			return
		}
	}
	if has_stage(stages, .checker) {
		c.check_program()
		if !c.has_errors {
			c.check_unused_imports()
			c.check_unused_defines()
		}
		if c.has_errors {
			c.sort_errors()
			return
		}
	}
	if has_stage(stages, .rewrite) {
		c.rewrite_all()
		if c.has_errors {
			return
		}
	}
	if has_stage(stages, .remove_dead_code) {
		c.prune_unused_decls()
		if c.has_errors {
			return
		}
	}
	if has_stage(stages, .rewrite) {
		c.finish_program()
		// TODO: last_pass currently marks last unused local variables so C backend transpiles to C "-Wall -Wextra" code.
		// TODO: last_pass should collect some final counts/stats of the program as well at some point so it can be
		// queried via `ProgramMetaData`, if enabled...
		c.last_pass()
	}
	c.facts.addr_taken_known = has_stage(stages, .rewrite)
	$if @d.dump_orphaned {
		c.sanity_check_orphaned_nodes()
	}

	// hand the checked types to the backends
	for unit in c.units {
		unit.code_ast.expr_types = unit.types.tids
	}
}

pub struct BitSet {
	words []u64
}

@[inline]
fn (b &BitSet) get(id ast.ExprId) bool {
	word_index :: int(id >> 6)
	if word_index >= int(b.words.len) {
		return false
	}
	return (b.words[word_index] >> (u64(id) & 63)) & 1 != 0
}

fn (b &BitSet) set(id ast.ExprId) {
	word_index :: int(id >> 6)
	for int(b.words.len) <= word_index {
		b.words << 0
	}
	b.words[word_index] = b.words[word_index] | (u64(1) << (u64(id) & 63))
}

@[inline]
fn has_stage(stages int, stage FinalizeStage) bool {
	return (stages & int(stage)) != 0
}

fn (c &Cat) new_unit(code_ast &ast.Ast, key string, scope_id string) &Unit {
	allocator :: c.allocator
	unit :: &Unit{
		@allocator:        allocator
		code_ast:          code_ast
		key:               key
		scope_id:          scope_id
		syms:              #[string]Sym{@allocator: allocator}
		comptime_consts:   #[string]ast.ExprId{@allocator: allocator}
		comptime_vars:     #[string]ast.ExprId{@allocator: allocator}
		global_init_stmts: #[int][]ast.StmtId{@allocator: allocator}
		global_init_temps: #[int][]ast.StmtId{@allocator: allocator}
		ffi_libs:          #[string]FFILib{@allocator: allocator}
		types:             &TypeTable{
			@allocator: allocator
			// handed to the tree `expr_types`
			tids:       []types.TypeId{len: int(code_ast.exprs.len) + 256, @allocator: code_ast.allocator}
		}
		rewritten_exprs:   &BitSet{
			@allocator: allocator
			words:      []u64{len: int(code_ast.exprs.len) / 64 + 8, @allocator: allocator}
		}
		container_calls:   &BitSet{
			@allocator: allocator
			words:      []u64{@allocator: allocator}
		}
		print_args:        &BitSet{
			@allocator: allocator
			words:      []u64{@allocator: allocator}
		}
		comptime_if_stmts: #[int]bool{@allocator: allocator}
	}
	return unit
}

enum MainError {
	redeclared
	closure
	params
	option_or_result
}

// main_error adds error `kind` for a wrong declaration of `main` at `pos`.
fn (c &Cat) main_error(kind MainError, pos w.Pos) {
	match kind {
		.redeclared { c.error('(${@code.file}:${@code.line}) function "main" can only be declared once in a program'@error, pos) }
		.closure { c.error('(${@code.file}:${@code.line}) function "main" can not be a closure and may thus not capture variables'@error, pos) }
		.params { c.error('(${@code.file}:${@code.line}) function "main" can not take parameters'@error, pos) }
		.option_or_result { c.error('(${@code.file}:${@code.line}) function "main" can not return an option or a result'@error, pos) }
	}
}

// error adds CAT error `msg` at `pos` to the program tree.
fn (c &Cat) error(msg string, pos w.Pos) {
	c.error_details(msg, pos, '')
}

// sanity_check_orphaned_nodes prints the count of expression nodes rewriting did not reach with `-d dump_orphaned`,
// e.g. nodes of unreachable code, templates and replaced subtrees.
fn (c &Cat) sanity_check_orphaned_nodes() {
	total := 0
	for unit in c.units {
		for i := 1; i < unit.code_ast.exprs.len; i++ {
			if !unit.rewritten_exprs.get(ast.ExprId(i)) {
				total++
			}
		}
	}
	eprintln('cat sanity_check_orphaned_nodes orphaned nodes: ${total}')
}

// sort_errors sorts errors by input and position, since checking follows uses, not the source order.
fn (c &Cat) sort_errors() {
	errors := c.program.code_ast.errors
	for i := 1; i < errors.len; i++ {
		werror :: errors[i]
		j := i - 1
		for j >= 0 && errors[j].pos.is_after(werror.pos) {
			errors[j + 1] = errors[j]
			j--
		}
		errors[j + 1] = werror
	}
}

// error_at adds CAT error `msg` at `pos` without the `$import` chain of its module.
fn (c &Cat) error_at(msg string, pos w.Pos) {
	c.has_errors = true
	c.program.code_ast.errors << w.make_error(.cat, msg, pos: pos)
}

// error_details adds CAT error `msg` at `pos` with `details` and the `$import` chain of its module.
fn (c &Cat) error_details(msg string, pos w.Pos, details string) {
	c.has_errors = true
	text := details
	chain :: c.import_chain(pos)
	if chain != '' {
		text = if text == '' { chain } else { '${text}\n${chain}'@(c.allocator) }
	}
	c.program.code_ast.errors << w.make_error(.cat, msg, pos: pos, details: w.Details{text: text})
}

// import_chain returns how the module containing `pos` is imported, one `$import` per line.
fn (c &Cat) import_chain(pos w.Pos) string {
	out := ''
	input_id := pos.input_id
	for _ in 0..64 {
		if input_id !in c.input_scopes {
			break
		}
		key :: c.input_scopes[input_id].all_after('global.', c.allocator)
		if key !in c.import_positions {
			break
		}
		import_pos :: c.import_positions[key]
		if import_pos.pos.line == 0 {
			break
		}
		line :: 'the module is imported by `\$import ${import_pos.path}` at ${c.pos_str(import_pos.pos)}'@(c.allocator)
		out = if out == '' { line } else { '${out}\n${line}'@(c.allocator) }
		input_id = import_pos.pos.input_id
	}
	return out
}
