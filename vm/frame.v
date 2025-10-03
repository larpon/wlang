module vm

import w.util

pub struct Frame {
pub mut:
	fun       Fn
	ip        int // instruction pointer within this function
	bp        int // stack offset for local variables
	slots     [$d('slots_max', 256)]Value
	slots_len int
}

fn (mut f Frame) read_byte() u8 {
	b := f.fun.chunk.code[f.ip]
	f.ip++
	return b
}

fn (mut f Frame) read_short_relative() u16 {
	// dump(v.ip)
	// dump(v.chunk.code.len)
	f.ip += 2
	m2 := f.fun.chunk.code[f.ip - 2]
	m1 := f.fun.chunk.code[f.ip - 1]
	b := u16((u16(m2) << 8) | m1)
	// dump(b)
	return b
}

fn (mut f Frame) read_short_direct() u16 {
	// dump(v.ip)
	// dump(v.chunk.code.len)

	mut b16 := [util.c_u16_size]u8{}
	b16[0] = f.read_byte()
	b16[1] = f.read_byte()

	b := util.fixed_to_u16(b16)
	return b
}

fn (mut f Frame) read_constant() Value {
	constant_index := int(f.read_byte())
	constant_value := f.fun.chunk.constants[constant_index] or {
		eprintln('frame failed getting constant at index ${constant_index} in function "${f.fun.name}"')
		return Value(c_nil)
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
