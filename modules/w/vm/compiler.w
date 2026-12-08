// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.ast
$import w.facts
$import w.infer
$import w.types
$import w.bytecode

// $if time_compile_ast ? || time_all ? {
// 	import time
// }

// pub const min_i8 = i8(-128)
// pub const max_i8 = i8(127)
//
// pub const min_i16 = i16(-32768)
// pub const max_i16 = i16(32767)
//
// pub const min_i32 = i32(-2147483648)
// pub const max_i32 = i32(2147483647)
//
// pub const min_int = int(-2147483648)
// pub const max_int = int(2147483647)

// -9223372036854775808 is wrong, because C compilers parse literal values
// without sign first, and 9223372036854775808 overflows i64, hence the
// consecutive subtraction by 1
// pub const min_i64 = i64(-9223372036854775807 - 1)
// pub const max_i64 = i64(9223372036854775807)
//
// pub const min_u8 = u8(0)
// pub const max_u8 = u8(255)
//
// pub const min_u16 = u16(0)
pub max_u16 :: u16(65535)
pub max_u32 :: u32(4294967295)

// pub const min_u32 = u32(0)
// pub const max_u32 = u32(4294967295)
//
// pub const min_u64 = u64(0)
// pub const max_u64 = u64(18446744073709551615)

pub enum CompilerMode {
	runtime
	comptime
}

@[params]
pub struct CompilerConfig {
	wtrace           w.Trace
	input            w.Input
	facts            &facts.Facts = nil
	memory           &Memory = nil // NOTE: required chunk constants are allocated in this and shared with the VM that runs the chunks. It unfortunately binds compiler, byte code and VM tightly :(
	enable_backtrace bool
	mode             CompilerMode
	compile_filter   &CompileFilter = nil

	types_reg        &types.Types = nil
	allocator        mem.Allocator
}

pub struct CompileFilter {
	decls   #[string][]bool // module alias -> fn decl stmt ids
	skipped #[int]bool
	missed  bool
}

pub struct Compiler {
	config              CompilerConfig
	ast                 &ast.Ast = nil
	infer               infer.Infer
	errors              []w.WError
	enclosing           &Compiler = nil
	is_top_level_fn     bool
	fun                 bytecode.Fn
	fun_type            bytecode.FnType

	cur_return_type     types.TypeId // return type of currently compiled function/method
	cur_callee_receiver ast.ExprId = ast.c_nothing // currently compiled receiver (`args[0]` injection)
	//
	i_last_op           int
	i_prev_op           int
	//
	symbols             #[string]Symbol
	num_defs            int
	max_num_locals      int
	addr_of_num_defs    int
	init_temp_slot      int // global slot for module global init temps (0 == none)
	free_symbols        []Symbol
	captures            []ast.FnCapture // captures of the fn being compiled
	// frame data of the function being compiled
	frame_slots         []bytecode.DataSlot
	param_copies        []bytecode.ParamCopy
	ref_params          #[u16]u16 // local slot of `array`/`map` param
	context_slot        u32
	// addr_taken holds every ident (`$<ident>`) the program takes addresses of
	addr_taken          #[string]bool
	//
	exits               []int // TODO: this can be optimized by using a fixed size and a length int
	continues           []int // TODO: this can be optimized by using a fixed size and a length int
	label_jumps         []LabelJump // `break <label>` / `continue <label>` jumps (should be patched)
	cur_line            int
	cur_source          w.InputId
}

pub fn (c &Compiler) init(fn_type bytecode.FnType) {
	// NOTE: already done via V's implicit zero fields
	// c.fun = NULL;
	c.fun_type = fn_type
}

@[inline]
pub fn (c &Compiler) facts() &facts.Facts {
	assert c.config.facts != nil
	return c.config.facts
}

@[inline]
pub fn (c &Compiler) memory() &Memory {
	return c.config.memory
}

