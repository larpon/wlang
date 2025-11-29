module vm

import os
import w
import w.util
import w.lexer
import w.parser
import w.valid
import w.facts as _ { Facts }

$if time_vm ? || time_vm_run ? || time_all ? {
	import time
}

const c_frames_max = $d('frames_max', 64)
const c_stack_max = $d('stack_max', 1024)

@[params]
pub struct Config {
pub:
	file                       string // TODO: make a better way to pass around a file and/or sources, this is always a problem in every application of this kind... solve it
	source                     string
	leave_stack_on_last_return bool // TODO: jesus.. naming is hard
	facts                      &Facts = unsafe { nil }
	check_config               valid.CheckConfig
}

@[noinit]
pub struct VM {
pub mut:
	config  Config
	globals []Value = []Value{len: 65536, cap: 65536, init: c_nil}

	stack    [$d('stack_max', 1024)]Value
	stack_ip int // always point to *next free* element

	frames       [$d('frames_max', 64)]&Frame
	frames_index int
	// TODO: figure access pattern of this global
	current Compiler //= unsafe { nil } // TODO: make_compiler vs. new_compiler
	// pub mut:
	errors []w.WError

	last_pop Value
}

pub enum Result {
	ok
	compile_error
	runtime_error
	unknown
}

pub fn make(config Config) VM {
	return VM{
		config: config
	}
}

// pub fn new(config Config) &VM {
// 	return &VM{
// 	config Config
// 	}
// }

pub fn (mut v VM) init() {
	v.errors.clear()
	v.reset()
}

pub fn (mut v VM) reset() {
	v.stack_ip = 0
	unsafe {
		for frame in v.frames {
			if frame != nil {
				free(frame)
			} else {
				frame = nil
			}
		}
	}
	v.frames_index = 0
}

pub fn (mut v VM) shutdown() {
	v.init()
	// NOTE: not on heap currently
	// unsafe { free(v.current) }
}

pub fn (mut v VM) stack_push(value Value) {
	$if debug_stack ? {
		eprintln('        | ${@FN} ${value.string().replace('\n', ' ')}')
	}
	if v.stack_ip >= c_stack_max {
		v.error('(${@FILE_LINE}) ${@FN} stack overflow (>= ${c_stack_max}) while pushing "${value}"')
		return
	}
	v.stack[v.stack_ip] = value
	v.stack_ip++
}

pub fn (mut v VM) stack_pop() Value {
	v.stack_ip--
	if v.stack_ip < 0 {
		eprintln('stack pop out of range, returning Nil')
		v.last_pop = c_nil
		return c_nil
	}
	v.last_pop = v.stack[v.stack_ip]
	$if debug_stack ? {
		eprintln('        | ${@FN}  ${v.last_pop.string().replace('\n', ' ')}')
	}

	return v.last_pop
	// return v.stack[v.stack_ip]
}

pub fn (mut v VM) stack_top() Value {
	if v.stack_ip <= 0 {
		eprintln('stack is empty returning nil')
		return c_nil
	}
	return v.stack[v.stack_ip - 1]
}

