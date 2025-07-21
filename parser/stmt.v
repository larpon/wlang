module parser

import w
import w.ast

pub fn (mut p Parser) stmt() ast.Stmt {
	tok := p.cur()

	match tok.kind {
		.key_const {
			return p.decl_stmt()
		}
		.key_assert {
			return p.assert_stmt()
		}
		.ident {
			peek_kind := p.peek(1).kind
			// dump(peek_kind)
			if peek_kind == .decl_assign {
				return p.decl_stmt()
			} else if tok.lexeme in w.print_identifiers {
				return p.print_stmt()
			}
		}
		.lcbr {
			return p.block_stmt()
		}
		// .key_fn {
		// // p.fn_decl_stmt(token.FN)
		// }
		.key_if {
			return p.if_stmt()
		}
		.key_for {
			return p.for_stmt()
		}
		.key_break {
			return p.break_stmt()
		}
		.key_continue {
			return p.continue_stmt()
		}
		// p.import_stmt(token.IMPORT)
		// p.struct_stmt(token.CLASS)
		else {}
	}
	// If nothing found above it must be an expression statement
	stmt_fn := p.stmt_lu[tok.kind] or {
		expr := any_expr(mut p, .default)
		return ast.ExprStmt{
			pos:  tok.pos()
			expr: expr
		}
	}
	return stmt_fn(mut p)
}

// block_stmt parses code like `{ ... }`.
pub fn (mut p Parser) block_stmt() ast.Stmt {
	start_pos := p.cur().pos()
	p.expect(.lcbr) or {
		p.error('(${@FILE_LINE}) error parsing start of block statement ${err.msg()}',
			pos: start_pos
		)
		return ast.ErrorStmt{
			pos:   start_pos
			value: p.last_error()
		}
	}
	mut body := []ast.Stmt{}
	for !p.done() {
		body << p.stmt()
		if p.match(.rcbr) {
			return ast.BlockStmt{
				body: body
			}
		}
	}

	p.error('(${@FILE_LINE}) could not find end of block statement', pos: start_pos)
	return ast.ErrorStmt{
		pos:   start_pos
		value: p.last_error()
	}
}

// decl_stmt parses `const x = ` or `x := `
pub fn (mut p Parser) decl_stmt() ast.Stmt {
	// tok := p.cur()

	is_const := p.match(.key_const)
	ident := p.cur()
	p.expect(.ident) or {
		p.error('(${@FILE_LINE}) could not parse declaration statement ${err.msg()}',
			pos: ident.pos()
		)
		return ast.ErrorStmt{
			pos:   ident.pos()
			value: p.last_error()
		}
	}
	tok_assign := p.cur()
	p.expect_any(.assign, .decl_assign) or {
		p.error('(${@FILE_LINE}) could not parse declaration statement ${err.msg()}',
			pos: tok_assign.pos()
		)
		return ast.ErrorStmt{
			pos:   ident.pos()
			value: p.last_error()
		}
	}

	value := p.any_expr(.default)

	typ := p.infer_type_from_expr(value)

	return ast.DeclStmt{
		pos:      ident.pos()
		ident:    ident.lexeme
		value:    value
		type:     typ
		is_const: is_const
	}
}

// assert_stmt parses `assert <expr>, <expr>`
pub fn (mut p Parser) assert_stmt() ast.Stmt {
	start_pos := p.cur().pos()
	p.expect(.key_assert) or {
		p.error('(${@FILE_LINE}) could not parse assert statement ${err.msg()}', pos: start_pos)
		return ast.ErrorStmt{
			pos:   start_pos
			value: p.last_error()
		}
	}
	expr := p.any_expr(.default)
	return ast.AssertStmt{
		pos:  start_pos
		expr: expr
	}
}

// print_stmt parses `println(<expr>)`
pub fn (mut p Parser) print_stmt() ast.Stmt {
	tok := p.cur()
	start_pos := tok.pos()
	if tok.lexeme !in w.print_identifiers {
		p.error('(${@FILE_LINE}) encountered unsupported print statement', pos: start_pos)
		return ast.ErrorStmt{
			pos:   start_pos
			value: p.last_error()
		}
	}
	p.expect(.ident) or {
		p.error('(${@FILE_LINE}) could not parse print statement ${err.msg()}', pos: start_pos)
		return ast.ErrorStmt{
			pos:   start_pos
			value: p.last_error()
		}
	}
	expr := p.grouping()
	return ast.PrintStmt{
		pos:  start_pos
		expr: expr
	}
}

// if_stmt parses `if <expr> <{block stmt}>`
pub fn (mut p Parser) if_stmt() ast.Stmt {
	start_pos := p.cur().pos()
	p.expect(.key_if) or {
		p.error('(${@FILE_LINE}) could not parse if statement ${err.msg()}', pos: start_pos)
		return ast.ErrorStmt{
			pos:   start_pos
			value: p.last_error()
		}
	}
	expr := p.any_expr(.default)

	body_stmt := p.block_stmt()

	// TODO: if else ??

	mut else_stmt := ?ast.Stmt(none)
	if p.match(.key_else) {
		else_stmt = p.block_stmt()
	}

	return ast.IfStmt{
		pos:  start_pos
		expr: expr
		stmt: body_stmt
		else: else_stmt
	}
}

// for_stmt parses `for (<expr>); (<expr>); (<expr>) <{block stmt}>`
pub fn (mut p Parser) for_stmt() ast.Stmt {
	mut pos := p.cur().pos()
	start_pos := pos
	p.expect(.key_for) or {
		p.error('(${@FILE_LINE}) could not parse for statement ${err.msg()}', pos: pos)
		return ast.ErrorStmt{
			pos:   pos
			value: p.last_error()
		}
	}
	if p.peek(1).kind == .lcbr {
		p.error('(${@FILE_LINE}) TODO: infinite for loops not implemented yet', pos: pos)
	}

	stmt_initializer := p.stmt()
	pos = p.cur().pos()
	p.expect(.semi_colon) or {
		p.error('(${@FILE_LINE}) could not parse for statement *initializer* expression ${err.msg()}',
			pos: pos
		)
		return ast.ErrorStmt{
			pos:   pos
			value: p.last_error()
		}
	}
	expr_condition := p.any_expr(.default)
	pos = p.cur().pos()
	p.expect(.semi_colon) or {
		p.error('(${@FILE_LINE}) could not parse for statement *condition* expression ${err.msg()}',
			pos: pos
		)
		return ast.ErrorStmt{
			pos:   pos
			value: p.last_error()
		}
	}
	expr_increment := p.any_expr(.default)
	// pos = p.cur().pos()

	body_stmt := p.block_stmt()

	return ast.ForStmt{
		pos:              start_pos
		stmt_initializer: stmt_initializer
		expr_condition:   expr_condition
		expr_increment:   expr_increment
		stmt:             body_stmt
	}
}

pub fn (mut p Parser) break_stmt() ast.Stmt {
	mut pos := p.cur().pos()
	p.expect(.key_break) or {
		p.error('(${@FILE_LINE}) could not parse break statement ${err.msg()}', pos: pos)
		return ast.ErrorStmt{
			pos:   pos
			value: p.last_error()
		}
	}
	return ast.BreakStmt{
		pos: pos
	}
}

pub fn (mut p Parser) continue_stmt() ast.Stmt {
	mut pos := p.cur().pos()
	p.expect(.key_continue) or {
		p.error('(${@FILE_LINE}) could not parse continue statement ${err.msg()}', pos: pos)
		return ast.ErrorStmt{
			pos:   pos
			value: p.last_error()
		}
	}
	return ast.ContinueStmt{
		pos: pos
	}
}
