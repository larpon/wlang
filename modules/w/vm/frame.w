// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.bytecode

pub struct Frame {
	closure       bytecode.Closure
	ip            int // instruction pointer within this function
	bp            int // value stack offset for local variables
	// dbp (frame data pointer) frame's base in `VM.data`, frame data stack.
	dbp           u32
	sret          u64 // address aggregate return values is written to
	// populated lazily by .debug opcodes (via `enable_backtrace` option):
	cur_line      int
	cur_col       int
	cur_source    w.InputId
	// implicit `context`
	context       bytecode.Value // type=.agg when initialised, .nil before
	context_stack []bytecode.Value // TODO: make it fixed size?? Only used for `push_context { ... }`
}

@[inline]
fn (f &Frame) read_byte() u8 {
	b := f.closure.fun.chunk.code[f.ip]
	f.ip++
	return b
}

fn (f &Frame) missing_constant(constant_index int) bytecode.Value {
	eprintln('frame failed getting constant at index ${constant_index} in function "${f.closure.fun.name}"')
	return bytecode.c_nil_value
}

fn (f &Frame) read_short() u16 {
	f.ip += 2
	m2 := f.closure.fun.chunk.code[f.ip - 2]
	m1 := f.closure.fun.chunk.code[f.ip - 1]
	b := u16((u16(m2) << 8) | m1)

	return b
}

fn (f &Frame) read_u32() u32 {
	b0 := u32(f.closure.fun.chunk.code[f.ip])
	b1 := u32(f.closure.fun.chunk.code[f.ip + 1])
	b2 := u32(f.closure.fun.chunk.code[f.ip + 2])
	b3 := u32(f.closure.fun.chunk.code[f.ip + 3])
	f.ip += 4
	b := (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
	return b
}

// read_type_id reads a runtime type id operand.
fn (f &Frame) read_type_id() u16 {
	return f.read_short()
}

fn (f &Frame) read_constant() bytecode.Value {
	constant_index := int(f.read_u32())
	if constant_index < 0 || constant_index >= f.closure.fun.chunk.constants.len {
		return f.missing_constant(constant_index)
	}
	constant_value := f.closure.fun.chunk.constants[constant_index]
	return constant_value
}
