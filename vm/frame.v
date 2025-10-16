module vm

import w.util

pub struct Frame {
pub mut:
	closure   Closure
	ip        int // instruction pointer within this function
	bp        int // stack offset for local variables
	slots     [$d('slots_max', 256)]Value
	slots_len int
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

fn (mut f Frame) read_short_relative() u16 {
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

fn (mut f Frame) read_short_direct() u16 {
	$if debug_frame ? {
		eprintln('> ${@FN} ip: ${f.ip}')
	}
	mut b16 := [util.c_u16_size]u8{}
	b16[0] = f.read_byte()
	b16[1] = f.read_byte()

	b := util.fixed_to_u16(b16)
	$if debug_frame ? {
		eprintln('< ${@FN} ip: ${f.ip} b: ${b}')
	}

	return b
}

fn (mut f Frame) read_constant() Value {
	$if debug_frame ? {
		eprintln('> ${@FN} ip: ${f.ip}')
	}
	constant_index := int(f.read_byte())
	constant_value := f.closure.fun.chunk.constants[constant_index] or {
		eprintln('frame failed getting constant at index ${constant_index} in function "${f.closure.fun.name}"')
		return Value(c_nil)
	}
	$if debug_frame ? {
		eprintln('< ${@FN} ip: ${f.ip} constant_index: ${constant_index} constant_value "${constant_value.string()}"')
	}
	return constant_value
}

// fn (mut f Frame) read_constant_u32() Value {
// 	mut b32 := [util.c_u32_size]u8{}
// 	b32[0] = f.read_byte()
// 	b32[1] = f.read_byte()
// 	b32[2] = f.read_byte()
// 	b32[3] = f.read_byte()
// 	constant_index := int(util.fixed_to_u32(b32))
// 	constant_value := f.fun.chunk.constants[constant_index]
// 	return constant_value
// }
