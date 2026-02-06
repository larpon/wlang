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
		BreakStmt, ContinueStmt, ErrorStmt, SemicolonStmt {}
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

@[params]
pub struct ErrorConfig {
pub:
	pos     w.Pos
	details w.Details
}

pub fn (mut a AST) error(msg string, error_config ErrorConfig) {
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

	a.errors << w.WError{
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

pub fn no_stmt(hint string) Stmt {
	return ErrorStmt{
		value: w.WError{
			text:    'undefined statement'
			details: w.Details{
				text: hint
			}
		}
	}
}

pub fn no_expr(hint string) Expr {
	return ErrorExpr{
		value: w.WError{
			text:    'undefined statement'
			details: w.Details{
				text: hint
			}
		}
	}
}
