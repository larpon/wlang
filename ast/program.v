module ast

import w

pub const c_no_stmt = Stmt{}
pub const c_no_expr = Expr{}

pub type Node = Expr | Stmt | Program

pub struct Module {
pub mut:
	body     []Stmt
	errors   []w.WError
	scope_id string
}

pub struct Program {
pub mut:
	body     []Stmt
	modules  map[string]Module
	errors   []w.WError
	scope_id string
}

pub type FnVisitNode = fn (mut Program, mut Node, voidptr) FnVisitControl // TODO: probably not needed, maybe just a bool, maybe nothing ¯\_(ツ)_/¯

pub struct FnVisitControl {
pub mut:
	stop bool
}

pub fn (p &Program) dump() {
	for stmt in p.body {
		eprintln('${stmt}')
	}
}

pub fn (p &Program) scope_string() string {
	mut body := ''
	for stmt in p.body {
		body += '${stmt.scope_string()}'
	}
	return body
}

pub fn (mut p Program) visit_node(mut node Node, fun FnVisitNode, ctx voidptr) {
	if fun(mut p, mut node, ctx).stop {
		return
	}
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
	if fun(mut p, mut stmt, ctx).stop {
		return
	}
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
			// TODO: ??
			// for field in stmt.fields {
			// 	fields += '${indents}${field.ident} ${p.type(field.type)}\n'
			// }
		}
	}
}

pub fn (mut p Program) visit_expr(mut expr Expr, fun FnVisitNode, ctx voidptr) {
	if fun(mut p, mut expr, ctx).stop {
		return
	}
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
		}
		FnExpr {
			p.visit_stmt(mut expr.body, fun, ctx)
		}
		InfixExpr {
			p.visit_expr(mut expr.left, fun, ctx)
			p.visit_expr(mut expr.right, fun, ctx)
		}
		CallExpr {
			p.visit_expr(mut expr.callee, fun, ctx)
			for mut arg in expr.args {
				p.visit_expr(mut arg, fun, ctx)
			}
		}
		CompTimeExpr {
			p.visit_expr(mut expr.expr, fun, ctx)
		}
		else {}
	}
}

@[params]
pub struct ErrorConfig {
pub:
	pos     w.Pos
	details w.Details
}

pub fn (mut p Program) error(msg string, error_config ErrorConfig) {
	details := error_config.details
	mut text := msg
	// if p.config.source.len > 0 {
	// 	// TODO: yuk-sauce but good enough for now
	// 	source := p.config.source
	// 	pos := error_config.pos
	// 	// NOTE: pos.index == start of token
	// 	mut index_of_eol_above := util.index(source, `\n`, pos.index, -1) + 1
	// 	if index_of_eol_above < 0 {
	// 		index_of_eol_above = 0
	// 	}
	// 	mut index_of_start_above := util.index(source, `\n`, index_of_eol_above, -1) - 1
	// 	excerpt_before := source#[index_of_start_above..index_of_eol_above].clone()
	//
	// 	mut index_of_eol := util.index(source, `\n`, pos.index, 1)
	// 	if index_of_eol < 0 {
	// 		index_of_eol = source.len
	// 	}
	// 	excerpt_mid := source#[index_of_eol_above..index_of_eol].clone()
	//
	// 	mut index_of_eol_below := util.index(source, `\n`, index_of_eol, 1)
	// 	excerpt_after := source#[index_of_eol..index_of_eol_below].clone()
	// 	mut excerpt := ''
	// 	if excerpt_before.len > 0 {
	// 		excerpt += unsafe { tos_clone(excerpt_before.data) }
	// 	}
	// 	if excerpt_mid.len > 0 {
	// 		excerpt += unsafe { tos_clone(excerpt_mid.data) }
	// 		excerpt_underline := ' '.repeat(pos.index - index_of_eol_above) + '~'.repeat(pos.len)
	// 		excerpt += '\n' + excerpt_underline
	// 	}
	// 	if excerpt_after.len > 0 {
	// 		excerpt += unsafe { tos_clone(excerpt_after.data) }
	// 	}
	// 	text += '\n' + excerpt
	// }

	p.errors << w.WError{
		text:     text
		location: w.Location{
			// TODO: path: if p.config.file != '' { p.config.file } else { '<memory>' }
			pos: error_config.pos
		}
		details:  details
	}

	// TODO: make logic for syncronization of parser state somehow:
	// https://craftinginterpreters.com/parsing-expressions.html#synchronizing-a-recursive-descent-parser
}
