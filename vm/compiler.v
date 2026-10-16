// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import w
import w.ast
import w.facts { Facts, ScopeKey }
import w.infer { Infer }
import w.types
import w.bytecode as bc

// $if time_compile_ast ? || time_all ? {
// 	import time
// }

const c_local_stack_max = $d('local_stack', 256)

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
pub const max_u16 = u16(65535)
pub const max_u32 = u32(4294967295)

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
pub:
	wtrace           w.Trace
	input            w.Input
	facts            &Facts  = unsafe { nil }
	memory           &Memory = unsafe { nil } // NOTE: required chunk constants are allocated in this and shared with the VM that runs the chunks. It unfortunately binds compiler, byte code and VM tightly :(
	enable_backtrace bool
	mode             CompilerMode
	compile_filter   &CompileFilter = unsafe { nil }
}

@[heap]
pub struct CompileFilter {
pub mut:
	decls   map[string]map[u32]bool // module alias -> fn decl stmt ids
	skipped map[int]bool
	missed  bool
}

pub struct Compiler {
pub:
	config CompilerConfig
pub mut:
	ast    &ast.AST = unsafe { nil }
	infer  Infer
	errors []w.WError
mut:
	enclosing       &Compiler = unsafe { nil }
	is_top_level_fn bool
	fun             bc.Fn
	fun_type        bc.FnType

	cur_return_type     ?types.Type // return type of currently compiled function/method
	cur_callee_receiver ast.ExprId = ast.c_nothing // currently compiled receiver (`args[0]` injection)
	//
	i_last_op int
	i_prev_op int
	//
	symbols          map[string]Symbol
	num_defs         int
	max_num_locals   int
	addr_of_num_defs int
	init_temp_slot   int // global slot for module global init temps (0 == none)
	free_symbols     []Symbol
	// frame layout of the function being compiled
	data_size      u32 // bytes of frame data this function needs
	param_copies   []bc.ParamCopy
	ref_params     map[u16]u16 // local slot of `array`/`map` param
	context_offset u32
	// addr_taken holds every ident (`$<ident>`) the program takes addresses of
	addr_taken map[string]bool
	//
	exits     []int = []int{cap: 20} // TODO: this can be optimized by using a fixed size and a length int
	continues []int = []int{cap: 20} // TODO: this can be optimized by using a fixed size and a length int
	// `break <label>` / `continue <label>` jumps (should be patched)
	label_breaks    map[string][]int
	label_continues map[string][]int
	cur_line        int
	cur_source      w.InputId
}

pub fn (mut c Compiler) init(fn_type bc.FnType) {
	// NOTE: already done via V's implicit zero fields
	// c.fun = NULL;
	c.fun_type = fn_type
}

pub fn (mut c Compiler) facts() &Facts {
	assert c.config.facts != unsafe { nil }
	return c.config.facts
}

@[inline]
pub fn (c &Compiler) memory() &Memory {
	return c.config.memory
}

