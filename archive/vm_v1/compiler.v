module vm_v1

import w
import w.util
import w.token

const c_local_stack_max = $d('local_stack', 256)

// pub const min_i8 = i8(-128)
// pub const max_i8 = i8(127)
//
// pub const min_i16 = i16(-32768)
// pub const max_i16 = i16(32767)
//
// pub const min_i32 = i32(-2147483648)
// pub const max_i32 = i32(2147483647)
//
// pub const min_int = int(-2147483648)
// pub const max_int = int(2147483647)

// -9223372036854775808 is wrong, because C compilers parse literal values
// without sign first, and 9223372036854775808 overflows i64, hence the
// consecutive subtraction by 1
// pub const min_i64 = i64(-9223372036854775807 - 1)
// pub const max_i64 = i64(9223372036854775807)
//
// pub const min_u8 = u8(0)
// pub const max_u8 = u8(255)
//
// pub const min_u16 = u16(0)
pub const max_u16 = u16(65535)

// pub const min_u32 = u32(0)
// pub const max_u32 = u32(4294967295)
//
// pub const min_u64 = u64(0)
// pub const max_u64 = u64(18446744073709551615)

pub struct Local {
pub mut:
	tok   token.Token
	depth int
	meta  Meta
}

pub struct Compiler {
pub:
	config Config
mut:
	enclosing &Compiler = unsafe { nil }
	fun       Fn
	fun_type  FnType

	locals      [$d('local_stack', 256)]Local
	locals_len  int
	scope_depth int
	buffer      []u8
	parser      &Parser = unsafe { nil }

	innermost_loop_start       int = -1
	innermost_loop_scope_depth int // = 0
pub mut:
	errors []w.WError
}

pub fn (mut c Compiler) init(fn_type FnType) {
	// c.enclosing = // TODO: just get from init fn arg??
	c.innermost_loop_start = -1
	c.innermost_loop_scope_depth = 0

	// NOTE: already done via V's implicit zero fields
	// c.fun = NULL;
	c.fun_type = fn_type
	//
	// c.local_count = 0;
	// c.scope_depth = 0;
	//
	// c.function = newFunction();

	// if c.fun_type != .script {
	//   c.fun.name = copyString(parser.previous.start, parser.previous.length)
	// }

	mut local := Local{
		tok:   token.make(.unknown, '', w.Pos{})
		depth: 0
		// is_captured: false
	}

	//> Methods and Initializers slot-zero
	if c.fun_type != .function {
		local.tok = token.make(.unknown, 'this', w.Pos{})
	}

	c.locals[c.locals_len] = local
	c.locals_len++
}

pub fn (mut c Compiler) parse_chunk() !Chunk {
	c.fun.chunk.init()

	assert c.parser != unsafe { nil }, 'No parser sat'

	// Transfer raw code buffer from scanner to avoid copying
	// TODO: test if this works:
	// if c.fun_type != .function {
	c.buffer = c.parser.scan.buffer
	// }

	chnk := c.parse()!

	if c.parser.errors.len > 0 {
		c.errors << c.parser.errors
	}
	// unsafe { free(c.parser) }
	return chnk
}

pub fn (mut c Compiler) parse() !Chunk {
	if c.fun_type != .function {
		// NOTE: silences "error: expected expression prefix fn from rule for "rcbr""
		c.parser.next()
	}
	for !c.parser.scan.done() {
		c.decl()
	}

	// Transfer scanner errors
	if c.parser.scan.errors.len > 0 {
		for e in c.parser.scan.errors {
			c.errors << e
		}
	}
	// END Parser
	c.emit_op(.return)
	return c.fun.chunk
}

pub fn (mut c Compiler) begin_scope() {
	c.scope_depth++
}

pub fn (mut c Compiler) end_scope() {
	c.scope_depth--

	for c.locals_len > 0 && c.locals[c.locals_len - 1].depth > c.scope_depth {
		c.emit_op(.pop)
		c.locals_len--
	}
}

pub fn (mut c Compiler) resolve_local(tok token.Token) int {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${tok.lexeme}" "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	// resolveLocal
	i := c.get_local_index(tok)
	if i >= 0 {
		local := c.locals[i]
		if tok.lexeme == local.tok.lexeme {
			if local.depth == -1 {
				c.error('can not read local variable "${tok.lexeme}" in its own initializer',
					pos: tok.pos()
				)
				// return -1
			}
			return i
		}
	}
	return -1
}

pub fn (c &Compiler) get_local_index(tok token.Token) int {
	for i := c.locals_len - 1; i >= 0; i-- {
		local := c.locals[i]
		if tok.lexeme == local.tok.lexeme {
			return i
		}
	}
	return -1
}

pub fn (mut c Compiler) add_local(tok token.Token, meta Meta) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} adding local "${tok.lexeme}" "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	if c.locals_len >= c_local_stack_max {
		c.error('too many local variables in function', pos: tok.pos())
		return
	}
	// Local* local = &current->locals[current->localCount++];
	// local->name = name;
	// local->depth = current->scopeDepth;
	c.locals[c.locals_len].tok = tok
	c.locals[c.locals_len].depth = -1 // c.scope_depth
	c.locals[c.locals_len].meta = meta
	// eprintln('Added "${tok.lexeme}" to locals at index ${c.locals_len}')
	c.locals_len++
}

pub fn (mut c Compiler) mark_initialized() {
	if c.scope_depth == 0 {
		return
	}
	c.locals[c.locals_len - 1].depth = c.scope_depth
}

pub fn (mut c Compiler) mark_const() {
	c.locals[c.locals_len - 1].meta.is_const = true
}

