module vm

import os
import w
import w.util
import w.scanner
import w.parser

const c_frames_max = $d('frames_max', 64)
const c_slots_max = $d('slots_max', 256) // "Per frame stack max"
const c_stack_max = $d('stack_max', 1024)

@[params]
pub struct Config {
pub:
	file   string
	source string
}

@[noinit]
pub struct VM {
pub mut:
	globals map[string]Value

	stack    [$d('stack_max', 1024)]Value
	stack_ip int // always point to *next free* element

	frames    [$d('frames_max', 64)]&Frame
	frame_len int
	// TODO: figure access pattern of this global
	current Compiler //= unsafe { nil } // TODO: make_compiler vs. new_compiler
	// pub mut:
	errors []w.WError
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
	v.reset()
}

pub fn (mut v VM) reset() {
	v.stack_ip = 0
	for mut frame in v.frames {
		if frame != unsafe { nil } {
			unsafe { free(frame) }
		} else {
			frame = unsafe { nil }
		}
	}
	v.frame_len = 0
}

pub fn (mut v VM) shutdown() {
	v.init()
	// NOTE: not on heap currently
	// unsafe { free(v.current) }
}

// fn (mut v VM) push_frame(frame &Frame) {
// 	if v.frame_len >= c_frames_max {
// 		v.error('(${@FILE_LINE}) ${@FN} frame stack overflow (>= ${c_frames_max}) while pushing')
// 		return
// 	}
// 	v.frames[v.frame_len] = frame
// 	v.frame_len++
// }
//
// fn (mut v VM) pop_frame() &Frame {
// 	v.frame_len--
// 	return v.frames[v.frame_len]
// }
//
// fn (mut v VM) cur_frame() &Frame {
// 	return v.frames[v.frame_len - 1]
// }

pub fn (mut v VM) stack_push(value Value) {
	if v.stack_ip >= c_stack_max {
		v.error('(${@FILE_LINE}) ${@FN} stack overflow (>= ${c_stack_max}) while pushing "${value}"')
		return
	}
	v.stack[v.stack_ip] = value
	v.stack_ip++
}

pub fn (mut v VM) stack_pop() Value {
	v.stack_ip--
	return v.stack[v.stack_ip]
}

pub fn (mut v VM) stack_top() Value {
	if v.stack_ip <= 0 {
		eprintln('stack is empty returning nil')
		return c_nil
	}
	return v.stack[v.stack_ip - 1]
}

pub fn (mut v VM) stack_last_popped() Value {
	if v.stack_ip < 0 {
		eprintln('stack is empty returning nil')
		return c_nil
	}
	return v.stack[v.stack_ip]
}

pub fn (mut v VM) stack_peek(n u8) Value {
	value := v.stack[v.stack_ip - 1 - n] or {
		mut err_msg := 'VM failed peeking ${n}. Stack:\n'
		for i in 0 .. v.stack_ip {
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
			path: if v.current.config.file != '' { v.current.config.file } else { '<memory>' }
			// pos:  pos
		}
	}
}

pub fn (mut v VM) interpret(config Config) !Result {
	v.init()
	func := v.compile(config)!
	v.stack_push(func)
	v.call(func, 0)!
	return v.run(func, config)
}