// compile compiles the AST/ExprId/StmtId `node` into it's VM chunk representation. Call `c.chunk/0` to get the compiled `Chunk`.
pub fn (c &Compiler) compile(node &ast.Ast) ! {
	c.fun.chunk.init()

	c.ast = node
	c.scan_addr_taken()
	if c.facts().code.has_context {
		c.context_slot = c.add_frame_slot(c.context_type_id(), u16(bytecode.c_rt_none))
	}
	mfacts := c.facts()
	// TODO: Urgh. All this is a bit yuk-sauce. We are doing fortune telling. Declare, then define kind of stuff.
	slot := c.num_defs
	for module_name, m in mfacts.modules {
		for stmt_id in m.code_ast.body {
			if c.stmt_allocates_global(module_name, m.code_ast, stmt_id) && !c.decl_value_is_fn(m.code_ast, stmt_id) {
				slot++
			}
		}
	}
	for module_name, m in mfacts.modules {
		for stmt_id in m.code_ast.body {
			if c.stmt_allocates_global(module_name, m.code_ast, stmt_id) && c.decl_value_is_fn(m.code_ast, stmt_id) {
				c.preregister_fn_slot(m.code_ast, stmt_id, slot)
				if !c.decl_kept(module_name, stmt_id) {
					c.config.compile_filter.skipped[slot] = true
				}
				slot++
			}
		}
	}
	for stmt_id in node.body {
		if c.stmt_allocates_global('', node, stmt_id) {
			c.preregister_fn_slot(node, stmt_id, slot)
			slot++
		}
	}
	// Compile module top-level declarations in 2 steps, then the program:
	//  1 non-function globals and types first
	//  2 function/method bodies
	//  3 program body.
	if !c.module_inits_run_code(mfacts) {
		for module_name, m in mfacts.modules {
			c.compile_module_decls(module_name, m.code_ast, fns: false)
		}
		for module_name, m in mfacts.modules {
			c.compile_module_decls(module_name, m.code_ast, fns: true)
		}
		for stmt_id in node.body {
			c.stmt(stmt_id)
		}
	} else {
		// runtime:
		// 1. fns is defined first
		// 2. init globals
		// 3. program runs
		// 4. global initializers can call fns
		to_fns := c.emit_jump(.jump)
		inits_start := c.code_end()
		c.init_temp_slot = slot
		// NOTE: simple globals of *all* modules first, an initializer may call a fn using them
		for module_name, m in mfacts.modules {
			c.compile_module_decls(module_name, m.code_ast, inits: .simple)
		}
		for module_name, m in mfacts.modules {
			c.compile_module_decls(module_name, m.code_ast, inits: .code)
		}
		c.init_temp_slot = 0
		to_program := c.emit_jump(.jump)
		c.patch_jump(to_fns, c.code_end())
		for module_name, m in mfacts.modules {
			c.compile_module_decls(module_name, m.code_ast, fns: true)
		}
		to_program_fns := c.emit_jump(.jump)
		c.patch_jump(to_program, c.code_end())

		program_fn_defs := []u8{@allocator: c.config.allocator}
		for stmt_id in node.body {
			start := c.code_end()
			c.stmt(stmt_id)
			if c.is_global_fn_decl(node, stmt_id) {
				c.append_fn_def_code(&program_fn_defs, start)
			}
		}
		if !c.is_last_op(.return_value) && !c.is_last_op(.return) {
			c.emit_op(.return)
		}
		c.patch_jump(to_program_fns, c.code_end())
		for b in program_fn_defs {
			c.emit_byte(b)
		}
		program_fn_defs.free()
		to_inits := c.emit_jump(.jump)
		c.patch_jump(to_inits, inits_start)
	}
	c.compile_end()
}

@[inline]
pub fn (c &Compiler) chunk() bytecode.Chunk {
	return c.fun.chunk
}

// make_fn returns the compiled function `name` with `arity` parameters.
pub fn (c &Compiler) make_fn(name string, arity int) bytecode.Fn {
	fun := bytecode.Fn{
		arity:        arity
		chunk:        c.chunk()
		name:         name
		num_locals:   c.get_peak_symbol_definitions()
		uses_context: c.uses_context()
		frame_slots:  c.frame_slots.clone(c.config.allocator)
		context_slot: c.context_slot
		param_copies: c.param_copies.clone(c.config.allocator)
	}
	fun.compute_frame_layout(c.rt_types())
	return fun
}

// uses_context returns `true` if the compiled function reads or writes `context`.
@[inline]
pub fn (c &Compiler) uses_context() bool {
	return c.fun.uses_context
}

pub struct Symbol {
	ident     string
	scope     Scope
	config    VarConfig
	index     int
	is_const  bool
	in_data   bool
	data_slot u32 // frame or global slot if `in_data`
	type_id   u16
}

pub enum Scope as u8 {
	local
	global
	function
	struct // TODO: struct, enum, alias, union are not really used for anything right now. They may come in handy???
	union
	enum
	alias
	member
	free
}

// Certain scopes (type names, fields) are not loadable values (see `load_symbol`).
c_non_value_scopes :[5]Scope: [.member, .struct, .enum, .union, .alias]

@[params]
pub struct VarConfig {
	scope     Scope
	is_const  bool
	has_scope bool
}

pub fn (c &Compiler) load_symbol(symbol Symbol) {
	if symbol.scope == .free {
		assert symbol.index >= 0 && symbol.index <= 255, 'invalid free symbol.index ${symbol.index}'
	} else if symbol.scope != .function && symbol.scope !in c_non_value_scopes {
		assert symbol.index >= 0 && symbol.index <= 65535, 'invalid symbol.index ${symbol.index}'
	}
	if symbol.in_data {
		c.emit_addr_of_symbol(symbol, w.Pos{})
		c.emit_op_short(.load, symbol.type_id)
		return
	}
	match symbol.scope {
		.global {
			c.emit_op_short(.get_global, u16(symbol.index))
		}
		.local {
			c.emit_op_short(.get_local, u16(symbol.index))
		}
		.free {
			c.emit_op_byte(.get_free, u8(symbol.index))
		}
		.function {
			c.emit_op(.current_closure)
		}
		.struct, .union, .enum, .alias, .member {
			panic('(${@code.file}:${@code.line}) load_symbol called with unexpected scope ${symbol.scope} for "${symbol.ident}"')
		}
	}
}

