// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module bytecode

pub enum OpCode as u8 {
	nil
	return
	return_value
	return_err
	return_none
	return_propagate
	clear_opt_res
	jump_if_no_opt_res
	assert
	closure
	current_closure
	constant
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
	bit_and
	bit_or
	bit_xor
	bit_not
	shl
	shr
	ushr
	mod
	pop
	get_global
	set_global
	get_local
	set_local
	get_free
	jump
	jump_if_false
	jump_if_true
	loop
	struct
	union
	member_get
	member_set
	index
	call
	spawn
	call_ffi
	read_ffi_var
	write_ffi_var
	get_context
	set_context
	context_push
	context_pop
	context_init_end // NOTE: NO-OP used to mark the end of the implicit `context`, used for easier testing of byte code
	builtin_end      // NOTE: NO-OP marking the end of injected builtin/module code (first byte of user code), used for easier testing of byte code
	loop_end
	debug // operands: kind u8 + value u16 (3 operand bytes = 4 bytes total)
	code_end
	addr_of     // operands: u8 scope (0=local, 1=global) + u16 slot/index + u8 (<w.Type enum value> 0=boxed Value). NOTE: always heap allocates
	deref       // dereference a pointer
	write_deref // write to the pointed to address (inverse of `deref`): `*ptr = ...`
	cast        // operands: target Type byte + is_ref byte
	reinterpret // operands: target Type byte. For bit identical C union fields
	fixed_array // operands: u8 FixedArrayInitKind + u16 len, builds a stack FixedArray (NOTE: in W's VM (in V) it is not *really* on the stack...)
}

// FixedArrayInitKind selects how `.fixed_array` consumes its top-of-stack operand(s).
pub enum FixedArrayInitKind as u8 {
	values // pops `len` values into the new array, in order.
	fill   // pops one value and fills the new array of `len` copies.
}

pub struct Chunk {
pub mut:
	// TODO: could also be just a fixed sized arrays someday...
	code      []u8    = []u8{cap: 1024}
	constants []Value = []Value{cap: 1024}
}

// TODO: this is currently useless, consider removing when development is further
pub fn (mut c Chunk) init() {
	c.code.clear()
	c.constants.clear()
}

pub fn (mut c Chunk) free() {
	unsafe {
		c.code.free()
		c.constants.free()
	}
}

pub fn (mut c Chunk) write(code u8) int {
	c.code << code
	return c.code.len - 1
}

pub fn (mut c Chunk) write_u16(bytes u16) int {
	c.code << u8((bytes >> 8) & 0xff)
	c.code << u8(bytes & 0xff)
	return c.code.len - 2
}

pub fn (mut c Chunk) write_u32(val u32) int {
	c.code << u8((val >> 24) & 0xff)
	c.code << u8((val >> 16) & 0xff)
	c.code << u8((val >> 8) & 0xff)
	c.code << u8(val & 0xff)
	return c.code.len - 4
}

@[inline]
pub fn (c &Chunk) read_u16_from(i int) u16 {
	return u16((u16(c.code[i]) << 8) | c.code[i + 1])
}

pub fn (mut c Chunk) write_op(op OpCode) int {
	c.code << u8(op)
	return c.code.len - 1
}

pub fn (mut c Chunk) add_constant(v Value) int {
	c.constants << v
	return c.constants.len - 1
}

// pub fn (mut c Chunk) has_constant(v Value) bool {
// 	for constant in c.constants {
// 		if constant == v {
// 			return true
// 		}
// 	}
// 	return false
// }

// Returns the number of bytes needed for the arguments to the instruction (the operands)
// at [ip] in [fn]'s bytecode.
// pub fn (c &Chunk) byte_operands(ip int) int {
// 	instruction := OpCode.from(c.code[ip]) or {
// 		panic('could not get amount of operands for byte at index ${ip}')
// 	}
// 	return Chunk.instruction_operands(instruction)
// }

pub fn Chunk.instruction_size(op_code OpCode) int {
	return 1 + Chunk.instruction_operands(op_code)
}

@[inline]
pub fn Chunk.instruction_operands(op_code OpCode) int {
	return match op_code {
		.nil, .return, .return_value, .return_err, .return_none, .return_propagate, .clear_opt_res,
		.assert, .eq, .gt, .lt, .add, .subtract, .multiply, .divide, .bit_and, .bit_or, .bit_xor,
		.bit_not, .shl, .shr, .ushr, .mod, .not, .negate, .true, .false, .pop, .index,
		.current_closure, .member_get, .member_set, .get_context, .set_context, .context_push,
		.context_pop, .context_init_end, .builtin_end, .deref, .write_deref {
			0
		}
		.struct, .union, .call, .get_free, .print, .reinterpret {
			1
		}
		.cast, .get_local, .set_local, .get_global, .set_global {
			2
		}
		.addr_of {
			// scope u8, slot u16, <w.Type enum value> u8 (0 = boxed Value)
			4
		}
		.debug, .fixed_array {
			3
		}
		.loop, .loop_end, .code_end, .jump, .jump_if_false, .jump_if_true, .jump_if_no_opt_res,
		.constant, .read_ffi_var, .write_ffi_var {
			4
		}
		.closure, .call_ffi, .spawn {
			5
		}
	}
}
