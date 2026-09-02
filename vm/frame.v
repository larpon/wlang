// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import w
import w.bytecode as bc

pub struct Frame {
pub mut:
	closure bc.Closure
	ip      int // instruction pointer within this function
	bp      int // value stack offset for local variables
	// dbp (frame data pointer) frame's base in `VM.data`, frame data stack.
	dbp  u32
	sret u64 // address aggregate return values is written to
	// populated lazily by .debug opcodes (via `enable_backtrace` option):
	cur_line   int
	cur_col    int
	cur_source w.InputId
	// implicit `context`
	context       bc.Value   // type=.agg when initialised, .nil before
	context_stack []bc.Value // TODO: make it fixed size?? Only used for `push_context { ... }`
}

@[direct_array_access; inline]
fn (mut f Frame) read_byte() u8 {
	$if debug_frame ? {
		eprintln('> ${@FN} ip: ${f.ip}')
	}
	b := f.closure.fun.chunk.code[f.ip]
	f.ip++
	$if debug_frame ? {
		eprintln('< ${@FN} ip: ${f.ip} b: ${b}')
	}
	return b
}

fn (f &Frame) missing_constant(constant_index int) bc.Value {
	eprintln('frame failed getting constant at index ${constant_index} in function "${f.closure.fun.name}"')
	return bc.c_nil_value
}

@[direct_array_access; inline]
fn (mut f Frame) read_short() u16 {
	$if debug_frame ? {
		eprintln('> ${@FN} ip: ${f.ip}')
	}
	f.ip += 2
	m2 := f.closure.fun.chunk.code[f.ip - 2]
	m1 := f.closure.fun.chunk.code[f.ip - 1]
	b := u16((u16(m2) << 8) | m1)
	$if debug_frame ? {
		eprintln('< ${@FN} ip: ${f.ip} b: ${b}')
	}

	return b
}

@[direct_array_access; inline]
fn (mut f Frame) read_u32() u32 {
	$if debug_frame ? {
		eprintln('> ${@FN} ip: ${f.ip}')
	}
	b0 := u32(f.closure.fun.chunk.code[f.ip])
	b1 := u32(f.closure.fun.chunk.code[f.ip + 1])
	b2 := u32(f.closure.fun.chunk.code[f.ip + 2])
	b3 := u32(f.closure.fun.chunk.code[f.ip + 3])
	f.ip += 4
	b := (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
	$if debug_frame ? {
		eprintln('< ${@FN} ip: ${f.ip} b: ${b}')
	}
	return b
}

// read_type_id reads a runtime type id operand.
@[inline]
fn (mut f Frame) read_type_id() u16 {
	return f.read_short()
}

@[direct_array_access; inline]
fn (mut f Frame) read_constant() bc.Value {
	$if debug_frame ? {
		eprintln('> ${@FN} ip: ${f.ip}')
	}
	constant_index := int(f.read_u32())
	if constant_index < 0 || constant_index >= f.closure.fun.chunk.constants.len {
		return f.missing_constant(constant_index)
	}
	constant_value := f.closure.fun.chunk.constants[constant_index]
	$if debug_frame ? {
		eprintln('< ${@FN} ip: ${f.ip} constant_index: ${constant_index} constant_value "${constant_value.literal()}"')
	}
	return constant_value
}