// call_returns_option_result returns `true` when `expr` is a call whose callee is a function declared with a
// return type that is either of:
//  * option (`?T`)
//  * result (`!T`)
fn (c &Compiler) call_returns_option_result(expr ast.Expr) bool {
	if expr.kind != .call {
		return false
	}
	ts := c.types_reg()
	ct := c.ast.expr_type(expr.data.call.left)
	if ct > 0 && ts.kind_of(ts.unwrap_alias(ct)) == .fn_type {
		rt := ts.get(ts.unwrap_alias(ct)).data.fnt.return_type
		if rt == types.c_tid_nothing {
			return false
		}
		k :: ts.kind_of(rt)
		return k == .option || k == .result
	}
	callee :: c.ast.expr(expr.data.call.left)
	if callee.kind != .ident || expr.data.call.scope_id == '' {
		return false
	}
	ident := callee.data.ident.value
	t := c.find_type(ident, expr.data.call.scope_id)
	if t <= 0 {
		return false
	}
	resolved := c.facts().resolve_type(t, expr.data.call.scope_id, ptr: false)
	if ts.kind_of(resolved) != .fn_type {
		return false
	}
	rt := ts.get(resolved).data.fnt.return_type
	if rt == types.c_tid_nothing {
		return false
	}
	kind :: ts.kind_of(rt)
	return kind == .option || kind == .result
}

pub fn (c &Compiler) get_peak_symbol_definitions() int {
	// Use peak locals + 1 (+1 = the function symbol) to ensure
	// enough stack slots are pre-allocated even when block scopes reuse local indices.
	return c.max_num_locals + 1
}

// delete_anon_local_symbols deletes local symbols created inside anonymous block scopes.
// See: `tests/common/block_scopes_x3_in_fn_script_test.w` for a test that otherwise fails.
fn (c &Compiler) delete_anon_local_symbols(index_limit int) {
	// NOTE: deleting entries while iterating the map can result in reads of freed (key) memory with `-gc none`.
	// NOTE: ... also mass `map.delete` can trigger map compaction (frees internal `all_deleted`, vlib `zeros_to_end`),
	// so later `map.free` becomes double free with `-gc none` it seems. Joys of hidden memory management in V...
	n := 0
	for _, sym in c.symbols {
		if sym.scope == .local && sym.index >= index_limit {
			n++
		}
	}
	if n == 0 {
		return
	}
	kept := #[string]Symbol{@allocator: c.config.allocator}
	for key, sym in c.symbols {
		if sym.scope == .local && sym.index >= index_limit {
			continue
		}
		kept[key] = sym
	}
	c.symbols.free()
	c.symbols = kept
}

// reserve_addr_of_local reserves local `slot` for a `&ident`
@[inline]
fn (c &Compiler) reserve_addr_of_local(slot int) {
	if slot >= c.addr_of_num_defs {
		c.addr_of_num_defs = slot + 1
	}
}

// restore_num_defs frees any local slots a scope used *except* for any in `reserve_addr_of_local`.
@[inline]
fn (c &Compiler) restore_num_defs(prev_num_defs int) {
	c.num_defs = if c.addr_of_num_defs > prev_num_defs { c.addr_of_num_defs } else { prev_num_defs }
}

pub fn (c &Compiler) define_var(ident string, var_config VarConfig) Symbol {
	scope := if c.enclosing == nil { Scope.global } else { .local }

	// TODO: make a way more efficient symbol table

	if var_config.has_scope {
		// eprintln('forcing scope "${force_scope}" from config on "${ident}"')
		scope = var_config.scope
	}

	// NOTE: functions and members is only used in the compiler so this is to prevent "<NIL>-holes" in the VM `globals`.
	var_index :: match scope {
		.function { -1 }
		.struct { -2 }
		.member { -3 }
		.enum { -4 }
		.union { -5 }
		.alias { -6 }
		else { c.num_defs }
	}

	// eprintln('compiler (${ptr_str(c)}) symbol.index: ${var_index} ident: "${ident}" scope: "${scope}"')
	symbol :: Symbol{
		ident:    ident
		scope:    scope
		is_const: var_config.is_const
		index:    var_index
	}

	// eprintln('defining var symbol "${ident}" as ${scope}: ${symbol}')
	c.symbols[ident] = symbol
	match scope {
		.function, .struct, .union, .enum, .alias, .member {
			// NOTE: functions, structs, unions, enums, aliases, and members are only used in the compiler so this is to prevent "<NIL>-holes" in the VM `globals`.
		}
		else {
			c.num_defs++
			if scope == .local && c.num_defs > c.max_num_locals {
				c.max_num_locals = c.num_defs
			}
		}
	}
	return symbol
}

