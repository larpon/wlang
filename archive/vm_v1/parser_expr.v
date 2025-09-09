module vm_v1

// import w
import w.token

pub fn (mut c Compiler) expr() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	c.precedence(.assignment)
}

pub fn number(mut c Compiler, can_assign bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// lit := c.parser.cur.lexeme
	lit := c.parser.prev.lexeme
	// dump(lit)
	if lit.index_any('.eE') >= 0 && lit[..2] !in ['0x', '0X', '0o', '0O', '0b', '0B'] {
		// ast.FloatLitExpr
		//	value: prefix + lit
		c.emit_constant(lit.f64())
	} else {
		// ast.IntegerLitExpr
		//	value: prefix + lit
		c.emit_constant(lit.int())
	}
}

pub fn binary(mut c Compiler, can_assign bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	prev := c.parser.prev
	operator_kind := prev.kind
	rule := c.get_rule(operator_kind)
	c.precedence(Precedence.from(u8(rule.precedence) + 1) or { Precedence.none })

	match operator_kind {
		.plus {
			c.emit_op(.add)
			// TODO: some common operations like "+1" and "-1" could (should?) be optimized down to only 1 op...
		}
		.dash {
			c.emit_op(.subtract)
		}
		.star {
			c.emit_op(.multiply)
		}
		.slash {
			c.emit_op(.divide)
		}
		.eq {
			c.emit_op(.eq)
		}
		.ne {
			c.emit_op(.eq)
			c.emit_op(.not)
		}
		.lt {
			c.emit_op(.lt)
		}
		.le {
			// TODO: can be optimized by having only 1 op for this
			c.emit_op(.gt)
			c.emit_op(.not)
		}
		.gt {
			c.emit_op(.gt)
		}
		.ge {
			// TODO: can be optimized by having only 1 op for this
			c.emit_op(.lt)
			c.emit_op(.not)
		}
		else {
			c.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn grouping(mut c Compiler, can_assign bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// eprintln('${@FN}')
	// c.parser.expect(.lpar) or { c.error(err.msg(), pos: c.parser.cur.pos()) }
	c.expr()
	c.parser.expect(.rpar) or { c.error(err.msg(), pos: c.parser.cur.pos()) }
}

pub fn unary(mut c Compiler, can_assign bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// c.parser.expect_any(.dash, .not) or { c.error(err.msg(), pos: c.parser.cur.pos()) }
	prev := c.parser.prev
	c.precedence(.unary)
	match prev.kind {
		.not {
			c.emit_op(.not)
		}
		.dash {
			c.emit_op(.negate)
		}
		else {
			c.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn literal(mut c Compiler, can_assign bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	prev := c.parser.prev
	match prev.kind {
		.key_true {
			c.emit_op(.true)
		}
		.key_false {
			c.emit_op(.false)
		}
		else {
			c.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn and_(mut c Compiler, can_assign bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	end_jump := c.emit_jump(.jump_if_false)

	c.emit_op(.pop)
	c.precedence(.and)

	c.patch_jump(end_jump)
}

pub fn or_(mut c Compiler, can_assign bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	else_jump := c.emit_jump(.jump_if_false)
	end_jump := c.emit_jump(.jump)

	c.patch_jump(else_jump)
	c.emit_op(.pop)

	c.precedence(.or)
	c.patch_jump(end_jump)
}

pub fn variable(mut c Compiler, can_assign bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) can assign = ${can_assign}, ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	prev := c.parser.prev
	match prev.kind {
		.ident {
			c.named_variable(can_assign)
		}
		else {
			c.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn call(mut c Compiler, can_assign bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	arg_count := c.fn_arguments()
	eprintln('> (${ptr_str(c)}) function call with ${arg_count} arguments')
	c.emit_op_byte(.call, arg_count)
}

pub fn (mut c Compiler) fn_arguments() u8 {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// argumentList
	mut arg_count := u8(0)
	if !c.parser.check(.rpar) {
		for {
			c.expr()
			if arg_count == 255 {
				c.error('(${@FILE_LINE}) function "${c.fun.name}" argument list is >= 255 (too many)',
					pos: c.parser.cur.pos()
				)
			}
			arg_count++
			if !c.parser.match(.comma) {
				break
			}
		}
	}
	c.parser.expect(.rpar) or {
		c.error('(${@FILE_LINE}) failed parsing function "${c.fun.name}" argument list end: ${err.msg()}',
			pos: c.parser.cur.pos()
		)
	}
	return arg_count
}

pub fn (mut c Compiler) named_variable(can_assign bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// namedVariable
	prev := c.parser.prev

	mut get_op := OpCode.get_global
	mut set_op := OpCode.set_global

	is_global := c.fun.chunk.has_constant(prev.lexeme)
	mut arg := if !is_global { c.resolve_local(prev) } else { -1 }
	if arg != -1 {
		get_op = .get_local
		set_op = .set_local
	} else {
		arg = c.ident_constant(c.parser.prev)
		get_op = .get_global
		set_op = .set_global
	}
	// TODO: ensure u8 -> int index is correct...

	if can_assign && (c.parser.match(.assign)) {
		c.expr()
		c.emit_op_byte(set_op, u8(arg))
	} else {
		c.emit_op_byte(get_op, u8(arg))
	}
}

pub fn strings(mut c Compiler, can_assign bool) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	prev := c.parser.prev
	match prev.kind {
		.string {
			c.emit_constant(prev.lexeme.trim('\'"'))
		}
		else {
			c.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn (mut c Compiler) fn_params() {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	c.parser.expect(.lpar) or {
		c.error('(${@FILE_LINE}) failed parsing function "${c.fun.name}" parameters start: ${err.msg()}')
		return
	}

	if !c.parser.check(.rpar) {
		for {
			c.fun.arity++
			if c.fun.arity > 255 {
				c.error('(${@FILE_LINE}) "${c.fun.name}" can not have more than 255 function parameters')
			}

			global_index := c.var() // parseVariable
			// c.mark_initialized()
			c.define_var(global_index, true) // TODO: define *const* / immutable var
			if !c.parser.match(.comma) {
				break
			}
		}
	}
	c.parser.expect(.rpar) or {
		c.error('(${@FILE_LINE}) failed parsing function "${c.fun.name}" parameters end: ${err.msg()}')
		return
	}
}

pub fn (mut c Compiler) function(type FnType) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	mut nc := make_compiler(c.config)
	// mut nc := new_compiler(c.config)
	// initCompiler
	nc.enclosing = c
	nc.init(type)
	nc.parser = c.parser

	mut fn_name := '<anonymous>'
	if type != .script {
		fn_name = nc.parser.prev.lexeme
	}
	eprintln('Parsing function "${fn_name}"')
	nc.fun.name = fn_name // TODO: is this ok to do??

	nc.begin_scope()

	nc.fn_params()

	// chunk := nc.parse_chunk() or {
	// 	c.error('(${@FILE_LINE}) failed parsing function "${fn_name}" body: ${err.msg()}')
	// 	return
	// }

	nc.parser.next()
	nc.block_stmt()

	nc.emit_return() // op(.return)
	chunk := nc.fun.chunk
	// INLINE START
	// nc.fun.chunk.init()
	// assert nc.parser != unsafe { nil }
	// // nc.buffer = nc.parser.scan.buffer
	// // chnk := nc.parse()!
	// // nc.parser.next()
	// for !nc.parser.scan.done() {
	// 	nc.decl()
	// }
	//
	// // Transfer scanner errors
	// if nc.parser.scan.errors.len > 0 {
	// 	for e in nc.parser.scan.errors {
	// 		nc.errors << e
	// 	}
	// }
	//
	// nc.emit_op(.return)
	// chunk := nc.fun.chunk
	// INLINE END

	if nc.parser.errors.len > 0 {
		nc.errors << nc.parser.errors
	}

	nc.end_scope()

	// endCompiler:
	if nc.errors.len > 0 {
		for e in nc.errors {
			c.errors << e
		}
	}

	// NOTE: no need to restore "current": current = current->enclosing;
	// NOTE: not on heap currently
	unsafe { free(nc) }

	// ObjFunction* function = endCompiler();
	fun := Fn{
		arity: nc.fun.arity
		chunk: chunk
		name:  nc.fun.name
	}
	c.emit_constant(fun)
}

pub fn (mut c Compiler) precedence(precedence Precedence) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	c.parser.next()
	prefix_fn := c.get_rule(c.parser.prev.kind).prefix
	if prefix_fn == dummy {
		c.error('expected expression prefix fn from rule for "${c.parser.prev.kind}"')
		return
	}

	can_assign := u8(precedence) <= u8(Precedence.assignment)
	prefix_fn(mut c, can_assign)

	for u8(precedence) <= u8(c.get_rule(c.parser.cur.kind).precedence) {
		c.parser.next()
		infix_fn := c.get_rule(c.parser.prev.kind).infix
		infix_fn(mut c, can_assign)
	}
	if can_assign && c.parser.match(.assign) {
		c.error('invalid assignment target')
	}
}

pub fn (mut c Compiler) get_rule(kind token.Kind) Rule {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	return match kind {
		.lpar {
			Rule{
				prefix:     grouping
				infix:      call
				precedence: .call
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
[TOKEN_LEFT_PAREN]    = {grouping, call,   PREC_CALL}, // ADDED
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
