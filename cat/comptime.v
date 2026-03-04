// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import os
import w
import w.vm
import w.ast
import w.lexer
import w.parser
import w.facts as _ { Facts, ScopeKey, StatsComptime }
import w.types
import w.bytecode as bc
import w.errors

$if time_cat ? || time_all ? {
	import time
}

// comptime resolves all compile-time constructs in the AST.
pub fn (mut c Cat) comptime(mut code_ast ast.AST) ! {
	c.comptime_calls++
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
	}
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	if c.facts.stats.comptime.total() == 0 {
		c.sort_top_level_orders(mut code_ast)!
		return
	}

	if c.comptime_calls > 50 {
		return error('(${@FILE_LINE}) too much recursion (> 50 calls), that usually means some compile time logic does not resolve as it should. Here is the stats:\n${c.facts.stats.comptime}')
	}

	// Compile AST as-is in this state
	mut nc := vm.make_compiler(vm.CompilerConfig{ facts: c.facts })
	nc.init(.script)
	c.comptime_compiler = nc

	mut nc_2 := vm.make_compiler(vm.CompilerConfig{ facts: c.facts })
	nc_2.init(.script)
	c.comptime_if_compiler = nc_2

	// TODO: find a smoother solution for these ...
	// Pre-register all method global indices so that when comptime_top_level
	// compiles method bodies (in source order), cross-method calls resolve
	// correctly regardless of declaration order. comptime_if_compiler skips
	// main, so we count only non-main DeclStmts to predict the global index.
	{
		mut virt_idx := 0
		for stmt in code_ast.body {
			if stmt is ast.DeclStmt {
				value := stmt.value
				if value is ast.FnExpr {
					if value.ident == w.c_main_fn_ident {
						// main is skipped by comptime_if_compiler
						continue
					}
					if value.is_method {
						c.facts.vm_struct_method_index_set(value.scope_id(), virt_idx)
					}
				}
				virt_idx++
			}
		}
	}

	// resolve top-level
	c.comptime_top_level(mut code_ast)!
	if code_ast.errors.len > 0 {
		return
	}

	c.sort_top_level_orders(mut code_ast)!
	if code_ast.errors.len > 0 {
		return
	}

	// Walk non-top-level AST nodes
	c.comptime_walk(mut code_ast)!
	if code_ast.errors.len > 0 {
		return
	}

	if c.facts.stats.comptime.stmts() > 0 || c.facts.stats.comptime.exprs() > 0 {
		// if there is still unresolved comptime AST nodes, call recursively
		c.comptime(mut code_ast)!
		if code_ast.errors.len > 0 {
			return
		}
	}
}