pub fn (c &Compiler) undefine_var(ident string) {
	c.symbols.delete(ident)
}

// shadow_var define `ident` and returns the symbol it shadows, or `none`.
pub fn (c &Compiler) shadow_var(ident string) ShadowVarRetRes {
	prev := Symbol{}
	has_prev := false
	if ident in c.symbols {
		prev = c.symbols[ident]
		has_prev = true
	}
	return ShadowVarRetRes{
		symbol:   c.define_var(ident)
		prev:     prev
		has_prev: has_prev
	}
}

// unshadow_var undefine `prev` shadowed symbol `ident`, or undefine `ident` for `none`.
pub fn (c &Compiler) unshadow_var(ident string, shadowed ShadowVarRetRes) {
	if shadowed.has_prev {
		c.symbols[ident] = shadowed.prev
		return
	}
	c.symbols.delete(ident)
}

@[params]
pub struct ResolveVarConfig {
	globals_only bool
}

pub fn (c &Compiler) resolve_var(ident string, config ResolveVarConfig) !Symbol {
	if ident in c.symbols {
		sym :: c.symbols[ident]
		matches :: if config.globals_only {
			sym.scope == .global
		} else {
			sym.scope !in c_non_value_scopes
		}
		if matches {
			return sym
		}
	}
	if c.enclosing != nil {
		symbol := c.enclosing.resolve_var(ident, config)!
		if symbol.scope != .local && symbol.scope != .free {
			return symbol
		}

		// "free" symbol
		c.free_symbols << symbol
		c.symbols[ident] = Symbol{
			...symbol
			index:   c.free_symbols.len - 1
			scope:   .free
			in_data: ast.captured_by_ref(c.captures, ident)
		}
		symbol = c.symbols[ident]
		return symbol
	}
	return error('(${@code.file}:${@code.line}) resolve_var failed to resolve identifier "${ident}"'@error)
}

// emit_method_global emits a closure of method `method_scope_id`.
pub fn (c &Compiler) emit_method_global(method_scope_id string, pos w.Pos) {
	if !c.try_emit_method_global(method_scope_id, pos) {
		c.error('(${@code.file}:${@code.line}) no global slot for method "${method_scope_id}"'@error, pos: pos)
	}
}

// resolve_module_var resolves `ident` while compiling a *module* type AST.
fn (c &Compiler) resolve_module_var(ident string) !Symbol {
	if c.ast != nil && c.ast.kind == .module {
		found := true
		sym := c.resolve_var(ident) or {
			found = false
			Symbol{}
		}
		if found && sym.scope != .global {
			return sym
		}
		scoped_ident := '${c.ast.scope_id}.${ident}'
		found = true
		scoped :: c.resolve_var(scoped_ident, globals_only: true) or {
			found = false
			Symbol{}
		}
		context.@allocator.free(scoped_ident.str)
		if found {
			return scoped
		}
	}
	return c.resolve_var(ident)!
}

// try_emit_method_global emits a closure of method `method_scope_id`, returns `true` if emitted.
pub fn (c &Compiler) try_emit_method_global(method_scope_id string, pos w.Pos) bool {
	symbol :: c.resolve_var(method_scope_id, globals_only: true) or { return false }
	c.emit_get_global(symbol.index, pos)
	return true
}

// try_emit_user_array_method emits a closure of *user method* `method` on `arr_ident` (`<scope>.[]Type.<m>`), returns `true` if emitted.
fn (c &Compiler) try_emit_user_array_method(scope_id string, arr_ident string, method string, pos w.Pos) bool {
	method_scope_id := c.facts().scope_id_of_user_array_method(scope_id, arr_ident, method)
	if method_scope_id == '' {
		return false
	}
	return c.try_emit_method_global(method_scope_id, pos)
}

// try_emit_user_map_method emits a closure of user method `method` on `map_ident` (`<scope>.#[K]V.<m>`), returns `true` if emitted.
fn (c &Compiler) try_emit_user_map_method(scope_id string, map_ident string, method string, pos w.Pos) bool {
	method_scope_id := c.facts().scope_id_of_user_map_method(scope_id, map_ident, method)
	if method_scope_id == '' {
		return false
	}
	return c.try_emit_method_global(method_scope_id, pos)
}

// module_inits_run_code returns `true` if a module global initializer may call a fn (`x :: f()`).
fn (c &Compiler) module_inits_run_code(mfacts &facts.Facts) bool {
	for module_name, m in mfacts.modules {
		for stmt_id in m.code_ast.body {
			if !c.stmt_allocates_global(module_name, m.code_ast, stmt_id) || c.decl_value_is_fn(m.code_ast, stmt_id) {
				continue
			}
			stmt :: m.code_ast.stmt(stmt_id)
			if stmt.kind == .decl && !ast.is_simple_init_expr(m.code_ast, stmt.data.decl.value) {
				return true
			}
		}
	}
	return false
}

