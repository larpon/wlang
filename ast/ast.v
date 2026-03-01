// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

import w

pub type Node = Expr | Stmt | AST

pub enum ASTType {
	program
	module
}

@[flag]
pub enum Hints {
	const
	compile_time_const
}

pub struct AST {
pub mut:
	type ASTType
	body []Stmt
	// modules  map[string]AST
	errors   []w.WError
	scope_id string
}

pub type FnVisitNode = fn (mut AST, mut Node, voidptr) FnVisitControl // TODO: probably not needed, maybe just a bool, maybe nothing ¯\_(ツ)_/¯

pub struct FnVisitControl {
pub mut:
	stop bool
}

pub fn (a &AST) dump() {
	eprintln('=== AST ${a.scope_id} (${a.type}) ===')
	// for _, module_ast in a.modules {
	// 	module_ast.dump()
	// }
	for stmt in a.body {
		eprintln('${stmt}')
	}
}

pub fn (a &AST) scope_string() string {
	mut body := ''
	for stmt in a.body {
		body += '${stmt.scope_string()}'
	}
	return body
}

pub fn (a &AST) lookup_ident(ident string) ?Expr {
	for stmt in a.body {
		if expr := stmt.lookup_ident(ident) {
			return expr
		}
	}
	return none
}

pub fn (mut a AST) visit_node(mut node Node, fun FnVisitNode, ctx voidptr) {
	if fun(mut a, mut node, ctx).stop {
		return
	}
	match mut node {
		Expr {
			a.visit_expr(mut node, fun, ctx)
		}
		Stmt {
			a.visit_stmt(mut node, fun, ctx)
		}
		AST {
			for mut stmt in node.body {
				a.visit_stmt(mut stmt, fun, ctx)
			}
		}
	}
}

pub fn (mut a AST) visit_stmt(mut stmt Stmt, fun FnVisitNode, ctx voidptr) {
	if fun(mut a, mut stmt, ctx).stop {
		return
	}
	match mut stmt {
		BlockStmt {
			for mut st in stmt.body {
				a.visit_stmt(mut st, fun, ctx)
			}
		}
		DeclStmt {
			a.visit_expr(mut stmt.value, fun, ctx)
		}
		AssertStmt {
			a.visit_expr(mut stmt.expr, fun, ctx)
		}
		PrintStmt {
			a.visit_expr(mut stmt.expr, fun, ctx)
		}
		ForStmt {
			if mut nit := stmt.init {
				a.visit_stmt(mut nit, fun, ctx)
				stmt.init = nit
			}
			if mut cnd := stmt.cond {
				a.visit_expr(mut cnd, fun, ctx)
				stmt.cond = cnd
			}
			if mut inc := stmt.incr {
				a.visit_expr(mut inc, fun, ctx)
				stmt.incr = inc
			}
			a.visit_stmt(mut stmt.body, fun, ctx)
		}
		ExprStmt {
			a.visit_expr(mut stmt.expr, fun, ctx)
		}
		ReturnStmt {
			if mut e := stmt.expr {
				a.visit_expr(mut e, fun, ctx)
				stmt.expr = e
			}
		}
		IfStmt {
			a.visit_expr(mut stmt.cond, fun, ctx)
			a.visit_stmt(mut stmt.body, fun, ctx)
			for mut el in stmt.elseif {
				a.visit_expr(mut el.cond, fun, ctx)
				a.visit_stmt(mut el.body, fun, ctx)
			}
			if mut els := stmt.else {
				a.visit_stmt(mut els, fun, ctx)
				stmt.else = els
			}
		}
		BreakStmt, ContinueStmt, ErrorStmt, SemicolonStmt, ImportStmt {}
		StructDeclStmt {
			// TODO: ??
			// for field in stmt.fields {
			// 	fields += '${indents}${field.ident} ${p.type(field.type)}\n'
			// }
		}
		CompTimeStmt {
			a.visit_stmt(mut stmt.stmt, fun, ctx)
		}
	}
}

pub fn (mut a AST) visit_expr(mut expr Expr, fun FnVisitNode, ctx voidptr) {
	if fun(mut a, mut expr, ctx).stop {
		return
	}
	match mut expr {
		BoolLitExpr {}
		IntegerLitExpr {}
		FloatLitExpr {}
		StringExpr {}
		IdentExpr {}
		StructInitExpr {
			for mut kv_pairs in expr.fields {
				a.visit_expr(mut kv_pairs.key, fun, ctx)
				a.visit_expr(mut kv_pairs.value, fun, ctx)
			}
		}
		FnExpr {
			a.visit_stmt(mut expr.body, fun, ctx)
		}
		InfixExpr {
			a.visit_expr(mut expr.left, fun, ctx)
			a.visit_expr(mut expr.right, fun, ctx)
		}
		CallExpr {
			a.visit_expr(mut expr.callee, fun, ctx)
			for mut arg in expr.args {
				a.visit_expr(mut arg, fun, ctx)
			}
		}
		CompTimeExpr {
			a.visit_expr(mut expr.expr, fun, ctx)
		}
		MemberExpr {
			a.visit_expr(mut expr.left, fun, ctx)
		}
		AssignExpr {
			a.visit_expr(mut expr.left, fun, ctx)
			a.visit_expr(mut expr.right, fun, ctx)
		}
		PrefixExpr {
			a.visit_expr(mut expr.right, fun, ctx)
		}
		else {
			// panic('missing branch for "${expr.type_name()}"')
		}
	}
}

pub fn (mut a AST) error(msg string, error_config w.WErrorConfig) {
	a.errors << w.make_error(.ast, msg, error_config)

	// TODO: make logic for syncronization of parser state somehow:
	// https://craftinginterpreters.com/parsing-expressions.html#synchronizing-a-recursive-descent-parser
}

pub fn error_stmt(hint string) Stmt {
	return ErrorStmt{
		value: w.make_error(.ast, 'undefined statement',
			details: w.Details{
				text: hint
			}
		)
	}
}

pub fn error_expr(hint string) Expr {
	return ErrorExpr{
		value: w.make_error(.ast, 'undefined expression',
			details: w.Details{
				text: hint
			}
		)
	}
}