// compile compiles the AST/ExprId/StmtId `node` into it's VM chunk representation. Call `c.chunk/0` to get the compiled `Chunk`.
pub fn (mut c Compiler) compile(node ast.Node) ! {
	// $if time_compile_ast ? || time_all ? {
	// 	wrap_type := match node {
	// 		ast.Stmt {
	// 			node.type_name()
	// 		}
	// 		ast.Expr {
	// 			node.type_name()
	// 		}
	// 		ast.AST {
	// 			''
	// 		}
	// 	}.all_after_last('.')
	//
	// 	mut sw := time.new_stopwatch()
	// 	defer(fn) { eprintln('> compiler (${ptr_str(c)}) compiled ${node.type_name()}(${wrap_type})  in ${sw.elapsed().debug().all_after('ion: ')}') }
	// }
	$if trace_compiler ? {
		eprintln('${c.config.wtrace.indent('>')} (${ptr_str(c)}) ${@FN} "${node.type_name()}"')
		defer(fn) { eprintln('${c.config.wtrace.indent('<')} (${ptr_str(c)}) ${@FN} "${node.type_name()}"') }
	}

	c.fun.chunk.init()

	// Compile complete AST node to *this* compiler's function chunk
	match node {
		ast.StmtId {
			c.stmt(node)
		}
		ast.ExprId {
			c.expr(node)
		}
		ast.AST {
			c.ast = &node
			c.scan_addr_taken()
			if c.facts().code.has_context {
				c.context_offset = c.alloc_frame_data_for(c.context_type_id())
			}
			mut mfacts := c.facts()
			// TODO: Urgh. All this is a bit yuk-sauce. We are doing fortune telling. Declare, then define kind of stuff.
			mut slot := c.num_defs
			for module_name, module_ast in mfacts.modules {
				for stmt_id in module_ast.body {
					if c.stmt_allocates_global(module_name, &module_ast, stmt_id)
						&& !c.decl_value_is_fn(&module_ast, stmt_id) {
						slot++
					}
				}
			}
			for module_name, module_ast in mfacts.modules {
				for stmt_id in module_ast.body {
					if c.stmt_allocates_global(module_name, &module_ast, stmt_id)
						&& c.decl_value_is_fn(&module_ast, stmt_id) {
						c.preregister_fn_slot(&module_ast, stmt_id, slot)
						if !c.decl_kept(module_name, stmt_id) {
							mut filter := c.config.compile_filter
							filter.skipped[slot] = true
						}
						slot++
					}
				}
			}
			for stmt_id in node.body {
				if c.stmt_allocates_global('', &node, stmt_id) {
					c.preregister_fn_slot(&node, stmt_id, slot)
					slot++
				}
			}
			// Compile module top-level declarations in 2 steps, then the program:
			//  1 non-function globals and types first
			//  2 function/method bodies
			//  3 program body.
			if !c.module_inits_run_code(mfacts) {
				for module_name, module_ast in mfacts.modules {
					c.compile_module_decls(module_name, &module_ast, fns: false)
				}
				for module_name, module_ast in mfacts.modules {
					c.compile_module_decls(module_name, &module_ast, fns: true)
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
				for module_name, module_ast in mfacts.modules {
					c.compile_module_decls(module_name, &module_ast, inits: .simple)
				}
				for module_name, module_ast in mfacts.modules {
					c.compile_module_decls(module_name, &module_ast, inits: .code)
				}
				c.init_temp_slot = 0
				to_program := c.emit_jump(.jump)
				c.patch_jump(to_fns, c.code_end())
				for module_name, module_ast in mfacts.modules {
					c.compile_module_decls(module_name, &module_ast, fns: true)
				}
				to_program_fns := c.emit_jump(.jump)
				c.patch_jump(to_program, c.code_end())

				mut program_fn_defs := []u8{}
				for stmt_id in node.body {
					start := c.code_end()
					c.stmt(stmt_id)
					if c.is_global_fn_decl(&node, stmt_id) {
						c.append_fn_def_code(mut program_fn_defs, start)
					}
				}
				if !c.is_last_op(.return_value) && !c.is_last_op(.return) {
					c.emit_op(.return)
				}
				c.patch_jump(to_program_fns, c.code_end())
				for b in program_fn_defs {
					c.emit_byte(b)
				}
				to_inits := c.emit_jump(.jump)
				c.patch_jump(to_inits, inits_start)
			}
		}
	}

	if !c.is_last_op(.return_value) && !c.is_last_op(.return) {
		c.emit_op(.return) // NOTE: makes sure functions *always* have a return as their last instruction
	}
	c.patch_ends(.code_end, 0)

	c.exits.clear()
	c.continues.clear()
}

pub fn (c &Compiler) chunk() bc.Chunk {
	return c.fun.chunk
}

// uses_context returns `true` if the compiled function reads or writes `context`.
pub fn (c &Compiler) uses_context() bool {
	return c.fun.uses_context
}

pub fn (c &Compiler) symbols() map[string]Symbol {
	return c.symbols
}

pub struct Symbol {
	ident    string
	scope    Scope
	config   VarConfig
	index    int
	is_const bool
mut:
	in_data     bool
	data_offset u32
	type_id     u16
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
const c_non_value_scopes = [Scope.member, .struct, .enum, .union, .alias]!

@[params]
pub struct VarConfig {
pub:
	scope    ?Scope
	is_const bool
}

pub fn (mut c Compiler) load_symbol(symbol Symbol) {
	$if trace_compiler ? || trace_compiler_var ? {
		eprintln('${c.config.wtrace.indent('>')} (${ptr_str(c)}) ${@FN} "${symbol.ident}" @${symbol.index} (${symbol.scope})')
		defer(fn) { eprintln('${c.config.wtrace.indent('<')} (${ptr_str(c)}) ${@FN} "${symbol.ident}" @${symbol.index} (${symbol.scope})') }
	}
	if symbol.scope == .free {
		assert symbol.index >= 0 && symbol.index <= 255, 'invalid free symbol.index ${symbol.index}'
	} else if symbol.scope !in [Scope.function, .member, .struct, .union, .enum, .alias]! {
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
			panic('(${@FILE_LINE}) load_symbol called with unexpected scope ${symbol.scope} for "${symbol.ident}"')
		}
	}
}

// call_returns_option_result returns `true` when `expr` is a call whose callee is a function declared with a
// return type that is either of:
//  * option (`?T`)
//  * result (`!T`)
fn (mut c Compiler) call_returns_option_result(expr ast.Expr) bool {
	if expr !is ast.CallExpr {
		return false
	}
	call := expr as ast.CallExpr
	callee := c.ast.expr(call.callee)
	if callee !is ast.IdentExpr || call.scope_id == '' {
		return false
	}
	ident := (callee as ast.IdentExpr).value
	key := ScopeKey.from_id(call.scope_id)
	type_opt, _ := c.facts().find_type(ident, key, var_refs: false)
	t := type_opt or { return false }
	resolved := c.facts().resolve_type(t, key, ptr: false)
	if resolved !is types.FnType {
		return false
	}
	rt := (resolved as types.FnType).return_type.get() or { return false }
	return rt is types.OptionType || rt is types.ResultType
}

pub fn (c &Compiler) get_peak_symbol_definitions() int {
	// Use peak locals + 1 (+1 = the function symbol) to ensure
	// enough stack slots are pre-allocated even when block scopes reuse local indices.
	return c.max_num_locals + 1
}

// delete_anon_local_symbols deletes local symbols created inside anonymous block scopes.
// See: `tests/common/block_scopes_x3_in_fn_script_test.w` for a test that otherwise fails.
fn (mut c Compiler) delete_anon_local_symbols(index_limit int) {
	// NOTE: deleting entries while iterating the map can result in reads of freed (key) memory with `-gc none`.
	// NOTE: ... also mass `map.delete` can trigger map compaction (frees internal `all_deleted`, vlib `zeros_to_end`),
	// so later `map.free` becomes double free with `-gc none` it seems. Joys of hidden memory management in V...
	mut n := 0
	for _, sym in c.symbols {
		if sym.scope == .local && sym.index >= index_limit {
			n++
		}
	}
	if n == 0 {
		return
	}
	mut kept := map[string]Symbol{}
	for key, sym in c.symbols {
		if sym.scope == .local && sym.index >= index_limit {
			continue
		}
		kept[key] = sym
	}
	unsafe { c.symbols.free() }
	c.symbols = kept.move()
}

// reserve_addr_of_local reserves local `slot` for a `&ident`
fn (mut c Compiler) reserve_addr_of_local(slot int) {
	if slot >= c.addr_of_num_defs {
		c.addr_of_num_defs = slot + 1
	}
}

// restore_num_defs frees any local slots a scope used *except* for any in `reserve_addr_of_local`.
fn (mut c Compiler) restore_num_defs(prev_num_defs int) {
	c.num_defs = if c.addr_of_num_defs > prev_num_defs { c.addr_of_num_defs } else { prev_num_defs }
}

pub fn (mut c Compiler) define_var(ident string, var_config VarConfig) Symbol {
	$if trace_compiler ? || trace_compiler_var ? {
		eprintln('${c.config.wtrace.indent('>')} (${ptr_str(c)}) ${@FN} "${ident}"')
	}

	mut scope := if c.enclosing == unsafe { nil } { Scope.global } else { Scope.local }

	// TODO: make a way more efficient symbol table

	if force_scope := var_config.scope {
		// eprintln('forcing scope "${force_scope}" from config on "${ident}"')
		scope = force_scope
	}

	// NOTE: functions and members is only used in the compiler so this is to prevent "<NIL>-holes" in the VM `globals`.
	var_index := match scope {
		.function { -1 }
		.struct { -2 }
		.member { -3 }
		.enum { -4 }
		.union { -5 }
		.alias { -6 }
		else { c.num_defs }
	}
	// eprintln('compiler (${ptr_str(c)}) symbol.index: ${var_index} ident: "${ident}" scope: "${scope}"')
	symbol := Symbol{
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
	$if trace_compiler ? || trace_compiler_var ? {
		eprintln('${c.config.wtrace.indent('<')} (${ptr_str(c)}) ${@FN} "${ident}" index: ${symbol.index} (${symbol.scope})')
	}
	return symbol
}

pub fn (mut c Compiler) undefine_var(ident string) {
	c.symbols.delete(ident)
}

// shadow_var define `ident` and returns the symbol it shadows, or `none`.
pub fn (mut c Compiler) shadow_var(ident string) (Symbol, ?Symbol) {
	mut prev := ?Symbol(none)
	if ident in c.symbols {
		prev = c.symbols[ident]
	}
	return c.define_var(ident), prev
}

// unshadow_var undefine `prev` shadowed symbol `ident`, or undefine `ident` for `none`.
pub fn (mut c Compiler) unshadow_var(ident string, prev ?Symbol) {
	if p := prev {
		c.symbols[ident] = p
		return
	}
	c.symbols.delete(ident)
}

fn (mut c Compiler) addr_of_native_wtype(ident string, scope_id string) w.Type {
	key := ScopeKey.from_id(scope_id)
	var_opt, _ := c.facts().find_var(ident, key)
	if v := var_opt {
		// NOTE: here we use `ptr: false` so vars that are *themselves* references (`&int`) works
		resolved := c.facts().resolve_type(v.type, key, ptr: false, alias: true)
		if wt := resolved.native_scalar_wtype() {
			return wt
		}
	}
	return w.Type.unknown
}

@[params]
pub struct ResolveVarConfig {
pub:
	globals_only bool
}

pub fn (mut c Compiler) resolve_var(ident string, config ResolveVarConfig) !Symbol {
	$if trace_compiler ? || trace_compiler_var ? {
		eprintln('${c.config.wtrace.indent('>')} (${ptr_str(c)}) ${@FN} "${ident}"')
	}

	if sym := c.symbols[ident] {
		matches := if config.globals_only {
			sym.scope == .global
		} else {
			sym.scope !in c_non_value_scopes
		}
		if matches {
			$if trace_compiler ? || trace_compiler_var ? {
				eprintln('${c.config.wtrace.indent('<')} (${ptr_str(c)}) ${@FN} "${sym.ident}" @${sym.index} (${sym.scope})')
			}
			return sym
		}
	}
	if c.enclosing != unsafe { nil } {
		mut symbol := c.enclosing.resolve_var(ident, config)!
		if symbol.scope !in [.local, .free]! {
			$if trace_compiler ? {
				eprintln('${c.config.wtrace.indent('<')} (${ptr_str(c)}) ${@FN} from enclosing "${symbol.ident}" @${symbol.index} (${symbol.scope})')
			}
			return symbol
		}

		// "free" symbol
		c.free_symbols << symbol
		$if trace_compiler ? || trace_compiler_var ? {
			eprintln('${c.config.wtrace.indent('+')} (${ptr_str(c)}) ${@FN} freeing "${symbol.ident}" @${symbol.index} (${symbol.scope})')
		}
		c.symbols[ident] = Symbol{
			...symbol
			index:   c.free_symbols.len - 1
			scope:   .free
			in_data: false // closures captures values outside the frame data
		}
		symbol = c.symbols[ident]
		$if trace_compiler ? || trace_compiler_var ? {
			eprintln('${c.config.wtrace.indent('<')} (${ptr_str(c)}) ${@FN} freed as "${symbol.ident}" @${symbol.index} (${symbol.scope})')
		}
		return symbol
	}
	return error('(${@FILE_LINE}) ${@FN} failed to resolve identifier "${ident}"')
}

// emit_method_global emits a closure of method `method_scope_id`.
pub fn (mut c Compiler) emit_method_global(method_scope_id string, pos w.Pos) {
	if !c.try_emit_method_global(method_scope_id, pos) {
		c.error('(${@FILE_LINE}) no global slot for method "${method_scope_id}"', pos: pos)
	}
}

// resolve_module_var resolves `ident` while compiling a *module* type AST.
fn (mut c Compiler) resolve_module_var(ident string) !Symbol {
	if c.ast != unsafe { nil } && c.ast.type == .module {
		if sym := c.resolve_var(ident) {
			if sym.scope != .global {
				return sym
			}
		}
		if scoped := c.resolve_var('${c.ast.scope_id}.${ident}', globals_only: true) {
			return scoped
		}
	}
	return c.resolve_var(ident)!
}

// try_emit_method_global emits a closure of method `method_scope_id`, returns `true` if emitted.
pub fn (mut c Compiler) try_emit_method_global(method_scope_id string, pos w.Pos) bool {
	symbol := c.resolve_var(method_scope_id, globals_only: true) or { return false }
	c.emit_get_global(symbol.index, pos)
	return true
}

// try_emit_user_array_method emits a closure of *user method* `method` on `arr_ident` (`<scope>.[]Type.<m>`), returns `true` if emitted.
fn (mut c Compiler) try_emit_user_array_method(key ScopeKey, arr_ident string, method string, pos w.Pos) bool {
	method_scope_id := c.facts().scope_id_of_user_array_method(key, arr_ident, method) or {
		return false
	}
	return c.try_emit_method_global(method_scope_id, pos)
}

// try_emit_user_map_method emits a closure of user method `method` on `map_ident` (`<scope>.#[K]V.<m>`), returns `true` if emitted.
fn (mut c Compiler) try_emit_user_map_method(key ScopeKey, map_ident string, method string, pos w.Pos) bool {
	method_scope_id := c.facts().scope_id_of_user_map_method(key, map_ident, method) or {
		return false
	}
	return c.try_emit_method_global(method_scope_id, pos)
}

// module_inits_run_code returns `true` if a module global initializer may call a fn (`x :: f()`).
fn (mut c Compiler) module_inits_run_code(mfacts &Facts) bool {
	for module_name, module_ast in mfacts.modules {
		for stmt_id in module_ast.body {
			if !c.stmt_allocates_global(module_name, &module_ast, stmt_id)
				|| c.decl_value_is_fn(&module_ast, stmt_id) {
				continue
			}
			stmt := module_ast.stmt(stmt_id)
			if stmt is ast.DeclStmt && !ast.is_simple_init_expr(&module_ast, stmt.value) {
				return true
			}
		}
	}
	return false
}

// is_global_fn_decl returns `true` if program statement `stmt_id` declare a global fn or method.
fn (mut c Compiler) is_global_fn_decl(code_ast &ast.AST, stmt_id ast.StmtId) bool {
	return c.stmt_allocates_global('', code_ast, stmt_id) && c.decl_value_is_fn(code_ast, stmt_id)
}

// append_fn_def_code appends the code from `start` to the end to `defs` (fn without captures).
fn (c &Compiler) append_fn_def_code(mut defs []u8, start u32) {
	code := c.fun.chunk.code
	mut i := start
	for i < u32(code.len) {
		op := unsafe { bc.OpCode(code[i]) }
		size := u32(bc.Chunk.instruction_size(op))
		if op == .closure {
			if code[i + size - 1] != 0 {
				return
			}
		} else if op !in [bc.OpCode.set_global, .pop] {
			return
		}
		i += size
	}
	defs << code[start..]
}

fn (mut c Compiler) stmt_allocates_global(module_name string, code_ast &ast.AST, stmt_id ast.StmtId) bool {
	stmt := code_ast.stmt(stmt_id)
	if stmt !is ast.DeclStmt {
		return false
	}
	decl := stmt as ast.DeclStmt
	if decl.foreign.present {
		return false
	}
	value := code_ast.expr(decl.value)
	if value is ast.FnExpr {
		if value.foreign.present {
			return false
		}
		if module_name == '' {
			return true
		}
		if c.config.mode == .comptime {
			return true
		}
		if module_name != w.c_builtin_ident {
			if value.is_method {
				return module_name in c.facts().all_imports
					|| c.facts().access_table.is_method_needed(value.scope_id())
			}
			return c.facts().solver.in_cycle(value.scope_id())
		}
		return false
	}
	return true
}

// preregister_fn_slot preregisters global slot for the fn or method decl `stmt_id`.
fn (mut c Compiler) preregister_fn_slot(code_ast &ast.AST, stmt_id ast.StmtId, slot int) {
	decl := code_ast.stmt(stmt_id) as ast.DeclStmt
	value := code_ast.expr(decl.value)
	if value is ast.FnExpr {
		// NOTE: methods and module fns are keyed by full scope id to allow fn, methods in program/module scopes to coexist
		ident := if value.is_method || code_ast.type == .module {
			value.scope_id()
		} else {
			decl.ident
		}
		c.declare_global_at(ident, slot)
	}
}

// declare_global_at deslares a global symbol for `ident` at `slot`.
// declare_global_at can be (/ is) used to forward declare idents.
fn (mut c Compiler) declare_global_at(ident string, slot int) {
	c.symbols[ident] = Symbol{
		ident:    ident
		scope:    .global
		is_const: true
		index:    slot
	}
}

// decl_kept returns `true` if the module fn decl `stmt_id` of `module_name` is compiled.
fn (c &Compiler) decl_kept(module_name string, stmt_id ast.StmtId) bool {
	if isnil(c.config.compile_filter) {
		return true
	}
	if module_name !in c.config.compile_filter.decls {
		return false
	}
	return u32(stmt_id) in c.config.compile_filter.decls[module_name]
}

fn (c &Compiler) decl_value_is_fn(code_ast &ast.AST, stmt_id ast.StmtId) bool {
	stmt := code_ast.stmt(stmt_id)
	if stmt is ast.DeclStmt {
		return code_ast.expr(stmt.value) is ast.FnExpr
	}
	return false
}

enum ModuleInits {
	all
	simple
	code
}

@[params]
struct ModuleCompilePass {
	fns   bool
	inits ModuleInits
}

// TODO: I am still unsure if this approach is feasible in terms of complexity and speed long-term.
fn (mut c Compiler) compile_module_decls(module_name string, module_ast &ast.AST, pass ModuleCompilePass) {
	$if trace_compiler ? {
		eprintln('${c.config.wtrace.indent('>')} (${ptr_str(c)}) ${@FN} "${module_name}" fns=${pass.fns}')
		defer(fn) { eprintln('${c.config.wtrace.indent('<')} (${ptr_str(c)}) ${@FN} "${module_name}"') }
	}
	saved_ast := c.ast
	c.ast = unsafe { module_ast }
	for stmt_id in module_ast.body {
		stmt := module_ast.stmt(stmt_id)
		allocates := c.stmt_allocates_global(module_name, module_ast, stmt_id)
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
				if pass.inits != .all && stmt is ast.DeclStmt {
					simple := ast.is_simple_init_expr(module_ast, stmt.value)
					if simple != (pass.inits == .simple) {
						continue
					}
				}
				c.stmt(stmt_id)
			} else if pass.inits != .code
				&& (stmt is ast.UnionOrStructDeclStmt || stmt is ast.EnumDeclStmt) {
				c.stmt(stmt_id)
			} else if pass.inits != .simple && ast.is_module_init_stmt(module_ast, stmt_id) {
				// desugared global initializer (`tab :: [1, 2]` -> `__new_array` + `__push` calls)
				c.stmt(stmt_id)
			}
		}
	}
	c.ast = saved_ast
}

