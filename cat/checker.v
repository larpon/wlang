// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast

$if time_cat ? || time_all ? {
	import time
}

@[params]
pub struct CheckerConfig {}

fn (mut c Cat) checker(mut code_ast ast.AST, config CheckerConfig) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	for i, expr in code_ast.exprs {
		if i == 0 {
			continue // skip sentinel
		}
		c.check_expr(mut code_ast, expr)
	}

	for i, stmt in code_ast.stmts {
		if i == 0 {
			continue // skip sentinel
		}
		c.check_stmt(mut code_ast, stmt)
	}
}

fn (mut c Cat) check_stmt(mut code_ast ast.AST, stmt ast.Stmt) {
	match stmt {
		ast.IfStmt {
			if stmt.is_match() && stmt.else == ast.c_nothing {
				code_ast.errors << w.make_error(.cat, 'match statement must be exhaustive; add an else branch',
					pos: stmt.pos
				)
			}
		}
		else {}
	}
}

fn (mut c Cat) check_expr(mut code_ast ast.AST, expr ast.Expr) {
	match expr {
		ast.PrefixExpr {
			if expr.operator.kind == .amp {
				// address-of: & only works on identifiers
				right := code_ast.expr(expr.right)
				if right !is ast.IdentExpr {
					code_ast.errors << w.make_error(.cat, 'address-of operator "&" requires an identifier operand',
						pos: expr.pos
					)
				}
			}
		}
		else {}
	}
}