pub fn (mut c Compiler) emit_jump(op_code OpCode) int {
	assert op_code in [OpCode.jump, .jump_if_false, .code_end]
	c.emit_op(op_code)
	c.emit_byte(0xff) // 16bit bytes for jumping over 65535 bytes of code
	c.emit_byte(0xff)
	// currentChunk()->count - 2
	return c.fun.chunk.code.len - 2
}

pub fn (mut c Compiler) emit_loop(loop_start int) {
	c.emit_op(.loop)

	offset := c.fun.chunk.code.len - loop_start + 2
	if offset > max_u16 {
		c.error('loop body too large. Max is ${max_u16}')
	}

	c.emit_byte(u8((offset >> 8) & 0xff))
	c.emit_byte(u8(offset & 0xff))
}

pub fn (mut c Compiler) emit_return() {
	// Calls and Functions return-nil < Methods and Initializers return-this
	//   emitByte(OP_NIL);

	c.emit_op(.nil)
	// if (c.fun_type == TYPE_INITIALIZER) {
	//   emitBytes(OP_GET_LOCAL, 0);
	// } else {
	//   emitByte(OP_NIL);
	// }

	//< Methods and Initializers return-this
	c.emit_op(.return)
}

pub fn (mut c Compiler) patch_jump(offset int) {
	// -2 to adjust for the bytecode for the jump offset itself.
	// currentChunk()->count - offset - 2;
	jump := c.fun.chunk.code.len - offset - 2

	if jump > max_u16 {
		c.error('can not jump over ${jump} bytes of code. Max is ${max_u16}')
	}

	// currentChunk()->code[offset] = (jump >> 8) & 0xff;
	// currentChunk()->code[offset + 1] = jump & 0xff;
	c.fun.chunk.code[offset] = u8((jump >> 8) & 0xff)
	c.fun.chunk.code[offset + 1] = u8(jump & 0xff)
}

pub fn (mut c Compiler) emit_op(op_code OpCode) {
	c.fun.chunk.write_op(op_code, pos: c.parser.cur.pos())
}

pub fn (mut c Compiler) emit_byte(b u8) {
	c.fun.chunk.write(b, pos: c.parser.cur.pos())
}

pub fn (mut c Compiler) emit_op_byte(op_code OpCode, b2 u8) {
	// "emit_bytes" / emitBytes
	c.fun.chunk.write_op(op_code, pos: c.parser.cur.pos())
	c.fun.chunk.write(b2, pos: c.parser.cur.pos())
}

pub fn (mut c Compiler) emit_constant(value Value) int {
	return c.fun.chunk.write_constant(value, pos: c.parser.cur.pos())
}

pub type ParseFn = fn (mut Compiler, bool)

pub struct Rule {
	prefix     ParseFn = dummy
	infix      ParseFn = dummy
	precedence Precedence
}

fn dummy(mut c Compiler, can_assign bool) {}

pub fn new_parser(config Config) &Parser {
	p := &Parser{
		config: config
	}
	return p
}

pub fn new_compiler(config Config) &Compiler {
	c := &Compiler{
		config: config
	}
	eprintln('New (heap) compiler ${ptr_str(c)}...')
	return c
}

pub fn make_compiler(config Config) Compiler {
	c := Compiler{
		config: config
	}
	eprintln('Made (stack) compiler ${ptr_str(c)}...')
	return c
}

// pub fn (c &Compiler) last_error() w.WError {
// 	return c.errors[c.errors.len - 1]
// }

pub fn (mut c Compiler) error_stmt(msg string, error_config ErrorConfig) {
	c.error(msg, error_config)
}

pub fn (mut c Compiler) error_expr(msg string, error_config ErrorConfig) {
	c.error(msg, error_config)
}

pub fn (mut c Compiler) error(msg string, error_config ErrorConfig) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${msg}" "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	}
	details := error_config.details
	mut text := msg
	if c.buffer.len > 0 {
		// TODO: yuk-sauce but good enough for now
		source := c.buffer
		pos := error_config.pos
		// NOTE: pos.index == start of token
		mut index_of_eol_above := util.index(source, `\n`, pos.index, -1) + 1
		if index_of_eol_above < 0 {
			index_of_eol_above = 0
		}
		mut index_of_start_above := util.index(source, `\n`, index_of_eol_above, -1) - 1
		excerpt_before := source#[index_of_start_above..index_of_eol_above].clone()

		mut index_of_eol := util.index(source, `\n`, pos.index, 1)
		if index_of_eol < 0 {
			index_of_eol = source.len
		}
		excerpt_mid := source#[index_of_eol_above..index_of_eol].clone()

		mut index_of_eol_below := util.index(source, `\n`, index_of_eol, 1)
		excerpt_after := source#[index_of_eol..index_of_eol_below].clone()
		mut excerpt := ''

		if excerpt_before.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_before.data) }
		}
		if excerpt_mid.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_mid.data) }
			excerpt_underline := ' '.repeat(pos.index - index_of_eol_above) + '~'.repeat(pos.len)
			excerpt += '\n' + excerpt_underline
		}
		if excerpt_after.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_after.data) }
		}
		text += '\n' + excerpt
	}

	c.errors << w.WError{
		text:     text
		location: w.Location{
			path: if c.config.file != '' { c.config.file } else { '<memory>' }
			pos:  error_config.pos
		}
		details:  details
	}

	// TODO: make logic for syncronization of parser state somehow:
	// https://craftinginterpreters.com/parsing-expressions.html#synchronizing-a-recursive-descent-parser
	// p.next() // advance just one token after error for now...
}
