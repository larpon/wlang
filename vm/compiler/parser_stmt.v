module compiler

import w
import w.token
import w.vm.chunk { OpCode }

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
	} else if p.match(.key_break) {
		p.break_stmt()
		return
	} else if p.match(.key_continue) {
		p.continue_stmt()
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
	start_pos := p.prev.pos()
	p.current.begin_scope()
	defer {
		// Find any break placeholder instructions (which will be .code_end in the bytecode) and replace them with real jumps.
		mut i := 0
		for i < p.chunk.code.len {
			if unsafe { OpCode(p.chunk.code[i]) } == .code_end {
				p.chunk.code[i] = u8(OpCode.jump)
				p.patch_jump(i + 1)
				i += 3
			} else {
				// Skip this instruction and its arguments.
				i += 1 + p.chunk.get_byte_count_for_arguments(i)
			}
		}

		p.current.end_scope()
	}

	// +continue
	mut surrounding_loop_start := 0
	mut surrounding_loop_scope_depth := 0
	// -continue

	// infinite loop
	if p.check(.lcbr) {
		// "for { ... }"
		// loop_start := p.chunk.code.len

		// +continue
		surrounding_loop_start = p.innermost_loop_start
		surrounding_loop_scope_depth = p.innermost_loop_scope_depth
		p.innermost_loop_start = p.chunk.code.len
		p.innermost_loop_scope_depth = p.current.scope_depth
		// -continue

		p.stmt()
		// p.emit_loop(loop_start)
		// +continue
		p.emit_loop(p.innermost_loop_start)
		p.innermost_loop_start = surrounding_loop_start
		p.innermost_loop_scope_depth = surrounding_loop_scope_depth
		// -continue
		return
	}

	// NOTE: Temporarily turn off ignoring of ";" since to detect `for ;; {`
	ignored_semi := p.ignore.contains(.semi_colon)
	if ignored_semi {
		p.ignore.delete(p.ignore.index(.semi_colon))
	}

	// Look-ahead and until "{" if semi_colon then go init,cond,incr else while??
	mut is_while_style := true
	mut peek := p.peek()
	for peek.kind != .eof {
		// dump(p.queue)
		if peek.kind == .lcbr {
			break
		}
		if peek.kind == .semi_colon {
			is_while_style = false
			break
		}
		peek = p.peek()
	}
	// dump(p.queue)
	if is_while_style {
		// eprintln('while-style for (${p.cur.kind})')

		// loop_start_while := p.chunk.code.len
		// +continue
		surrounding_loop_start = p.innermost_loop_start
		surrounding_loop_scope_depth = p.innermost_loop_scope_depth
		p.innermost_loop_start = p.chunk.code.len
		p.innermost_loop_scope_depth = p.current.scope_depth
		// -continue

		// "while"-style loop START
		p.expr() // initializer or while-condition

		//  // "while"-style loop BODY
		exit_jump := p.emit_jump(.jump_if_false)
		p.emit_op(.pop)
		p.stmt()
		// p.emit_loop(loop_start_while)
		p.emit_loop(p.innermost_loop_start)

		p.patch_jump(exit_jump)
		p.emit_op(.pop)

		// +continue
		p.innermost_loop_start = surrounding_loop_start
		p.innermost_loop_scope_depth = surrounding_loop_scope_depth
		// -continue

		return
	}

	// eprintln('initializer (${p.cur.kind})')
	// initializer
	if p.match(.semi_colon) {
		// No initializer...
		// eprintln('no initializer')
	} else if p.check(.ident) {
		// eprintln('var declaration initializer')
		// i := x
		p.decl_stmt()
	} else {
		// eprintln('expr_stmt initializer')
		p.expr_stmt() // initializer (or while-condition??)
	}

	p.expect(.semi_colon) or {
		p.error_stmt('(${@FILE_LINE}) could not parse for statement (initializer) ${err.msg()}',
			pos: start_pos
		)
		return
	}

	// +continue
	surrounding_loop_start = p.innermost_loop_start
	surrounding_loop_scope_depth = p.innermost_loop_scope_depth
	p.innermost_loop_start = p.chunk.code.len
	p.innermost_loop_scope_depth = p.current.scope_depth
	// -continue

	// mut loop_start := p.chunk.code.len

	// eprintln('condition (for exit) (${p.cur.kind})')
	// for exit / condition
	mut exit_jump := -1
	if !p.match(.semi_colon) {
		// eprintln('> condition')
		p.expr()
		// consume(TOKEN_SEMICOLON, "Expect ';' after loop condition.");
		p.expect(.semi_colon) or {
			p.error_stmt('(${@FILE_LINE}) could not parse for statement (condition) ${err.msg()}',
				pos: start_pos
			)
			return
		}
		// Jump out of the loop if the condition is false.
		exit_jump = p.emit_jump(.jump_if_false)
		p.emit_op(.pop) // Condition.
	}

	// increment
	// eprintln('increment (${p.cur.kind})')
	if !p.match(.lcbr) {
		// eprintln('> increment')
		body_jump := p.emit_jump(.jump)

		increment_start := p.chunk.code.len
		p.expr()
		p.emit_op(.pop)
		// consume(TOKEN_RIGHT_PAREN, "Expect ')' after for clauses.");
		if !p.check(.lcbr) {
			p.error_stmt('(${@FILE_LINE}) could not parse for statement (increment) expecting ".lcbr" got ".${p.cur.kind}"}',
				pos: p.cur.pos()
			)
			return
		}

		// +continue
		p.emit_loop(p.innermost_loop_start)
		p.innermost_loop_start = increment_start
		// -continue

		// p.emit_loop(loop_start)
		// loop_start = increment_start

		p.patch_jump(body_jump)
	}

	// eprintln('body (${p.cur.kind})')
	p.stmt()

	// p.emit_loop(loop_start)
	// +continue
	p.emit_loop(p.innermost_loop_start)
	// -continue

	if exit_jump != -1 {
		p.patch_jump(exit_jump)
		p.emit_op(.pop) // Condition.
	}

	// +continue
	p.innermost_loop_start = surrounding_loop_start
	p.innermost_loop_scope_depth = surrounding_loop_scope_depth
	// -continue

	// NOTE: Restore ignoring of ";" if it was ignored before `for ;; {`
	if ignored_semi {
		p.ignore << .semi_colon
	}
}

pub fn (mut p Parser) break_stmt() {
	if p.innermost_loop_start == -1 {
		p.error_stmt("can not use 'break' outside of a loop", pos: p.cur.pos())
		return
	}

	// Discard any locals created inside the loop.
	for i := p.current.locals_len - 1; i >= 0
		&& p.current.locals[i].depth > p.innermost_loop_scope_depth; i-- {
		p.emit_op(.pop)
	}

	// Jump to top of current innermost loop.
	p.emit_jump(.code_end)
}

pub fn (mut p Parser) continue_stmt() {
	if p.innermost_loop_start == -1 {
		p.error_stmt("can not use 'continue' outside of a loop", pos: p.cur.pos())
		return
	}

	// Discard any locals created inside the loop.
	for i := p.current.locals_len - 1; i >= 0
		&& p.current.locals[i].depth > p.innermost_loop_scope_depth; i-- {
		p.emit_op(.pop)
	}

	// Jump to top of current innermost loop.
	p.emit_loop(p.innermost_loop_start)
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
		// p.emit_op(.pop)
		return
	} else if p.match(.colon_colon) {
		// varDeclaration
		p.expr()
		p.define_var(global_index, true) // TODO: define *const* / immutable var
		// p.emit_op(.pop)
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
		p.emit_op(.pop)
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
