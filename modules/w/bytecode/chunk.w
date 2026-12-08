// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

pub enum OpCode as u8 {
	nil
	return
	return_value
	return_err
	return_none
	return_propagate
	clear_opt_res
	jump_if_no_opt_res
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
	ge
	lt
	le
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
	call
	spawn
	call_ffi
	read_ffi_var
	write_ffi_var
	get_context
	context_push // operands: u32 frame slot of the saved `context`
	context_pop // operands: u32 frame slot of the saved `context`
	context_init_end // NOTE: NO-OP used to mark the end of the implicit `context`, used for easier testing of byte code
	builtin_end // NOTE: NO-OP marking the end of injected builtin/module code (first byte of user code), used for easier testing of byte code
	loop_end
	debug // operands: kind u8 + value u16 (3 operand bytes = 4 bytes total)
	code_end
	cast // operands: target Type byte + is_ref byte
	reinterpret // operands: target Type byte. For bit identical C union fields
	//
	// W VM values is stored in C-ABI layout (`target.DataLayout`).
	frame_addr // operands: u32 frame slot. Pushes the address of the slot in the frame data
	global_addr // operands: u32 global slot. Pushes the address of the slot in the globals data
	sret_addr // push return address
	field // operands: u16 type id + u16 field index. addr -> address of the field
	elem // operands: u16 type id of the element. (addr, index) -> addr + index * element stride
	size_of // operands: u16 type id. Pushes size of the type in bytes as an `int`
	offset_of // operands: u16 type id + u16 field index. Pushes offset of the field in bytes as an `int`
	array_index // operands: u16 type id of the element. (array, index) -> element address
	load // operands: u16 type id. addr -> value
	store // operands: u16 type id. (addr, value) -> (), (aggregate byte copy)
	copy // operands: u16 type id. (dst addr, src addr) -> (), (value copy)
	zero // operands: u32 frame slot. Zeroes the slot
	dup // duplicate the top of the stack
	c_callback // operands: u32 constant index C signature (`c_callback_sig`). closure -> C fn pointer
	set_free // operands: u8 index. Stores the top of the stack in a captured value of the running closure
	closure_free // closure -> (). Frees the captured values of a closure (`f.free()`)
	call_c_ptr // operands same as `call_ffi`. `FFISymbol` -> C signature. (C fn pointer, args) -> result
}

pub c_callback_ptr :: u8(0xff)

pub c_no_frame_slot :: u32(0xffffffff)

pub struct Chunk {
	// TODO: could also be just a fixed sized arrays someday...
	code      []u8
	constants []Value
}

pub fn new_chunk(allocator mem.Allocator) Chunk {
	return Chunk{
		code:      []u8{cap: 1024, @allocator: allocator}
		constants: []Value{cap: 1024, @allocator: allocator}
	}
}

// TODO: this is currently useless, consider removing when development is further
pub fn (c &Chunk) init() {
	c.code.clear()
	c.constants.clear()
}

pub fn (c &Chunk) free() {
	c.code.free()
	c.constants.free()
}

@[inline]
pub fn (c &Chunk) write(code u8) int {
	c.code << code
	return c.code.len - 1
}

@[inline]
pub fn (c &Chunk) write_u16(bytes u16) int {
	c.code << u8((bytes >> 8) & 0xff)
	c.code << u8(bytes & 0xff)
	return c.code.len - 2
}

pub fn (c &Chunk) write_u32(val u32) int {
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

@[inline]
pub fn (c &Chunk) read_u32_from(i int) u32 {
	return (u32(c.code[i]) << 24) | (u32(c.code[i + 1]) << 16) | (u32(c.code[i + 2]) << 8) | u32(c.code[i + 3])
}

// offset_after returns the byte index after the first `op` in `c`, or `0` if there is none.
pub fn (c &Chunk) offset_after(op OpCode) int {
	i := 0
	for i < c.code.len {
		cur := OpCode(c.code[i])
		size :: instruction_size(cur)
		if cur == op {
			return i + size
		}
		i += size
	}
	return 0
}

@[inline]
pub fn (c &Chunk) write_op(op OpCode) int {
	c.code << u8(op)
	return c.code.len - 1
}

@[inline]
pub fn (c &Chunk) add_constant(v Value) int {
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

@[inline]
pub fn instruction_size(op_code OpCode) int {
	return 1 + instruction_operands(op_code)
}

pub fn instruction_operands(op_code OpCode) int {
	return match op_code {
		.nil, .return, .return_value, .return_err, .return_none, .return_propagate, .clear_opt_res, .eq, .gt, .lt, .le, .ge, .add, .subtract, .multiply, .divide, .bit_and, .bit_or, .bit_xor, .bit_not, .shl, .shr, .ushr, .mod, .not, .negate, .true, .false, .pop, .current_closure, .get_context, .context_init_end, .builtin_end, .sret_addr, .dup, .closure_free {
			0
		}
		.get_free, .set_free, .print, .reinterpret {
			1
		}
		.cast, .get_local, .set_local, .get_global, .set_global, .array_index, .load, .store, .copy, .elem, .size_of {
			2
		}
		.debug, .spawn {
			3
		}
		.loop, .loop_end, .code_end, .jump, .jump_if_false, .jump_if_true, .jump_if_no_opt_res, .constant, .read_ffi_var, .write_ffi_var, .frame_addr, .global_addr, .field, .offset_of, .zero, .context_push, .context_pop, .c_callback {
			4
		}
		.call, .closure {
			5
		}
		.call_ffi, .call_c_ptr {
			9
		}
	}
}