pub fn (mut v VM) compile(config Config) !Fn {
	mut source_code := config.source
	if os.is_file(config.file) {
		source_code = os.read_file(config.file)!
	}
	mut s := scanner.make(source: source_code, file: config.file)
	// eprintln('scanning "${file}"...')
	tokens := s.scan_all()
	if s.errors.len > 0 {
		mut errors := ''
		for e in s.errors {
			errors += e.msg() + '\n'
			v.errors << e
		}
		return error(errors.trim('\n'))
	}
	mut p := parser.make(
		tokens: tokens
		source: s.buffer
		file:   config.file
	)
	p.init()
	// eprintln('parsing "${file}"...')
	stmt := p.parse()!
	if p.errors.len > 0 {
		mut errors := ''
		for e in p.errors {
			errors += e.msg() + '\n'
			v.errors << e
		}
		return error(errors.trim('\n'))
	}

	// initCompiler
	mut c := make_compiler(config)
	// mut c := new_compiler(config)
	c.init(.script)

	c.compile(stmt)!
	c.emit_op(.return) // TODO: implict / explicit returns...
	chunk := c.chunk()

	if c.errors.len > 0 {
		mut errors := ''
		for e in c.errors {
			errors += e.msg() + '\n'
			v.errors << e
		}
		return error(errors.trim('\n'))
	}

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
	if frame == unsafe { nil } {
		$if trace_compiler ? {
			eprintln('Heap allocating new Frame..')
		}
		frame = &Frame{}
	}

	// eprintln('VM.call ${callee.name}')

	// Bind arguments to parameters
	frame.fun = callee
	frame.ip = 0 // func.chunk.code
	// frame->slots = vm.stackTop - arg_count - 1
	// mut si := v.stack_ip - arg_count - 1 // TODO: 1="reserved_slots"
	// added := v.stack_ip - si
	// dump(added)
	// TODO: FIX this mess
	// for i in 0 .. 256 {
	// 	if i >= added {
	// 		break
	// 	}
	// 	// eprintln('copy v.stack[${si}] -> ${i}') // ${v.stack[si]}')
	// 	// dump(v.stack[i])
	// 	frame.slots[i] = v.stack[si]
	// 	frame.slots_len = i + 1
	// 	si++
	// }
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

	$if debug_execution ? {
		name := if frame.fun.name == '' {
			'<script "${config.file}">'
		} else {
			frame.fun.name
		}
		println('== ${name} ==')
	}
	// mut prev_frame_ip := 0
	for frame.ip < frame.fun.chunk.code.len {
		$if debug_execution ? {
			print('        |>')
			for i in 0 .. v.stack_ip {
				value := v.stack[i]
				print('[ ')
				print(value.literal())
				print(' ]')
			}
			println('')
			frame.fun.chunk.disassemble_instruction(frame.ip - 0)
		}

		instruction := OpCode.from(frame.read_byte()) or {
			v.runtime_error('(${@FILE_LINE}) error converting OpCode from byte ${err.msg()}')
			return .runtime_error
		}
		$if trace_compiler ? {
			eprintln('> Frame(${ptr_str(frame)}) ${@FN} ${instruction}')
		}
		match instruction {
			// .loop {
			// 	offset := frame.read_short()
			// 	frame.ip -= offset
			// }
			// .call {
			// 	// prev_frame_ip = frame.ip
			// 	arg_count := frame.read_byte()
			// 	// dump('CALL args ${arg_count}')
			// 	// dump(frame.slots)
			// 	// dump(v.stack[1..5])
			// 	// dump(v.stack_peek(arg_count))
			// 	v.call_value(v.stack_peek(arg_count), arg_count) or {
			// 		v.runtime_error('(${@FILE_LINE}) error calling function: ${err.msg()}')
			// 		return .runtime_error
			// 	}
			// 	// If call_value() is succeeds, there will be a new frame on the Frame stack for the called function.
			// 	// The run() function has it's own version of the current frame, so we need to update that.
			// 	// eprintln('----------------------------BEFORE-------------------------')
			// 	// dump(frame)
			// 	frame = v.frames[v.frame_len - 1]
			// 	// eprintln('----------------------------AFTER-------------------------')
			// 	// dump(frame)
			// }
			.jump_direct {
				address := frame.read_short_direct()
				frame.ip = address
			}
			.jump_relative {
				offset := frame.read_short_relative()
				frame.ip += offset
			}
			.jump_direct_if_false {
				index := frame.read_short_direct()
				a := v.stack_peek(0)
				if a.kind() != .bool {
					v.runtime_error('(${@FILE_LINE}) expected bool operand, got "${a.literal()}"')
					return .runtime_error
				}
				b := a as bool
				if !b {
					frame.ip = index
				}
			}
			.jump_relative_if_false {
				offset := frame.read_short_relative()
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
				// v.frame_len--
				// if v.frame_len == 0 {
				// 	if v.stack_ip > 0 {
				// 		v.stack_pop()
				// 	}
				// 	return .ok
				// }
				// // vm.stackTop = frame->slots;
				// // for i in 0 .. frame.slots_len {
				// // 	v.stack_pop()
				// // }
				// v.stack_push(result)
				// frame = v.frames[v.frame_len - 1]
				// frame.ip = prev_frame_ip + 1

				// ```c
				// Value result = pop();
				// vm.frameCount--;
				// if (vm.frameCount == 0) {
				//   pop();
				//   return INTERPRET_OK;
				// }
				//
				// vm.stackTop = frame->slots;
				// push(result);
				// frame = &vm.frames[vm.frameCount - 1];
				// ```
			}
			.return_value {
				panic('(${@FILE_LINE}) TODO: unimplemented instruction ${instruction}')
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
			.print {
				value := v.stack_pop()
				println(value.string())
			}
			.constant {
				value := frame.read_constant()
				v.stack_push(value)
				// println(value)
				// break
			}
			// .constant_u32 {
			// 	value := frame.read_constant_u32()
			// 	v.stack_push(value)
			// 	// println(value)
			// 	// break
			// }
			.add, .subtract, .multiply, .divide {
				b := v.stack_pop()
				a := v.stack_pop()
				if (a.kind() == .number || a.kind() == .string)
					&& (b.kind() == .number || b.kind() == .string) {
					if a.kind() != b.kind() {
						// TODO: move to checker step...
						v.runtime_error('(${@FILE_LINE}) operands must both be of the same type got "${a.literal()} + ${b.literal()}"')
						return .runtime_error
					}
				} else {
					// TODO: move to checker step...
					v.runtime_error('(${@FILE_LINE}) operands must be either number or strings got "${a.literal()} + ${b.literal()}"')
					return .runtime_error
				}
				match instruction {
					.add {
						v.stack_push(a.add(b))
					}
					.subtract {
						v.stack_push(a.subtract(b))
					}
					.multiply {
						v.stack_push(a.multiply(b))
					}
					.divide {
						v.stack_push(a.divide(b))
					}
					else {
						panic('This should never happen')
					}
				}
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
					// TODO: figure out if we should allow different types?
					v.runtime_error('(${@FILE_LINE}) operands must both be numbers, got "${a.kind()} > ${b.kind()}"')
					return .runtime_error
					// v.stack_push(Value(false))
				} else {
					v.stack_push(a.lt(b))
				}
			}
			.gt {
				b := v.stack_pop()
				a := v.stack_pop()
				if a.kind() != .number || b.kind() != .number {
					// TODO: figure out if we should allow different types?
					v.runtime_error('(${@FILE_LINE}) operands must both be numbers, got "${a.kind()} < ${b.kind()}"')
					return .runtime_error
					// v.stack_push(Value(false))
				} else {
					v.stack_push(a.gt(b))
				}
			}
			.pop {
				v.stack_pop()
			}
			// .define_global {
			// 	name := frame.read_constant() as string
			// 	v.globals[name] = v.stack_peek(0)
			// 	// v.stack_pop() // TODO: Why ???
			// 	v.stack_pop()
			// }
			.get_global {
				ident := frame.read_constant() as string
				value := v.globals[ident] or {
					v.runtime_error('(${@FILE_LINE}) ${instruction} undefined variable "${ident}"')
					return .runtime_error
				}
				v.stack_push(value)
			}
			.set_global {
				ident := frame.read_constant() as string
				// if already_defined := v.globals[ident] {
				// 	v.runtime_error('(${@FILE_LINE}) ${instruction} redefinition of variable "${ident}" = "${already_defined.literal()}"')
				// 	return .runtime_error
				// }
				value := v.stack_pop()
				v.globals[ident] = value
			}
			// .get_local {
			// 	slot := frame.read_byte()
			// 	// dump(frame.slots)
			// 	// v.stack_push(frame.slots[slot])
			// }
			// .set_local {
			// 	slot := frame.read_byte()
			// 	// frame.slots[slot] = v.stack_peek(0)
			// }
			.index {
				index := v.stack_pop()
				left := v.stack_pop()
				v.execute_index_expr(left, index) or {
					v.runtime_error('(${@FILE_LINE}) ${instruction} failed executing index expression: ${err.msg()}')
					return .runtime_error
				}
			}
			.array {
				len := int(frame.read_byte())
				array := v.build_array(v.stack_ip - len, v.stack_ip)
				v.stack_ip = v.stack_ip - len
				v.stack_push(array)
			}
			.map {
				len := int(frame.read_byte()) * 2 // * 2, because 1 for key, 1 value
				hash_map := v.build_map(v.stack_ip - len, v.stack_ip)
				v.stack_ip = v.stack_ip - len
				v.stack_push(hash_map)
			}
			else {
				panic('(${@FILE_LINE}) unimplemented instruction ${instruction}')
			}
		}
		$if debug_execution ? {
			print('        |<')
			for i in 0 .. v.stack_ip {
				value := v.stack[i]
				print('[ ')
				print(value.literal())
				print(' ]')
			}
			println('\n        |')
		}
	}
	return .unknown
}

