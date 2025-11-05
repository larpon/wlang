module vm

import w
import w.ast

$if time_compile_ast ? {
	import time
}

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

pub const c_return_op_codes = [OpCode.return, .return_value]

pub struct Compiler {
pub:
	config Config
mut:
	enclosing &Compiler = unsafe { nil }
	fun       Fn
	fun_type  FnType
	//
	i_last_op int
	i_prev_op int
	//
	symbols      map[string]Symbol
	num_defs     int
	free_symbols []Symbol
	//
	exits     []int = []int{cap: 20} // TODO: this can be optimized by using a fixed size and a length int
	continues []int = []int{cap: 20} // TODO: this can be optimized by using a fixed size and a length int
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

// compile compiles the AST `node` into it's VM chunk representation. Call `c.chunk/0` to get the compiled `Chunk`.
pub fn (mut c Compiler) compile(node ast.Node) ! {
	$if time_compile_ast ? {
		mut sw := time.new_stopwatch()
		defer { eprintln('> complied ${node.type_name()} AST in ${sw.elapsed().debug()}') }
	}
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${node.type_name()}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${node.type_name()}"') }
	}

	c.fun.chunk.init()

	// Compile complete AST node to *this* compiler's function chunk
	match node {
		ast.Stmt {
			c.stmt(node)
		}
		ast.Expr {
			c.expr(node)
		}
		ast.Program {
			for stmt in node.body {
				c.stmt(stmt)
			}
		}
	}

	if !c.is_last_op(.return_value) && !c.is_last_op(.return) {
		c.emit_op(.return) // NOTE: functions *always* have a return as their last instruction
	}
	c.patch_ends(.code_end, 0)

	c.exits.clear()
	c.continues.clear()
}

pub fn (c &Compiler) chunk() Chunk {
	return c.fun.chunk
}

pub struct Symbol {
	ident    string
	scope    Scope
	config   VarConfig
	index    int
	is_const bool
}

pub enum Scope as u8 {
	global
	local
	function
	struct
	free
}

@[params]
pub struct VarConfig {
	scope         ?Scope
	is_const      bool
	ignore_lookup bool // TODO: remove this
}

pub fn (mut c Compiler) load_symbol(symbol Symbol) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${symbol.ident}" @${symbol.index} (${symbol.scope})')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${symbol.ident}" @${symbol.index} (${symbol.scope})') }
	}
	if symbol.scope != Scope.function {
		assert symbol.index >= 0 && symbol.index <= 255, 'invalid symbol.index ${symbol.index}'
	}
	match symbol.scope {
		.global, .struct {
			c.emit_op_byte(.get_global, u8(symbol.index))
		}
		.local {
			c.emit_op_byte(.get_local, u8(symbol.index))
		}
		.free {
			c.emit_op_byte(.get_free, u8(symbol.index))
		}
		.function {
			// if !c.is_last_op(.nil) {
			// 	//c.remove_last_op()
			//      c.emit_op(.nil)
			// }
			c.emit_op(.current_closure)
		}
	}
}

// pub fn (mut c Compiler) lookup_var(ident string) ?Symbol {
// 	return c.symbols[ident] or {
// 		if c.enclosing != unsafe { nil } {
// 			sym := c.enclosing.resolve_var(ident) or { return none }
// 			return sym
// 		}
// 		return none
// 	}
// }

pub fn (mut c Compiler) define_function(ident string) Symbol {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${ident}"')
		defer {
			sym := c.symbols[ident]
			eprintln('< (${ptr_str(c)}) ${@FN} "${ident}" @${sym.index} (${sym.scope})')
		}
	}

	// TODO: make a way more efficient symbol table

	// eprintln('compiler (${ptr_str(c)}) symbol.index: -1 ident: "${ident}" scope: "${scope}"')
	symbol := Symbol{
		ident:    ident
		scope:    .function
		is_const: true
		index:    -1
	}
	// eprintln('defining var symbol "${ident}" as ${scope}:')
	c.symbols[ident] = symbol
	return symbol
}

