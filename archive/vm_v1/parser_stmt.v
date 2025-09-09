module vm_v1

import w
import w.token

pub fn (mut c Compiler) decl() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	c.stmt()
}

pub fn (mut c Compiler) stmt() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	cur := c.parser.cur
	// kind := cur.kind

	// NOTE: remember to `return` before `expr_stmt`

	if cur.kind == .key_assert {
		c.assert_stmt()
		return
	}

	// if cur.kind == .rcbr {
	// 	c.parser.next()
	// 	return
	// }

	if c.parser.check(.ident) {
		peek := c.parser.peek()
		// dump(peek.lexeme)
		if cur.lexeme in w.print_identifiers {
			// c.parser.next()
			c.print_stmt()
			return
		} else if peek.kind != .lpar {
			// c.parser.next()
			c.decl_stmt()
			return
		}
	} else if c.parser.match(.key_fn) {
		c.fn_decl()
		return
	} else if c.parser.match(.key_if) {
		c.if_stmt()
		return
	} else if c.parser.match(.key_for) {
		c.for_stmt()
		return
	} else if c.parser.match(.key_break) {
		c.break_stmt()
		return
	} else if c.parser.match(.key_continue) {
		c.continue_stmt()
		return
	} else if c.parser.match(.key_return) {
		c.return_stmt()
		return
	} else if c.parser.match(.lcbr) {
		c.begin_scope()
		c.block_stmt()
		c.end_scope()
		return
	} else if c.parser.match(.eof) {
		return
	}

	// NOTE: remember to `return` in all branches above before `expr_stmt`
	c.expr_stmt()
}

pub fn (mut c Compiler) assert_stmt() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	tok := c.parser.cur
	start_pos := tok.pos()
	if tok.kind != .key_assert {
		c.error_stmt('(${@FILE_LINE}) expected "assert" got "${tok.lexeme}"',
			pos: start_pos
		)
	}
	c.parser.next()
	c.expr()
	c.emit_op(.assert)
}

pub fn (mut c Compiler) print_stmt() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	tok := c.parser.cur
	// tok := c.parser.prev
	start_pos := tok.pos()
	if tok.lexeme !in w.print_identifiers {
		c.error_stmt('(${@FILE_LINE}) encountered unsupported print statement',
			pos: start_pos
		)
		return
	}
	c.parser.next()

	c.parser.expect(.lpar) or {
		c.error_stmt('(${@FILE_LINE}) could not parse print statement ${err.msg()}',
			pos: start_pos
		)
		return
	}

	c.expr()

	c.parser.expect(.rpar) or {
		c.error_stmt('(${@FILE_LINE}) could not parse print statement ${err.msg()}',
			pos: start_pos
		)
		return
	}

	c.emit_op(.println)
}

pub fn (mut c Compiler) if_stmt() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	c.expr()
	then_jump := c.emit_jump(.jump_if_false)
	c.emit_op(.pop)
	c.stmt()
	else_jump := c.emit_jump(.jump)
	c.patch_jump(then_jump)
	c.emit_op(.pop)
	if c.parser.match(.key_else) {
		if c.parser.match(.key_if) {
			c.if_stmt()
		} else {
			c.stmt()
		}
	}
	c.patch_jump(else_jump)
}

