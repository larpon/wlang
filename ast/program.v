module ast

import w

pub struct Program {
pub mut:
	body   []Stmt
	errors []w.WError
}

pub type FnVisitNode = fn (mut Program, mut Node, voidptr)

pub fn (p &Program) scope_string() string {
	mut body := ''
	for stmt in p.body {
		body += '${stmt.scope_string()}'
	}
	return body
}

pub fn (mut p Program) visit_node(mut node Node, fun FnVisitNode, ctx voidptr) {
	fun(mut p, mut node, ctx)
	match mut node {
		Expr {
			p.visit_expr(mut node, fun, ctx)
		}
		Stmt {
			p.visit_stmt(mut node, fun, ctx)
		}
		Program {
			for mut stmt in node.body {
				p.visit_stmt(mut stmt, fun, ctx)
			}
		}
	}
}

pub fn (mut p Program) visit_stmt(mut stmt Stmt, fun FnVisitNode, ctx voidptr) {
	fun(mut p, mut stmt, ctx)
	match mut stmt {
		BlockStmt {
			for mut st in stmt.body {
				p.visit_stmt(mut st, fun, ctx)
			}
		}
		DeclStmt {
			p.visit_expr(mut stmt.value, fun, ctx)
		}
		AssertStmt {
			p.visit_expr(mut stmt.expr, fun, ctx)
		}
		PrintStmt {
			p.visit_expr(mut stmt.expr, fun, ctx)
		}
		ForStmt {
			if mut nit := stmt.init {
				p.visit_stmt(mut nit, fun, ctx)
				stmt.init = nit
			}
			if mut cnd := stmt.cond {
				p.visit_expr(mut cnd, fun, ctx)
				stmt.cond = cnd
			}
			if mut inc := stmt.incr {
				p.visit_expr(mut inc, fun, ctx)
				stmt.incr = inc
			}
			p.visit_stmt(mut stmt.body, fun, ctx)
		}
		ExprStmt {
			p.visit_expr(mut stmt.expr, fun, ctx)
		}
		ReturnStmt {
			if mut e := stmt.expr {
				p.visit_expr(mut e, fun, ctx)
				stmt.expr = e
			}
		}
		IfStmt {
			p.visit_expr(mut stmt.cond, fun, ctx)
			p.visit_stmt(mut stmt.body, fun, ctx)
			for mut el in stmt.elseif {
				p.visit_expr(mut el.cond, fun, ctx)
				p.visit_stmt(mut el.body, fun, ctx)
			}
			if mut els := stmt.else {
				p.visit_stmt(mut els, fun, ctx)
				stmt.else = els
			}
		}
		BreakStmt, ContinueStmt, ErrorStmt, SemicolonStmt {}
		StructDeclStmt {
			// for field in stmt.fields {
			// 	fields += '${indents}${field.ident} ${p.type(field.type)}\n'
			// }
		}
	}
}

pub fn (mut p Program) visit_expr(mut expr Expr, fun FnVisitNode, ctx voidptr) {
	fun(mut p, mut expr, ctx)
	match mut expr {
		BoolLitExpr {}
		IntegerLitExpr {}
		FloatLitExpr {}
		StringExpr {}
		StructInitExpr {
			for mut kv_pairs in expr.fields {
				p.visit_expr(mut kv_pairs.key, fun, ctx)
				p.visit_expr(mut kv_pairs.value, fun, ctx)
			}
			for mut kv_pairs in expr.methods {
				p.visit_expr(mut kv_pairs.key, fun, ctx)
				p.visit_expr(mut kv_pairs.value, fun, ctx)
			}
		}
		FnExpr {
			if mut body := expr.body {
				p.visit_stmt(mut body, fun, ctx)
				expr.body = body
			}
		}
		else {}
	}
}