// TODO: maybe move the functionality of this and `define_function` to `define_var` and rename that to `define_symbol`,
// also remove the result error (!), since it cannot fail other that on OS / allocation level?
// pub fn (mut c Compiler) define_struct(ident string) Symbol {
// 	$if trace_compiler ? {
// 		eprintln('> (${ptr_str(c)}) ${@FN} "${ident}"')
// 		defer {
// 			sym := c.symbols[ident]
// 			eprintln('< (${ptr_str(c)}) ${@FN} "${ident}" @${sym.index} (${sym.scope})')
// 		}
// 	}
//
// 	// TODO: make a way more efficient symbol table
//
// 	// eprintln('compiler (${ptr_str(c)}) symbol.index: -1 ident: "${ident}" scope: "${scope}"')
// 	symbol := Symbol{
// 		ident:    ident
// 		scope:    .struct
// 		is_const: true
// 		index:    -2
// 	}
// 	// eprintln('defining var symbol "${ident}" as ${scope}:')
// 	c.symbols[ident] = symbol
// 	return symbol
// }

pub fn (mut c Compiler) define_var(ident string, var_config VarConfig) Symbol {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${ident}"')
		defer {
			sym := c.symbols[ident]
			eprintln('< (${ptr_str(c)}) ${@FN} "${ident}" @${sym.index} (${sym.scope})')
		}
	}

	mut scope := if c.enclosing == unsafe { nil } { Scope.global } else { Scope.local }

	// TODO: make a way more efficient symbol table
	var_index := c.num_defs
	//  if scope == .global {
	// 	c.fun.chunk.add_constant(ident)
	// } else {
	//    c.num_defs
	// 	// c.symbols.len
	// }

	if force_scope := var_config.scope {
		// eprintln('forcing scope "${force_scope}" from config on "${ident}".')
		scope = force_scope
	}

	// eprintln('compiler (${ptr_str(c)}) symbol.index: ${var_index} ident: "${ident}" scope: "${scope}"')
	symbol := Symbol{
		ident:    ident
		scope:    scope
		is_const: var_config.is_const
		index:    var_index
	}
	// eprintln('defining var symbol "${ident}" as ${scope}:')
	c.symbols[ident] = symbol
	c.num_defs++
	return symbol
}

pub fn (mut c Compiler) resolve_var(ident string) !Symbol {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${ident}"')
	}

	sym := c.symbols[ident] or {
		if c.enclosing != unsafe { nil } {
			mut symbol := c.enclosing.resolve_var(ident)!
			if symbol.scope == .global {
				// eprintln('resolved "${symbol.ident}" in parent scope ${symbol.scope}.')
				// eprintln('Symbol "${symbol.ident}" in parent scope ${symbol.scope} from: ${symbol.index}.')
				// symbol = c.define_var(symbol.ident, VarConfig{
				// 	...symbol.config
				// 	scope: .global
				// })!
				// eprintln('Symbol "${symbol.ident}" in parent scope ${symbol.scope} to: ${symbol.index}.')
				// eprintln('transferred "${ident}" to global scope of compiler (${ptr_str(c)}).')
				$if trace_compiler ? {
					eprintln('< (${ptr_str(c)}) ${@FN} from global enclosing "${symbol.ident}" @${symbol.index} (${symbol.scope})')
				}
				return symbol
			}

			// "free" symbol
			c.free_symbols << symbol
			$if trace_compiler ? {
				eprintln('+ (${ptr_str(c)}) ${@FN} freeing "${symbol.ident}" @${symbol.index} (${symbol.scope}) ...')
			}
			c.enclosing.symbols[ident] = Symbol{
				...symbol
				index: c.free_symbols.len - 1
				scope: .free
			}
			symbol = c.enclosing.symbols[ident]
			$if trace_compiler ? {
				eprintln('< (${ptr_str(c)}) ${@FN} freed as "${symbol.ident}" @${symbol.index} (${symbol.scope})')
			}
			return symbol
		}
		return error('${@FILE_LINE} ${@FN} failed to resolve identifier "${ident}"')
	}
	$if trace_compiler ? {
		eprintln('< (${ptr_str(c)}) ${@FN} "${sym.ident}" @${sym.index} (${sym.scope})')
	}
	return sym
}

