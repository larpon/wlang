// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import w
import w.bytecode as bc
import w.util

pub struct Frame {
pub mut:
	closure bc.Closure
	ip      int // instruction pointer within this function
	bp      int // stack offset for local variables
	// populated lazily by .debug opcodes (via `enable_backtrace` option):
	cur_line   int
	cur_col    int
	cur_source w.InputId
	// implicit context
	context       bc.Struct
	context_stack []bc.Struct // TODO: make it fixed size?? Only used for `push_context { ... }`
}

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

fn (mut f Frame) read_constant() bc.Value {
	$if debug_frame ? {
		eprintln('> ${@FN} ip: ${f.ip}')
	}
	constant_index := int(f.read_byte())
	constant_value := f.closure.fun.chunk.constants[constant_index] or {
		eprintln('frame failed getting constant at index ${constant_index} in function "${f.closure.fun.name}"')
		return bc.Value(bc.c_nil)
	}
	$if debug_frame ? {
		eprintln('< ${@FN} ip: ${f.ip} constant_index: ${constant_index} constant_value "${constant_value.string()}"')
	}
	return constant_value
}

fn (mut f Frame) read_constant_u32() bc.Value {
	mut b32 := [util.c_u32_size]u8{}
	b32[0] = f.read_byte()
	b32[1] = f.read_byte()
	b32[2] = f.read_byte()
	b32[3] = f.read_byte()
	constant_index := int(util.fixed_to_u32(b32))
	constant_value := f.closure.fun.chunk.constants[constant_index] or {
		eprintln('frame failed getting constant at index ${constant_index} in function "${f.closure.fun.name}"')
		return bc.Value(bc.c_nil)
	}
	return constant_value
}