pub fn (mut c Compiler) for_stmt() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	start_pos := c.parser.prev.pos()
	c.begin_scope()
	defer {
		// Find any break placeholder instructions (which will be .code_end in the bytecode) and replace them with real jumps.
		mut i := 0
		for i < c.fun.chunk.code.len {
			if unsafe { OpCode(c.fun.chunk.code[i]) } == .code_end {
				c.fun.chunk.code[i] = u8(OpCode.jump)
				c.patch_jump(i + 1)
				i += 3
			} else {
				// Skip this instruction and its arguments.
				i += 1 + c.fun.chunk.get_byte_count_for_arguments(i)
			}
		}

		c.end_scope()
	}

	// +continue
	mut surrounding_loop_start := 0
	mut surrounding_loop_scope_depth := 0
	// -continue

	// infinite loop
	if c.parser.check(.lcbr) {
		// "for { ... }"
		// loop_start := c.fun.chunk.code.len

		// +continue
		surrounding_loop_start = c.innermost_loop_start
		surrounding_loop_scope_depth = c.innermost_loop_scope_depth
		c.innermost_loop_start = c.fun.chunk.code.len
		c.innermost_loop_scope_depth = c.scope_depth
		// -continue

		c.stmt()
		// c.emit_loop(loop_start)
		// +continue
		c.emit_loop(c.innermost_loop_start)
		c.innermost_loop_start = surrounding_loop_start
		c.innermost_loop_scope_depth = surrounding_loop_scope_depth
		// -continue
		return
	}

	// NOTE: Temporarily turn off ignoring of ";" since to detect `for ;; {`
	ignored_semi := c.parser.ignore.contains(.semi_colon)
	if ignored_semi {
		c.parser.ignore.delete(c.parser.ignore.index(.semi_colon))
	}

	// Look-ahead and until "{" if semi_colon then go init,cond,incr else while??
	mut is_while_style := true
	mut peek := c.parser.peek()
	for peek.kind != .eof {
		// dump(p.queue)
		if peek.kind == .lcbr {
			break
		}
		if peek.kind == .semi_colon {
			is_while_style = false
			break
		}
		peek = c.parser.peek()
	}
	// dump(p.queue)
	if is_while_style {
		// eprintln('while-style for (${c.parser.cur.kind})')

		// loop_start_while := c.fun.chunk.code.len
		// +continue
		surrounding_loop_start = c.innermost_loop_start
		surrounding_loop_scope_depth = c.innermost_loop_scope_depth
		c.innermost_loop_start = c.fun.chunk.code.len
		c.innermost_loop_scope_depth = c.scope_depth
		// -continue

		// "while"-style loop START
		c.expr() // initializer or while-condition

		//  // "while"-style loop BODY
		exit_jump := c.emit_jump(.jump_if_false)
		c.emit_op(.pop)
		c.stmt()
		// c.emit_loop(loop_start_while)
		c.emit_loop(c.innermost_loop_start)

		c.patch_jump(exit_jump)
		c.emit_op(.pop)

		// +continue
		c.innermost_loop_start = surrounding_loop_start
		c.innermost_loop_scope_depth = surrounding_loop_scope_depth
		// -continue

		return
	}

	// eprintln('initializer (${c.parser.cur.kind})')
	// initializer
	if c.parser.match(.semi_colon) {
		// eprintln('no initializer')
	} else if c.parser.check(.ident) {
		// eprintln('var declaration initializer')
		// i := x
		c.decl_stmt()
	} else {
		// eprintln('expr_stmt initializer')
		c.expr_stmt() // initializer (or while-condition??)
	}

	c.parser.expect(.semi_colon) or {
		c.error_stmt('(${@FILE_LINE}) could not parse for statement (initializer) ${err.msg()}',
			pos: start_pos
		)
		return
	}

	// +continue
	surrounding_loop_start = c.innermost_loop_start
	surrounding_loop_scope_depth = c.innermost_loop_scope_depth
	c.innermost_loop_start = c.fun.chunk.code.len
	c.innermost_loop_scope_depth = c.scope_depth
	// -continue

	// mut loop_start := c.fun.chunk.code.len

	// eprintln('condition (for exit) (${c.parser.cur.kind})')
	// for exit / condition
	mut exit_jump := -1
	if !c.parser.match(.semi_colon) {
		// eprintln('> condition')
		c.expr()
		// consume(TOKEN_SEMICOLON, "Expect ';' after loop condition.");
		c.parser.expect(.semi_colon) or {
			c.error_stmt('(${@FILE_LINE}) could not parse for statement (condition) ${err.msg()}',
				pos: start_pos
			)
			return
		}
		// Jump out of the loop if the condition is false.
		exit_jump = c.emit_jump(.jump_if_false)
		c.emit_op(.pop) // Condition.
	}

	// increment
	// eprintln('increment (${c.parser.cur.kind})')
	if !c.parser.match(.lcbr) {
		// eprintln('> increment')
		body_jump := c.emit_jump(.jump)

		increment_start := c.fun.chunk.code.len
		c.expr()
		c.emit_op(.pop)
		// consume(TOKEN_RIGHT_PAREN, "Expect ')' after for clauses.");
		if !c.parser.check(.lcbr) {
			c.error_stmt('(${@FILE_LINE}) could not parse for statement (increment) expecting ".lcbr" got ".${c.parser.cur.kind}"}',
				pos: c.parser.cur.pos()
			)
			return
		}

		// +continue
		c.emit_loop(c.innermost_loop_start)
		c.innermost_loop_start = increment_start
		// -continue

		// c.emit_loop(loop_start)
		// loop_start = increment_start

		c.patch_jump(body_jump)
	}

	// eprintln('body (${c.parser.cur.kind})')
	c.stmt()

	// c.emit_loop(loop_start)
	// +continue
	c.emit_loop(c.innermost_loop_start)
	// -continue

	if exit_jump != -1 {
		c.patch_jump(exit_jump)
		c.emit_op(.pop) // Condition.
	}

	// +continue
	c.innermost_loop_start = surrounding_loop_start
	c.innermost_loop_scope_depth = surrounding_loop_scope_depth
	// -continue

	// TODO: move to defer...
	// NOTE: Restore ignoring of ";" if it was ignored before `for ;; {`
	if ignored_semi {
		c.parser.ignore << .semi_colon
	}
}