pub fn (mut c Compiler) emit_op(op_code OpCode) int {
	// c.fun.chunk.write_op(op_code, pos: c.parser.cur.pos())
	c.i_prev_op = c.i_last_op
	c.i_last_op = c.fun.chunk.write_op(op_code)
	return c.i_last_op
}

pub fn (mut c Compiler) emit_byte(b u8) int {
	// c.fun.chunk.write(b, pos: c.parser.cur.pos())
	return c.fun.chunk.write(b)
}

pub fn (mut c Compiler) emit_op_byte(op_code OpCode, b1 u8) int {
	// // "emit_bytes" / emitBytes
	// c.fun.chunk.write_op(op_code, pos: c.parser.cur.pos())
	// c.fun.chunk.write(b2, pos: c.parser.cur.pos())
	code_index := c.emit_op(op_code)
	c.fun.chunk.write(b1)
	return code_index
}

pub fn (mut c Compiler) emit_short(b u16) int {
	return c.fun.chunk.write_u16(b)
}

pub fn (mut c Compiler) emit_op_short(op_code OpCode, b u16) int {
	code_index := c.emit_op(op_code)
	c.fun.chunk.write_u16(b)
	return code_index
}

pub fn (mut c Compiler) emit_constant(value Value) {
	// return c.fun.chunk.write_constant(value, pos: c.parser.cur.pos())
	// return c.fun.chunk.write_constant(value) //, pos: c.parser.cur.pos())

	index := c.fun.chunk.add_constant(value)
	if index > max_u8 {
		eprintln('NOTE: Using .constant_u32 ...')
		panic('TODO: more testing of which values fits best instead of guessing...')
		// u32b := util.u32_to_fixed(u32(index))
		// c.write_op(.constant_u32, meta)
		// for b in u32b {
		// 	c.write(b, meta)
		// }
		// return index // c.constants.len - 1
	}
	// c.write_op(.constant, meta)
	assert index >= 0 && index <= max_u8
	c.emit_op_byte(.constant, u8(index))
	// c.write(u8(index), meta)
	// return index // c.constants.len - 1
}

pub fn (mut c Compiler) emit_closure(value Value, amount_free_vars int) {
	fn_index := c.fun.chunk.add_constant(value)
	if fn_index > max_u8 {
		eprintln('NOTE: Using .constant_u32 ...')
		panic('TODO: more testing of which values fits best instead of guessing...')
		// u32b := util.u32_to_fixed(u32(index))
		// c.write_op(.constant_u32, meta)
		// for b in u32b {
		// 	c.write(b, meta)
		// }
		// return index // c.constants.len - 1
	}
	// c.write_op(.constant, meta)
	assert fn_index >= 0 && fn_index <= max_u8
	c.emit_op(.closure)
	c.emit_byte(u8(fn_index))
	c.emit_byte(u8(amount_free_vars))
}

pub fn (c &Compiler) is_last_op(op_code OpCode) bool {
	if c.i_last_op < 0 || c.i_last_op >= c.fun.chunk.code.len {
		return false
	}
	return c.fun.chunk.code[c.i_last_op] == u8(op_code)
}

pub fn (c &Compiler) get_last_op() OpCode {
	if c.i_last_op < 0 || c.i_last_op >= c.fun.chunk.code.len {
		return .code_end
	}
	return unsafe { OpCode(c.fun.chunk.code[c.i_last_op]) }
}

pub fn (mut c Compiler) remove_last_op() {
	code_index := c.i_last_op
	op_code := unsafe { OpCode(c.fun.chunk.code[code_index]) }
	// eprintln('removing "${op_code}"')
	op_operands := Chunk.instruction_operands(op_code)
	mut delete := 1 + op_operands
	for i := code_index + op_operands; i < c.fun.chunk.code.len; i-- {
		c.fun.chunk.code.delete(i)
		delete--
		if delete <= 0 {
			break
		}
	}
}

pub fn (mut c Compiler) emit_jump(op_code OpCode) int {
	assert op_code in [OpCode.jump, .jump_if_false, .jump_if_true, .loop_end, .code_end]
	//.jump_relative, .jump_if_false, .jump_relative_if_false, .code_end]
	ci := c.emit_op_short(op_code, 65535) // 16bit bytes for jumping over <= 65535 bytes of code
	// eprintln('emitting jump .${op_code} at index ${ci}')
	// if op_code in [.jump_relative, .jump_relative_if_false] {
	// 	return c.fun.chunk.code.len - 2 // code index where 1st byte after op_code was inserted
	// }
	return ci // code index where op_code was inserted
}

