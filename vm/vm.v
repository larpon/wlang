module vm

import w
import w.util

const c_frames_max = $d('frames_max', 64)
const c_slots_max = $d('slots_max', 256) // "Per frame stack max"
const c_stack_max = $d('stack_max', 16384) // c_frames_max * c_slot_stack_max

@[params]
pub struct Config {
pub:
	file   string
	source string
	dump   bool
}

pub struct CallFrame {
pub mut:
	fun       Fn
	ip        int                         // (&)u8
	slots     [$d('slots_max', 256)]Value // TODO: switch to &Value ???
	slots_len int
}

@[noinit]
pub struct VM {
pub mut:
	errors []w.WError
mut:
	// chunk     Chunk
	globals map[string]Value
	// ip        int // TODO: yes this is slower than the original pointer arithmetics...
	stack     [$d('stack_max', 16384)]Value
	stack_top int
	frames    [$d('frames_max', 64)]CallFrame
	frame_len int
	// TODO: figure access pattern of this global
	current Compiler //= unsafe { nil } // TODO: make_compiler vs. new_compiler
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
	// v.chunk.init()
	// v.ip = 0
	v.stack_reset()
}

pub fn (mut v VM) stack_reset() {
	v.stack_top = 0
	v.frame_len = 0
	// v.open_upvalues = NULL
}

pub fn (mut v VM) shutdown() {
	v.init()
	// NOTE: not on heap currently
	// unsafe { free(v.current) }
}

fn (mut v VM) stack_push(value Value) {
	v.stack[v.stack_top] = value
	v.stack_top++
}

fn (mut v VM) stack_pop() Value {
	// index := util.clamp_int(int(v.stack_top - 1), 0, v.stack.len)
	value := v.stack[v.stack_top - 1]
	v.stack_top--
	return value
}