pub fn (mut v VM) stack_last_popped() Value {
	return v.last_pop
	// if v.stack_ip < 0 {
	// 	eprintln('stack is empty returning nil')
	// 	return c_nil
	// }
	// return v.stack[v.stack_ip]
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

pub fn (mut v VM) new_frame(closure Closure, base_pointer int) !&Frame {
	if v.frames_index == c_frames_max {
		return error('(${@FILE_LINE}) ${@FN} stack overflow before "${closure.fun.name}". Index ${v.frames_index} of ${c_frames_max}. Too much recursion')
	}
	mut frame := v.frames[v.frames_index]
	if frame == unsafe { nil } {
		$if trace_compiler ? {
			eprintln('Heap allocating new Frame')
		}
		frame = &Frame{}
	}
	// Bind arguments to parameters
	frame.closure = closure
	frame.ip = 0
	frame.bp = base_pointer
	return frame
}

pub fn (v &VM) current_frame() &Frame {
	if v.frames_index - 1 < 0 {
		eprintln('${@FN} accessing invalid frame at index ${v.frames_index - 1}. Expect a panic')
	}
	return v.frames[v.frames_index - 1]
}

pub fn (mut v VM) frame_push(frame &Frame) {
	v.frames[v.frames_index] = unsafe { frame }
	v.frames_index++
}

pub fn (mut v VM) frame_pop() &Frame {
	v.frames_index--
	return v.frames[v.frames_index]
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
	$if time_vm ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> vm interpret in ${sw.elapsed().debug()}') }
	}
	v.init()
	closure := v.compile(config)!
	v.stack_push(closure)
	v.call(closure, 0)!
	return v.run(closure, config)
}

pub fn (mut v VM) compile(config Config) !Closure {
	v.config = config // TODO: solve this mess passing around "stuff" all the time, it must be possible
	mut source_code := config.source
	if os.is_file(config.file) {
		source_code = os.read_file(config.file)!
	}
	$if dump_source ? {
		dump(source_code)
	}

	mut l := lexer.make(source: source_code, file: config.file)
	// eprintln('lexing "${file}"...')
	tokens := l.lex_all()
	if l.errors.len > 0 {
		mut errors := ''
		for e in l.errors {
			errors += e.msg() + '\n'
			// v.errors << e
		}
		return error(errors.trim('\n'))
	}

	mut facts := Facts.new()
	mut p := parser.make(
		tokens: tokens
		source: l.buffer
		file:   config.file
		facts:  facts
	)

	// eprintln('parsing "${file}"...')
	mut program := p.parse()!
	if p.errors.len > 0 {
		mut errors := ''
		for e in p.errors {
			errors += e.msg() + '\n'
			// v.errors << e
		}
		return error(errors.trim('\n'))
	}

	valid.check_and_prepare(mut program, mut facts, config.check_config)

	$if dump_program ? {
		dump(program.body)
	}
	if program.errors.len > 0 {
		mut errors := ''
		for e in program.errors {
			errors += e.msg() + '\n'
			// v.errors << e
		}
		return error(errors.trim('\n'))
	}

	mut c := make_compiler(Config{ ...config, facts: facts })
	// mut c := new_compiler(config)
	c.init(.script)
	c.compile(program)!
	num_locals := c.symbols.len
	chunk := c.chunk()

	if c.errors.len > 0 {
		mut errors := ''
		for e in c.errors {
			errors += e.msg() + '\n'
			// v.errors << e
		}
		return error(errors.trim('\n'))
	}
	c.shutdown()

	return Closure{
		fun: Fn{
			arity:      0
			chunk:      chunk
			name:       w.c_program_fn_ident
			num_locals: num_locals
		}
	}
}

