module cat

import os
import w
import w.vm
import w.ast
import w.lexer
import w.parser
import w.facts as _ { Facts, ScopeKey }
import w.types
import w.bytecode as bc
import w.errors

$if time_cat ? || time_all ? {
	import time
}

// comptime resolves all compile-time constructs in the AST.
pub fn (mut c Cat) comptime(mut code_ast ast.AST) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	// Resolve $load (top-level only)
	mut new_body := []ast.Stmt{}
	for stmt in code_ast.body {
		if stmt is ast.CompTimeStmt && stmt.ident == .load {
			c.facts.stats.comptime_load_stmt--
			loaded_body := c.comptime_load(stmt) or {
				code_ast.error('(${@FILE_LINE}) ${err.msg()}',
					pos: stmt.pos
				)
				return
			}
			new_body << loaded_body
		} else {
			new_body << stmt
		}
	}
	code_ast.body.clear()
	code_ast.body = new_body

	c.sort_top_level_orders(mut code_ast)!

	if c.facts.stats.comptime_stmt() > 0 {
		// Loop passes until comptime_stmt stabilizes
		for {
			prev := c.facts.stats.comptime_stmt()

			mut nc := vm.make_compiler(vm.CompilerConfig{ facts: c.facts })
			nc.init(.script)

			c.facts.reset_key(counts: true)
			mut i := 0
			for i < code_ast.body.len {
				stmt := code_ast.body[i]
				match stmt {
					ast.CompTimeStmt {
						match stmt.ident {
							.import {
								c.process_import(mut code_ast, stmt, i)!
								// element deleted at i, don't increment
								continue
							}
							.if {
								if c.process_comptime_if(mut code_ast, nc, i)! {
									// body inserted at i, don't increment to process new stmts
									continue
								}
							}
							else {}
						}
					}
					ast.DeclStmt {
						if stmt.hints.has(.compile_time_const) {
							if stmt.value is ast.FnExpr {
								if stmt.value.scope_id() == w.c_main_fn_scope_id {
									i++
									continue
								}
							}
							nc.compile(ast.Stmt(stmt))!
						}
					}
					ast.StructDeclStmt {
						if stmt.hints.has(.compile_time_const) {
							nc.compile(ast.Stmt(stmt))!
						}
					}
					else {}
				}
				i++
			}

			c.tl_vm_compiler = nc

			if c.facts.stats.comptime_stmt() == prev {
				break
			}
		}

		// Walk into function bodies to resolve nested $if, $load, and module member references
		c.facts.reset_key(counts: true)
		for mut stmt in code_ast.body {
			c.resolve_nested_comptime(mut stmt)!
		}
	}

	// Resolve `$run` expressions
	if c.facts.stats.comptime_expr() > 0 {
		mut nc := vm.make_compiler(vm.CompilerConfig{ facts: c.facts })
		nc.init(.script)
		nc.compile(code_ast)!
		num_locals := nc.get_peak_symbol_definitions()
		chunk := nc.chunk()
		name := match code_ast.type {
			.program { w.c_program_fn_ident }
			.module { w.c_module_fn_ident }
		}
		nc.shutdown()
		fun := bc.Fn{
			arity:      0
			chunk:      chunk
			name:       name
			num_locals: num_locals
		}

		c.facts.fn_cache[code_ast.scope_id] = fun

		c.facts.reset_key(counts: true)
		for mut stmt in code_ast.body {
			c.resolve_run_in_stmt(mut stmt)!
		}
	}
}