pub fn (mut c Compiler) emit_op(op_code bc.OpCode) int {
	if op_code in [bc.OpCode.get_context, .context_push, .context_pop] {
		c.fun.uses_context = true
	}
	c.i_prev_op = c.i_last_op
	c.i_last_op = c.fun.chunk.write_op(op_code)
	return c.i_last_op
}

pub fn (mut c Compiler) emit_byte(b u8) int {
	return c.fun.chunk.write(b)
}

pub fn (mut c Compiler) emit_op_byte(op_code bc.OpCode, b1 u8) int {
	code_index := c.emit_op(op_code)
	c.fun.chunk.write(b1)
	return code_index
}

const c_max_globals = 65535

pub fn (mut c Compiler) emit_get_global(slot int, pos w.Pos) int {
	if slot < 0 || slot > c_max_globals {
		// OPTIMIZE: hide behind a flag?
		panic('(${@FILE_LINE}) too many globals: slot ${slot} exceeds the get_global u16 limit (${c_max_globals}) at ${pos}')
	}
	return c.emit_op_short(.get_global, u16(slot))
}

pub fn (mut c Compiler) emit_set_global(slot int, pos w.Pos) int {
	if slot < 0 || slot > c_max_globals {
		// OPTIMIZE: hide behind a flag?
		panic('(${@FILE_LINE}) too many globals: slot ${slot} exceeds the set_global u16 limit (${c_max_globals}) at ${pos}')
	}
	return c.emit_op_short(.set_global, u16(slot))
}