// is_global_fn_decl returns `true` if program statement `stmt_id` declare a global fn or method.
fn (c &Compiler) is_global_fn_decl(code_ast &ast.Ast, stmt_id ast.StmtId) bool {
	return c.stmt_allocates_global('', code_ast, stmt_id) && c.decl_value_is_fn(code_ast, stmt_id)
}

// append_fn_def_code appends the code from `start` to the end to `defs` (fn without captures).
fn (c &Compiler) append_fn_def_code(defs &[]u8, start u32) {
	code :: c.fun.chunk.code
	i := start
	for i < u32(code.len) {
		op := bytecode.OpCode(code[i])
		size :: u32(bytecode.instruction_size(op))
		if op == .closure {
			if code[i + size - 1] != 0 {
				return
			}
		} else if op != .set_global && op != .pop {
			return
		}
		i += size
	}
	for j := int(start); j < code.len; j++ {
		defs << code[j]
	}
}

fn (c &Compiler) stmt_allocates_global(module_name string, code_ast &ast.Ast, stmt_id ast.StmtId) bool {
	stmt :: code_ast.stmt(stmt_id)
	if stmt.kind != .decl {
		return false
	}
	if stmt.data.decl.foreign_lib != '' {
		return false
	}
	value := code_ast.expr(stmt.data.decl.value)
	if value.kind == .fn_expr {
		if code_ast.fn_data(value).foreign_lib != '' {
			return false
		}
		if module_name == '' {
			return true
		}
		if c.config.mode == .comptime {
			return true
		}
		if module_name != w.c_builtin_ident {
			scope_id := ast.fn_scope_id(c.types_reg(), code_ast.fn_data(value))
			if code_ast.fn_data(value).is_method {
				return c.facts().is_module_key(module_name) || c.facts().access_table.is_method_needed(scope_id)
			}
			return c.facts().solver.in_cycle(scope_id)
		}
		return false
	}
	return true
}

// preregister_fn_slot preregisters global slot for the fn or method decl `stmt_id`.
fn (c &Compiler) preregister_fn_slot(code_ast &ast.Ast, stmt_id ast.StmtId, slot int) {
	decl :: code_ast.stmt(stmt_id)
	value := code_ast.expr(decl.data.decl.value)
	if value.kind == .fn_expr {
		// NOTE: methods and module fns are keyed by full scope id to allow fn, methods in program/module scopes to coexist
		ident := if code_ast.fn_data(value).is_method || code_ast.kind == .module {
			ast.fn_scope_id(c.types_reg(), code_ast.fn_data(value))
		} else {
			decl.data.decl.ident
		}
		c.declare_global_at(ident, slot)
	}
}

// declare_global_at deslares a global symbol for `ident` at `slot`.
// declare_global_at can be (/ is) used to forward declare idents.
fn (c &Compiler) declare_global_at(ident string, slot int) {
	c.symbols[ident] = Symbol{
		ident:    ident
		scope:    .global
		is_const: true
		index:    slot
	}
}

// decl_kept returns `true` if `stmt_id` of `module_name` is compiled.
fn (c &Compiler) decl_kept(module_name string, stmt_id ast.StmtId) bool {
	f :: c.config.compile_filter
	if f == nil {
		return true
	}
	if module_name !in f.decls {
		return false
	}
	kept := f.decls[module_name]
	return int(stmt_id) < kept.len && kept[stmt_id]
}

fn (c &Compiler) decl_value_is_fn(code_ast &ast.Ast, stmt_id ast.StmtId) bool {
	stmt :: code_ast.stmt(stmt_id)
	if stmt.kind == .decl {
		return code_ast.expr(stmt.data.decl.value).kind == .fn_expr
	}
	return false
}

@[params]
struct ModuleCompilePass {
	fns   bool
	inits ModuleInits
}

enum ModuleInits {
	all
	simple
	code
}

// TODO: I am still unsure if this approach is feasible in terms of complexity and speed long-term.
fn (c &Compiler) compile_module_decls(module_name string, module_ast &ast.Ast, pass ModuleCompilePass) {
	saved_ast :: c.ast
	c.ast = module_ast
	for stmt_id in module_ast.body {
		stmt := module_ast.stmt(stmt_id)
		allocates :: c.stmt_allocates_global(module_name, module_ast, stmt_id)
		if pass.fns {
			if allocates && c.decl_value_is_fn(module_ast, stmt_id) {
				if c.decl_kept(module_name, stmt_id) {
					c.stmt(stmt_id)
				} else {
					c.num_defs++
				}
			}
		} else {
			if allocates && !c.decl_value_is_fn(module_ast, stmt_id) {
				if pass.inits != .all && stmt.kind == .decl {
					simple :: ast.is_simple_init_expr(module_ast, stmt.data.decl.value)
					if simple != (pass.inits == .simple) {
						continue
					}
				}
				c.stmt(stmt_id)
			} else if pass.inits != .code && (stmt.kind == .struct_decl || stmt.kind == .enum_decl) {
				c.stmt(stmt_id)
			} else if pass.inits != .simple && ast.is_module_init_stmt(module_ast, stmt_id) {
				// desugared global initializer (`tab :: [1, 2]` -> `__new_array` + `__push` calls)
				c.stmt(stmt_id)
			}
		}
	}
	c.ast = saved_ast
}

