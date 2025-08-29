module compiler

// import w
import w.token
import w.vm.chunk { OpCode }

pub fn (mut p Parser) expr() {
	p.precedence(.assignment)
}

pub fn number(mut p Parser, can_assign bool) {
	// lit := p.cur.lexeme
	lit := p.prev.lexeme
	// dump(lit)
	if lit.index_any('.eE') >= 0 && lit[..2] !in ['0x', '0X', '0o', '0O', '0b', '0B'] {
		// ast.FloatLitExpr
		//	value: prefix + lit
		p.emit_constant(lit.f64())
	} else {
		// ast.IntegerLitExpr
		//	value: prefix + lit
		p.emit_constant(lit.int())
	}
}

pub fn binary(mut p Parser, can_assign bool) {
	prev := p.prev
	operator_kind := prev.kind
	rule := p.get_rule(operator_kind)
	p.precedence(Precedence.from(u8(rule.precedence) + 1) or { Precedence.none })

	match operator_kind {
		.plus {
			p.emit_op(.add)
			// TODO: some common operations like "+1" and "-1" could (should?) be optimized down to only 1 op...
		}
		.dash {
			p.emit_op(.subtract)
		}
		.star {
			p.emit_op(.multiply)
		}
		.slash {
			p.emit_op(.divide)
		}
		.eq {
			p.emit_op(.eq)
		}
		.ne {
			p.emit_op(.eq)
			p.emit_op(.not)
		}
		.lt {
			p.emit_op(.lt)
		}
		.le {
			// TODO: can be optimized by having only 1 op for this
			p.emit_op(.gt)
			p.emit_op(.not)
		}
		.gt {
			p.emit_op(.gt)
		}
		.ge {
			// TODO: can be optimized by having only 1 op for this
			p.emit_op(.lt)
			p.emit_op(.not)
		}
		else {
			p.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn grouping(mut p Parser, can_assign bool) {
	// p.expect(.lpar) or { p.error(err.msg(), pos: p.cur.pos()) }
	p.expr()
	p.expect(.rpar) or { p.error(err.msg(), pos: p.cur.pos()) }
}

pub fn unary(mut p Parser, can_assign bool) {
	// p.expect_any(.dash, .not) or { p.error(err.msg(), pos: p.cur.pos()) }
	prev := p.prev
	p.precedence(.unary)
	match prev.kind {
		.not {
			p.emit_op(.not)
		}
		.dash {
			p.emit_op(.negate)
		}
		else {
			p.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn literal(mut p Parser, can_assign bool) {
	prev := p.prev
	match prev.kind {
		.key_true {
			p.emit_op(.true)
		}
		.key_false {
			p.emit_op(.false)
		}
		else {
			p.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn and_(mut p Parser, can_assign bool) {
	end_jump := p.emit_jump(.jump_if_false)

	p.emit_op(.pop)
	p.precedence(.and)

	p.patch_jump(end_jump)
}

pub fn or_(mut p Parser, can_assign bool) {
	else_jump := p.emit_jump(.jump_if_false)
	end_jump := p.emit_jump(.jump)

	p.patch_jump(else_jump)
	p.emit_op(.pop)

	p.precedence(.or)
	p.patch_jump(end_jump)
}

pub fn variable(mut p Parser, can_assign bool) {
	prev := p.prev
	match prev.kind {
		.ident {
			p.named_variable(can_assign)
		}
		else {
			p.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn (mut p Parser) named_variable(can_assign bool) {
	// namedVariable
	prev := p.prev

	mut get_op := OpCode.get_global
	mut set_op := OpCode.set_global

	is_global := p.chunk.has_constant(prev.lexeme)
	mut arg := if !is_global { p.current.resolve_local(prev) } else { -1 }
	if arg != -1 {
		get_op = .get_local
		set_op = .set_local
	} else {
		arg = p.ident_constant(p.prev)
		get_op = .get_global
		set_op = .set_global
	}
	// TODO: ensure u8 -> int index is correct...

	if can_assign && (p.match(.assign)) {
		p.expr()
		p.emit_op_byte(set_op, u8(arg))
	} else {
		p.emit_op_byte(get_op, u8(arg))
	}
}

pub fn strings(mut p Parser, can_assign bool) {
	prev := p.prev
	match prev.kind {
		.string {
			p.emit_constant(prev.lexeme.trim('\'"'))
		}
		else {
			p.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn (mut p Parser) precedence(precedence Precedence) {
	p.next()
	prefix_fn := p.get_rule(p.prev.kind).prefix
	if prefix_fn == dummy {
		p.error('expected expression prefix fn from rule for "${p.prev.kind}"')
		return
	}

	can_assign := u8(precedence) <= u8(Precedence.assignment)
	prefix_fn(mut p, can_assign)

	for u8(precedence) <= u8(p.get_rule(p.cur.kind).precedence) {
		p.next()
		infix_fn := p.get_rule(p.prev.kind).infix
		infix_fn(mut p, can_assign)
	}
	if can_assign && p.match(.assign) {
		p.error('invalid assignment target')
	}
}

pub fn (mut p Parser) get_rule(kind token.Kind) Rule {
	return match kind {
		.lpar {
			Rule{
				prefix: grouping
			}
		}
		.dash {
			Rule{
				prefix:     unary
				infix:      binary
				precedence: .term
			}
		}
		.plus {
			Rule{
				infix:      binary
				precedence: .term
			}
		}
		.slash, .star {
			Rule{
				infix:      binary
				precedence: .factor
			}
		}
		.not {
			Rule{
				prefix: unary
			}
		}
		.ne, .eq {
			Rule{
				infix:      binary
				precedence: .equality
			}
		}
		.gt, .ge, .lt, .le {
			Rule{
				infix:      binary
				precedence: .comparison
			}
		}
		.number {
			Rule{
				prefix: number
			}
		}
		.string {
			Rule{
				prefix: strings
			}
		}
		.key_true, .key_false {
			Rule{
				prefix: literal
			}
		}
		.and {
			Rule{
				infix:      and_
				precedence: .and
			}
		}
		.or {
			Rule{
				infix:      or_
				precedence: .or
			}
		}
		.ident {
			Rule{
				prefix: variable
			}
		}
		else {
			Rule{}
		}
	}
}

/*
Rule rules[] = {
  //  token                prefix    infix   precedence
  // ---------------------------------------------------------
  [TOKEN_LEFT_PAREN]    = {grouping, NULL,   PREC_NONE},
  [TOKEN_RIGHT_PAREN]   = {NULL,     NULL,   PREC_NONE},
  [TOKEN_LEFT_BRACE]    = {NULL,     NULL,   PREC_NONE},
  [TOKEN_RIGHT_BRACE]   = {NULL,     NULL,   PREC_NONE},
  [TOKEN_COMMA]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_DOT]           = {NULL,     NULL,   PREC_NONE},
  [TOKEN_MINUS]         = {unary,    binary, PREC_TERM},
  [TOKEN_PLUS]          = {NULL,     binary, PREC_TERM},
  [TOKEN_SEMICOLON]     = {NULL,     NULL,   PREC_NONE},
  [TOKEN_SLASH]         = {NULL,     binary, PREC_FACTOR},
  [TOKEN_STAR]          = {NULL,     binary, PREC_FACTOR},
[TOKEN_BANG]          = {unary,    NULL,   PREC_NONE}, // ADDED
[TOKEN_BANG_EQUAL]    = {NULL,     binary, PREC_EQUALITY}, // ADDED
  [TOKEN_EQUAL]         = {NULL,     NULL,   PREC_NONE},
[TOKEN_EQUAL_EQUAL]   = {NULL,     binary, PREC_EQUALITY}, // ADDED
[TOKEN_GREATER]       = {NULL,     binary, PREC_COMPARISON}, // ADDED
[TOKEN_GREATER_EQUAL] = {NULL,     binary, PREC_COMPARISON}, // ADDED
[TOKEN_LESS]          = {NULL,     binary, PREC_COMPARISON}, // ADDED
[TOKEN_LESS_EQUAL]    = {NULL,     binary, PREC_COMPARISON}, // ADDED
[TOKEN_IDENTIFIER]    = {variable, NULL,   PREC_NONE}, // ADDED
[TOKEN_STRING]        = {string,   NULL,   PREC_NONE}, // ADDED
  [TOKEN_NUMBER]        = {number,   NULL,   PREC_NONE},
[TOKEN_AND]           = {NULL,     and,   PREC_AND}, // ADDED
  [TOKEN_CLASS]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_ELSE]          = {NULL,     NULL,   PREC_NONE},
[TOKEN_FALSE]         = {literal,  NULL,   PREC_NONE}, // ADDED
  [TOKEN_FOR]           = {NULL,     NULL,   PREC_NONE},
  [TOKEN_FUN]           = {NULL,     NULL,   PREC_NONE},
  [TOKEN_IF]            = {NULL,     NULL,   PREC_NONE},
  [TOKEN_NIL]           = {NULL,     NULL,   PREC_NONE},
[TOKEN_OR]            = {NULL,     or,   PREC_OR}, // ADDED
  [TOKEN_PRINT]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_RETURN]        = {NULL,     NULL,   PREC_NONE},
  [TOKEN_SUPER]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_THIS]          = {NULL,     NULL,   PREC_NONE},
[TOKEN_TRUE]          = {literal,  NULL,   PREC_NONE}, // ADDED
  [TOKEN_VAR]           = {NULL,     NULL,   PREC_NONE},
  [TOKEN_WHILE]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_ERROR]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_EOF]           = {NULL,     NULL,   PREC_NONE},
}
*/