pub fn (mut c Compiler) emit_short(b u16) int {
	return c.fun.chunk.write_u16(b)
}

pub fn (mut c Compiler) emit_op_short(op_code bc.OpCode, b u16) int {
	if op_code == .get_global && !isnil(c.config.compile_filter)
		&& int(b) in c.config.compile_filter.skipped {
		mut filter := c.config.compile_filter
		filter.missed = true
	}
	code_index := c.emit_op(op_code)
	c.fun.chunk.write_u16(b)
	return code_index
}

pub fn (mut c Compiler) emit_u32(b u32) int {
	return c.fun.chunk.write_u32(b)
}

pub fn (mut c Compiler) emit_op_u32(op_code bc.OpCode, b u32) int {
	code_index := c.emit_op(op_code)
	c.fun.chunk.write_u32(b)
	return code_index
}

pub fn (mut c Compiler) emit_constant[T](raw T) {
	value := c.memory().make_value(raw)
	index := c.fun.chunk.add_constant(value)
	assert index >= 0 && u32(index) <= max_u32
	c.emit_op_u32(.constant, u32(index))
}

pub fn (mut c Compiler) emit_call_ffi(ffi_fn bc.FFISymbol, arg_count int) {
	assert ffi_fn.is_fn(), '(${@FILE_LINE}) emit_call_ffi: ${ffi_fn.name} is not a function'
	fn_index := c.fun.chunk.add_constant(c.memory().code_object_value(.ffi_symbol, ffi_fn))
	assert fn_index >= 0 && u32(fn_index) <= max_u32

	mut dest_offset := u32(0)
	if rt := ffi_fn.fn_type().return_type.get() {
		ret_tid := c.rt_type_id(rt, w.c_global_ident)
		if ret_tid != bc.c_rt_none && c.is_aggregate_type(ret_tid) {
			dest_offset = c.alloc_frame_data_for(ret_tid)
		}
	}
	c.emit_op_u32(.call_ffi, u32(fn_index))
	c.emit_byte(u8(arg_count))
	c.emit_u32(dest_offset)
}