pub fn (mut c Cat) comptime_top_level(mut code_ast ast.AST) ! {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
	}
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	mut new_body := []ast.Stmt{}
	for stmt in code_ast.body {
		match stmt {
			ast.CompTimeStmt {
				match stmt.ident {
					.load {
						// .load results in new AST nodes
						c.facts.stats.comptime.load_stmt--
						loaded_ast := c.comptime_load(stmt) or {
							return error('(${@FILE_LINE}) CompTimeStmt "${stmt.ident}" failed: ${err.msg()}')
							// code_ast.error('(${@FILE_LINE}) ${err.msg()}',
							// 	pos: stmt.pos
							// )
							// return
						}
						new_body << loaded_ast
					}
					.import {
						// had_builtin_before := if _ := c.facts.modules[w.c_builtin_ident] {
						// 	true
						// } else {
						// 	false
						// }
						// .import results in a module AST added to internal `facts.modules`
						c.facts.stats.comptime.import_stmt--
						c.comptime_import(stmt) or {
							code_ast.error('(${@FILE_LINE}) ${err.msg()}',
								pos: stmt.pos
							)
							return
						}
						// if builtin_ast := c.facts.modules[w.c_builtin_ident] {
						// 	if !had_builtin_before && c.facts.has_main_fn {
						// 		for bi_stmt in builtin_ast.body.reverse() {
						// 			new_body.insert(0, bi_stmt)
						// 		}
						// 	}
						// }
					}
					.if {
						// .if results in new AST nodes (the body of the evaluation)
						c.facts.stats.comptime.if_stmt--
						body_ast := c.comptime_if(stmt) or {
							return error('(${@FILE_LINE}) CompTimeStmt "${stmt.ident}" failed: ${err.msg()}')
							// code_ast.error('(${@FILE_LINE}) ${err.msg()}',
							// 	pos: stmt.pos
							// )
							// return
						}
						if body_ast.len > 0 {
							new_body << body_ast
						}
					}
					// CompTimeExpr can not be top-level, but it can be part of a CompTimeStmt
					else {
						new_body << stmt
					}
				}
			}
			ast.DeclStmt {
				mut is_main := false
				if stmt.value is ast.FnExpr {
					fn_expr := stmt.value
					if fn_expr.ident == w.c_main_fn_ident {
						is_main = true
					}
				}
				if !is_main {
					c.comptime_if_compiler.stmt(stmt)
				}

				value := stmt.value
				// TODO: Resolve module.member references
				// if value is ast.MemberExpr {
				// 	if value.left is ast.IdentExpr {
				// 		module_ident := value.left.value
				// 		if mod := c.facts.modules[module_ident] {
				// 			for mod_stmt in mod.body {
				// 				if mod_stmt is ast.DeclStmt {
				// 					if mod_stmt.ident == value.ident {
				// 						if mod_stmt.value.is_literal() {
				// 							value = mod_stmt.value
				// 							break
				// 						}
				// 					}
				// 				}
				// 			}
				// 		}
				// 	}
				// }

				mut val := stmt.value
				if value is ast.CompTimeExpr {
					match value.ident {
						.run {
							c.facts.stats.comptime.run_expr--
							val = c.comptime_run_expr(mut code_ast, value) or {
								return error('(${@FILE_LINE}) CompTimeExpr "${value.ident}" failed: ${err.msg()}')
							}
						}
						.system_library {
							c.facts.stats.comptime.system_library_expr--
							// str_expr := (value.expr as ast.StringExpr)
							_, _ := c.facts.find_var_or_error(stmt.ident, ScopeKey.from_id(stmt.scope_id)) or {
								return error('(${@FILE_LINE}) CompTimeExpr "${value.ident}" should have a known var type at this point')
							}
							// it has a type as expected, move on
							continue
						}
						else {
							return error('(${@FILE_LINE}) unexpected or unimplemented CompTimeExpr "${value.ident}"')
						}
					}
				}

				new_body << ast.Stmt(ast.DeclStmt{
					...stmt
					value: val
				})
			}
			else {
				new_body << stmt
			}
		}
	}
	code_ast.body.clear()
	code_ast.body = new_body
}