pub fn (mut c Compiler) break_stmt() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	if c.innermost_loop_start == -1 {
		c.error_stmt("can not use 'break' outside of a loop", pos: c.parser.cur.pos())
		return
	}

	// Discard any locals created inside the loop.
	for i := c.locals_len - 1; i >= 0 && c.locals[i].depth > c.innermost_loop_scope_depth; i-- {
		c.emit_op(.pop)
	}

	// Jump to top of current innermost loop.
	c.emit_jump(.code_end)
}

pub fn (mut c Compiler) continue_stmt() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	if c.innermost_loop_start == -1 {
		c.error_stmt("can not use 'continue' outside of a loop", pos: c.parser.cur.pos())
		return
	}

	// Discard any locals created inside the loop.
	for i := c.locals_len - 1; i >= 0 && c.locals[i].depth > c.innermost_loop_scope_depth; i-- {
		c.emit_op(.pop)
	}

	// Jump to top of current innermost loop.
	c.emit_loop(c.innermost_loop_start)
}

pub fn (mut c Compiler) return_stmt() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}

	if c.fun_type == .script {
		c.error_stmt('can not return from top-level code')
	}

	// ignored_semi := c.parser.ignore.contains(.semi_colon)
	// if ignored_semi {
	// 	c.parser.ignore.delete(c.parser.ignore.index(.semi_colon))
	// }
	// peek := c.parser.peek()
	// if ignored_semi {
	// 	c.parser.ignore << .semi_colon
	// }

	// if (match(TOKEN_SEMICOLON)) {
	if c.parser.cur.kind == .rcbr {
		dump('-------------------------------------')
		c.emit_return()
	} else {
		// Methods and Initializers return-from-init
		// if (current->type == TYPE_INITIALIZER) {
		//   error("Can't return a value from an initializer.");
		// }

		c.expr()
		// consume(TOKEN_SEMICOLON, "Expect ';' after return value.");
		c.emit_op(.return)
	}
}

pub fn (mut c Compiler) var() int {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// parseVariable
	c.parser.expect(.ident) or {
		c.error_stmt('(${@FILE_LINE}) could not parse variable identifier ${err.msg()}',
			pos: c.parser.cur.pos()
		)
		return -1
	}
	c.declare_var()
	if c.scope_depth > 0 {
		return 0
	}

	// return identifierConstant(&parser.previous);
	return c.ident_constant(c.parser.prev)
}

pub fn (mut c Compiler) ident_constant(tok token.Token) int {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} ident "${tok.lexeme}" "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// return identifierConstant(&parser.previous);
	return c.fun.chunk.write_constant(tok.lexeme, pos: tok.pos())
}