// NOTE: W's VM support the `spwan`/`thread` syntax but executes synchronously
pub fn (mut c Compiler) emit_spawn(thread_type types.Type, scope_id string, arg_count int) {
	type_id := c.rt_type_id(thread_type, scope_id)
	if type_id == bc.c_rt_none {
		c.error('(${@FILE_LINE}) could not describe the `thread` type "${thread_type.ident()}" at runtime')
		return
	}
	c.emit_op_short(.spawn, type_id)
	c.emit_byte(u8(arg_count))
}

pub fn (mut c Compiler) emit_ffi_var(op_code bc.OpCode, ffi_sym bc.FFISymbol) {
	assert op_code in [bc.OpCode.read_ffi_var, .write_ffi_var]!
	assert !ffi_sym.is_fn(), '(${@FILE_LINE}) emit_ffi_var: ${ffi_sym.name} is not a constant or variable'
	const_idx := c.fun.chunk.add_constant(c.memory().code_object_value(.ffi_symbol, ffi_sym))
	assert const_idx >= 0 && u32(const_idx) <= max_u32
	c.emit_op_u32(op_code, u32(const_idx))
}

pub fn (mut c Compiler) emit_closure(fun bc.Fn, amount_free_vars int) {
	value := c.memory().code_object_value(.fn, fun)
	fn_index := c.fun.chunk.add_constant(value)
	assert fn_index >= 0 && u32(fn_index) <= max_u32
	c.emit_op_u32(.closure, u32(fn_index))
	c.emit_byte(u8(amount_free_vars))
}