pub fn (mut c Compiler) patch_jump(jump_code_index int, jump_address int) {
	if jump_address > max_u16 {
		c.error('can not jump over ${jump_address} bytes of code. Max is ${max_u16}')
	}

	// eprintln('patching jump at index ${jump_code_index}/${c.fun.chunk.code.len}...')
	op_code := unsafe { OpCode(c.fun.chunk.code[jump_code_index]) }
	assert op_code in [OpCode.jump, .jump_if_false, .jump_if_true], c.config.source
	// eprintln('patching jump .${op_code} at index ${jump_code_index}')

	jump := u16(jump_address)
	offset := jump_code_index + 1
	// bytes := util.u16_to_fixed(jump)
	// c.fun.chunk.code[offset] = bytes[0]
	// c.fun.chunk.code[offset + 1] = bytes[1]
	c.fun.chunk.code[offset] = u8((jump >> 8) & 0xff)
	c.fun.chunk.code[offset + 1] = u8(jump & 0xff)
}

//
// OFFSET (relative) BASED JUMP (WORKING)
//

// pub fn (mut c Compiler) patch_relative_jump(offset int) {
// 	// -2 to adjust for the bytecode for the jump offset itself.
// 	// currentChunk()->count - offset - 2;
// 	jump := c.fun.chunk.code.len - offset - 2
//
// 	if jump > max_u16 {
// 		c.error('can not jump over ${jump} bytes of code. Max is ${max_u16}')
// 	}
// 	// currentChunk()->code[offset] = (jump >> 8) & 0xff;
// 	// currentChunk()->code[offset + 1] = jump & 0xff;
// 	c.fun.chunk.code[offset] = u8((jump >> 8) & 0xff)
// 	c.fun.chunk.code[offset + 1] = u8(jump & 0xff)
// }

// pub fn (mut c Compiler) replace_instruction(pos int, new_instruction [4]byte, new_instruction_len u8) {
//   assert new_instruction_len <= 4
//   assert c.fun.chunk.byte_operands(pos) == new_instruction_len
// 	for i := 0; i < new_instruction_len; i++ {
// 		c.fun.chunk.code[pos+i] = new_instruction[i]
// 	}
// }

// pub fn (mut c Compiler) change_u8_operand(op_pos int, operand u8) {
// 	assert c.fun.chunk.byte_operands(op_pos) == 1
// 	c.fun.chunk.code[op_pos + i] = operand
// }
//
// pub fn (mut c Compiler) change_u16_operand(op_pos int, operand u16) {
// 	assert c.fun.chunk.byte_operands(op_pos) == 2
// 	c.fun.chunk.code[op_pos + i] = operand
// }

pub fn (c &Compiler) code_end() int {
	return c.fun.chunk.code.len
}

pub fn (mut c Compiler) patch_ends(op_end OpCode, from int) {
	assert op_end in [OpCode.code_end, .loop_end]
	// Find any placeholder instructions (which will be .code_end in the bytecode) and replace them with real jumps to *current* position.
	mut i := from
	code_end := c.code_end()
	for i < code_end {
		op_code := unsafe { OpCode(c.fun.chunk.code[i]) }
		// dump(op_code)
		op_size := Chunk.instruction_size(op_code)
		if op_code == op_end {
			c.fun.chunk.code[i] = u8(OpCode.jump)
			c.patch_jump(i, code_end)
		} else {
			// Next instruction and it's operands
			i += op_size
		}
	}
}

pub fn (mut c Compiler) emit_loop(loop_start int) int {
	assert loop_start >= 0 && loop_start <= max_u16
	ci := c.emit_op_short(.loop, u16(loop_start))
	return ci // code index where '.loop' was inserted
}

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
	$if trace_compiler ? {
		eprintln('Made (stack) compiler ${ptr_str(c)}...')
	}
	return c
}

pub fn (mut c Compiler) shutdown() {
	unsafe { c.symbols.free() }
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