pub fn (c &Compiler) emit_op(op_code bytecode.OpCode) int {
	if op_code == .get_context || op_code == .context_push || op_code == .context_pop {
		c.fun.uses_context = true
	}
	c.i_prev_op = c.i_last_op
	c.i_last_op = c.fun.chunk.write_op(op_code)
	return c.i_last_op
}

pub fn (c &Compiler) emit_byte(b u8) int {
	return c.fun.chunk.write(b)
}

pub fn (c &Compiler) emit_op_byte(op_code bytecode.OpCode, b1 u8) int {
	code_index :: c.emit_op(op_code)
	c.fun.chunk.write(b1)
	return code_index
}

pub c_max_globals :: 65535

pub fn (c &Compiler) emit_get_global(slot int, pos w.Pos) int {
	if slot < 0 || slot > c_max_globals {
		// OPTIMIZE: hide behind a flag?
		panic('(${@code.file}:${@code.line}) too many globals: slot ${slot} exceeds the get_global u16 limit (${c_max_globals}) at ${pos.line}:${pos.col}')
	}
	return c.emit_op_short(.get_global, u16(slot))
}

pub fn (c &Compiler) emit_set_global(slot int, pos w.Pos) int {
	if slot < 0 || slot > c_max_globals {
		// OPTIMIZE: hide behind a flag?
		panic('(${@code.file}:${@code.line}) too many globals: slot ${slot} exceeds the set_global u16 limit (${c_max_globals}) at ${pos.line}:${pos.col}')
	}
	return c.emit_op_short(.set_global, u16(slot))
}

pub fn (c &Compiler) emit_short(b u16) int {
	return c.fun.chunk.write_u16(b)
}

pub fn (c &Compiler) emit_op_short(op_code bytecode.OpCode, b u16) int {
	if op_code == .get_global && c.config.compile_filter != nil && int(b) in c.config.compile_filter.skipped {
		c.config.compile_filter.missed = true
	}
	code_index :: c.emit_op(op_code)
	c.fun.chunk.write_u16(b)
	return code_index
}

pub fn (c &Compiler) emit_u32(b u32) int {
	return c.fun.chunk.write_u32(b)
}

pub fn (c &Compiler) emit_op_u32(op_code bytecode.OpCode, b u32) int {
	code_index :: c.emit_op(op_code)
	c.fun.chunk.write_u32(b)
	return code_index
}

pub fn (c &Compiler) emit_constant(raw $T) {
	value := c.memory().make_value(raw)
	index := c.fun.chunk.add_constant(value)
	assert index >= 0 && u32(index) <= max_u32
	c.emit_op_u32(.constant, u32(index))
}

pub fn (c &Compiler) emit_call_ffi(ffi_fn bytecode.FFISymbol, arg_count int) {
	assert ffi_fn.is_fn(c.types_reg()), '(${@code.file}:${@code.line}) emit_call_ffi: ${ffi_fn.name} is not a function'
	c.emit_ffi_call_op(.call_ffi, ffi_fn, arg_count)
}

// emit_call_c_ptr emits a call of the C fn pointer below the `arg_count` arguments on the stack, `fn_type` is its
// `@[c_abi]` fn type.
fn (c &Compiler) emit_call_c_ptr(fn_type types.TypeId, arg_count int) {
	c.emit_ffi_call_op(.call_c_ptr, bytecode.FFISymbol{name: 'C fn pointer', type: fn_type}, arg_count)
}

fn (c &Compiler) emit_ffi_call_op(op_code bytecode.OpCode, ffi_fn bytecode.FFISymbol, arg_count int) {
	ts := c.types_reg()
	fn_index := c.fun.chunk.add_constant(c.memory().code_object_value(.ffi_symbol, ffi_fn))
	assert fn_index >= 0 && u32(fn_index) <= max_u32

	dest_slot := u32(bytecode.c_no_frame_slot)
	rt := ts.get(ffi_fn.type).data.fnt.return_type
	if rt != types.c_tid_nothing {
		ret_tid := c.rt_type_id(rt, w.c_global_ident)
		if ret_tid != u16(bytecode.c_rt_none) && c.is_aggregate_type(ret_tid) {
			dest_slot = c.add_frame_slot(ret_tid, u16(bytecode.c_rt_none))
		}
	}
	c.emit_op_u32(op_code, u32(fn_index))
	c.emit_byte(u8(arg_count))
	c.emit_u32(dest_slot)
}