pub fn (mut v VM) execute_index_expr(left Value, index Value) ! {
	match left {
		[]Value {
			if index is int {
				v.execute_array_index(left, index)!
				return
			}
		}
		Map {
			v.execute_hash_index(left, index)!
			return
		}
		else {}
	}
	return error('index operator not supported for type `${left.kind()}`.')
}

fn (mut v VM) execute_array_index(array []Value, index int) ! {
	max := array.len - 1
	if index < 0 || index > max {
		return error('index out of range 0 - ${max}')
	}
	v.stack_push(array[index])
}

fn (mut v VM) execute_hash_index(hash_map Map, index Value) ! {
	value := hash_map.get(index) or {
		return error('getting value from hash map failed: ${err.msg()}')
	}
	v.stack_push(value)
}

pub fn (v &VM) build_array(index_from int, index_to int) []Value {
	mut elements := []Value{len: index_to - index_from, init: Value(c_nil)}
	for i := index_from; i < index_to; i++ {
		elements[i - index_from] = v.stack[i]
	}
	return elements
}

pub fn (v &VM) build_map(index_from int, index_to int) Map {
	mut kv_pairs := []Value{len: index_to - index_from, init: Value(c_nil)}
	for i := index_from; i < index_to; i++ {
		kv_pairs[i - index_from] = v.stack[i]
	}
	assert kv_pairs.len % 2 == 0
	mut m := Map{}
	for i := 0; i < kv_pairs.len; i += 2 {
		m.set(kv_pairs[i], kv_pairs[i + 1])
	}
	// BUG: V has a C gen error with Map.create(kv_pairs):
	// https://github.com/vlang/v/issues/25424
	return m
}

