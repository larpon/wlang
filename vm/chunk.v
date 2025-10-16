module vm

import w
// import w.util

pub enum OpCode as u8 {
	nil
	return
	return_value
	assert
	closure
	current_closure
	constant
	constant_u32
	not
	negate
	print
	true
	false
	eq
	gt
	lt
	add
	subtract
	multiply
	divide
	pop
	// define_global
	get_global
	set_global
	get_local
	set_local
	get_free
	jump_direct_if_false
	jump_relative_if_false
	jump_direct
	jump_relative
	loop
	array
	map
	index
	call
	code_end
}

@[params]
pub struct Meta {
pub mut:
	pos w.Pos
}

pub struct Chunk {
pub mut:
	code      []u8
	meta      []Meta // TODO: get rid of this completely. Performance sink...
	constants []Value
}

fn (c Chunk) str() string {
	s := '${@MOD}.${@STRUCT} {
  code: ${c.code}
  meta: [...${c.meta.len}]
  constants: ${c.constants}
}'
	return s
}

pub fn (mut c Chunk) init() {
	c.code.clear()
	c.constants.clear()
	c.meta.clear()
}

pub fn (mut c Chunk) write(code u8, meta Meta) int {
	c.code << code
	c.meta << meta
	return c.code.len - 1
}

pub fn (mut c Chunk) write_u16(bytes u16, meta Meta) int {
	c.code << u8((bytes >> 8) & 0xff)
	c.code << u8(bytes & 0xff)
	c.meta << meta
	c.meta << meta
	return c.code.len - 2
}

pub fn (mut c Chunk) write_op(op OpCode, meta Meta) int {
	c.code << u8(op)
	c.meta << meta
	return c.code.len - 1
}

fn (mut c Chunk) add_constant(v Value) int {
	c.constants << v
	return c.constants.len - 1
}

pub fn (mut c Chunk) has_constant(v Value) bool {
	for constant in c.constants {
		if constant == v {
			return true
		}
	}
	return false
}

// pub fn (mut c Chunk) get_constant_meta(v Value) Meta {
// 	for i, constant in c.constants {
// 		if constant == v {
// 			return c.meta[i]
// 		}
// 	}
// 	return Meta{}
// }

// MOVED TO COMPILER
// pub fn (mut c Chunk) write_constant(v Value, meta Meta) int {
// 	index := c.add_constant(v)
// 	if index > 255 {
// 		eprintln('NOTE: Using .constant_u32 ...')
// 		u32b := util.u32_to_fixed(u32(index))
// 		c.write_op(.constant_u32, meta)
// 		for b in u32b {
// 			c.write(b, meta)
// 		}
// 		return index // c.constants.len - 1
// 	}
// 	c.write_op(.constant, meta)
// 	assert index >= 0 && index <= 255
// 	c.write(u8(index), meta)
// 	return index // c.constants.len - 1
// }

// Returns the number of bytes needed for the arguments to the instruction (the operands)
// at [ip] in [fn]'s bytecode.
pub fn (c &Chunk) byte_operands(ip int) int {
	instruction := OpCode.from(c.code[ip]) or {
		panic('could not get amount of operands for byte at index ${ip}')
	}
	return Chunk.instruction_operands(instruction)
}

pub fn Chunk.instruction_size(op_code OpCode) int {
	return 1 + Chunk.instruction_operands(op_code)
}

pub fn Chunk.instruction_operands(op_code OpCode) int {
	return match op_code {
		.nil, .return, .return_value, .assert, .eq, .gt, .lt, .add, .subtract, .multiply, .divide,
		.not, .negate, .true, .false, .print, .pop, .index, .current_closure {
			0
		}
		.constant, .array, .map, .call, .get_local, .set_local, .get_global, .set_global,
		.get_free {
			1
		}
		.loop, .closure, .code_end, .jump_direct, .jump_relative, .jump_relative_if_false,
		.jump_direct_if_false {
			2
		}
		.constant_u32 {
			4
		}
	}
}