pub fn (c &Compiler) is_last_op(op_code bc.OpCode) bool {
	if c.i_last_op < 0 || c.i_last_op >= c.fun.chunk.code.len {
		return false
	}
	return c.fun.chunk.code[c.i_last_op] == u8(op_code)
}

pub fn (c &Compiler) get_last_op() bc.OpCode {
	if c.i_last_op < 0 || c.i_last_op >= c.fun.chunk.code.len {
		return .code_end
	}
	return unsafe { bc.OpCode(c.fun.chunk.code[c.i_last_op]) }
}

pub fn (mut c Compiler) remove_last_op() {
	code_index := c.i_last_op
	op_code := unsafe { bc.OpCode(c.fun.chunk.code[code_index]) }
	// eprintln('removing "${op_code}"')
	op_operands := bc.Chunk.instruction_operands(op_code)
	if code_index + 1 + op_operands >= c.fun.chunk.code.len {
		c.fun.chunk.code.trim(code_index)
		return
	}
	c.fun.chunk.code.delete_many(code_index, 1 + op_operands)
}

pub fn (mut c Compiler) emit_jump(op_code bc.OpCode) int {
	assert op_code in [bc.OpCode.jump, .jump_if_false, .jump_if_true, .jump_if_no_opt_res, .loop_end,
		.code_end]
	ci := c.emit_op_u32(op_code, max_u32) // 32bit address placeholder for jumping
	// eprintln('emitting jump .${op_code} at index ${ci}')
	return ci // code index where op_code was inserted
}

