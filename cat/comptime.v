module cat

import os
import w
import w.vm
import w.ast
import w.lexer
import w.parser
// import w.facts as _
// import w.types
import w.bytecode as bc

$if time_cat ? || time_all ? {
	import time
}

pub fn (mut c Cat) comptime(mut program ast.AST) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	if c.facts.stats.comptime_expr == 0 {
		return
	}

	c.imports(mut program)!

	mut nc := vm.make_compiler(vm.CompilerConfig{ facts: c.facts })

	nc.init(.script)
	nc.compile(program)!
	num_locals := nc.symbols().len
	chunk := nc.chunk()
	// if nc.errors.len > 0 {
	// 	mut errors := ''
	// 	for e in nc.errors {
	// 		errors += e.msg() + '\n'
	// 		// v.errors << e
	// 	}
	// 	return error(errors.trim('\n'))
	// }
	nc.shutdown()
	fun := bc.Fn{
		arity:      0
		chunk:      chunk
		name:       w.c_program_fn_ident
		num_locals: num_locals
	}
	ctc := CompileTimeConfig{
		bytecode: fun
	}
	// dump(fun)

	c.mode = .compile_time_execution
	c.facts.reset_key()
	for mut stmt in program.body {
		c.comptime_stmt(mut stmt, ctc)!
	}
}

pub fn (mut c Cat) imports(mut program ast.AST) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	if c.facts.stats.comptime_expr == 0 {
		return
	}

	c.facts.reset_key()
	for i := 0; i < program.body.len; i++ {
		stmt := program.body[i]
		if stmt is ast.ExprStmt {
			expr := stmt.expr
			if expr is ast.CompTimeExpr {
				if expr.ident == .import {
					// dump(expr)
					mod := (expr.expr as ast.IdentExpr).value
					defer {
						program.body.delete(i)
						c.facts.stats.comptime_expr--
					}
					if _ := c.facts.modules[mod] {
						continue
					}

					module_path := os.join_path(@VMODROOT, 'modules', mod)
					module_file := os.join_path(module_path, '${mod}.w')
					if !os.is_dir(module_path) {
						return error('Expected to find module directory "${module_path}" for module "${mod}"')
					}
					if !os.is_file(module_file) {
						return error('Expected to find module file "${module_file}" for module "${mod}"')
					}

					source_code := os.read_file(module_file)!
					$if dump_source ? {
						eprintln('> cat compile module "${mod}" source code:')
						eprintln(source_code)
					}

					mut l := lexer.make(source: source_code, file: module_file)
					tokens := l.lex_all()
					if l.errors.len > 0 {
						mut errors := ''
						for e in l.errors {
							errors += e.msg() + '\n'
							// v.errors << e
						}
						return error(errors.trim('\n'))
					}

					// mut facts := Facts.new()
					c.facts.module_key(mod)
					// dump(p.facts.key)

					mut p := parser.make(
						tokens: tokens
						source: l.buffer
						file:   module_file
						facts:  c.facts
					)

					mut program_ := p.parse()!
					$if dump_ast ? {
						eprintln('> cat parsed module "${mod}" AST:')
						program_.dump()
					}
					if p.errors.len > 0 {
						mut errors := ''
						for e in p.errors {
							errors += e.msg() + '\n'
							// v.errors << e
						}
						return error(errors.trim('\n'))
					}

					// mut acat := make(facts: c.facts)
					// c.complete_types(mut program_) or { panic(err) }
					// c.comptime(mut program_) or { panic(err) }
					// acat.finalize(mut program_)
					c.finalize(mut program_)
					if program_.errors.len > 0 {
						mut errors := ''
						for e in program_.errors {
							errors += e.msg() + '\n'
							// v.errors << e
						}
						return error(errors.trim('\n'))
					}

					$if dump_module ? {
						eprintln('> cat final module "${mod}" AST:')
						program_.dump()
					}
					module_ := ast.AST{
						type:     .module
						body:     program_.body.clone()
						errors:   program_.errors.clone()
						scope_id: program.scope_id
					}

					c.facts.default_key()

					c.facts.modules[mod] = module_

					// dump(module_)
					// dump(c.facts)
				}
			}
		}
	}

	c.mode = .imports
	c.facts.reset_key()
	for mut stmt in program.body {
		c.comptime_stmt(mut stmt)!
	}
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
		else {
			panic('(${@FILE_LINE}) unimplemented stmt: ${stmt}')
		}
	}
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
	// 		if fun := locate_fn(config.bytecode, var_ident) {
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
				fn_name := callee.value
				if fun := locate_fn(config.bytecode, fn_name) {
					// dump(fun)
					closure := bc.Closure{
						fun: fun
					}
					mut v := vm.make()
					// fn call_and_run(mut v vm.VM, closure bc.Closure, c vm.CompilerConfig) !vm.Result {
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
					cc := vm.CompilerConfig{
						facts: c.facts
					}
					v.run(closure, cc)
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
					return error('(${@FILE_LINE}) could not locate ${fn_name} in program')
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
