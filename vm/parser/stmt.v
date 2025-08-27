module parser

import w
import w.token
// import w.vm.chunk { OpCode }

pub fn (mut p Parser) decl() {
	p.stmt()
}

pub fn (mut p Parser) stmt() {
	cur := p.cur
	// kind := cur.kind

	if cur.kind == .key_assert {
		p.assert_stmt()
		return
	}

	if p.check(.ident) {
		if cur.lexeme in w.print_identifiers {
			p.print_stmt()
		} else {
			p.decl_stmt()
		}
		return
	} else if p.check(.eof) {
		return
	}

	p.expr_stmt()
}

pub fn (mut p Parser) assert_stmt() {
	tok := p.cur
	start_pos := tok.pos()
	if tok.kind != .key_assert {
		p.error_stmt('(${@FILE_LINE}) expected "assert" got "${tok.lexeme}"',
			pos: start_pos
		)
	}
	p.next()
	p.expr()
	p.emit_op(.assert)
}

pub fn (mut p Parser) print_stmt() {
	tok := p.cur
	start_pos := tok.pos()
	if tok.lexeme !in w.print_identifiers {
		p.error_stmt('(${@FILE_LINE}) encountered unsupported print statement',
			pos: start_pos
		)
		return
	}
	p.next()

	p.expect(.lpar) or {
		p.error_stmt('(${@FILE_LINE}) could not parse print statement ${err.msg()}',
			pos: start_pos
		)
		return
	}

	p.expr()

	p.expect(.rpar) or {
		p.error_stmt('(${@FILE_LINE}) could not parse print statement ${err.msg()}',
			pos: start_pos
		)
		return
	}

	p.emit_op(.println)
}

pub fn (mut p Parser) var() int {
	// parseVariable
	p.expect(.ident) or {
		p.error_stmt('(${@FILE_LINE}) could not parse variable identifier ${err.msg()}',
			pos: p.cur.pos()
		)
		return -1
	}

	// return identifierConstant(&parser.previous);
	return p.ident_constant(p.prev)
}

pub fn (mut p Parser) ident_constant(tok token.Token) int {
	// return identifierConstant(&parser.previous);
	return p.chunk.write_constant(tok.lexeme, tok.pos().line)
}

pub fn (mut p Parser) define_var(index int) {
	p.emit_op_byte(.define_global, u8(index))
}

pub fn (mut p Parser) decl_stmt() {
	tok := p.cur
	global_index := p.var() // parseVariable
	assert global_index >= 0 && global_index < 256, 'TODO index stuff ...'
	if p.match(.decl_assign) {
		// varDeclaration
		p.expr()

		p.define_var(global_index)
		// p.emit_op_byte(.get_global, u8(global_index))
		// p.emit_op_byte(.set_global, u8(global_index))
		// p.emit_op(.pop)
		return
	} else if p.match(.colon_colon) {
		p.expr()
		p.define_var(global_index) // TODO: define *const* / immutable var
		return
	}
	//  else if p.match(.assign) {
	// 	p.expr()
	// 	p.emit_op_byte(.set_global, u8(global_index))
	// 	return
	// }

	p.error_stmt('(${@FILE_LINE}) could not parse declaration statement',
		pos: tok.pos()
	)
}

pub fn (mut p Parser) expr_stmt() {
	p.expr()
	p.emit_op(.pop)
}