pub fn (mut c Compiler) patch_jump(jump_code_index int, jump_address u32) {
	// eprintln('patching jump at index ${jump_code_index}/${c.fun.chunk.code.len}...')
	op_code := unsafe { bc.OpCode(c.fun.chunk.code[jump_code_index]) }
	assert op_code in [bc.OpCode.jump, .jump_if_false, .jump_if_true, .jump_if_no_opt_res]! // , c.config.source
	// eprintln('patching jump .${op_code} at index ${jump_code_index}')

	offset := jump_code_index + 1
	c.fun.chunk.code[offset] = u8((jump_address >> 24) & 0xff)
	c.fun.chunk.code[offset + 1] = u8((jump_address >> 16) & 0xff)
	c.fun.chunk.code[offset + 2] = u8((jump_address >> 8) & 0xff)
	c.fun.chunk.code[offset + 3] = u8(jump_address & 0xff)
}

pub fn (c &Compiler) code_end() u32 {
	return u32(c.fun.chunk.code.len)
}

// patch_jumps_to writes `target_pos` into every jump placeholder in `list[from_index..]` and trims `list` back to `from_index`.
// This is useful for `continues` and `exits` in nested and/or sub-sequent loops.
pub fn (mut c Compiler) patch_jumps_to(mut list []int, from_index int, target_pos u32) {
	for i in from_index .. list.len {
		c.patch_jump(list[i], target_pos)
	}
	list.trim(from_index)
}