// NOTE: W's VM support the `spwan`/`thread` syntax but executes synchronously
pub fn (c &Compiler) emit_spawn(thread_type types.TypeId, scope_id string, arg_count int) {
	type_id := c.rt_type_id(thread_type, scope_id)
	if type_id == u16(bytecode.c_rt_none) {
		c.error('(${@code.file}:${@code.line}) could not describe the `thread` type "${c.types_reg().ident(thread_type)}" at runtime'@error)
		return
	}
	c.emit_op_short(.spawn, type_id)
	c.emit_byte(u8(arg_count))
}

pub fn (c &Compiler) emit_ffi_var(op_code bytecode.OpCode, ffi_sym bytecode.FFISymbol) {
	assert op_code == .read_ffi_var || op_code == .write_ffi_var
	assert !ffi_sym.is_fn(c.types_reg()), '(${@code.file}:${@code.line}) emit_ffi_var: ${ffi_sym.name} is not a constant or variable'
	const_idx := c.fun.chunk.add_constant(c.memory().code_object_value(.ffi_symbol, ffi_sym))
	assert const_idx >= 0 && u32(const_idx) <= max_u32
	c.emit_op_u32(op_code, u32(const_idx))
}

pub fn (c &Compiler) emit_closure(fun bytecode.Fn, amount_free_vars int) {
	value := c.memory().code_object_value(.fn, fun)
	fn_index := c.fun.chunk.add_constant(value)
	assert fn_index >= 0 && u32(fn_index) <= max_u32
	c.emit_op_u32(.closure, u32(fn_index))
	c.emit_byte(u8(amount_free_vars))
}

pub fn (c &Compiler) is_last_op(op_code bytecode.OpCode) bool {
	if c.i_last_op < 0 || c.i_last_op >= c.fun.chunk.code.len {
		return false
	}
	return c.fun.chunk.code[c.i_last_op] == u8(op_code)
}

pub fn (c &Compiler) get_last_op() bytecode.OpCode {
	if c.i_last_op < 0 || c.i_last_op >= c.fun.chunk.code.len {
		return .code_end
	}
	return bytecode.OpCode(c.fun.chunk.code[c.i_last_op])
}

pub fn (c &Compiler) remove_last_op() {
	code_index := c.i_last_op
	op_code := bytecode.OpCode(c.fun.chunk.code[code_index])
	// eprintln('removing "${op_code}"')
	op_operands := bytecode.instruction_operands(op_code)
	if code_index + 1 + op_operands >= c.fun.chunk.code.len {
		for c.fun.chunk.code.len > code_index {
			_ = c.fun.chunk.code.pop()
		}
		return
	}
	c.fun.chunk.code.delete_many(code_index, 1 + op_operands)
}

pub fn (c &Compiler) emit_jump(op_code bytecode.OpCode) int {
	assert op_code == .jump || op_code == .jump_if_false || op_code == .jump_if_true || op_code == .jump_if_no_opt_res || op_code == .loop_end || op_code == .code_end
	ci :: c.emit_op_u32(op_code, max_u32) // 32bit address placeholder for jumping
	// eprintln('emitting jump .${op_code} at index ${ci}')
	return ci // code index where op_code was inserted
}

pub fn (c &Compiler) patch_jump(jump_code_index int, jump_address u32) {
	// eprintln('patching jump at index ${jump_code_index}/${c.fun.chunk.code.len}...')
	op_code :: bytecode.OpCode(c.fun.chunk.code[jump_code_index])
	assert op_code == .jump || op_code == .jump_if_false || op_code == .jump_if_true || op_code == .jump_if_no_opt_res // , c.config.source
	// eprintln('patching jump .${op_code} at index ${jump_code_index}')

	offset :: jump_code_index + 1
	c.fun.chunk.code[offset] = u8((jump_address >> 24) & 0xff)
	c.fun.chunk.code[offset + 1] = u8((jump_address >> 16) & 0xff)
	c.fun.chunk.code[offset + 2] = u8((jump_address >> 8) & 0xff)
	c.fun.chunk.code[offset + 3] = u8(jump_address & 0xff)
}

@[inline]
pub fn (c &Compiler) code_end() u32 {
	return u32(c.fun.chunk.code.len)
}

// patch_jumps_to writes `target_pos` into every jump placeholder in `list[from_index..]` and trims `list` back to `from_index`.
// This is useful for `continues` and `exits` in nested and/or sub-sequent loops.
pub fn (c &Compiler) patch_jumps_to(list &[]int, from_index int, target_pos u32) {
	for i in from_index..list.len {
		c.patch_jump(list[i], target_pos)
	}
	for list.len > from_index {
		_ = list.pop()
	}
}

