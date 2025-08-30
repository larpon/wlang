module chunk

import w
import w.vm.value { Value }
import w.util

pub enum OpCode as u8 {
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

pub fn (c &Chunk) disassemble(name string) {
	eprintln('== ${name} ==')
	mut offset := 0
	for offset < c.code.len {
		offset = c.disassemble_instruction(offset)
	}
}

// Returns the number of bytes for the arguments to the instruction
// at [ip] in [fn]'s bytecode.
pub fn (c &Chunk) get_byte_count_for_arguments(ip int) int {
	instruction := unsafe { OpCode(c.code[ip]) }
	return match instruction {
		.return, .code_end, .assert, .eq, .gt, .lt, .add, .subtract, .multiply, .divide, .not,
		.negate, .true, .false, .println, .pop {
			0
		}
		.get_local, .set_local, .constant, .define_global, .get_global, .set_global {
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

pub fn (c &Chunk) disassemble_instruction(offset int) int {
	// dump(c)
	code := c.code[offset]
	instruction := OpCode.from(code) or { panic('unknown OpCode ${code}: ${err}') }

	line_info := if offset > 0 && c.meta[offset].pos.line == c.meta[offset - 1].pos.line {
		'   | '
	} else {
		'${c.meta[offset].pos.line:4}'
	}

	match instruction {
		.loop {
			sign := -1
			mut jump := u16(u16(c.code[offset + 1]) << 8)
			jump |= c.code[offset + 2]
			eprintln('${offset:04} ${line_info} .${instruction} ${offset + 3 + sign * jump}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			return offset + 1 + 2
		}
		.jump, .jump_if_false {
			sign := 1
			mut jump := u16(u16(c.code[offset + 1]) << 8)
			jump |= c.code[offset + 2]
			eprintln('${offset:04} ${line_info} .${instruction} ${offset + 3 + sign * jump}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			return offset + 1 + 2
		}
		.return, .code_end {
			// simpleInstruction
			eprintln('${offset:04} ${line_info} .${instruction}')
			return offset + 1
		}
		.get_local, .set_local {
			// byteInstruction(const char* name, Chunk* chunk, int offset)
			slot := c.code[offset + 1]
			// printf("%-16s %4d\n", name, slot);
			eprintln('${offset:04} ${line_info} .${instruction} -> ${slot}')
			return offset + 1 + 1
		}
		.constant, .define_global, .get_global, .set_global {
			// constantInstruction
			constant_index := c.code[offset + 1]
			constant_value := c.constants[constant_index]
			constant := constant_value.literal()
			eprintln('${offset:04} ${line_info} .${instruction}:${constant_index} -> "${constant}"')
			return offset + 1 + 1
		}
		.constant_u32 {
			// constantInstruction
			mut b32 := [util.c_u32_size]u8{}
			b32[0] = c.code[offset + 1]
			b32[1] = c.code[offset + 2]
			b32[2] = c.code[offset + 3]
			b32[3] = c.code[offset + 4]
			constant_index := util.fixed_to_u32(b32)
			constant_value := c.constants[constant_index]
			constant := constant_value.literal()
			eprintln('${offset:04} ${line_info} .${instruction}:${constant_index} -> "${constant}"')
			return offset + 1 + 4
		}
		.assert, .eq, .gt, .lt, .add, .subtract, .multiply, .divide, .not, .negate, .true, .false,
		.println, .pop {
			// simpleInstruction
			eprintln('${offset:04} ${line_info} .${instruction}')
			return offset + 1
		}
	}
	panic('ouch')
	// return offset + 1
}