pub fn (v &VM) stack_dump() {
	println('=== stack ===')
	for i in 0 .. v.stack_ip {
		value := v.stack[i]
		print('[ ')
		print(value.literal())
		print(' ]')
	}
	println('===')
}

pub fn (v &VM) disassemble(name string, chunk Chunk) {
	// disassembleChunk
	eprintln('== ${name} ==')
	mut offset := 0
	for offset < chunk.code.len {
		offset = chunk.disassemble_instruction(offset)
	}
}

pub fn (chunk &Chunk) disassemble_instruction(offset int) int {
	code := chunk.code[offset]
	instruction := OpCode.from(code) or { panic('unknown OpCode ${code}: ${err}') }

	line_info := if offset > 0 && chunk.meta[offset].pos.line == chunk.meta[offset - 1].pos.line {
		'   |'
	} else {
		'${chunk.meta[offset].pos.line:4}'
	}

	instruction_size := Chunk.instruction_size(instruction)
	match instruction {
		.loop {
			sign := -1
			mut jump := u16(u16(chunk.code[offset + 1]) << 8)
			jump |= chunk.code[offset + 2]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} ${offset} -> ${
				offset + 3 + sign * jump}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			// return offset + 1 + 2
		}
		.jump_relative, .jump_relative_if_false {
			sign := 1
			mut jump := u16(u16(chunk.code[offset + 1]) << 8)
			jump |= chunk.code[offset + 2]
			address := offset + 3 + sign * jump
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} ${offset} -> ${address:04}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			// return offset + 1 + 2
		}
		.jump_direct, .jump_direct_if_false {
			// sign := 1
			mut b16 := [util.c_u16_size]u8{}
			b16[0] = chunk.code[offset + 1]
			b16[1] = chunk.code[offset + 2]

			address := util.fixed_to_u16(b16)
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} ${offset} -> ${address:04}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			// return offset + 1 + 2
		}
		.return, .return_value, .code_end {
			// simpleInstruction
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}')
			// return offset + 1
		}
		.get_local, .set_local, .call {
			// byteInstruction(const char* name, Chunk* chunk, int offset)
			slot := chunk.code[offset + 1]
			// printf("%-16s %4d\n", name, slot);
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} -> ${slot}')
			// return offset + 1 + 1
		}
		.array {
			array_len := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} -> [${array_len}]')
		}
		.map {
			map_len := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} -> #{${map_len}}')
		}
		.constant, .get_global, .set_global {
			// constantInstruction
			constant_index := chunk.code[offset + 1]
			constant_value := chunk.constants[constant_index] or {
				panic('ERROR ${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} no constant at index ${constant_index}')
			}
			constant := constant_value.literal()
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} -> "${constant}"')
			// return offset + 1 + 1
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
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} -> "${constant}"')
			return offset + 1 + 4
		}
		.nil, .assert, .eq, .gt, .lt, .add, .subtract, .multiply, .divide, .not, .negate, .true,
		.false, .print, .pop, .index {
			// simpleInstruction
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}')
			// return offset + 1
		}
	}
	return offset + instruction_size
}