pub fn (mut c Compiler) declare_var() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// declareVariable
	if c.scope_depth == 0 {
		return
	}
	tok := c.parser.prev
	// if c.fun.chunk.has_constant(tok.lexeme) {
	// 	c.error_stmt('(${@FILE_LINE}) could not declare variable "${tok.lexeme}" another (global) variable with this name exists. Shadowing is not allowed',
	// 		pos: tok.pos()
	// 	)
	// }

	for i := c.locals_len - 1; i >= 0; i-- {
		local := c.locals[i]

		// NOTE: Omitting this disables *local* variable shadowing:
		// if local.depth != -1 && local.depth < c.scope_depth {
		// 	break
		// }

		// if (identifiersEqual(name, &local->name)) ...
		if tok.lexeme == local.tok.lexeme {
			// TODO: for W there should be *no* shadowing allowed at all, also check global scope somehow??
			c.error_stmt('(${@FILE_LINE}) could not declare variable "${tok.lexeme}" another variable with this name exists. Shadowing is not allowed',
				pos: tok.pos()
			)
			return
		}
	}

	c.add_local(tok, pos: tok.pos())
	// c.mark_initialized()
}

pub fn (mut c Compiler) define_var(index int, is_const bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} index: ${index} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// defineVariable
	if c.scope_depth > 0 {
		c.mark_initialized()
		if is_const {
			c.mark_const()
		}
		return
	}
	c.emit_op_byte(.define_global, u8(index))
	if is_const {
		c.fun.chunk.meta[index].is_const = true
	}
}

pub fn (mut c Compiler) decl_stmt() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	tok := c.parser.cur
	global_index := c.var() // parseVariable
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} global index: ${global_index}')
	}
	assert global_index >= 0 && global_index < 256, 'TODO index stuff (${global_index}) ...'
	if c.parser.match(.decl_assign) {
		// varDeclaration
		c.expr()
		c.define_var(global_index, false)

		if c.scope_depth > 0 {
			i := c.get_local_index(tok)
			c.emit_op_byte(.set_local, u8(i))
		} else {
			// c.emit_op_byte(.set_global, u8(global_index))
			// c.emit_op(.pop)
		}
		return
	} else if c.parser.match(.colon_colon) {
		// varDeclaration
		c.expr()
		c.define_var(global_index, true) // TODO: define *const* / immutable var
		if c.scope_depth > 0 {
			i := c.get_local_index(tok)
			c.emit_op_byte(.set_local, u8(i))
		} else {
			// c.emit_op_byte(.set_global, u8(global_index))
			// c.emit_op(.pop)
		}

		return
	} else if c.parser.match(.assign) {
		assert global_index >= 0 && global_index < 256, 'TODO index stuff (${global_index}) ...'
		if c.scope_depth > 0 {
			local_index := c.get_local_index(tok)
			if local_index >= 0 {
				local := c.locals[local_index]
				if local.meta.is_const {
					c.error_stmt('(${@FILE_LINE}) can not assign to local constant "${tok.lexeme}"',
						pos: c.parser.prev.pos()
					)
				}
			}
		} else {
			meta := c.fun.chunk.get_constant_meta(tok.lexeme)
			if meta.is_const {
				c.error_stmt('(${@FILE_LINE}) can not assign to constant "${tok.lexeme}"',
					pos: c.parser.prev.pos()
				)
			}
		}

		c.expr()
		c.emit_op_byte(.set_global, u8(global_index))
		c.emit_op(.pop)
		return
	}

	c.error_stmt('(${@FILE_LINE}) could not parse declaration statement',
		pos: tok.pos()
	)
}

pub fn (mut c Compiler) fn_decl() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// c.parser.next()
	// tok := c.parser.cur
	global_index := c.var() // parseVariable
	// uint8_t global = parseVariable("Expect function name.");
	c.mark_initialized()
	c.function(.function)
	c.define_var(global_index, true) // TODO: define *const* / immutable var
}

pub fn (mut c Compiler) expr_stmt() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	c.expr()
	c.emit_op(.pop)
}

pub fn (mut c Compiler) block_stmt() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// c.parser.next()
	start_pos := c.parser.prev.pos()
	// block
	for !c.parser.check(.rcbr) && !c.parser.check(.eof) {
		c.decl()
	}
	//  if c.parser.match(.eof) {
	// 	return
	// }
	c.parser.expect(.rcbr) or {
		c.error_stmt('(${@FILE_LINE}) could not parse end of block statement ${err.msg()}',
			pos: start_pos
		)
		return
	}
}
