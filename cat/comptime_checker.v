// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.types

$if time_cat ? || time_all ? {
	import time
}

// comptime_checker runs CAT checks that can be done *before* the `comptime` stage.
// NOTE: there should never be redundant checks run here and in the final checker stage.
// See also: @Cat.checker
fn (mut c Cat) comptime_checker(mut code_ast ast.AST, config CheckerConfig) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}

	c.check_fn_return_types(mut code_ast, code_ast.body)
}

// check_fn_return_types validates that `return <expr>` can be assigned it's enclosing function's declared return type.
pub fn (mut c Cat) check_fn_return_types(mut code_ast ast.AST, body []ast.StmtId) {
	for stmt_id in body {
		c.check_fn_return_types_stmt(mut code_ast, code_ast.stmt(stmt_id))
	}
}

fn (mut c Cat) check_fn_return_types_stmt(mut code_ast ast.AST, stmt ast.Stmt) {
	match stmt {
		ast.DeclStmt {
			val := code_ast.expr(stmt.value)
			if val is ast.FnExpr {
				if _ := val.foreign_lib {
					return
				}
				saved := c.checker.current_fn_return_type
				c.checker.current_fn_return_type = val.return_type
				block := code_ast.stmt(val.body)
				if block is ast.BlockStmt {
					c.check_fn_return_types(mut code_ast, block.body)
				}
				c.checker.current_fn_return_type = saved
			}
		}
		ast.BlockStmt {
			c.check_fn_return_types(mut code_ast, stmt.body)
		}
		ast.ForStmt {
			c.check_fn_return_types_stmt(mut code_ast, code_ast.stmt(stmt.body))
		}
		ast.ContextPushStmt {
			c.check_fn_return_types_stmt(mut code_ast, code_ast.stmt(stmt.body))
		}
		ast.ExprStmt {
			c.check_fn_return_types_expr(mut code_ast, code_ast.expr(stmt.expr))
		}
		ast.ReturnStmt {
			c.check_return_stmt(mut code_ast, stmt)
		}
		else {}
	}
}

fn (mut c Cat) check_fn_return_types_expr(mut code_ast ast.AST, expr ast.Expr) {
	match expr {
		ast.IfExpr {
			c.check_fn_return_types_stmt(mut code_ast, code_ast.stmt(expr.body))
			for elseif in expr.elseif {
				c.check_fn_return_types_stmt(mut code_ast, code_ast.stmt(elseif.body))
			}
			if expr.else != ast.c_nothing {
				c.check_fn_return_types_stmt(mut code_ast, code_ast.stmt(expr.else))
			}
		}
		else {}
	}
}

fn (c &Cat) check_return_stmt(mut code_ast ast.AST, stmt ast.ReturnStmt) {
	expected := c.checker.current_fn_return_type or { return }
	if stmt.expr == ast.c_nothing {
		return
	}
	if expected is types.Void {
		return
	}
	expr := code_ast.expr(stmt.expr)
	actual := c.infer_type(code_ast, expr) or { return }
	if !actual.can_be_assigned_to(expected) {
		code_ast.errors << w.make_error(.cat, 'cannot return value of type `${actual.ident()}` from function declared to return `${expected.ident()}`. Use an explicit cast like `${expected.ident()}(<expr>)`',
			pos: stmt.pos
		)
	}
}
