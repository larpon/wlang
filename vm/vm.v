module vm

import w
import w.util
import w.vm.chunk { Chunk, OpCode }
import w.vm.value as _ { Value }
import w.vm.parser

const c_stack_max = $d('stack_max', 256)

@[params]
pub struct Config {
pub:
	file   string
	source string
	dump   bool
	// tokens []token.Token
}

@[noinit]
pub struct VM {
pub mut:
	errors []w.WError
mut:
	chunk     Chunk
	ip        int // TODO: yes this is slower than the original pointer arithmetics...
	stack     [$d('stack_max', 256)]Value
	stack_len int
}

pub enum Result {
	ok
	compile_error
	runtime_error
	unknown
}

pub fn make() VM {
	return VM{}
}

// pub fn new() &VM {
// 	return &VM{}
// }

fn (mut v VM) init() {
	v.errors.clear()
	v.chunk.init()
	v.ip = 0
	v.stack_len = 0
}

pub fn (mut v VM) interpret(config Config) !Result {
	v.init()
	v.compile(config)!
	// v.ip = 0
	return v.run()
}

pub fn (mut v VM) compile(config Config) ! {
	mut p := parser.make(source: config.source, file: config.file, dump: config.dump)
	v.chunk = p.parse()!
}

fn (mut v VM) read_byte() u8 {
	b := v.chunk.code[v.ip]
	v.ip++
	return b
}

fn (mut v VM) stack_push(value Value) {
	v.stack[v.stack_len] = value
	v.stack_len++
}

fn (mut v VM) stack_pop() Value {
	value := v.stack[v.stack_len - 1]
	v.stack_len--
	return value
}

fn (mut v VM) read_constant() Value {
	constant_index := int(v.read_byte())
	constant_value := v.chunk.constants[constant_index]
	return constant_value
}

fn (mut v VM) read_constant_u32() Value {
	mut b32 := [util.c_u32_size]u8{}
	b32[0] = v.read_byte()
	b32[1] = v.read_byte()
	b32[2] = v.read_byte()
	b32[3] = v.read_byte()
	constant_index := int(util.fixed_to_u32(b32))
	constant_value := v.chunk.constants[constant_index]
	return constant_value
}

pub fn (mut v VM) run() Result {
	for v.ip < v.chunk.code.len {
		$if debug_execution ? {
			print('        | ')
			for i in 0 .. v.stack_len {
				value := v.stack[i]
				print('[ ')
				print(value.print())
				print(' ]')
			}
			println('')
			v.chunk.disassemble_instruction(v.ip)
		}
		instruction := OpCode.from(v.read_byte()) or { panic(err) }
		match instruction {
			.return {
				value := v.stack_pop()
				println(value.print())
				return .ok
			}
			.constant {
				value := v.read_constant()
				v.stack_push(value)
				// println(value)
				// break
			}
			.constant_u32 {
				value := v.read_constant_u32()
				v.stack_push(value)
				// println(value)
				// break
			}
			.add {
				b := v.stack_pop()
				a := v.stack_pop()
				v.stack_push(a.add(b))
			}
			.subtract {
				b := v.stack_pop()
				a := v.stack_pop()
				v.stack_push(a.subtract(b))
			}
			.multiply {
				b := v.stack_pop()
				a := v.stack_pop()
				v.stack_push(a.multiply(b))
			}
			.divide {
				b := v.stack_pop()
				a := v.stack_pop()
				v.stack_push(a.divide(b))
			}
			.negate {
				v.stack_push(v.stack_pop().negate())
			}
		}
	}
	return .unknown
}