pub fn (c &Compiler) patch_ends(op_end bytecode.OpCode, from u32) {
	assert op_end == .code_end || op_end == .loop_end
	// Find any placeholder instructions (which will be .code_end in the bytecode) and replace them with real jumps to *current* position.
	i := from
	code_end := c.code_end()
	for i < code_end {
		op_code := bytecode.OpCode(c.fun.chunk.code[i])
		op_size :: u32(bytecode.instruction_size(op_code))
		if op_code == op_end {
			c.fun.chunk.code[i] = u8(bytecode.OpCode.jump)
			c.patch_jump(int(i), code_end)
		} else {
			// Next instruction and it's operands
			i += op_size
		}
	}
}

pub fn (c &Compiler) emit_loop(loop_start u32) int {
	ci :: c.emit_op_u32(.loop, loop_start)
	return ci // code index where '.loop' was inserted
}

pub fn make_compiler(config CompilerConfig) Compiler {
	assert config.memory != nil, 'CompilerConfig.memory is required'
	al := config.allocator
	c := Compiler{
		config:       config
		errors:       []w.WError{@allocator: al}
		symbols:      #[string]Symbol{@allocator: al}
		free_symbols: []Symbol{@allocator: al}
		frame_slots:  []bytecode.DataSlot{@allocator: al}
		param_copies: []bytecode.ParamCopy{@allocator: al}
		ref_params:   #[u16]u16{@allocator: al}
		addr_taken:   #[string]bool{@allocator: al}
		exits:        []int{cap: 20, @allocator: al}
		continues:    []int{cap: 20, @allocator: al}
		label_jumps:  []LabelJump{@allocator: al}
	}
	c.fun.chunk = bytecode.new_chunk(al)
	if config.facts != nil {
		c.infer = infer.make_infer(config.facts, config.types_reg)
		memory := config.memory
		if memory.rt_types.resolve_ctx != &void(config.facts) {
			if memory.rt_types.resolve_ctx == nil {
				memory.rt_types.layout.foreign.free()
			}
			memory.rt_types.resolve_ctx = config.facts
			memory.rt_types.resolve = rt_resolve_type_ref
			memory.rt_types.layout = config.facts.data_layout()
			array_tid := config.facts.builtin_type_of(w.c_builtin_array_ident) or { 0 }
			map_tid := config.facts.builtin_type_of(w.c_builtin_map_ident) or { 0 }
			memory.rt_types.set_builtin_types(array_tid, map_tid)
		}
	}
	return c
}

pub fn (c &Compiler) shutdown() {
	c.symbols.free()
	c.free_symbols.free()
	c.exits.free()
	c.continues.free()
	c.label_jumps.free()
	c.frame_slots.free()
	c.param_copies.free()
	c.ref_params.free()
	c.addr_taken.free()
	c.errors.free()
}

// pub fn (c &Compiler) last_error() w.WError {
// 	return c.errors[c.errors.len - 1]
// }

pub fn (c &Compiler) make_declare_help_details() w.Details {
	details := w.Details{
		text: 'Use `::` (const) or `:=` (mutable) to declare a variable. For example `my_var := 5` or `my_const :: 5`\nUse `struct St {}` to declare a struct\nUse `fn f() {}` or `f :: fn() {}` to declare a function'
	}
	if !c.facts().code.has_fn_main {
		details = w.Details{
			text: '${details.text}.\nWhen no ${w.c_main_fn_ident} is provided, declaration order of types matter and must be known at compile time'@error
		}
	}
	return details
}

pub fn (c &Compiler) error_stmt(msg string, error_config w.WErrorConfig) {
	c.error(msg, error_config)
}

pub fn (c &Compiler) error_expr(msg string, error_config w.WErrorConfig) {
	c.error(msg, error_config)
}

pub fn (c &Compiler) error(msg string, error_config w.WErrorConfig) {
	c.errors << w.make_error(.bytecode_compiler, msg, error_config)

	// TODO: make logic for syncronization of parser state somehow:
	// https://craftinginterpreters.com/parsing-expressions.html#synchronizing-a-recursive-descent-parser
}

@[inline]
fn (c &Compiler) types_reg() &types.Types {
	return c.config.types_reg
}

pub fn (c &Compiler) compile_stmt(id ast.StmtId) ! {
	c.fun.chunk.init()
	c.stmt(id)
	c.compile_end()
}

fn (c &Compiler) compile_end() {
	if !c.is_last_op(.return_value) && !c.is_last_op(.return) {
		c.emit_op(.return) // NOTE: makes sure functions *always* have a return as their last instruction
	}
	c.patch_ends(.code_end, 0)

	c.exits.clear()
	c.continues.clear()
}

fn (c &Compiler) find_type(ident string, scope_id string) types.TypeId {
	r := c.facts().find_object(ident, scope_id)
	if !r.found() {
		return -1
	}
	obj :: c.facts().object_at(r.si, r.oi)
	if obj.kind == .var_obj || obj.tid <= 0 {
		return -1
	}
	return obj.tid
}

pub struct ShadowVarRetRes {
	symbol   Symbol
	prev     Symbol
	has_prev bool
}

$load './compiler_stmt.w'
$load './compiler_types.w'
$load './compiler_expr.w'
