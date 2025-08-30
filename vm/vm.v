module vm

import w
import w.util
import w.vm.chunk { Chunk, OpCode }
import w.vm.value as _ { Value }
import w.vm.compiler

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
	globals   map[string]Value
	ip        int // TODO: yes this is slower than the original pointer arithmetics...
	stack     [$d('stack_max', 256)]Value
	stack_len int
	// TODO: figure access pattern of this global
	current &compiler.Compiler = unsafe { nil }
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

pub fn (mut v VM) init() {
	v.errors.clear()
	v.chunk.init()
	v.ip = 0
	v.stack_len = 0
}

pub fn (mut v VM) shutdown() {
	v.init()
	unsafe { free(v.current) }
}

pub fn (mut v VM) interpret(config Config) !Result {
	v.init()
	v.compile(config)!
	// v.ip = 0
	return v.run()
}

pub fn (mut v VM) compile(config Config) ! {
	v.current = compiler.new(source: config.source, file: config.file, dump: config.dump)
	// TODO: figure access pattern of this global
	mut c := v.current
	c.current = v.current
	v.chunk = c.parse()!

	if c.errors.len > 0 {
		mut errors := ''
		for e in c.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}
}

fn (mut v VM) read_byte() u8 {
	b := v.chunk.code[v.ip]
	v.ip++
	return b
}

fn (mut v VM) read_short() u16 {
	// dump(v.ip)
	// dump(v.chunk.code.len)
	v.ip += 2
	m2 := v.chunk.code[v.ip - 2]
	m1 := v.chunk.code[v.ip - 1]
	b := u16((u16(m2) << 8) | m1)
	// dump(b)
	return b
}

fn (mut v VM) stack_push(value Value) {
	v.stack[v.stack_len] = value
	v.stack_len++
}

fn (mut v VM) stack_pop() Value {
	// index := util.clamp_int(int(v.stack_len - 1), 0, v.stack.len)
	value := v.stack[v.stack_len - 1]
	v.stack_len--
	return value
}

fn (mut v VM) stack_peek(n u8) Value {
	// index := util.clamp_int(int(v.stack_len - 1 - n), 0, v.stack.len)
	// value := v.stack[index]
	value := v.stack[v.stack_len - 1 - n] // or { Value(false) } // TODO: should be something else
	return value
}

fn (mut v VM) error(msg string, location w.Location) {
	v.errors << w.WError{
		text:     msg
		location: w.Location{
			path: if v.current.config.file != '' { v.current.config.file } else { 'memory.w' }
			// pos:  pos
		}
	}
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
				print(value.literal())
				print(' ]')
			}
			println('')
			v.chunk.disassemble_instruction(v.ip)
		}

		instruction := OpCode.from(v.read_byte()) or { panic(err) }
		match instruction {
			.loop {
				offset := v.read_short()
				v.ip -= offset
			}
			.jump {
				offset := v.read_short()
				v.ip += offset
			}
			.jump_if_false {
				offset := v.read_short()
				a := v.stack_peek(0)
				if a.kind() != .bool {
					v.error('(${@FILE_LINE}) expected bool operand, got "${a.literal()}"')
				}
				b := a as bool
				if !b {
					v.ip += offset
				}
			}
			.code_end {
				v.error('(${@FILE_LINE}) unexpected code_end instruction')
			}
			.return {
				return .ok
			}
			.assert {
				value := v.stack_pop()
				if value is bool {
					if !value {
						v.error('(${@FILE_LINE}) assert failed')
						return .runtime_error
					}
				} else {
					v.error('(${@FILE_LINE}) can not assert non-bool value "${value.literal()}"')
					return .runtime_error
				}
			}
			.println {
				value := v.stack_pop()
				println(value.string())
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
				if (a.kind() == .number || a.kind() == .string)
					&& (b.kind() == .number || b.kind() == .string) {
					if a.kind() != b.kind() {
						// TODO: fix this
						v.error('(${@FILE_LINE}) operands must both be of the same type got "${a.literal()} + ${b.literal()}"')
						return .runtime_error
					}
				} else {
					v.error('(${@FILE_LINE}) operands must be either number or strings got "${a.literal()} + ${b.literal()}"')
					return .runtime_error
				}
				v.stack_push(a.add(b))
			}
			.subtract {
				b := v.stack_pop()
				a := v.stack_pop()
				if a.kind() != .number || b.kind() != .number {
					// TODO: fix this
					v.error('(${@FILE_LINE}) operands must both be numbers got "${a.literal()} + ${b.literal()}"')
					return .runtime_error
				}
				v.stack_push(a.subtract(b))
			}
			.multiply {
				b := v.stack_pop()
				a := v.stack_pop()
				if a.kind() != .number || b.kind() != .number {
					// TODO: fix this
					v.error('(${@FILE_LINE}) operands must both be numbers got "${a.literal()} + ${b.literal()}"')
					return .runtime_error
				}
				v.stack_push(a.multiply(b))
			}
			.divide {
				b := v.stack_pop()
				a := v.stack_pop()
				if a.kind() != .number || b.kind() != .number {
					// TODO: fix this
					v.error('(${@FILE_LINE}) operands must both be numbers got "${a.literal()} + ${b.literal()}"')
					return .runtime_error
				}
				v.stack_push(a.divide(b))
			}
			.not {
				a := v.stack_pop()
				if a.kind() != .bool {
					v.error('(${@FILE_LINE}) expected bool operand, got "${a.literal()}"')
				}
				v.stack_push(a.not())
			}
			.negate {
				if v.stack_peek(0).kind() != .number {
					v.error('(${@FILE_LINE}) operand must be a number got "!${v.stack_peek(0).literal()}"') // location is really the instruction *before* this...
					return .runtime_error
				}
				v.stack_push(v.stack_pop().negate())
			}
			.true {
				v.stack_push(true)
			}
			.false {
				v.stack_push(false)
			}
			.eq {
				b := v.stack_pop()
				a := v.stack_pop()
				v.stack_push(a.eq(b))
			}
			.lt {
				b := v.stack_pop()
				a := v.stack_pop()
				if a.kind() != .number || b.kind() != .number {
					// TODO: fix this
					v.error('(${@FILE_LINE}) operands must both be numbers')
					return .runtime_error
				}
				v.stack_push(a.lt(b))
			}
			.gt {
				b := v.stack_pop()
				a := v.stack_pop()
				if a.kind() != .number || b.kind() != .number {
					// TODO: fix this
					v.error('(${@FILE_LINE}) operands must both be numbers')
					return .runtime_error
				}
				v.stack_push(a.gt(b))
			}
			.pop {
				v.stack_pop()
			}
			.define_global {
				name := v.read_constant() as string
				v.globals[name] = v.stack_peek(0)
				v.stack_pop() // TODO: Why ???
				v.stack_pop()
			}
			.get_global {
				name := v.read_constant() as string
				value := v.globals[name] or {
					v.error('(${@FILE_LINE}) undefined variable "${name}"')
					return .runtime_error
				}
				v.stack_pop() // TODO: WHY??
				v.stack_push(value)
			}
			.set_global {
				name := v.read_constant() as string
				_ := v.globals[name] or {
					v.error('(${@FILE_LINE}) undefined variable "${name}"')
					return .runtime_error
				}
				v.globals[name] = v.stack_peek(0)
			}
			.get_local {
				slot := v.read_byte()
				v.stack_push(v.stack[slot])
			}
			.set_local {
				slot := v.read_byte()
				v.stack[slot] = v.stack_peek(0)
			}
		}
	}
	return .unknown
}
