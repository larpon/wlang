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

pub fn (mut c Cat) comptime(mut code_ast ast.AST) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	if c.facts.stats.comptime_expr + c.facts.stats.comptime_stmt == 0 {
		return
	}

	mut nc := vm.make_compiler(vm.CompilerConfig{ facts: c.facts })

	nc.init(.script)
	nc.compile(code_ast)!
	num_locals := nc.get_peak_symbol_definitions()
	chunk := nc.chunk()
	// if nc.errors.len > 0 {
	// 	mut errors := ''
	// 	for e in nc.errors {
	// 		errors += e.msg() + '\n'
	// 		// v.errors << e
	// 	}
	// 	return error(errors.trim('\n'))
	// }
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

	ctc := CompileTimeConfig{}

	c.mode = .compile_time_execution
	c.facts.reset_key(counts: true)
	for mut stmt in code_ast.body {
		c.comptime_stmt(mut stmt, ctc)!
	}
}

pub fn (mut c Cat) imports(mut code_ast ast.AST) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	if c.facts.stats.comptime_stmt == 0 {
		return
	}

	// dump(c.facts.stats.comptime_stmt)
	mut nc := vm.make_compiler(vm.CompilerConfig{ facts: c.facts })
	nc.init(.script)

	// TODO: make no_stmt/0 and no_expr/0 parser methods take args so they can be traced somehow:
	// See output of: `v -g -d dump_source run cmd/w.v tests/vm/compile_time_if_stmt_with_main.w`

	// if code_ast.type == .program {
	// code_ast.dump()
	// }

	// eprintln('1st PASS')
	c.facts.reset_key(counts: true)
	for i := 0; i < code_ast.body.len; i++ {
		stmt := code_ast.body[i]
		match stmt {
			ast.CompTimeStmt {
				match stmt.ident {
					.import {
						// dump(stmt)
						module_ident := ((stmt.stmt as ast.ExprStmt).expr as ast.IdentExpr).value
						c.facts.stats.comptime_stmt--
						defer {
							code_ast.body.delete(i)
						}
						if _ := c.facts.modules[module_ident] {
							continue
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

						// mut facts := Facts.new()
						c.facts.module_key(module_ident)
						// dump(p.facts.key)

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
					.if {
						// dump(stmt)
						if_stmt := (stmt.stmt as ast.IfStmt)
						// dump(if_stmt)
						ident := (if_stmt.cond as ast.IdentExpr)
						// dump(c.facts.scopes)
						type, _ := c.facts.find_var_or_error(ident.value, ScopeKey.from_id(ident.scope_id)) or {
							return error('(${@FILE_LINE}) error: ${err.msg()}. W only supports refering constants at compile time. Constant "${ident.value}" was not found')
						}

						mut c_nc := vm.Compiler{
							...nc
						}
						c_nc.stmt(ast.Stmt(ast.ExprStmt{
							expr: ident
						}))
						// if nc.errors.len > 0 {
						// 	mut errors := ''
						// 	for e in nc.errors {
						// 		errors += e.msg() + '\n'
						// 		// v.errors << e
						// 	}
						// 	return error(errors.trim('\n'))
						// }
						closure := bc.Closure{
							fun: bc.Fn{
								arity:      0
								chunk:      c_nc.chunk()
								name:       '<temporary \$if ${ident.value}>'
								num_locals: c_nc.get_peak_symbol_definitions()
							}
						}
						mut v := vm.make()
						v.stack_push(closure)
						v.call(closure, closure.fun.arity) or {
							// c.error('running function "${fn_ident}" at compile time failed: ${err.msg()}',
							// 	pos: ident_expr.pos
							// )
							// return
						}
						// cc := vm.CompilerConfig{
						// 	facts: c.facts
						// }
						v.run(closure)
						// res := v.run(closure, cc)
						value := v.stack_last_popped()
						// dump(closure)
						if type.type.w() == .bool {
							bc_value := value as bool
							if bc_value {
								code_ast.body.delete(i)
								c.facts.stats.comptime_stmt--
								for if_body_stmt in (if_stmt.body as ast.BlockStmt).body {
									code_ast.body.insert(i, if_body_stmt)
								}
							}
						} else {
							panic('(${@FILE_LINE}) Oooof... WIP here')
						}
						// if res != .ok {
						// 	if v.errors.len > 0 {
						// 		mut errors := ''
						// 		for e in v.errors {
						// 			errors += e.msg() + '\n'
						// 		}
						// 		c.error(errors.trim('\n'))
						// 		return
						// 	}
						// }
						// dump(res)
						// value := expr.value.int()
						// dump(value)
						// decl_stmt.value = ast.Expr(ast.IntegerLitExpr{
						// 	pos:   var_value.pos
						// 	value: value.literal()
						// })
						// dump(nc)
						// dump(type)
					}
					else {}
				}
			}
			ast.DeclStmt {
				if stmt.hints.has(.compile_time_const) {
					if stmt.value is ast.FnExpr {
						if stmt.value.scope_id() == w.c_main_fn_scope_id {
							// TODO: here we need to look up if a functions dependants are ignored (no `.compile_time_const`),
							// that can be done via the graph resolved for dependencies and maintaining a blacklist of idents
							// having no `.compile_time_const`
							continue
						}
					}
					// eprintln('Compiling declaration ${stmt.ident}')
					nc.compile(ast.Stmt(stmt))!
					// chunk := nc.chunk()
				}
			}
			ast.StructDeclStmt {
				if stmt.hints.has(.compile_time_const) {
					// eprintln('Compiling struct declaration ${stmt.ident}')
					nc.compile(ast.Stmt(stmt))!
					// chunk := nc.chunk()
				}
			}
			else {}
			// dump(stmt)
		}
	}

	// if code_ast.type == .program {
	// 	code_ast.dump()
	// }
	// num_locals := nc.get_peak_symbol_definitions()
	// chunk := nc.chunk()
	// if nc.errors.len > 0 {
	// 	mut errors := ''
	// 	for e in nc.errors {
	// 		errors += e.msg() + '\n'
	// 		// v.errors << e
	// 	}
	// 	return error(errors.trim('\n'))
	// }
	// name := match code_ast.type {
	// 	.program { w.c_program_fn_ident }
	// 	.module { w.c_module_fn_ident }
	// }
	nc.shutdown()
	// c.tl_vm_compiler = nc
	// fun := bc.Fn{
	// 	arity:      0
	// 	chunk:      chunk
	// 	name:       name
	// 	num_locals: num_locals
	// }

	// eprintln('2nd PASS')

	nc = vm.make_compiler(vm.CompilerConfig{ facts: c.facts })
	nc.init(.script)

	if c.facts.stats.comptime_stmt > 0 {
		c.facts.reset_key(counts: true)
		for i := 0; i < code_ast.body.len; i++ {
			stmt := code_ast.body[i]
			if stmt is ast.CompTimeStmt {
				if stmt.ident == .import {
					// dump(stmt)
					module_ident := ((stmt.stmt as ast.ExprStmt).expr as ast.IdentExpr).value
					c.facts.stats.comptime_stmt--
					defer {
						code_ast.body.delete(i)
					}
					if _ := c.facts.modules[module_ident] {
						continue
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

					// mut facts := Facts.new()
					c.facts.module_key(module_ident)
					// dump(p.facts.key)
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
				} else if stmt.ident == .if {
					return error('(${@FILE_LINE}) all compile time `\$if ... {` statements should have been resolved at this point')
				}
			} else {
				match stmt {
					ast.DeclStmt {
						if stmt.hints.has(.compile_time_const) {
							if stmt.value is ast.FnExpr {
								if stmt.value.scope_id() == w.c_main_fn_scope_id {
									// TODO: here we need to look up if a functions dependants are ignored (no `.compile_time_const`),
									// that can be done via the graph resolved for dependencies and maintaining a blacklist of idents
									// having no `.compile_time_const`
									continue
								}
							}
							// eprintln('Compiling declaration ${stmt.ident}')
							nc.compile(ast.Stmt(stmt))!
							// chunk := nc.chunk()
						}
					}
					ast.StructDeclStmt {
						if stmt.hints.has(.compile_time_const) {
							// eprintln('Compiling struct declaration ${stmt.ident}')
							nc.compile(ast.Stmt(stmt))!
							// chunk := nc.chunk()
						}
					}
					else {}
				}
				// dump(stmt)
			}
		}
	}

	// if code_ast.type == .program {
	// 	code_ast.dump()
	// }
	// if nc.errors.len > 0 {
	// 	mut errors := ''
	// 	for e in nc.errors {
	// 		errors += e.msg() + '\n'
	// 		// v.errors << e
	// 	}
	// 	return error(errors.trim('\n'))
	// }

	// eprintln('3rd PASS')
	c.tl_vm_compiler = nc

	c.mode = .imports
	c.facts.reset_key(counts: true)
	for mut stmt in code_ast.body {
		c.comptime_stmt(mut stmt)!
	}
	// if code_ast.type == .program {
	// 	code_ast.dump()
	// }
}

pub fn (mut c Cat) comptime_expr(mut expr ast.Expr, config CompileTimeConfig) ! {
	c.facts.scope_enter(expr)
	defer { c.facts.scope_leave(expr) }
	match mut expr {
		ast.FnExpr {
			mut block := expr.body as ast.BlockStmt
			for mut stmt in block.body {
				c.comptime_stmt(mut stmt, config)!
			}
		}
		ast.InfixExpr {
			c.comptime_expr(mut expr.left, config)!
			c.comptime_expr(mut expr.right, config)!
		}
		ast.MemberExpr {
			c.comptime_expr(mut expr.left, config)!
		}
		// ast.CompTimeExpr {}
		else {}
	}
}

pub fn (mut c Cat) comptime_stmt(mut stmt ast.Stmt, config CompileTimeConfig) ! {
	c.facts.scope_enter(stmt)
	defer { c.facts.scope_leave(stmt) }
	mut o_stmt := stmt
	match mut stmt {
		ast.BreakStmt, ast.ContinueStmt, ast.SemicolonStmt {}
		ast.BlockStmt {
			for mut stm in stmt.body {
				c.comptime_stmt(mut stm, config)!
			}
		}
		ast.ExprStmt {
			c.comptime_expr(mut stmt.expr, config)!
		}
		ast.IfStmt {
			c.comptime_expr(mut stmt.cond, config)!
			c.comptime_stmt(mut stmt.body, config)!
			for mut elif in stmt.elseif {
				c.comptime_expr(mut elif.cond, config)!
				c.comptime_stmt(mut elif.body, config)!
			}
			if mut el := stmt.else {
				c.comptime_stmt(mut el, config)!
			}
		}
		ast.ForStmt {
			if mut init := stmt.init {
				c.comptime_stmt(mut init, config)!
			}
			if mut cond := stmt.cond {
				c.comptime_expr(mut cond, config)!
			}
			if mut incr := stmt.incr {
				c.comptime_expr(mut incr, config)!
			}
			c.comptime_stmt(mut stmt.body, config)!
		}
		ast.DeclStmt {
			// c.comptime_expr(mut stmt.value, config)!
			c.comptime_decl_stmt(mut stmt, config)!
		}
		ast.StructDeclStmt {
			for mut field in stmt.fields {
				if mut def := field.default {
					c.comptime_expr(mut def, config)!
				}
			}
		}
		ast.AssertStmt {
			c.comptime_expr(mut stmt.expr, config)!
		}
		ast.PrintStmt {
			c.comptime_expr(mut stmt.expr, config)!
		}
		ast.ReturnStmt {
			if mut rv := stmt.expr {
				c.comptime_expr(mut rv, config)!
			}
		}
		ast.CompTimeStmt {
			// dump(stmt)
			match stmt.ident {
				.import {
					return error('Unexpected "\$import" TODO TODO :(')
				}
				.if {
					// dump(stmt)
					if_stmt := (stmt.stmt as ast.IfStmt)
					// dump(if_stmt)
					ident := (if_stmt.cond as ast.IdentExpr)
					// dump(c.facts.scopes)
					type, _ := c.facts.find_var_or_error(ident.value, ScopeKey.from_id(ident.scope_id)) or {
						return error('(${@FILE_LINE}) error: ${err.msg()}. W only supports refering constants at compile time. Constant "${ident.value}" was not found')
					}

					mut c_nc := vm.Compiler{
						...c.tl_vm_compiler
					}
					c_nc.stmt(ast.Stmt(ast.ExprStmt{
						expr: ident
					}))
					// if c_nc.errors.len > 0 {
					// 	mut errors := ''
					// 	for e in c_nc.errors {
					// 		errors += e.msg() + '\n'
					// 		// v.errors << e
					// 	}
					// 	return error(errors.trim('\n'))
					// }
					closure := bc.Closure{
						fun: bc.Fn{
							arity:      0
							chunk:      c_nc.chunk()
							name:       '<temporary \$if ${ident.value}>'
							num_locals: c_nc.get_peak_symbol_definitions()
						}
					}
					// leave_stack_on_last_return: true
					mut v := vm.make()
					v.stack_push(closure)
					v.call(closure, closure.fun.arity) or {
						// c.error('running function "${fn_ident}" at compile time failed: ${err.msg()}',
						// 	pos: ident_expr.pos
						// )
						// return
					}
					v.run(closure)
					// res := v.run(closure, cc)
					value := v.stack_last_popped()
					// dump(closure)
					// dump(v)
					if type.type.w() == .bool {
						bc_value := value as bool
						if bc_value {
							o_stmt = if_stmt.body
							c.facts.stats.comptime_stmt--
							c.comptime_stmt(mut o_stmt, config)!
						}
					} else {
						panic('(${@FILE_LINE}) Oooof... WIP here')
					}
				}
				.load {
					defer {
						c.facts.stats.comptime_stmt--
					}
					// TODO: this can be made into a CAT method and probably be reused in top-level `$load <expr>` compile time scenarios
					str_expr := ((stmt.stmt as ast.ExprStmt).expr as ast.StringExpr)
					// NOTE: interpolated string can not be used
					mut code_file_path := str_expr.value
					if !str_expr.hints.has(.compile_time_const) {
						return error('(${@FILE_LINE}) "\$load" argument "${code_file_path}" is not a constant string')
						// code_ast.error('(${@FILE_LINE}) "\$load" argument "${code_file_path}" is not a constant string',
						// 	pos: str_expr.pos
						// )
						// return
					}

					if code_file_path.starts_with('.${os.path_separator}')
						|| code_file_path.starts_with('..${os.path_separator}') {
						input_loaded_from := c.facts.get_input(stmt.pos.input_id) or {
							return error('(${@FILE_LINE}) failed loading relative file "${code_file_path}": ${err.msg()}')
							// code_ast.error('(${@FILE_LINE}) failed loading relative file "${code_file_path}": ${err.msg()}',
							// 	pos: str_expr.pos
							// )
							// return
						}
						assert input_loaded_from.type == .file
						code_file_path = os.real_path(os.join_path(input_loaded_from.source.all_before_last(os.path_separator),
							code_file_path))
					}

					// NOTE: "mut facts := c.facts" does not work for a couple of reasons I can think of:
					// * "facts.solver" gets reset when parsing starts (because of p.mode(s)) - so loaded code will not get registered in the solver
					// * if parsed as program something errors with "V panic: (compiler_stmt.v) unexpected ErrorStmt encountered during bytecode compilation"
					//   *after* the CAT finalize stage??
					// mut facts := c.facts

					mut facts := Facts.new()
					defer { unsafe { free(facts) } }

					// module_file := os.join_path(module_path, '${module_ident}.w')
					if !os.is_file(code_file_path) {
						return error('(${@FILE_LINE}) Expected to find file "${code_file_path}" for "\$load" statement')
						// code_ast.error('(${@FILE_LINE}) Expected to find file "${code_file_path}" for "\$load" statement',
						// 	pos: str_expr.pos
						// )
						// return
					}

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
						for error in l.errors {
							w_errors += errors.pretty(facts, error) + '\n'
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
					// file_code_ast.type = .module
					$if dump_ast ? {
						eprintln('> cat ${@FN} load file "${code_file_path}" AST:')
						file_code_ast.dump()
					}
					if p.errors.len > 0 {
						mut w_errors := ''
						for error in p.errors {
							w_errors += errors.pretty(facts, error) + '\n'
						}
						return error(w_errors.trim('\n'))
					}

					c.facts.merge(facts) or {
						return error('(${@FILE_LINE}) error in \$load "${code_file_path}" while merging facts: ${err.msg()}')
					}

					// c.finalize(mut file_code_ast)
					// if file_code_ast.errors.len > 0 {
					// 	mut w_errors := ''
					// 	for error in file_code_ast.errors {
					// 		w_errors += errors.pretty(facts, error) + '\n'
					// 	}
					// 	return error(w_errors.trim('\n'))
					// }

					$if dump_load ? {
						eprintln('> cat ${@FN} load file "${code_file_path}" AST:')
						file_code_ast.dump()
					}
					o_stmt = ast.BlockStmt{
						pos:       stmt.pos
						body:      file_code_ast.body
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

pub fn (mut c Cat) comptime_decl_stmt(mut decl_stmt ast.DeclStmt, config CompileTimeConfig) ! {
	if c.mode == .imports {
		value := decl_stmt.value
		if value is ast.MemberExpr {
			if value.left is ast.IdentExpr {
				module_ident := value.left.value
				if mod := c.facts.modules[module_ident] {
					for mod_stmt in mod.body {
						if mod_stmt is ast.DeclStmt {
							if mod_stmt.ident == value.ident {
								if mod_stmt.value.is_literal() {
									// dump(mod_stmt)
									decl_stmt.value = mod_stmt.value
									break
								}
							}
						}
					}
				}
			}
		}
		c.comptime_expr(mut decl_stmt.value, config)!
	}

	if c.mode != .compile_time_execution {
		return
	}
	//
	// var_ident := decl_stmt.ident
	var_value := decl_stmt.value
	// var_scope_id := decl_stmt.scope
	// if var_value is ast.FnExpr {
	// 	if !var_value.is_method && var_ident != w.c_main_fn_ident {
	// 		if fun := locate_fn_bytecode(config.bytecode, var_ident) {
	// 		} else {
	// 			return error('(${@FILE_LINE}) could not locate ${var_ident} in program')
	// 		}
	// 	}
	// }

	if var_value is ast.CompTimeExpr {
		expr := var_value
		match expr.ident {
			.run {
				// dump(expr)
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
						c.facts.stats.comptime_expr--
						c.facts.update_usage(parent_scope_id, fqid,
							ct_calls: -1
						)
					}
					closure := bc.Closure{
						fun: fun
					}
					mut v := vm.make()
					// fn call_and_run(mut v vm.VM, closure bc.Closure, c vm.CompilerConfig, facts) !vm.Result {
					v.stack_push(closure)
					// TODO: this might have to be in reverse order, untested
					for arg_expr in call_expr.args {
						match arg_expr {
							ast.IntegerLitExpr {
								v.stack_push(arg_expr.value.int())
							}
							else {
								// c.error('expecting literals only as arguments when running functions like "${fn_ident}" at compile time',
								// 	pos: arg_expr.pos
								// )
								// return
							}
						}
					}
					v.call(closure, closure.fun.arity) or {
						// c.error('running function "${fn_ident}" at compile time failed: ${err.msg()}',
						// 	pos: ident_expr.pos
						// )
						// return
					}
					v.run(closure)
					// res := v.run(closure, cc)
					value := v.stack_last_popped()
					// dump(value)
					// if res != .ok {
					// 	if v.errors.len > 0 {
					// 		mut errors := ''
					// 		for e in v.errors {
					// 			errors += e.msg() + '\n'
					// 		}
					// 		c.error(errors.trim('\n'))
					// 		return
					// 	}
					// }
					// dump(res)
					// value := expr.value.int()
					// dump(value)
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

	// mut scope := facts.scope(facts.key)

	c.comptime_expr(mut decl_stmt.value, config)!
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