fn (mut v VM) stack_peek(n u8) Value {
	value := v.stack[v.stack_top - 1 - n] or {
		mut err_msg := 'VM failed peeking ${n}. Stack:\n'
		for i in 0 .. v.stack_top {
			err_msg += '${i}: ${v.stack[i]}\n'
		}
		v.error(err_msg.trim_space_right())
		Value(false) // TODO: return error value??!
	}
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

fn (mut v VM) read_byte(mut frame CallFrame) u8 {
	b := frame.fun.chunk.code[frame.ip]
	frame.ip++
	return b
}

fn (mut v VM) read_short(mut frame CallFrame) u16 {
	// dump(v.ip)
	// dump(v.chunk.code.len)
	frame.ip += 2
	m2 := frame.fun.chunk.code[frame.ip - 2]
	m1 := frame.fun.chunk.code[frame.ip - 1]
	b := u16((u16(m2) << 8) | m1)
	// dump(b)
	return b
}

fn (mut v VM) read_constant(mut frame CallFrame) Value {
	constant_index := int(v.read_byte(mut frame))
	constant_value := frame.fun.chunk.constants[constant_index]
	return constant_value
}

fn (mut v VM) read_constant_u32(mut frame CallFrame) Value {
	mut b32 := [util.c_u32_size]u8{}
	b32[0] = v.read_byte(mut frame)
	b32[1] = v.read_byte(mut frame)
	b32[2] = v.read_byte(mut frame)
	b32[3] = v.read_byte(mut frame)
	constant_index := int(util.fixed_to_u32(b32))
	constant_value := frame.fun.chunk.constants[constant_index]
	return constant_value
}

pub fn (v &VM) disassemble(name string, chunk Chunk) {
	// disassembleChunk
	eprintln('== ${name} ==')
	mut offset := 0
	for offset < chunk.code.len {
		offset = v.disassemble_instruction(chunk, offset)
	}
}

pub fn (v &VM) disassemble_instruction(chunk Chunk, offset int) int {
	// dump(c)
	code := chunk.code[offset]
	instruction := OpCode.from(code) or { panic('unknown OpCode ${code}: ${err}') }

	line_info := if offset > 0 && chunk.meta[offset].pos.line == chunk.meta[offset - 1].pos.line {
		'   | '
	} else {
		'${chunk.meta[offset].pos.line:4}'
	}

	match instruction {
		.loop {
			sign := -1
			mut jump := u16(u16(chunk.code[offset + 1]) << 8)
			jump |= chunk.code[offset + 2]
			eprintln('${offset:04} ${line_info} .${instruction} ${offset + 3 + sign * jump}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			return offset + 1 + 2
		}
		.jump, .jump_if_false {
			sign := 1
			mut jump := u16(u16(chunk.code[offset + 1]) << 8)
			jump |= chunk.code[offset + 2]
			eprintln('${offset:04} ${line_info} .${instruction} ${offset + 3 + sign * jump}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			return offset + 1 + 2
		}
		.return, .code_end {
			// simpleInstruction
			eprintln('${offset:04} ${line_info} .${instruction}')
			return offset + 1
		}
		.get_local, .set_local, .call {
			// byteInstruction(const char* name, Chunk* chunk, int offset)
			slot := chunk.code[offset + 1]
			// printf("%-16s %4d\n", name, slot);
			eprintln('${offset:04} ${line_info} .${instruction} -> ${slot}')
			return offset + 1 + 1
		}
		.constant, .define_global, .get_global, .set_global {
			// constantInstruction
			constant_index := chunk.code[offset + 1]
			constant_value := chunk.constants[constant_index]
			constant := constant_value.literal()
			eprintln('${offset:04} ${line_info} .${instruction}:${constant_index} -> "${constant}"')
			return offset + 1 + 1
		}
		.constant_u32 {
			// constantInstruction
			mut b32 := [util.c_u32_size]u8{}
			b32[0] = chunk.code[offset + 1]
			b32[1] = chunk.code[offset + 2]
			b32[2] = chunk.code[offset + 3]
			b32[3] = chunk.code[offset + 4]
			constant_index := util.fixed_to_u32(b32)
			constant_value := chunk.constants[constant_index]
			constant := constant_value.literal()
			eprintln('${offset:04} ${line_info} .${instruction}:${constant_index} -> "${constant}"')
			return offset + 1 + 4
		}
		.nil, .assert, .eq, .gt, .lt, .add, .subtract, .multiply, .divide, .not, .negate, .true,
		.false, .println, .pop {
			// simpleInstruction
			eprintln('${offset:04} ${line_info} .${instruction}')
			return offset + 1
		}
	}
	panic('ouch')
	// return offset + 1
}

pub fn (mut v VM) interpret(config Config) !Result {
	v.init()
	func := v.compile(config)!
	v.stack_push(func)
	v.call(func, 0)!
	// TEST START
	// mut frame := v.frames[v.frame_len]
	// frame.fun = func
	// // dump(v.stack_top)
	// frame.ip = 0 // func.chunk.code
	// mut si := v.stack_top - 1 // 1=function itself
	// for i in 0 .. 256 {
	// 	// eprintln('copy stack: ${i} -> ${si}')
	// 	// dump(v.stack[i])
	// 	frame.slots[i] = v.stack[si]
	// 	si++
	// 	frame.slots_len++
	// }
	// v.frames[v.frame_len] = frame
	// v.frame_len++
	// TEST END

	// v.ip = 0
	return v.run(func, config)
}

pub fn (mut v VM) compile(config Config) !Fn {
	// initCompiler
	// mut c := make_compiler(config)
	mut c := new_compiler(config)
	c.init(.script)

	c.parser = new_parser(config)
	c.parser.init()

	chunk := c.parse_chunk()!

	// endCompiler:
	if c.errors.len > 0 {
		mut errors := ''
		for e in c.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}

	unsafe { free(c.parser) }

	return Fn{
		arity: 0
		chunk: chunk
		name:  'main'
	}
}

// TODO: implement stack traces
pub fn (mut v VM) runtime_error(msg string) {
	v.error(msg)
	// for i := v.frame_len - 1; i >= 0; i-- {
	// frame := v.frames[i]
	// func := frame.fun
	// instruction := frame->ip - function->chunk.code - 1;
	// eprintln("[line %d] in ",             function->chunk.lines[instruction]);
	// if (function->name == NULL) {
	//   fprintf(stderr, "script\n");
	// } else {
	//   fprintf(stderr, "%s()\n", function->name->chars);
	// }
	// }
}

pub fn (mut v VM) call(callee Fn, arg_count int) ! {
	// call
	if arg_count != callee.arity {
		return error('(${@FILE_LINE}) ${@FN} expected ${callee.arity} arguments but got ${arg_count}')
	}

	if v.frame_len == c_frames_max {
		return error('(${@FILE_LINE}) ${@FN} stack overflow before "${callee.name}"')
	}
	mut frame := v.frames[v.frame_len]

	// eprintln('VM.call ${callee.name}')

	// Bind arguments to parameters
	frame.fun = callee
	frame.ip = 0 // func.chunk.code
	// frame->slots = vm.stackTop - arg_count - 1
	mut si := v.stack_top - arg_count - 1 // TODO: 1="reserved_slots"
	added := v.stack_top - si
	// dump(added)
	// TODO: FIX this mess
	for i in 0 .. 256 {
		if i >= added {
			break
		}
		// eprintln('copy v.stack[${si}] -> ${i}') // ${v.stack[si]}')
		// dump(v.stack[i])
		frame.slots[i] = v.stack[si]
		frame.slots_len = i + 1
		si++
	}
	// dump(frame)
	v.frames[v.frame_len] = frame
	v.frame_len++
}

pub fn (mut v VM) call_value(callee Value, arg_count int) ! {
	// callValue
	if callee is Fn {
		v.call(callee, arg_count)!
		return
	}
	// Non-callable object type.
	return error('(${@FILE_LINE}) ${@FN} can only call functions and struct methods')
}

pub fn (mut v VM) run(func Fn, config Config) Result {
	mut frame := v.frames[v.frame_len - 1]

	// TODO: incapsulate so `read_byte` etc. is CallFrame methods??? instead of this shit

	$if debug_execution ? {
		name := if frame.fun.name == '' {
			'<script "${config.file}">'
		} else {
			frame.fun.name
		}
		println('== ${name} ==')
	}
	for frame.ip < frame.fun.chunk.code.len {
		$if debug_execution ? {
			print('        | ')
			for i in 0 .. v.stack_top {
				value := v.stack[i]
				print('[ ')
				print(value.literal())
				print(' ]')
			}
			println('')
			v.disassemble_instruction(frame.fun.chunk, frame.ip - 0)
		}

		instruction := OpCode.from(v.read_byte(mut frame)) or {
			v.runtime_error('(${@FILE_LINE}) error converting OpCode from byte ${err.msg()}')
			return .runtime_error
		}
		$if trace_compiler ? {
			eprintln('> Frame(${ptr_str(frame)}) ${@FN} ${instruction}')
		}
		match instruction {
			.loop {
				offset := v.read_short(mut frame)
				frame.ip -= offset
			}
			.call {
				arg_count := v.read_byte(mut frame)
				// dump('CALL args ${arg_count}')
				// dump(frame.slots)
				// dump(v.stack[1..5])
				// dump(v.stack_peek(arg_count))
				v.call_value(v.stack_peek(arg_count), arg_count) or {
					v.runtime_error('(${@FILE_LINE}) error calling function: ${err.msg()}')
					return .runtime_error
				}
				// If call_value() is succeeds, there will be a new frame on the CallFrame stack for the called function.
				// The run() function has it's own version of the current frame, so we need to update that.
				// eprintln('----------------------------BEFORE-------------------------')
				// dump(frame)
				frame = v.frames[v.frame_len - 1]
				// eprintln('----------------------------AFTER-------------------------')
				// dump(frame)
			}
			.jump {
				offset := v.read_short(mut frame)
				frame.ip += offset
			}
			.jump_if_false {
				offset := v.read_short(mut frame)
				a := v.stack_peek(0)
				if a.kind() != .bool {
					v.runtime_error('(${@FILE_LINE}) expected bool operand, got "${a.literal()}"')
					return .runtime_error
				}
				b := a as bool
				if !b {
					frame.ip += offset
				}
			}
			.code_end {
				v.runtime_error('(${@FILE_LINE}) unexpected code_end instruction')
				return .runtime_error
			}
			.nil {
				v.stack_push(c_nil)
			}
			.return {
				return .ok
				// result := v.stack_pop()
				// if result is Fn {
				// 	// TODO: fix this...
				// 	if result.name == 'main' {
				// 		return .ok
				// 	}
				// }
				// v.frame_len--
				// if v.frame_len == 0 {
				// 	v.stack_pop()
				// 	return .ok
				// }
				//
				// // TODO: copy frame.slots_len of values to v.stack somehow, adjust v.stack_len
				// // vm.stackTop = frame->slots;
				// old_stack := v.stack
				// v.stack_reset()
				// for i in 0 .. frame.slots_len {
				// 	v.stack[i] = frame.slots[i]
				// }
				// v.stack_len = frame.slots_len
				//
				// v.stack_push(result)
				// frame = v.frames[v.frame_len - 1]
			}
			.assert {
				value := v.stack_pop()
				if value is bool {
					if !value {
						v.runtime_error('(${@FILE_LINE}) assert failed')
						return .runtime_error
					}
				} else {
					v.runtime_error('(${@FILE_LINE}) can not assert non-bool value "${value.literal()}"')
					return .runtime_error
				}
			}
			.println {
				value := v.stack_pop()
				println(value.string())
			}
			.constant {
				value := v.read_constant(mut frame)
				v.stack_push(value)
				// println(value)
				// break
			}
			.constant_u32 {
				value := v.read_constant_u32(mut frame)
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
						v.runtime_error('(${@FILE_LINE}) operands must both be of the same type got "${a.literal()} + ${b.literal()}"')
						return .runtime_error
					}
				} else {
					v.runtime_error('(${@FILE_LINE}) operands must be either number or strings got "${a.literal()} + ${b.literal()}"')
					return .runtime_error
				}
				v.stack_push(a.add(b))
			}
			.subtract {
				b := v.stack_pop()
				a := v.stack_pop()
				if a.kind() != .number || b.kind() != .number {
					// TODO: fix this
					v.runtime_error('(${@FILE_LINE}) operands must both be numbers got "${a.literal()} + ${b.literal()}"')
					return .runtime_error
				}
				v.stack_push(a.subtract(b))
			}
			.multiply {
				b := v.stack_pop()
				a := v.stack_pop()
				if a.kind() != .number || b.kind() != .number {
					// TODO: fix this
					v.runtime_error('(${@FILE_LINE}) operands must both be numbers got "${a.literal()} + ${b.literal()}"')
					return .runtime_error
				}
				v.stack_push(a.multiply(b))
			}
			.divide {
				b := v.stack_pop()
				a := v.stack_pop()
				if a.kind() != .number || b.kind() != .number {
					// TODO: fix this
					v.runtime_error('(${@FILE_LINE}) operands must both be numbers got "${a.literal()} + ${b.literal()}"')
					return .runtime_error
				}
				v.stack_push(a.divide(b))
			}
			.not {
				a := v.stack_pop()
				if a.kind() != .bool {
					v.runtime_error('(${@FILE_LINE}) expected bool operand, got "${a.literal()}"')
					return .runtime_error
				}
				v.stack_push(a.not())
			}
			.negate {
				if v.stack_peek(0).kind() != .number {
					v.runtime_error('(${@FILE_LINE}) operand must be a number got "!${v.stack_peek(0).literal()}"') // location is really the instruction *before* this...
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
					v.runtime_error('(${@FILE_LINE}) operands must both be numbers')
					return .runtime_error
				}
				v.stack_push(a.lt(b))
			}
			.gt {
				b := v.stack_pop()
				a := v.stack_pop()
				if a.kind() != .number || b.kind() != .number {
					// TODO: fix this
					v.runtime_error('(${@FILE_LINE}) operands must both be numbers')
					return .runtime_error
				}
				v.stack_push(a.gt(b))
			}
			.pop {
				v.stack_pop()
			}
			.define_global {
				name := v.read_constant(mut frame) as string
				v.globals[name] = v.stack_peek(0)
				v.stack_pop() // TODO: Why ???
				v.stack_pop()
			}
			.get_global {
				name := v.read_constant(mut frame) as string
				value := v.globals[name] or {
					v.runtime_error('(${@FILE_LINE}) undefined variable "${name}"')
					return .runtime_error
				}
				v.stack_pop() // TODO: WHY??
				v.stack_push(value)
			}
			.set_global {
				name := v.read_constant(mut frame) as string
				_ := v.globals[name] or {
					v.runtime_error('(${@FILE_LINE}) undefined variable "${name}"')
					return .runtime_error
				}
				v.globals[name] = v.stack_peek(0)
			}
			.get_local {
				slot := v.read_byte(mut frame)
				// dump(frame.slots)
				// v.stack_push(v.stack[slot])
				v.stack_push(frame.slots[slot])
			}
			.set_local {
				slot := v.read_byte(mut frame)
				frame.slots[slot] = v.stack_peek(0)
				// v.stack[slot] = v.stack_peek(0)
			}
		}
	}
	return .unknown
}