// process_import handles a single `$import` statement: loads and finalizes the module,
// then deletes the import statement from code_ast.body at index `i`.
fn (mut c Cat) process_import(mut code_ast ast.AST, stmt ast.CompTimeStmt, i int) ! {
	module_ident := ((stmt.stmt as ast.ExprStmt).expr as ast.IdentExpr).value
	c.facts.stats.comptime_import_stmt--
	code_ast.body.delete(i)

	if _ := c.facts.modules[module_ident] {
		return
	}

	module_path := os.join_path(@VMODROOT, 'modules', module_ident)
	module_file := os.join_path(module_path, '${module_ident}.w')
	if !os.is_dir(module_path) {
		return error('Expected to find module directory "${module_path}" for module "${module_ident}"')
	}
	if !os.is_file(module_file) {
		return error('Expected to find module file "${module_file}" for module "${module_ident}"')
	}

	input := w.Input{
		source: module_file
		type:   .file
	}

	input_id := c.facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!

	$if dump_source ? {
		eprintln('> cat import compile module "${module_ident}" source code:')
		input.dump()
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

	c.facts.module_key(module_ident)

	mut p := parser.make(
		tokens: tokens
		buffer: l.buffer
		facts:  c.facts
	)

	mut module_ast := p.parse()!
	module_ast.type = .module
	$if dump_ast ? {
		eprintln('> cat import parsed module "${module_ident}" AST:')
		module_ast.dump()
	}
	if p.errors.len > 0 {
		mut w_errors := ''
		for error in p.errors {
			w_errors += errors.pretty(c.facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}
	c.finalize(mut module_ast)
	if module_ast.errors.len > 0 {
		mut w_errors := ''
		for error in module_ast.errors {
			w_errors += errors.pretty(c.facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	$if dump_module ? {
		eprintln('> cat import final module "${module_ident}" AST:')
		module_ast.dump()
	}

	c.facts.default_key()

	c.facts.modules[module_ident] = module_ast
}

// process_comptime_if evaluates a top-level `$if` condition and, if true, splices the body
// into code_ast.body at index `i` (replacing the `$if`). Returns true if the condition was true.
fn (mut c Cat) process_comptime_if(mut code_ast ast.AST, nc vm.Compiler, i int) !bool {
	ct_stmt := code_ast.body[i] as ast.CompTimeStmt
	if_stmt := (ct_stmt.stmt as ast.IfStmt)

	mut c_nc := vm.Compiler{
		...nc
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
	bc_value := value as bool
	if bc_value {
		code_ast.body.delete(i)
		c.facts.stats.comptime_if_stmt--
		for if_body_stmt in (if_stmt.body as ast.BlockStmt).body {
			code_ast.body.insert(i, if_body_stmt)
		}
		return true
	}
	return false
}

// resolve_nested_comptime recursively walks statements to resolve nested `$if`, `$load`,
// and module member references inside function bodies.
fn (mut c Cat) resolve_nested_comptime(mut stmt ast.Stmt) ! {
	c.facts.scope_enter(stmt)
	defer { c.facts.scope_leave(stmt) }
	mut o_stmt := stmt
	match mut stmt {
		ast.BreakStmt, ast.ContinueStmt, ast.SemicolonStmt {}
		ast.BlockStmt {
			for mut stm in stmt.body {
				c.resolve_nested_comptime(mut stm)!
			}
		}
		ast.ExprStmt {
			c.resolve_nested_expr(mut stmt.expr)!
		}
		ast.IfStmt {
			c.resolve_nested_expr(mut stmt.cond)!
			c.resolve_nested_comptime(mut stmt.body)!
			for mut elif in stmt.elseif {
				c.resolve_nested_expr(mut elif.cond)!
				c.resolve_nested_comptime(mut elif.body)!
			}
			if mut el := stmt.else {
				c.resolve_nested_comptime(mut el)!
			}
		}
		ast.ForStmt {
			if mut init := stmt.init {
				c.resolve_nested_comptime(mut init)!
			}
			if mut cond := stmt.cond {
				c.resolve_nested_expr(mut cond)!
			}
			if mut incr := stmt.incr {
				c.resolve_nested_expr(mut incr)!
			}
			c.resolve_nested_comptime(mut stmt.body)!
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
			c.resolve_nested_expr(mut stmt.value)!
		}
		ast.StructDeclStmt {
			for mut field in stmt.fields {
				if mut def := field.default {
					c.resolve_nested_expr(mut def)!
				}
			}
		}
		ast.AssertStmt {
			c.resolve_nested_expr(mut stmt.expr)!
		}
		ast.PrintStmt {
			c.resolve_nested_expr(mut stmt.expr)!
		}
		ast.ReturnStmt {
			if mut rv := stmt.expr {
				c.resolve_nested_expr(mut rv)!
			}
		}
		ast.CompTimeStmt {
			match stmt.ident {
				.import {
					return error('Unexpected "\$import" TODO TODO :(')
				}
				.if {
					if_stmt := (stmt.stmt as ast.IfStmt)

					mut c_nc := vm.Compiler{
						...c.tl_vm_compiler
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
					bc_value := value as bool
					if bc_value {
						o_stmt = if_stmt.body
						c.facts.stats.comptime_if_stmt--
						c.resolve_nested_comptime(mut o_stmt)!
					}
				}
				.load {
					defer {
						c.facts.stats.comptime_load_stmt--
					}
					loaded_body := c.comptime_load(stmt)!
					o_stmt = ast.BlockStmt{
						pos:       stmt.pos
						body:      loaded_body
						is_scoped: false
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

// resolve_nested_expr recursively walks expressions to resolve nested compile-time constructs.
fn (mut c Cat) resolve_nested_expr(mut expr ast.Expr) ! {
	c.facts.scope_enter(expr)
	defer { c.facts.scope_leave(expr) }
	match mut expr {
		ast.FnExpr {
			mut block := expr.body as ast.BlockStmt
			for mut stmt in block.body {
				c.resolve_nested_comptime(mut stmt)!
			}
		}
		ast.InfixExpr {
			c.resolve_nested_expr(mut expr.left)!
			c.resolve_nested_expr(mut expr.right)!
		}
		ast.MemberExpr {
			c.resolve_nested_expr(mut expr.left)!
		}
		else {}
	}
}

// resolve_run_in_stmt recursively walks statements to resolve `$run` expressions.
fn (mut c Cat) resolve_run_in_stmt(mut stmt ast.Stmt) ! {
	c.facts.scope_enter(stmt)
	defer { c.facts.scope_leave(stmt) }
	match mut stmt {
		ast.BreakStmt, ast.ContinueStmt, ast.SemicolonStmt {}
		ast.BlockStmt {
			for mut stm in stmt.body {
				c.resolve_run_in_stmt(mut stm)!
			}
		}
		ast.ExprStmt {
			c.resolve_run_in_expr(mut stmt.expr)!
		}
		ast.IfStmt {
			c.resolve_run_in_expr(mut stmt.cond)!
			c.resolve_run_in_stmt(mut stmt.body)!
			for mut elif in stmt.elseif {
				c.resolve_run_in_expr(mut elif.cond)!
				c.resolve_run_in_stmt(mut elif.body)!
			}
			if mut el := stmt.else {
				c.resolve_run_in_stmt(mut el)!
			}
		}
		ast.ForStmt {
			if mut init := stmt.init {
				c.resolve_run_in_stmt(mut init)!
			}
			if mut cond := stmt.cond {
				c.resolve_run_in_expr(mut cond)!
			}
			if mut incr := stmt.incr {
				c.resolve_run_in_expr(mut incr)!
			}
			c.resolve_run_in_stmt(mut stmt.body)!
		}
		ast.DeclStmt {
			c.resolve_run_in_decl(mut stmt)!
		}
		ast.StructDeclStmt {
			for mut field in stmt.fields {
				if mut def := field.default {
					c.resolve_run_in_expr(mut def)!
				}
			}
		}
		ast.AssertStmt {
			c.resolve_run_in_expr(mut stmt.expr)!
		}
		ast.PrintStmt {
			c.resolve_run_in_expr(mut stmt.expr)!
		}
		ast.ReturnStmt {
			if mut rv := stmt.expr {
				c.resolve_run_in_expr(mut rv)!
			}
		}
		ast.CompTimeStmt {}
		else {
			panic('(${@FILE_LINE}) unimplemented stmt: ${stmt}')
		}
	}
}

// resolve_run_in_expr recursively walks expressions for `$run` resolution.
fn (mut c Cat) resolve_run_in_expr(mut expr ast.Expr) ! {
	c.facts.scope_enter(expr)
	defer { c.facts.scope_leave(expr) }
	match mut expr {
		ast.FnExpr {
			mut block := expr.body as ast.BlockStmt
			for mut stmt in block.body {
				c.resolve_run_in_stmt(mut stmt)!
			}
		}
		ast.InfixExpr {
			c.resolve_run_in_expr(mut expr.left)!
			c.resolve_run_in_expr(mut expr.right)!
		}
		ast.MemberExpr {
			c.resolve_run_in_expr(mut expr.left)!
		}
		else {}
	}
}

// resolve_run_in_decl resolves `$run` expressions in declaration statement values.
fn (mut c Cat) resolve_run_in_decl(mut decl_stmt ast.DeclStmt) ! {
	var_value := decl_stmt.value

	if var_value is ast.CompTimeExpr {
		expr := var_value
		match expr.ident {
			.run {
				call_expr := expr.expr as ast.CallExpr
				callee := call_expr.callee as ast.IdentExpr
				fn_ident := callee.value
				parent_scope_id := call_expr.scope_id

				mut mod_name := parent_scope_id
				mut fqid := '${mod_name}.${fn_ident}'
				type_opt, scope := c.facts.find_type(fn_ident, ScopeKey.from_id(parent_scope_id))
				if type_opt != none {
					assert type_opt is types.FnType
					mod_name = scope.name
					fqid = '${scope.name}.${fn_ident}'
				}
				if fun := locate_fn_bytecode(c.facts, mod_name, fn_ident) {
					defer {
						c.facts.stats.comptime_run_expr--
						c.facts.update_usage(parent_scope_id, fqid,
							ct_calls: -1
						)
					}
					closure := bc.Closure{
						fun: fun
					}
					mut v := vm.make()
					v.stack_push(closure)
					// TODO: this might have to be in reverse order, untested
					for arg_expr in call_expr.args {
						match arg_expr {
							ast.IntegerLitExpr {
								v.stack_push(arg_expr.value.int())
							}
							else {}
						}
					}
					v.call(closure, closure.fun.arity) or {}
					v.run(closure)
					value := v.stack_last_popped()
					decl_stmt.value = ast.Expr(ast.IntegerLitExpr{
						pos:   var_value.pos
						value: value.literal()
					})
				} else {
					return error('(${@FILE_LINE}) could not locate ${fqid} in program')
				}
			}
			else {
				return error('(${@FILE_LINE}) invalid compile time ident ${expr.ident}')
			}
		}
	}

	c.resolve_run_in_expr(mut decl_stmt.value)!
}

// comptime_load returns an array of `ast.AST` `ast.Stmt` nodes loaded from the file (`string`) argument of `$load`.
fn (mut c Cat) comptime_load(stmt ast.CompTimeStmt) ![]ast.Stmt {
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
			w_errors += errors.pretty(facts, err_item) + '\n'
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
			w_errors += errors.pretty(facts, err_item) + '\n'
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

	return file_code_ast.body
}

fn locate_fn_bytecode(f &Facts, mod_name string, fn_name string) ?bc.Fn {
	if mod_fn := f.fn_cache[mod_name] {
		return locate_fn(mod_fn, fn_name)
	}
	return none
}

fn locate_fn(f bc.Fn, fn_name string) ?bc.Fn {
	if f.name == fn_name {
		return f
	}
	for value in f.chunk.constants {
		if value is bc.Fn {
			return locate_fn(value, fn_name)
		}
	}
	return none
}
