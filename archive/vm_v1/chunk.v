module vm_v1

import w
import w.util

pub enum OpCode as u8 {
	nil
	return
	assert
	constant
	constant_u32
	not
	negate
	println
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
	define_global
	get_global
	set_global
	get_local
	set_local
	jump_if_false
	jump
	loop
	call
	code_end
}

@[params]
pub struct Meta {
pub mut:
	pos      w.Pos
	is_const bool
}

pub struct Chunk {
pub mut:
	code      []u8
	constants []Value
	meta      []Meta
}

pub fn (mut c Chunk) init() {
	c.code.clear()
	c.constants.clear()
	c.meta.clear()
}

pub fn (mut c Chunk) write(code u8, meta Meta) {
	c.code << code
	c.meta << meta
}

pub fn (mut c Chunk) write_op(op OpCode, meta Meta) {
	c.code << u8(op)
	c.meta << meta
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

pub fn (mut c Chunk) get_constant_meta(v Value) Meta {
	for i, constant in c.constants {
		if constant == v {
			return c.meta[i]
		}
	}
	return Meta{}
}

pub fn (mut c Chunk) write_constant(v Value, meta Meta) int {
	index := c.add_constant(v)
	if index > 255 {
		eprintln('NOTE: Using .constant_u32 ...')
		u32b := util.u32_to_fixed(u32(index))
		c.write_op(.constant_u32, meta)
		for b in u32b {
			c.write(b, meta)
		}
		return index // c.constants.len - 1
	}
	c.write_op(.constant, meta)
	assert index >= 0 && index <= 255
	c.write(u8(index), meta)
	return index // c.constants.len - 1
}

// Returns the number of bytes for the arguments to the instruction
// at [ip] in [fn]'s bytecode.
pub fn (c &Chunk) get_byte_count_for_arguments(ip int) int {
	instruction := unsafe { OpCode(c.code[ip]) }
	return match instruction {
		.nil, .return, .code_end, .assert, .eq, .gt, .lt, .add, .subtract, .multiply, .divide,
		.not, .negate, .true, .false, .println, .pop {
			0
		}
		.call, .get_local, .set_local, .constant, .define_global, .get_global, .set_global {
			1
		}
		.loop, .jump, .jump_if_false {
			2
		}
		.constant_u32 {
			4
		}
	}
}
