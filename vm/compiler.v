module vm

import w
import w.ast
// import w.util
// import w.token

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

pub struct Compiler {
pub:
	config Config
mut:
	enclosing &Compiler = unsafe { nil }
	fun       Fn
	fun_type  FnType
pub mut:
	errors []w.WError
}

@[params]
pub struct ErrorConfig {
	pos     w.Pos
	details w.Details
}

pub fn (mut c Compiler) init(fn_type FnType) {
	// NOTE: already done via V's implicit zero fields
	// c.fun = NULL;
	c.fun_type = fn_type
}

pub fn (mut c Compiler) compile(node ast.Node) !Chunk {
	c.fun.chunk.init()
	// Compile complete AST to this compiler's function chunk
	match node {
		ast.Stmt {
			c.stmt(node)
		}
		ast.Expr {
			c.expr(node)
		}
	}

	c.emit_op(.return) // TODO: implict / explicit returns...
	return c.fun.chunk
}

// pub fn (mut c Compiler) emit_jump(op_code OpCode) int {
// 	assert op_code in [OpCode.jump, .jump_if_false, .code_end]
// 	c.emit_op(op_code)
// 	c.emit_byte(0xff) // 16bit bytes for jumping over <= 65535 bytes of code
// 	c.emit_byte(0xff)
// 	// currentChunk()->count - 2
// 	return c.fun.chunk.code.len - 2
// }
//
// pub fn (mut c Compiler) emit_loop(loop_start int) {
// 	c.emit_op(.loop)
//
// 	offset := c.fun.chunk.code.len - loop_start + 2
// 	if offset > max_u16 {
// 		c.error('loop body too large. Max is ${max_u16}')
// 	}
//
// 	c.emit_byte(u8((offset >> 8) & 0xff))
// 	c.emit_byte(u8(offset & 0xff))
// }
//
// pub fn (mut c Compiler) emit_return() {
// 	// Calls and Functions return-nil < Methods and Initializers return-this
// 	//   emitByte(OP_NIL);
//
// 	c.emit_op(.nil)
// 	// if (c.fun_type == TYPE_INITIALIZER) {
// 	//   emitBytes(OP_GET_LOCAL, 0);
// 	// } else {
// 	//   emitByte(OP_NIL);
// 	// }
//
// 	//< Methods and Initializers return-this
// 	c.emit_op(.return)
// }
//
// pub fn (mut c Compiler) patch_jump(offset int) {
// 	// -2 to adjust for the bytecode for the jump offset itself.
// 	// currentChunk()->count - offset - 2;
// 	jump := c.fun.chunk.code.len - offset - 2
//
// 	if jump > max_u16 {
// 		c.error('can not jump over ${jump} bytes of code. Max is ${max_u16}')
// 	}
//
// 	// currentChunk()->code[offset] = (jump >> 8) & 0xff;
// 	// currentChunk()->code[offset + 1] = jump & 0xff;
// 	c.fun.chunk.code[offset] = u8((jump >> 8) & 0xff)
// 	c.fun.chunk.code[offset + 1] = u8(jump & 0xff)
// }
//
pub fn (mut c Compiler) emit_op(op_code OpCode) {
	// c.fun.chunk.write_op(op_code, pos: c.parser.cur.pos())
	c.fun.chunk.write_op(op_code)
}

pub fn (mut c Compiler) emit_byte(b u8) {
	// c.fun.chunk.write(b, pos: c.parser.cur.pos())
}

pub fn (mut c Compiler) emit_op_byte(op_code OpCode, b2 u8) {
	// // "emit_bytes" / emitBytes
	// c.fun.chunk.write_op(op_code, pos: c.parser.cur.pos())
	// c.fun.chunk.write(b2, pos: c.parser.cur.pos())
	c.fun.chunk.write_op(op_code)
	c.fun.chunk.write(b2)
}

pub fn (mut c Compiler) emit_constant(value Value) int {
	// return c.fun.chunk.write_constant(value, pos: c.parser.cur.pos())
	return 0
}

// pub fn new_compiler(config Config) &Compiler {
// 	c := &Compiler{
// 		config: config
// 	}
// 	eprintln('New (heap) compiler ${ptr_str(c)}...')
// 	return c
// }

pub fn make_compiler(config Config) Compiler {
	c := Compiler{
		config: config
	}
	$if trace_compiler ? {
		eprintln('Made (stack) compiler ${ptr_str(c)}...')
	}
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
	// $if trace_compiler ? {
	// 	eprintln('> (${ptr_str(c)}) ${@FN} "${msg}" "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"')
	// 	defer { eprintln('< (${ptr_str(c)}) ${@FN} "${c.parser.prev.lexeme}" -> "${c.parser.cur.lexeme}"') }
	// }
	details := error_config.details
	mut text := msg
	// if c.buffer.len > 0 {
	// 	// TODO: yuk-sauce but good enough for now
	// 	source := c.buffer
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
	//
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
