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

	if p.check(.ident) {
		if cur.lexeme in w.print_identifiers {
			p.print_stmt()
		} else {
			p.decl_stmt()
		}
	} else if p.check(.eof) {
		return
	} else {
		p.expr_stmt()
	}
	// match kind {
	// 	.eof {
	// 		break
	// 	}
	// 	.number, .dash, .not, .lpar, .plus, .star, .slash, .key_true, .key_false, .string {
	// 		p.expr()
	// 	}
	// 	else {
	// 		panic('TODO: token.Kind "${kind}" not implemented')
	// 	}
	// }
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

	if p.match(.decl_assign) {
		p.expr()
		// dump(p)
		p.define_var(global_index)
		// val_index := p.var()
		// p.emit_op_byte(.set_global, u8(val_index))
		// p.emit_constant(p.prev.lexeme)
		return
	}
	if p.match(.assign) {
		p.expr()
		// dump(p)
		p.emit_op_byte(.set_global, u8(global_index))
		// p.define_var(global_index)
		return
	}

	// if p.match(.colon_colon) {
	// 	return
	// } else if p.match(.decl_assign) {
	// 	p.define_var(global_index)
	// 	// p.expr()
	// 	// p.emit_op_byte(.set_global, u8(global_index))
	// 	return
	// }
	p.error_stmt('(${@FILE_LINE}) could not parse declaration statement',
		pos: tok.pos()
	)
	// p.stmt()
}

pub fn (mut p Parser) expr_stmt() {
	p.next()
	p.expr()
	p.emit_op(.pop)
}
