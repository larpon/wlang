// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast

// set_program_args makes the builtin `__program_args` return the `-d __w_args` value, after `builtin` is imported.
fn (mut c Cat) set_program_args() {
	value := c.env.define(w.c_program_args_define) or { return }
	mut builtin_ast := c.facts.modules[w.c_builtin_ident] or {
		panic('(${@FILE_LINE}) `${w.c_builtin_ident}` is not imported')
	}
	for stmt_id in builtin_ast.body {
		stmt := builtin_ast.stmt(stmt_id)
		if stmt !is ast.DeclStmt {
			continue
		}
		decl := stmt as ast.DeclStmt
		if decl.ident != w.c_program_args_fn_ident {
			continue
		}
		fn_expr := builtin_ast.expr(decl.value) as ast.FnExpr
		block := builtin_ast.stmt(fn_expr.body) as ast.BlockStmt
		ret := builtin_ast.stmt(block.body[0]) as ast.ReturnStmt
		lit := builtin_ast.expr(ret.expr) as ast.BasicLitExpr
		builtin_ast.set_expr(ret.expr, ast.BasicLitExpr{
			...lit
			value: value
		})
		c.facts.modules[w.c_builtin_ident] = builtin_ast
		return
	}
	panic('(${@FILE_LINE}) no `${w.c_program_args_fn_ident}` fn in `${w.c_builtin_ident}`')
}