pub fn (mut c Compiler) patch_ends(op_end bc.OpCode, from u32) {
	assert op_end in [bc.OpCode.code_end, .loop_end]!
	// Find any placeholder instructions (which will be .code_end in the bytecode) and replace them with real jumps to *current* position.
	mut i := from
	code_end := c.code_end()
	for i < code_end {
		op_code := unsafe { bc.OpCode(c.fun.chunk.code[i]) }
		op_size := u32(bc.Chunk.instruction_size(op_code))
		if op_code == op_end {
			c.fun.chunk.code[i] = u8(bc.OpCode.jump)
			c.patch_jump(int(i), code_end)
		} else {
			// Next instruction and it's operands
			i += op_size
		}
	}
}

pub fn (mut c Compiler) emit_loop(loop_start u32) int {
	ci := c.emit_op_u32(.loop, loop_start)
	return ci // code index where '.loop' was inserted
}

pub fn make_compiler(config CompilerConfig) Compiler {
	assert config.memory != unsafe { nil }, 'CompilerConfig.memory is required'
	c := Compiler{
		config: config
	}
	if config.facts != unsafe { nil } {
		unsafe {
			c.infer.facts = config.facts
		}
		mut memory := config.memory
		if memory.rt_types.resolve_ctx != voidptr(config.facts) {
			memory.rt_types.resolve_ctx = config.facts
			memory.rt_types.resolve = rt_resolve_type_ref
			memory.rt_types.layout = config.facts.data_layout()
			memory.rt_types.builtin_array = config.facts.builtin_type_of(w.c_builtin_array_ident)
			memory.rt_types.builtin_map = config.facts.builtin_type_of(w.c_builtin_map_ident)
		}
	}
	$if trace_compiler ? {
		eprintln('${c.config.wtrace.indent('>')} Made (stack) compiler ${ptr_str(c)}')
	}
	return c
}

pub fn (mut c Compiler) shutdown() {
	unsafe {
		c.symbols.free()
		c.free_symbols.free()
		c.exits.free()
		c.continues.free()
	}
}

// pub fn (c &Compiler) last_error() w.WError {
// 	return c.errors[c.errors.len - 1]
// }

pub fn (mut c Compiler) make_declare_help_details() w.Details {
	mut details := w.Details{
		text: 'Use `::` (const) or `:=` (mutable) to declare a variable. For example `my_var := 5` or `my_const :: 5`\nUse `struct St {}` to declare a struct\nUse `fn f() {}` or `f :: fn() {}` to declare a function'
	}
	if !c.facts().code.has_fn_main {
		details = w.Details{
			text: '${details.text}.\nWhen no ${w.c_main_fn_ident} is provided, declaration order of types matter and must be known at compile time'
		}
	}
	return details
}

pub fn (mut c Compiler) error_stmt(msg string, error_config w.WErrorConfig) {
	c.error(msg, error_config)
}

pub fn (mut c Compiler) error_expr(msg string, error_config w.WErrorConfig) {
	c.error(msg, error_config)
}

pub fn (mut c Compiler) error(msg string, error_config w.WErrorConfig) {
	// $if trace_compiler ? {
	// 	eprintln('> (${ptr_str(c)}) ${@FN} "${msg}" "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
	// 	defer(fn) { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	// }
	c.errors << w.make_error(.bytecode_compiler, msg, error_config)

	// TODO: make logic for syncronization of parser state somehow:
	// https://craftinginterpreters.com/parsing-expressions.html#synchronizing-a-recursive-descent-parser
}