// TODO: implement stack traces
pub fn (mut v VM) runtime_error(msg string) {
	v.error(msg)
	// for i := v.frames_index - 1; i >= 0; i-- {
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

pub fn (mut v VM) call(callee Closure, arg_count int) ! {
	if arg_count != callee.fun.arity {
		return error('(${@FILE_LINE}) ${@FN} expected ${callee.fun.arity} arguments but got ${arg_count}')
	}
	$if debug_execution ? {
		v.disassemble(Value(callee).string(), callee.fun.chunk)
	}
	frame := v.new_frame(callee, v.stack_ip - arg_count)!
	v.frame_push(frame)
}

pub fn (mut v VM) call_value(callee Value, arg_count int) ! {
	if callee is Closure {
		v.call(callee, arg_count)!

		frame := v.current_frame()
		v.stack_ip = frame.bp + callee.fun.num_locals
		v.run(callee) // TODO: no config and this is... uhm .. mind-fuckery...
		return
	}
	// Non-callable object type.
	return error('(${@FILE_LINE}) ${@FN} can only call closures got "${callee.string()}"')
}

// TODO: `closure` is mostly unused - find a nicer setup for the API: vm.compile fn -> vm.run fn (without all the push fn to stack before run and the call/call_value BS)
pub fn (mut v VM) run(closure Closure, config Config) Result {
	$if time_vm_run ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> ran closure "${closure.fun.name}" in ${sw.elapsed().debug()}') }
	}
	// eprintln('${@FN} > called for ${closure.fun.name}')
	// defer {
	// 	eprintln('${@FN} < out for ${closure.fun.name}')
	// 	v.stack_dump()
	// }
	mut frame := v.current_frame()

	$if debug_execution ? && debug_frame ? {
		println('=== (FRAME) ${Value(closure).string()} ===')
	}
	for frame.ip < frame.closure.fun.chunk.code.len {
		// frame.ip++ // NOTE: this is done in frame.read_X functions
		$if debug_execution ? && debug_stack ? {
			print('        |<')
			for i in 0 .. v.stack_ip {
				value := v.stack[i]
				print('[ ')
				print(value.literal().replace('\n', ' '))
				print(' ]')
			}
			println('')
		}
		$if debug_execution ? && debug_frame ? {
			frame.closure.fun.chunk.disassemble_instruction(frame.ip)
		}

		instruction := OpCode.from(frame.read_byte()) or {
			v.runtime_error('(${@FILE_LINE}) error converting OpCode from byte ${err.msg()}')
			return .runtime_error
		}
		// $if trace_compiler ? {
		// 	eprintln('> Frame(${ptr_str(frame)}).ip == ${frame.ip} VM.${@FN} .${instruction}')
		// }
		// $if debug_execution ? {
		// 	eprintln('${@FN} executing frame(${ptr_str(frame)}).ip == ${frame.ip} .${instruction}')
		// }
		match instruction {
			.call {
				arg_count := frame.read_byte()
				f := v.stack_peek(arg_count)
				v.call_value(f, arg_count) or {
					v.runtime_error('(${@FILE_LINE}) error calling function: ${err.msg()}')
					return .runtime_error
				}
				frame = v.current_frame()
			}
			.return {
				// eprintln('${frame.closure.fun.name} returned')
				frame = v.frame_pop()
				// eprintln('@frame index: ${v.frames_index}')
				if frame.closure.fun.name == w.c_program_fn_ident
					&& v.config.leave_stack_on_last_return {
					eprintln('NOTE: leaving last stack frame')
				} else {
					v.stack_ip = frame.bp - 1
				}
				return .ok
			}
			.return_value {
				return_value := v.stack_pop()
				// eprintln('${frame.closure.fun.name} returned (with value ${return_value})')
				// v.stack_dump()
				frame = v.frame_pop()
				// eprintln('@frame index: ${v.frames_index}')
				v.stack_ip = frame.bp - 1
				v.stack_push(return_value)
			}
			.closure {
				func := frame.read_constant()
				num_free := frame.read_byte()
				if func !is Fn {
					v.runtime_error('(${@FILE_LINE}) expected function constant, got ${func.type_name()} "${func.literal()}"')
					return .runtime_error
				}

				// TODO: this couls be a fixed size array on the stack and just a length sat on Closure...
				mut free_values := []Value{}
				for i := 0; i < num_free; i++ {
					si := v.stack_ip - num_free + i
					free_values << v.stack[si]
				}
				v.stack_ip = v.stack_ip - num_free

				closure_fn := Closure{
					fun:  func as Fn
					free: free_values
				}
				v.stack_push(closure_fn)
			}
			.jump, .loop {
				address := frame.read_short()
				frame.ip = address
			}
			.jump_if_false, .jump_if_true {
				index := frame.read_short()
				a := v.stack_peek(0)
				if a.kind() != .bool {
					v.runtime_error('(${@FILE_LINE}) expected bool operand, got ${a.type_name()} "${a.literal()}"')
					return .runtime_error
				}
				b := a as bool
				if instruction == .jump_if_false && !b {
					frame.ip = index
				} else if instruction == .jump_if_true && b {
					frame.ip = index
				}
			}
			// .jump_relative {
			// 	offset := frame.read_short()
			// 	frame.ip += offset
			// }
			// .jump_relative_if_false {
			// 	offset := frame.read_short()
			// 	a := v.stack_peek(0)
			// 	if a.kind() != .bool {
			// 		v.runtime_error('(${@FILE_LINE}) expected bool operand, got ${a.type_name()} "${a.literal()}"')
			// 		return .runtime_error
			// 	}
			// 	b := a as bool
			// 	if !b {
			// 		frame.ip += offset
			// 	}
			// }
			.code_end, .loop_end {
				v.runtime_error('(${@FILE_LINE}) unexpected .${instruction} instruction, `.${instruction}` should always be patched at compile time')
				return .runtime_error
			}
			.nil {
				v.stack_push(c_nil)
			}
			.assert {
				value := v.stack_pop()
				if value is bool {
					if !value {
						v.runtime_error('(${@FILE_LINE}) assert failed')
						return .runtime_error
					}
				} else {
					v.runtime_error('(${@FILE_LINE}) can not assert non-bool value ${value.type_name()} "${value.literal()}"')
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

				if instruction == .add && a.kind() == .string {
					v.stack_push(a.add(b))
				} else {
					if (a.kind() == .number || a.kind() == .string)
						&& (b.kind() == .number || b.kind() == .string) {
						if a.kind() != b.kind() {
							// TODO: move to checker step...
							v.runtime_error('(${@FILE_LINE}) operands must both be of the same type got "${a.literal()} + ${b.literal()}" (${a.type_name()} + ${b.type_name()})')
							return .runtime_error
						}
					} else {
						// TODO: move to checker step...
						// v.stack_dump()
						v.runtime_error('(${@FILE_LINE}) operands must be either number or strings got "${a.literal()} + ${b.literal()}" (${a.type_name()} + ${b.type_name()})')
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
							panic('encountering .${instruction} should never happen at this point')
						}
					}
				}
			}
			.not {
				a := v.stack_pop()
				if a.kind() != .bool {
					v.runtime_error('(${@FILE_LINE}) expected bool operand, got "${a.literal()}" (${a.type_name()})')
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
					v.runtime_error('(${@FILE_LINE}) operands must both be numbers, got "${a.type_name()} < ${b.type_name()}"')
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
					v.runtime_error('(${@FILE_LINE}) operands must both be numbers, got "${a.type_name()} > ${b.type_name()}"')
					return .runtime_error
					// v.stack_push(Value(false))
				} else {
					v.stack_push(a.gt(b))
				}
			}
			.pop {
				v.stack_pop()
			}
			.get_global {
				index := int(frame.read_byte())
				value := v.globals[index] or {
					v.runtime_error('(${@FILE_LINE}) .${instruction} undefined global at index "${index}"')
					return .runtime_error
				}
				v.stack_push(value)
			}
			.set_global {
				index := int(frame.read_byte())
				// TODO: checker step
				// if already_defined := v.globals[ident] {
				// 	v.runtime_error('(${@FILE_LINE}) ${instruction} redefinition of variable "${ident}" = "${already_defined.literal()}"')
				// 	return .runtime_error
				// }
				value := v.stack_pop()
				v.globals[index] = value
				$if debug_execution ? {
					print('        |< globals')
					for i in 0 .. index + 1 {
						print('[ ${i}: ')
						print(v.globals[i].literal().replace('\n', ' '))
						print(' ]')
					}
					println('')
				}
			}
			.get_local {
				slot := frame.read_byte()
				local := v.stack[frame.bp + int(slot)]
				v.stack_push(local)
			}
			.set_local {
				slot := frame.read_byte()
				local := v.stack_pop()
				$if debug_execution ? {
					eprintln('> .${instruction} ${slot} <- ${local.string()}')
				}
				v.stack[frame.bp + int(slot)] = local
			}
			.get_free {
				free_index := frame.read_byte() // code.ReadUint8(ins[ip+1:])
				v.stack_push(frame.closure.free[free_index] or {
					panic('could not get free value at index ${free_index}')
				})
			}
			.current_closure {
				current_closure := v.current_frame().closure
				v.stack_push(current_closure)
			}
			.member_get {
				type := unsafe { w.MemberType(frame.read_byte()) }
				member := v.stack_pop() as string
				left := v.stack_pop() // as Struct
				// eprintln('${left.literal()}.${member} (${type}) -> stack')
				if left is Struct {
					value := left.get_member(member, type) or {
						v.runtime_error('(${@FILE_LINE}) ${instruction} failed getting member value from struct failed: ${err.msg()}')
						return .runtime_error
					}
					v.stack_push(value)
					// match type {
					// 	.field {
					// 		value := left.get_member(member, type) or {
					// 			v.runtime_error('(${@FILE_LINE}) ${instruction} failed getting member value from struct failed: ${err.msg()}')
					// 			return .runtime_error
					// 		}
					// 		v.stack_push(value)
					// 	}
					// 	.method {
					// 		index_value := left.get_member(member, type) or {
					// 			v.runtime_error('(${@FILE_LINE}) ${instruction} failed getting member value from struct failed: ${err.msg()}')
					// 			return .runtime_error
					// 		}
					// 		value := v.globals[(index_value as int)]
					// 		v.stack_push(value)
					// 	}
					// }
				} else {
					v.runtime_error('(${@FILE_LINE}) ${instruction} failed: operator not supported for type `${left.kind()}`')
					return .runtime_error
				}
			}
			.member_set {
				type := unsafe { w.MemberType(frame.read_byte()) }
				value := v.stack_pop()
				member := v.stack_pop() as string
				mut left := v.stack_pop()
				if mut left is Struct {
					// eprintln('${left.ident}.${member} (${type}) = ${value.literal()}')
					left.set_member(member, type, value)
				} else {
					v.runtime_error('(${@FILE_LINE}) ${instruction} failed: operator not supported for type `${left.kind()}`')
					return .runtime_error
				}
			}
			.index {
				index := v.stack_pop()
				left := v.stack_pop()
				v.execute_index_expr(left, index) or {
					v.runtime_error('(${@FILE_LINE}) ${instruction} failed executing index expression: ${err.msg()}')
					return .runtime_error
				}
			}
			.struct {
				len := int(frame.read_byte()) * 2 + 1 // * 2, because 1 for key, 1 value, +1 for the struct ident/name
				st := v.build_struct(v.stack_ip - len, v.stack_ip)
				v.stack_ip = v.stack_ip - len
				v.stack_push(st)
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
				panic('(${@FILE_LINE}) unimplemented instruction ".${instruction}"')
			}
		}
		$if debug_execution ? && debug_stack ? {
			print('        |>')
			for i in 0 .. v.stack_ip {
				value := v.stack[i]
				print('[ ')
				print(value.literal().replace('\n', ' '))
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
	return error('index operator not supported for type `${left.kind()}`')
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

pub fn (v &VM) build_struct(index_start int, index_to int) Struct {
	len := index_to - index_start - 1
	index_from := index_start + 1
	mut kv_pairs := []Value{len: len, init: Value(c_nil)}
	for i := index_from; i < index_to; i++ {
		kv_pairs[i - index_from] = v.stack[i]
	}
	assert kv_pairs.len % 2 == 0
	ident_val := v.stack[index_start] as string
	return Struct.create(ident_val, ...kv_pairs)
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
	return Map.create(...kv_pairs)
}

pub fn (v &VM) stack_dump() {
	println('=== stack dump ===')
	for i in 0 .. v.stack_ip {
		value := v.stack[i]
		print('[ ')
		print(value.literal().replace('\n', ' '))
		print(' ]')
	}
	println('===')
}

pub fn (v &VM) disassemble(name string, chunk Chunk) {
	eprintln('== ${name} ==')
	mut offset := 0
	for offset < chunk.code.len {
		offset = chunk.disassemble_instruction(offset)
	}
	$if !debug_execution ? {
		eprintln('(pass `-d debug_execution` for full execution traces)')
	}
}

pub fn (chunk &Chunk) disassemble_instruction(offset int) int {
	code := chunk.code[offset]
	instruction := OpCode.from(code) or { panic('unknown OpCode ${code}: ${err}') }

	line_info := '   |'

	instruction_size := Chunk.instruction_size(instruction)
	match instruction {
		.loop {
			m1 := chunk.code[offset + 1]
			m2 := chunk.code[offset + 2]
			address := u16((u16(m1) << 8) | m2)

			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} ${offset:04} -> ${address:04}')
			// sign := -1
			// mut jump := u16(u16(chunk.code[offset + 1]) << 8)
			// jump |= chunk.code[offset + 2]
			// eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} ${offset} -> ${
			// 	offset + 3 + sign * jump}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			// return offset + 1 + 2
		}
		.closure {
			constant_index := chunk.code[offset + 1]
			constant_value := chunk.constants[constant_index] or {
				panic('ERROR ${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} no constant at index ${constant_index}')
			}
			constant := constant_value.literal()
			free_variable_index := chunk.code[offset + 2]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} -> "${constant}" [${free_variable_index}]')
			// return offset + 1 + 2
		}
		// .jump_relative, .jump_relative_if_false {
		// 	sign := 1
		// 	mut jump := u16(u16(chunk.code[offset + 1]) << 8)
		// 	jump |= chunk.code[offset + 2]
		// 	address := offset + 3 + sign * jump
		// 	eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} ${offset} -> ${address:04}')
		// 	// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
		// 	// return offset + 1 + 2
		// }
		.jump, .jump_if_false, .jump_if_true {
			m1 := chunk.code[offset + 1]
			m2 := chunk.code[offset + 2]
			address := u16((u16(m1) << 8) | m2)

			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} ${offset:04} -> ${address:04}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			// return offset + 1 + 2
		}
		.return, .return_value, .loop_end, .code_end {
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}')
			// return offset + 1
		}
		.get_local, .set_local {
			direction := if instruction == .get_local { '<-' } else { '->' }
			slot := chunk.code[offset + 1]

			slot_string := 'index:${slot}'

			// printf("%-16s %4d\n", name, slot);
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${slot} ${direction} ${slot_string}')
			// return offset + 1 + 1
		}
		.get_free {
			index := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${index}')
		}
		.struct {
			fields := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} -> struct{ fields: ${fields} }')
		}
		.array {
			array_len := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} -> [${array_len}]')
		}
		.map {
			map_len := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} -> #{${map_len}}')
		}
		.call {
			constant_index := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}(num args: ${constant_index})')
		}
		.constant {
			constant_index := chunk.code[offset + 1]
			constant_value := chunk.constants[constant_index] or {
				panic('ERROR ${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} no constant at index ${constant_index}')
			}
			constant := constant_value.literal()
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} -> "${constant}"')
			// return offset + 1 + 1
		}
		.member_get, .member_set {
			member_type := unsafe { w.MemberType(chunk.code[offset + 1]) }
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${member_type}')
			// return offset + 1 + 1
		}
		.get_global, .set_global {
			index := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:globals[${index}]')
			// return offset + 1 + 1
		}
		.constant_u32 {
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
		.false, .print, .pop, .index, .current_closure {
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}')
			// return offset + 1
		}
	}
	return offset + instruction_size
}
