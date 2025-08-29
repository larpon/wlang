module compiler

import w
import w.token
// import w.vm.chunk { OpCode }

pub fn (mut p Parser) decl() {
	p.stmt()
}

pub fn (mut p Parser) stmt() {
	cur := p.cur
	// kind := cur.kind

	// NOTE: remember to `return` before `expr_stmt`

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
	} else if p.match(.key_if) {
		p.if_stmt()
		return
	} else if p.match(.key_for) {
		p.for_stmt()
		return
	} else if p.match(.lcbr) {
		p.current.begin_scope()
		p.block_stmt()
		p.current.end_scope()
		return
	} else if p.match(.eof) {
		return
	}

	// NOTE: remember to `return` before `expr_stmt`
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

pub fn (mut p Parser) if_stmt() {
	p.expr()
	then_jump := p.emit_jump(.jump_if_false)
	p.emit_op(.pop)
	p.stmt()
	else_jump := p.emit_jump(.jump)
	p.patch_jump(then_jump)
	p.emit_op(.pop)
	if p.match(.key_else) {
		if p.match(.key_if) {
			p.if_stmt()
		} else {
			p.stmt()
		}
	}
	p.patch_jump(else_jump)
}

pub fn (mut p Parser) for_stmt() {
	// mut pos := p.cur().pos()
	// start_pos := pos
	// p.expect(.key_for) or {
	// 	return p.error_stmt('(${@FILE_LINE}) could not parse for statement ${err.msg()}', pos: pos)
	// }
	//
	// // infinite loop
	// if p.cur().kind == .lcbr {
	// 	body_stmt := p.block_stmt()
	// 	return ast.ForStmt{
	// 		pos:  start_pos
	// 		init: ast.ExprStmt{
	// 			pos:  start_pos
	// 			expr: ast.BoolLitExpr{
	// 				pos:   start_pos
	// 				value: true
	// 			}
	// 		}
	// 		cond: none
	// 		incr: none
	// 		body: body_stmt
	// 	}
	// }
	//
	// ignored_semi := p.ignore.contains(.semi_colon)
	// if ignored_semi {
	// 	p.ignore.delete(p.ignore.index(.semi_colon))
	// }
	//

	loop_start := p.chunk.code.len

	// "while"
	p.expr()

	exit_jump := p.emit_jump(.jump_if_false)
	p.emit_op(.pop)
	p.stmt()
	p.emit_loop(loop_start)

	p.patch_jump(exit_jump)
	p.emit_op(.pop)
	//
	// init := p.stmt()
	// pos = p.cur().pos()
	// p.expect(.semi_colon) or {
	// 	return p.error_stmt('(${@FILE_LINE}) could not parse for statement *initializer* expression ${err.msg()}',
	// 		pos: pos
	// 	)
	// }
	// cond := p.any_expr(.default)
	// pos = p.cur().pos()
	// p.expect(.semi_colon) or {
	// 	return p.error_stmt('(${@FILE_LINE}) could not parse for statement *condition* expression ${err.msg()}',
	// 		pos: pos
	// 	)
	// }
	// if ignored_semi {
	// 	p.ignore << .semi_colon
	// }
	//
	// incr := p.any_expr(.default)
	// // pos = p.cur().pos()
	//
	// body_stmt := p.block_stmt()
	//
	// return ast.ForStmt{
	// 	pos:  start_pos
	// 	init: init
	// 	cond: cond
	// 	incr: incr
	// 	body: body_stmt
	// }
}

pub fn (mut p Parser) var() int {
	// parseVariable
	p.expect(.ident) or {
		p.error_stmt('(${@FILE_LINE}) could not parse variable identifier ${err.msg()}',
			pos: p.cur.pos()
		)
		return -1
	}

	p.declare_var()
	if p.current.scope_depth > 0 {
		return 0
	}

	// return identifierConstant(&parser.previous);
	return p.ident_constant(p.prev)
}

pub fn (mut p Parser) ident_constant(tok token.Token) int {
	// return identifierConstant(&parser.previous);
	return p.chunk.write_constant(tok.lexeme, pos: tok.pos())
}

pub fn (mut p Parser) declare_var() {
	// declareVariable
	if p.current.scope_depth == 0 {
		return
	}
	tok := p.prev

	// if p.chunk.has_constant(tok.lexeme) {
	// 	p.error_stmt('(${@FILE_LINE}) could not declare variable "${tok.lexeme}" another (global) variable with this name exists. Shadowing is not allowed',
	// 		pos: tok.pos()
	// 	)
	// }

	for i := p.current.locals_len - 1; i >= 0; i-- {
		local := p.current.locals[i]

		// NOTE: Omitting this disables *local* variable shadowing:
		// if local.depth != -1 && local.depth < p.current.scope_depth {
		// 	break
		// }

		// if (identifiersEqual(name, &local->name)) ...
		if tok.lexeme == local.tok.lexeme {
			// TODO: for W there should be *no* shadowing allowed at all, also check global scope somehow??
			p.error_stmt('(${@FILE_LINE}) could not declare variable "${tok.lexeme}" another variable with this name exists. Shadowing is not allowed',
				pos: tok.pos()
			)
			return
		}
	}

	p.current.add_local(tok, pos: tok.pos())
}

pub fn (mut p Parser) define_var(index int, is_const bool) {
	// defineVariable
	if p.current.scope_depth > 0 {
		p.current.mark_initialized()
		if is_const {
			p.current.mark_const()
		}
		return
	}
	p.emit_op_byte(.define_global, u8(index))
	if is_const {
		p.chunk.meta[index].is_const = true
	}
}

pub fn (mut p Parser) decl_stmt() {
	tok := p.cur
	global_index := p.var() // parseVariable
	assert global_index >= 0 && global_index < 256, 'TODO index stuff ...'
	if p.match(.decl_assign) {
		// varDeclaration
		p.expr()
		p.define_var(global_index, false)
		return
	} else if p.match(.colon_colon) {
		// varDeclaration
		p.expr()
		p.define_var(global_index, true) // TODO: define *const* / immutable var
		return
	} else if p.match(.assign) {
		if p.current.scope_depth > 0 {
			local_index := p.current.get_local_index(tok)
			if local_index >= 0 {
				local := p.current.locals[local_index]
				if local.meta.is_const {
					p.error_stmt('(${@FILE_LINE}) can not assign to local constant "${tok.lexeme}"',
						pos: p.prev.pos()
					)
				}
			}
		} else {
			meta := p.chunk.get_constant_meta(tok.lexeme)
			if meta.is_const {
				p.error_stmt('(${@FILE_LINE}) can not assign to constant "${tok.lexeme}"',
					pos: p.prev.pos()
				)
			}
		}

		p.expr()
		p.emit_op_byte(.set_global, u8(global_index))
		return
	}

	p.error_stmt('(${@FILE_LINE}) could not parse declaration statement',
		pos: tok.pos()
	)
}

pub fn (mut p Parser) expr_stmt() {
	p.expr()
	p.emit_op(.pop)
}

pub fn (mut p Parser) block_stmt() {
	start_pos := p.prev.pos()
	// block
	for !p.check(.rcbr) && !p.check(.eof) {
		p.decl()
	}
	//  if p.match(.eof) {
	// 	return
	// }
	p.expect(.rcbr) or {
		p.error_stmt('(${@FILE_LINE}) could not parse end of block statement ${err.msg()}',
			pos: start_pos
		)
		return
	}
}