// comptime_import handles a single `$import` statement: loads and finalizes the module,
// an `$import` only mutates internal data structures so does not return any "new" AST nodes.
fn (mut c Cat) comptime_import(stmt ast.CompTimeStmt) ! {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	assert stmt.ident == .import
	import_stmt := stmt.stmt as ast.ImportStmt
	alias := import_stmt.alias

	// Detect cyclic $import using the module dependency graph.
	// 'builtin' is excluded: include_builtin injects $import builtin into every module,
	// so sub-modules of builtin (e.g. mem) will always reference it - not a user cycle.
	if alias != w.c_builtin_ident {
		c.module_solver.add_once(c.facts.key.module_id(), [
			'${w.c_global_ident}.${alias}',
		])
		c.module_solver.reset_traversal()
		c.module_solver.resolve() or {
			return error('(${@FILE_LINE}) cyclic \$import: ${err.msg()}')
		}
	}

	// already handled under this alias
	if _ := c.facts.modules[alias] {
		return
	}

	// Resolve the module file path
	module_file := match import_stmt.source {
		ast.IdentExpr {
			// Stdlib: @VMODROOT/modules/<name>/<name>.w
			module_ident := (import_stmt.source as ast.IdentExpr).value
			module_path := os.join_path(@VMODROOT, 'modules', module_ident)
			mf := os.join_path(module_path, '${module_ident}.w')
			if !os.is_dir(module_path) {
				return error('Expected to find module directory "${module_path}" for module "${module_ident}"')
			}
			if !os.is_file(mf) {
				return error('Expected to find module file "${mf}" for module "${module_ident}"')
			}
			mf
		}
		ast.StringExpr {
			// Relative path: resolve relative to the source file containing the $import
			rel_path := (import_stmt.source as ast.StringExpr).value
			input_loaded_from := c.facts.get_input(stmt.pos.input_id) or {
				return error('(${@FILE_LINE}) failed to resolve relative \$import: could not find source input')
			}
			assert input_loaded_from.type == .file
			source_dir := input_loaded_from.source.all_before_last(os.path_separator)
			base := os.base(rel_path)
			resolved_dir := os.real_path(os.join_path(source_dir, rel_path))
			mf := os.join_path(resolved_dir, '${base}.w')
			if !os.is_dir(resolved_dir) {
				return error('Expected to find module directory "${resolved_dir}" for \$import "${rel_path}"')
			}
			if !os.is_file(mf) {
				return error('Expected to find module file "${mf}" for \$import "${rel_path}"')
			}
			mf
		}
		else {
			return error('(${@FILE_LINE}) unexpected source type in ImportStmt')
		}
	}

	input := w.Input{
		source: module_file
		type:   .file
	}

	input_id := c.facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!

	$if dump_source ? {
		eprintln('> cat ${@FN} compile module "${alias}" source code:')
		input.dump()
	}

	$if trace_facts ? {
		eprintln('> cat ${@FN} importing "${alias}" from entry point "${module_file}"')
	}

	mut l := lexer.make(
		input_id: input_id
		buffer:   input_u8.buffer_u8
	)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		mut w_errors := ''
		for error in l.errors {
			w_errors += errors.pretty(c.facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	mut facts := Facts.new()
	defer { unsafe { free(facts) } }
	// Copy the parent's registered inputs so that relative $load paths inside the module
	// (e.g. `$load './pi.w'` in math.w) can resolve their source file.
	// The module AST positions carry input_ids from the parent facts (because the lexer was
	// created with an id registered there), so the module facts must be able to look them up.
	facts.copy_inputs_from(c.facts)
	facts.modules = c.facts.modules.clone() // TODO: this is messy...

	facts.module_key(alias)
	if alias == w.c_builtin_ident {
		// dump(facts.key)
		// pop so the facts.key becomes just `global` (builtin types is stored in global)
		facts.key.pop()
	}

	// Register a placeholder before finalization to break cyclic imports.
	// Without this, a module imported by builtin (e.g. mem) gets $import builtin
	// injected by include_builtin, which would re-enter comptime_import("builtin")
	// before builtin's own entry is registered - causing infinite recursion.
	facts.modules[alias] = ast.AST{}

	mut p := parser.make(
		tokens:    tokens
		buffer:    l.buffer
		facts:     facts
		reset_key: facts.key
	)

	mut code_ast := p.parse()!
	code_ast.type = .module
	$if dump_ast ? {
		eprintln('> cat ${@FN} parsed module "${alias}" AST:')
		code_ast.dump()
	}
	if p.errors.len > 0 {
		mut w_errors := ''
		for error in p.errors {
			w_errors += errors.pretty(c.facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}
	c.push_comptime_state()
	c.facts = facts
	c.part(mut code_ast)!
	if code_ast.errors.len > 0 {
		mut w_errors := ''
		for error in code_ast.errors {
			w_errors += errors.pretty(c.facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}
	c.pop_comptime_state()

	c.facts.merge(facts) or {
		return error('(${@FILE_LINE}) error in \$import "${module_file}" while merging facts: ${err.msg()}')
	}

	$if dump_module ? {
		eprintln('> cat ${@FN} final module "${alias}" AST:')
		code_ast.dump()
	}

	c.facts.default_key()

	c.facts.modules[alias] = code_ast
}

// comptime_if evaluates a compile time `$if` condition and returns the AST element from the body of the evaluation.
fn (mut c Cat) comptime_if(stmt ast.CompTimeStmt) ![]ast.Stmt {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	assert stmt.ident == .if
	if_stmt := (stmt.stmt as ast.IfStmt)

	mut c_nc := vm.Compiler{
		...c.comptime_if_compiler
	}
	c_nc.stmt(ast.Stmt(ast.ExprStmt{
		expr: if_stmt.cond
	}))
	closure := bc.Closure{
		fun: bc.Fn{
			arity:      0
			chunk:      c_nc.chunk()
			name:       '<temporary \$if>'
			num_locals: c_nc.get_peak_symbol_definitions()
		}
	}
	mut v := vm.make()
	v.stack_push(closure)
	v.call(closure, closure.fun.arity) or {}
	v.run(closure)
	value := v.stack_last_popped()
	if value !is bool {
		return error('(${@FILE_LINE}) resulting value of comptime \$if is not a bool, this was not suppossed to happen')
	}
	mut stmts := []ast.Stmt{}
	bc_value := value as bool
	if bc_value {
		for if_body_stmt in (if_stmt.body as ast.BlockStmt).body {
			stmts << if_body_stmt
		}
	} else {
		cs := comptime_stats(if_stmt.body)
		c.facts.stats.comptime.minus(cs)
		// dump(if_stmt.body)
		// c.facts.stats.comptime.load_stmt--
	}
	return stmts
}

// comptime_load returns an array of `ast.AST` `ast.Stmt` nodes loaded from the file (`string`) argument of `$load`.
fn (mut c Cat) comptime_load(stmt ast.CompTimeStmt) ![]ast.Stmt {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	assert stmt.ident == .load
	str_expr := ((stmt.stmt as ast.ExprStmt).expr as ast.StringExpr)
	mut code_file_path := str_expr.value
	if !str_expr.hints.has(.compile_time_const) {
		return error('(${@FILE_LINE}) "\$load" argument "${code_file_path}" is not a constant string')
	}
	if code_file_path.starts_with('.${os.path_separator}')
		|| code_file_path.starts_with('..${os.path_separator}') {
		input_loaded_from := c.facts.get_input(stmt.pos.input_id) or {
			return error('(${@FILE_LINE}) failed loading relative file "${code_file_path}": ${err.msg()}')
		}
		assert input_loaded_from.type == .file
		code_file_path = os.real_path(os.join_path(input_loaded_from.source.all_before_last(os.path_separator),
			code_file_path))
	}

	if !os.is_file(code_file_path) {
		return error('(${@FILE_LINE}) Expected to find file "${code_file_path}" for "\$load" statement')
	}

	// NOTE: "mut facts := c.facts" does not work for a couple of reasons I can think of:
	// * "facts.solver" gets reset when parsing starts (because of p.mode(s)) - so loaded code will not get registered in the solver
	// * if parsed as program something errors with "V panic: (compiler_stmt.v) unexpected ErrorStmt encountered during bytecode compilation"
	//   *after* the CAT finalize stage??
	// mut facts := c.facts

	mut facts := Facts.new()
	defer { unsafe { free(facts) } }

	input := w.Input{
		source: code_file_path
		type:   .file
	}

	input_id := c.facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!

	$if dump_source ? {
		eprintln('> cat ${@FN} load file "${code_file_path}" source code:')
		input.dump()
	}

	mut l := lexer.make(
		input_id: input_id
		buffer:   input_u8.buffer_u8
	)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		mut w_errors := ''
		for err_item in l.errors {
			w_errors += errors.pretty(c.facts, err_item) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	mut p := parser.make(
		tokens:    tokens
		buffer:    l.buffer
		facts:     facts
		reset_key: c.facts.key
	)

	mut file_code_ast := p.parse()!
	$if dump_ast ? {
		eprintln('> cat ${@FN} load file "${code_file_path}" AST:')
		file_code_ast.dump()
	}
	if p.errors.len > 0 {
		mut w_errors := ''
		for err_item in p.errors {
			w_errors += errors.pretty(c.facts, err_item) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	c.facts.merge(facts) or {
		return error('(${@FILE_LINE}) error in \$load "${code_file_path}" while merging facts: ${err.msg()}')
	}

	$if dump_load ? {
		eprintln('> cat ${@FN} load file "${code_file_path}" AST:')
		file_code_ast.dump()
	}

	// Filter out $system_library declarations: their facts are already merged above,
	// and keeping the CompTimeExpr in the body would cause errors in later passes.
	mut result_stmts := []ast.Stmt{}
	for loaded_stmt in file_code_ast.body {
		if loaded_stmt is ast.DeclStmt {
			if loaded_stmt.value is ast.CompTimeExpr {
				if (loaded_stmt.value as ast.CompTimeExpr).ident == .system_library {
					continue
				}
			}
		}
		result_stmts << loaded_stmt
	}
	return result_stmts
}

// comptime_run_expr runs the function in the `$run` expression and returns it's value.
fn (mut c Cat) comptime_run_expr(mut code_ast ast.AST, expr ast.CompTimeExpr) !ast.Expr {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	assert expr.ident == .run
	match expr.ident {
		.run {
			call_expr := expr.expr as ast.CallExpr

			// TODO: determine return type more thoroughly
			callee := call_expr.callee as ast.IdentExpr // TODO: may someday be module in MemberExpr?
			fn_ident := callee.value
			parent_scope_id := call_expr.scope_id

			fn_type_wrap, _ := c.facts.find_type_or_error(fn_ident, ScopeKey.from_id(parent_scope_id)) or {
				return error('(${@FILE_LINE}) no type found for compile time \$run function "${fn_ident}": ${err.msg()}')
			}
			assert fn_type_wrap is types.FnType
			fn_type := fn_type_wrap as types.FnType

			// Clone the AST, append the call, compile it, run it, get the value it leaves on the stack
			// TODO: the compile should probably only handle true const nodes, e.g. not `x := y`
			// OPTIMIZE: Hard to cache all this, think of something at a later point in time
			mut nc := vm.Compiler{
				...c.comptime_compiler
			}
			mut code_ast_clone := ast.AST{
				type:     code_ast.type
				body:     code_ast.body.clone()
				scope_id: code_ast.scope_id
			}
			code_ast_clone.body << ast.ExprStmt{
				expr: call_expr
			}

			nc.init(.script)
			nc.compile(code_ast_clone)!
			num_locals := nc.get_peak_symbol_definitions()
			chunk := nc.chunk()
			name := match code_ast.type {
				.program { w.c_program_fn_ident }
				.module { w.c_module_fn_ident }
			}
			nc.shutdown()
			func := bc.Fn{
				arity:      0
				chunk:      chunk
				name:       name
				num_locals: num_locals
			}
			closure := bc.Closure{
				fun: func
			}
			mut v := vm.make()
			v.stack_push(closure)
			v.call(closure, closure.fun.arity) or {}
			v.run(closure)

			if fn_return_type := fn_type.return_type {
				return_type := fn_return_type as types.Primitive // TODO: add support for more
				value := v.stack_last_popped()
				return match return_type.type {
					.f64 {
						ast.Expr(ast.FloatLitExpr{
							pos:   expr.pos
							value: value.literal()
						})
					}
					.int {
						ast.Expr(ast.IntegerLitExpr{
							pos:   expr.pos
							value: value.literal()
						})
					}
					else {
						return error('(${@FILE_LINE}) unsupported compile time \$run function "${fn_ident}" return type "${fn_return_type.ident()}"')
					}
				}
			} else {
				return error('(${@FILE_LINE}) compile time \$run function "${fn_ident}" does not return a value')
			}
		}
		else {
			return error('(${@FILE_LINE}) invalid compile time ident ${expr.ident}')
		}
	}
	return error('(${@FILE_LINE}) this should not happen for a CompTimeExpr')
}

fn (mut c Cat) comptime_walk(mut code_ast ast.AST) ! {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	c.facts.reset_key(counts: true)
	for mut stmt in code_ast.body {
		c.comptime_walk_stmt(mut code_ast, mut stmt) or {
			code_ast.error('(${@FILE_LINE}) ${err.msg()}',
				pos: stmt.pos
			)
			return
		}
	}
}

// comptime_walk_stmt recursively walks statements to resolve remaining comptime AST nodes.
fn (mut c Cat) comptime_walk_stmt(mut code_ast ast.AST, mut stmt ast.Stmt) ! {
	c.facts.scope_enter(stmt)
	defer { c.facts.scope_leave(stmt) }
	mut o_stmt := stmt
	match mut stmt {
		ast.BreakStmt, ast.ContinueStmt, ast.SemicolonStmt {}
		ast.BlockStmt {
			for mut stm in stmt.body {
				c.comptime_walk_stmt(mut code_ast, mut stm)!
			}
		}
		ast.ExprStmt {
			c.comptime_walk_expr(mut code_ast, mut stmt.expr)!
		}
		ast.IfStmt {
			c.comptime_walk_expr(mut code_ast, mut stmt.cond)!
			c.comptime_walk_stmt(mut code_ast, mut stmt.body)!
			for mut elif in stmt.elseif {
				c.comptime_walk_expr(mut code_ast, mut elif.cond)!
				c.comptime_walk_stmt(mut code_ast, mut elif.body)!
			}
			if mut el := stmt.else {
				c.comptime_walk_stmt(mut code_ast, mut el)!
			}
		}
		ast.ForStmt {
			if mut init := stmt.init {
				c.comptime_walk_stmt(mut code_ast, mut init)!
			}
			if mut cond := stmt.cond {
				c.comptime_walk_expr(mut code_ast, mut cond)!
			}
			if mut incr := stmt.incr {
				c.comptime_walk_expr(mut code_ast, mut incr)!
			}
			c.comptime_walk_stmt(mut code_ast, mut stmt.body)!
		}
		ast.DeclStmt {
			// Resolve module.member references
			value := stmt.value
			if value is ast.MemberExpr {
				if value.left is ast.IdentExpr {
					module_ident := value.left.value
					if mod := c.facts.modules[module_ident] {
						for mod_stmt in mod.body {
							if mod_stmt is ast.DeclStmt {
								if mod_stmt.ident == value.ident {
									if mod_stmt.value.is_literal() {
										stmt.value = mod_stmt.value
										break
									}
								}
							}
						}
					}
				}
			}

			if value is ast.CompTimeExpr {
				match value.ident {
					.run {
						c.facts.stats.comptime.run_expr--
						stmt.value = c.comptime_run_expr(mut code_ast, value) or {
							code_ast.error('(${@FILE_LINE}) ${err.msg()}',
								pos: stmt.pos
							)
							return
						}
						// dump(stmt.value)
					}
					else {
						return error('(${@FILE_LINE}) unexpected or unimplemented CompTimeExpr "${value.ident}"')
					}
				}
			}

			// NOTE: not needed?
			c.comptime_walk_expr(mut code_ast, mut stmt.value)!
		}
		ast.StructDeclStmt {
			for mut field in stmt.fields {
				if mut def := field.default {
					c.comptime_walk_expr(mut code_ast, mut def)!
				}
			}
		}
		ast.AssertStmt {
			c.comptime_walk_expr(mut code_ast, mut stmt.expr)!
		}
		ast.PrintStmt {
			c.comptime_walk_expr(mut code_ast, mut stmt.expr)!
		}
		ast.ReturnStmt {
			if mut rv := stmt.expr {
				c.comptime_walk_expr(mut code_ast, mut rv)!
			}
		}
		ast.CompTimeStmt {
			match stmt.ident {
				.load {
					// .load results in new AST nodes
					c.facts.stats.comptime.load_stmt--
					loaded_ast := c.comptime_load(stmt) or {
						code_ast.error('(${@FILE_LINE}) ${err.msg()}',
							pos: stmt.pos
						)
						return
					}
					o_stmt = ast.BlockStmt{
						pos:       stmt.pos
						body:      loaded_ast
						is_scoped: false
					}
				}
				.import {
					// .import results in a module AST added to internal `facts.modules`
					c.facts.stats.comptime.import_stmt--
					c.comptime_import(stmt) or {
						code_ast.error('(${@FILE_LINE}) ${err.msg()}',
							pos: stmt.pos
						)
						return
					}
					o_stmt = ast.BlockStmt{
						pos:       stmt.pos
						body:      []
						is_scoped: false
					}
				}
				.if {
					// .if results in new AST nodes (the body of the evaluation)
					c.facts.stats.comptime.if_stmt--
					body_ast := c.comptime_if(stmt) or {
						code_ast.error('(${@FILE_LINE}) ${err.msg()}',
							pos: stmt.pos
						)
						return
					}
					if body_ast.len > 0 {
						o_stmt = ast.BlockStmt{
							pos:       stmt.pos
							body:      body_ast
							is_scoped: false
						}
					} else {
						o_stmt = ast.SemicolonStmt{
							pos: stmt.pos
						}
					}
				}
				else {}
			}
		}
		else {
			panic('(${@FILE_LINE}) unimplemented stmt: ${stmt}')
		}
	}
	stmt = o_stmt
}

// comptime_walk_expr recursively walks expressions to resolve nested compile-time constructs.
fn (mut c Cat) comptime_walk_expr(mut code_ast ast.AST, mut expr ast.Expr) ! {
	c.facts.scope_enter(expr)
	defer { c.facts.scope_leave(expr) }
	mut o_expr := expr
	match mut expr {
		ast.FnExpr {
			mut block := expr.body as ast.BlockStmt
			for mut stmt in block.body {
				c.comptime_walk_stmt(mut code_ast, mut stmt)!
			}
		}
		ast.InfixExpr {
			c.comptime_walk_expr(mut code_ast, mut expr.left)!
			c.comptime_walk_expr(mut code_ast, mut expr.right)!
		}
		ast.MemberExpr {
			c.comptime_walk_expr(mut code_ast, mut expr.left)!
		}
		ast.CompTimeExpr {
			match expr.ident {
				.run {
					c.facts.stats.comptime.run_expr--
					o_expr = c.comptime_run_expr(mut code_ast, expr) or {
						code_ast.error('(${@FILE_LINE}) ${err.msg()}',
							pos: expr.pos
						)
						return
					}
				}
				else {
					return error('(${@FILE_LINE}) unexpected or unimplemented CompTimeExpr "${expr.ident}"')
				}
			}
		}
		else {
			// TODO: implement support for more expr types here
		}
	}
	expr = o_expr
}

pub fn comptime_stats(node ast.Node) StatsComptime {
	mut sc := StatsComptime{}
	match node {
		ast.AST {
			for stmt in node.body {
				sc.add(comptime_stats(stmt))
			}
		}
		ast.Stmt {
			sc.add(comptime_stats_stmt(node))
		}
		ast.Expr {
			sc.add(comptime_stats_expr(node))
		}
	}
	return sc
}

pub fn comptime_stats_stmt(stmt ast.Stmt) StatsComptime {
	mut sc := StatsComptime{}
	match stmt {
		ast.CompTimeStmt {
			match stmt.ident {
				.if {
					sc.if_stmt++
					sc.add(comptime_stats_stmt(stmt.stmt))
				}
				.load {
					sc.load_stmt++
					sc.add(comptime_stats(stmt.stmt))
				}
				.import {
					sc.import_stmt++
					sc.add(comptime_stats(stmt.stmt))
				}
				else {}
			}
		}
		ast.BlockStmt {
			for st in stmt.body {
				sc.add(comptime_stats_stmt(st))
			}
		}
		ast.DeclStmt {
			sc.add(comptime_stats_expr(stmt.value))
		}
		ast.AssertStmt {
			sc.add(comptime_stats_expr(stmt.expr))
		}
		ast.PrintStmt {
			sc.add(comptime_stats_expr(stmt.expr))
		}
		ast.ForStmt {
			if nit := stmt.init {
				sc.add(comptime_stats_stmt(nit))
			}
			if cnd := stmt.cond {
				sc.add(comptime_stats_expr(cnd))
			}
			if inc := stmt.incr {
				sc.add(comptime_stats_expr(inc))
			}
			sc.add(comptime_stats_stmt(stmt.body))
		}
		ast.ExprStmt {
			sc.add(comptime_stats_expr(stmt.expr))
		}
		ast.ReturnStmt {
			if e := stmt.expr {
				sc.add(comptime_stats_expr(e))
			}
		}
		ast.IfStmt {
			sc.add(comptime_stats_expr(stmt.cond))
			sc.add(comptime_stats_stmt(stmt.body))
			for el in stmt.elseif {
				sc.add(comptime_stats_expr(el.cond))
				sc.add(comptime_stats_stmt(el.body))
			}
			if els := stmt.else {
				sc.add(comptime_stats_stmt(els))
			}
		}
		ast.BreakStmt, ast.ContinueStmt, ast.ErrorStmt, ast.SemicolonStmt, ast.ImportStmt {}
		ast.StructDeclStmt {
			panic('missing implementation in comptime_stats_stmt')
			// TODO: ??
			// for field in stmt.fields {
			// 	fields += '${indents}${field.ident} ${p.type(field.type)}\n'
			// }
		}
	}
	return sc
}

pub fn comptime_stats_expr(expr ast.Expr) StatsComptime {
	mut sc := StatsComptime{}
	match expr {
		ast.CompTimeExpr {
			match expr.ident {
				.run {
					sc.run_expr++
				}
				else {}
			}
		}
		ast.BoolLitExpr {}
		ast.IntegerLitExpr {}
		ast.FloatLitExpr {}
		ast.StringExpr {}
		ast.IdentExpr {}
		ast.StructInitExpr {
			for kv_pairs in expr.fields {
				comptime_stats_expr(kv_pairs.value)
			}
		}
		ast.FnExpr {
			comptime_stats_stmt(expr.body)
		}
		ast.InfixExpr {
			comptime_stats_expr(expr.left)
			comptime_stats_expr(expr.right)
		}
		ast.CallExpr {
			comptime_stats_expr(expr.callee)
			for arg in expr.args {
				comptime_stats_expr(arg)
			}
		}
		ast.MemberExpr {
			comptime_stats_expr(expr.left)
		}
		ast.AssignExpr {
			comptime_stats_expr(expr.left)
			comptime_stats_expr(expr.right)
		}
		ast.PrefixExpr {
			comptime_stats_expr(expr.right)
		}
		else {
			panic('missing implementation in comptime_stats_expr')
		}
	}
	return sc
}
