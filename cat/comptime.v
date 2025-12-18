module cat

import w
import w.vm
import w.ast
// import w.facts as _
// import w.types

$if time_cat ? || time_all ? {
	import time
}

pub fn (mut c Cat) comptime(mut program ast.Program) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	if c.facts.stats.comptime_expr == 0 {
		return
	}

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
	fun := vm.Fn{
		arity:      0
		chunk:      chunk
		name:       w.c_program_fn_ident
		num_locals: num_locals
	}
	ctc := CompileTimeConfig{
		bytecode: fun
	}
	// dump(fun)

	c.facts.reset_key()
	for mut stmt in program.body {
		c.comptime_stmt(mut stmt, ctc)!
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
		if expr.ident == 'run' {
			// dump(expr)
			call_expr := expr.expr as ast.CallExpr
			callee := call_expr.callee as ast.IdentExpr
			fn_name := callee.value
			if fun := locate_fn(config.bytecode, fn_name) {
				// dump(fun)
				closure := vm.Closure{
					fun: fun
				}
				mut v := vm.make()
				// fn call_and_run(mut v vm.VM, closure vm.Closure, c vm.CompilerConfig) !vm.Result {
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
		} else {
			return error('(${@FILE_LINE}) invalid compile time ident ${expr.ident}')
		}
	}

	// mut scope := facts.scope(facts.key)

	c.comptime_expr(mut decl_stmt.value, config)!
}

fn locate_fn(f vm.Fn, fn_name string) ?vm.Fn {
	if f.name == fn_name {
		return f
	}
	for value in f.chunk.constants {
		if value is vm.Fn {
			return locate_fn(value, fn_name)
		}
	}
	return none
}
