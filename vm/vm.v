// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import os
import w
import w.ast
import w.facts { Facts }
import w.bytecode as bc

$if time_vm ? || time_vm_run ? || time_all ? {
	import time
}

const c_frames_max = $d('frames_max', 64)
const c_stack_max = $d('stack_max', 1024)

@[params]
pub struct Config {
pub:
	wtrace                     w.Trace
	std                        w.Std = ~w.Std.zero()
	leave_stack_on_last_return bool // TODO: jesus.. naming is hard
	enable_backtrace           bool
	facts                      &Facts = unsafe { nil }
}

@[noinit]
pub struct VM {
pub mut:
	config  Config
	globals []bc.Value = []bc.Value{len: 65536, cap: 65536, init: bc.c_nil}

	stack    [$d('stack_max', 1024)]bc.Value
	stack_ip int // always point to *next free* element

	frames       [$d('frames_max', 64)]&Frame
	frames_index int
	// pub mut:
	errors []w.WError

	last_pop bc.Value

	cur_instruction bc.OpCode

	ffi              FFI
	writeback_queue  []AddrOfEntry
	writeback_cursor int

	// captured variable "slots" for closures. See `free_*` related fields on `bytecode.Closure`
	// TODO: leaks AF on long running programs...
	free_pool []bc.FreeSlot = []bc.FreeSlot{cap: 64}
}

struct AddrOfEntry {
	ptr         voidptr // heap-alloc'd sizeof(Value) buffer
	stack_index int = -1 // v.stack index to write back to (-1 = no writeback)
	raw_pointer bool // `true` if original value was a Pointer/Nil (used for e.g. C function "**" arguments).
	frame_index int  // VM frame depth at allocation time; entry is freed when that frame is popped
}

// dereference_pointer reads a bc.Value from the heap address held by a bc.Pointer.
fn dereference_pointer(ptr bc.Pointer) bc.Value {
	mut val := bc.Value(bc.c_nil)
	unsafe { vmemcpy(&val, voidptr(ptr.addr), bc.c_sizeof_value) }
	return val
}

// write_pointer writes a bc.Value to the heap address held by a bc.Pointer.
fn write_pointer(ptr bc.Pointer, val bc.Value) {
	unsafe { vmemcpy(voidptr(ptr.addr), &val, bc.c_sizeof_value) }
}

fn (mut v VM) writeback_addr_of_entries() {
	if v.writeback_cursor >= v.writeback_queue.len {
		return
	}
	for i := v.writeback_cursor; i < v.writeback_queue.len; i++ {
		entry := v.writeback_queue[i]
		if entry.stack_index < 0 {
			continue
		}
		if entry.raw_pointer {
			updated := bc.Pointer.make(unsafe { *(&u64(entry.ptr)) })
			$if debug_execution ? {
				eprintln('  writeback stack[${entry.stack_index}] = ${updated.addr:016x}')
			}
			v.stack[entry.stack_index] = bc.Value(updated)
		} else {
			updated := dereference_pointer(bc.Pointer.make(u64(entry.ptr)))
			$if debug_execution ? {
				eprintln('  writeback stack[${entry.stack_index}]')
			}
			v.stack[entry.stack_index] = updated
		}
	}
	v.writeback_cursor = v.writeback_queue.len
}

fn (mut v VM) free_addr_of_entries() {
	if v.writeback_queue.len == 0 {
		return
	}
	for entry in v.writeback_queue {
		$if vm_trace_heap ? {
			eprintln('  heap free ${u64(entry.ptr):016x}')
		}
		$if gcboehm ? {
			// TODO: free W from the GC hell
			// NOTE: using free with GC enabled is a no-op in V currently, it does nothing...
			unsafe { free(entry.ptr) }
		}
	}
	v.writeback_queue.clear()
	v.writeback_cursor = 0
}

fn (mut v VM) free_addr_of_entries_at_or_above(frame_depth int) {
	if v.writeback_queue.len == 0 {
		return
	}
	mut cut := v.writeback_queue.len
	for cut > 0 && v.writeback_queue[cut - 1].frame_index >= frame_depth {
		cut--
	}
	for i := cut; i < v.writeback_queue.len; i++ {
		$if vm_trace_heap ? {
			eprintln('  heap free ${u64(v.writeback_queue[i].ptr):016x} (frame ${v.writeback_queue[i].frame_index})')
		}
		$if gcboehm ? {
			// TODO: free W from the GC hell
			// NOTE: using free with GC enabled is a no-op in V currently, it does nothing...
			unsafe { free(v.writeback_queue[i].ptr) }
		}
	}
	v.writeback_queue.trim(cut)
	if v.writeback_cursor > v.writeback_queue.len {
		v.writeback_cursor = v.writeback_queue.len
	}
}

pub enum Result {
	ok
	compile_error
	runtime_error
	unknown
}

pub fn make(config Config) VM {
	if config.enable_backtrace {
		assert config.facts != unsafe { nil }, 'enable_backtrace requires facts to be set'
	}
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
	v.free_pool.clear()
}

pub fn (mut v VM) shutdown() {
	v.free_addr_of_entries()
	v.init()
	// NOTE: not on heap currently
	// unsafe { free(v.current) }
}

pub fn (mut v VM) stack_push(value bc.Value) {
	$if debug_stack ? {
		eprintln('        | ${@FN} ${v.cur_instruction} : stack << ${value.debug()}')
	}
	if v.stack_ip >= c_stack_max {
		v.error('(${@FILE_LINE}) ${@FN} stack overflow (>= ${c_stack_max}) while pushing "${value}"')
		return
	}
	v.stack[v.stack_ip] = value
	v.stack_ip++
}

pub fn (mut v VM) stack_pop() bc.Value {
	v.stack_ip--
	if v.stack_ip < 0 {
		eprintln('stack pop out of range, returning Nil')
		v.last_pop = bc.c_nil
		return bc.c_nil
	}
	v.last_pop = v.stack[v.stack_ip]
	$if debug_stack ? {
		eprintln('        | ${@FN} ${v.cur_instruction} : stack[${v.stack_ip}] -> ${v.last_pop.debug().replace('\n',
			' ')}')
	}

	return v.last_pop
	// return v.stack[v.stack_ip]
}

pub fn (mut v VM) stack_top() bc.Value {
	if v.stack_ip <= 0 {
		eprintln('stack is empty returning nil')
		return bc.c_nil
	}
	return v.stack[v.stack_ip - 1]
}

pub fn (v &VM) stack_last_popped() bc.Value {
	return v.last_pop
	// if v.stack_ip < 0 {
	// 	eprintln('stack is empty returning nil')
	// 	return bc.c_nil
	// }
	// return v.stack[v.stack_ip]
}

pub fn (mut v VM) stack_peek(n u8) !bc.Value {
	value := v.stack[v.stack_ip - 1 - n] or {
		mut err_msg := 'VM failed peeking ${n}. Stack:\n'
		for i in 0 .. v.stack_ip {
			err_msg += '${i}: ${v.stack[i]}\n'
		}
		return error(err_msg.trim_space_right())
	}
	return value
}

pub fn (mut v VM) new_frame(closure bc.Closure, base_pointer int) !&Frame {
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
	v.free_addr_of_entries_at_or_above(v.frames_index)
	return v.frames[v.frames_index]
}

fn (mut v VM) error(msg string, error_config w.WErrorConfig) {
	v.errors << w.make_error(.vm, msg, error_config)
}

// read_ffi_sym returns a `FFISymbol` and ensures its library is loaded.
fn (mut v VM) read_ffi_sym(mut frame Frame) ?bc.FFISymbol {
	value := frame.read_constant()
	if value !is bc.FFISymbol {
		v.runtime_error('(${@FILE_LINE}) expected FFISymbol from constant, got ${value.type_name()} "${value.literal()}"')
		return none
	}
	ffi_sym := value as bc.FFISymbol
	v.ffi.ensure_access(ffi_sym) or {
		v.runtime_error('(${@FILE_LINE}) error ensuring access to FFI symbol "${ffi_sym.name}": ${err.msg()}')
		return none
	}
	return ffi_sym
}

pub fn (mut v VM) runtime_error(msg string) {
	if v.config.enable_backtrace {
		mut trace := '\nstack trace:\n'
		for i := v.frames_index - 1; i >= 0; i-- {
			frame := v.frames[i]
			if frame.closure.fun.name == '' || frame.closure.fun.name == w.c_program_fn_ident {
				if v.config.facts != unsafe { nil } {
					if input := v.config.facts.get_input(frame.cur_source) {
						if input.type == .file {
							trace += 'in file ${os.file_name(input.source)}:${frame.cur_line}\n'
							continue
						}
					}
				}
				trace += '[line ${frame.cur_line}] in script\n'
			} else {
				trace += '[line ${frame.cur_line}] in ${frame.closure.fun.name}()\n'
			}
		}
		v.error(msg + trace)
	} else {
		v.error(msg)
	}
}

pub fn (mut v VM) call(callee bc.Closure, arg_count int) ! {
	if arg_count != callee.fun.arity {
		return error('(${@FILE_LINE}) ${@FN} expected ${callee.fun.arity} arguments but got ${arg_count}')
	}
	$if debug_execution ? {
		v.disassemble(bc.Value(callee).debug(), callee.fun.chunk)
	}
	mut frame := v.new_frame(callee, v.stack_ip - arg_count)!
	// Default is pass-by-value (copy) except for references/pointers
	for i in 0 .. arg_count {
		si := frame.bp + i
		v.stack[si] = v.stack[si].deep_copy()
	}
	// Propagate context from caller to callee (clone fields for scoped semantics)
	// TODO: this allows for custom comptime fields, do we want this - and do we want it in the Frame even?
	if v.config.facts != unsafe { nil } && v.config.facts.code.has_context {
		caller_context := if v.frames_index > 0 {
			v.current_frame().context
		} else {
			bc.Struct{
				ident: w.c_builtin_context_ident
			}
		}
		frame.context = bc.Struct{
			ident:  caller_context.ident
			fields: caller_context.fields.clone()
		}
	}
	v.frame_push(frame)
}

pub fn (mut v VM) call_value(callee bc.Value, arg_count int) ! {
	if callee is bc.Closure {
		v.call(callee, arg_count)!

		frame := v.current_frame()
		v.stack_ip = frame.bp + callee.fun.num_locals
		v.execute()! // This is... uhm .. mind-fuckery...
		return
	}
	// Non-callable object type.
	return error('(${@FILE_LINE}) ${@FN} can only call closures got "${callee.debug()}"')
}

pub fn (mut v VM) run(closure bc.Closure) !Result {
	v.stack_push(closure)
	v.call(closure, closure.fun.arity)!
	return v.execute()!
}

pub fn (mut v VM) execute() !Result {
	mut frame := v.current_frame()

	$if time_vm_run ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${v.config.wtrace.indent('*')} vm ${@FN} closure "${frame.closure.fun.name}" took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	$if debug_execution ? && debug_frame ? {
		println('=== (FRAME) ${bc.Value(frame.closure).debug()} ===')
	}
	for frame.ip < frame.closure.fun.chunk.code.len {
		// frame.ip++ // NOTE: this is done in frame.read_X functions
		$if debug_execution ? && debug_stack ? {
			eprint('        |<')
			for i in 0 .. v.stack_ip {
				value := v.stack[i]
				eprint('[ ')
				eprint(value.literal().replace('\n', ' '))
				eprint(' ]')
			}
			eprintln('')
		}
		$if debug_execution ? && debug_frame ? {
			disassemble_instruction(frame.closure.fun.chunk, frame.ip)
		}

		instruction := bc.OpCode.from(frame.read_byte()) or {
			v.runtime_error('(${@FILE_LINE}) error converting OpCode from byte ${err.msg()}')
			return .runtime_error
		}
		$if debug_stack ? {
			v.cur_instruction = instruction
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
				f := v.stack_peek(arg_count)!
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${f.debug()}')
				}
				v.call_value(f, arg_count) or {
					v.runtime_error('(${@FILE_LINE}) error calling function: ${err.msg()}')
					return .runtime_error
				}
				frame = v.current_frame()
			}
			.return {
				// eprintln('${frame.closure.fun.name} returning')
				frame = v.frame_pop()
				// eprintln('@frame index: ${v.frames_index}')
				if frame.closure.fun.name == w.c_program_fn_ident
					&& v.config.leave_stack_on_last_return {
					// eprintln('NOTE: leaving last stack frame')
				} else {
					v.stack_ip = frame.bp - 1
					v.stack_push(bc.c_nil) // void functions (call_expr) leaves a NIL on the stack like every other expr
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack ip = ${frame.bp - 1}, stack << NIL')
					}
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
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack ip = ${frame.bp - 1}, stack << ${return_value.debug()}')
				}
				v.stack_push(return_value)
				break
			}
			.closure {
				func := frame.read_constant()
				num_free := frame.read_byte()
				if func !is bc.Fn {
					v.runtime_error('(${@FILE_LINE}) expected function constant, got ${func.type_name()} "${func.literal()}"')
					return .runtime_error
				}

				// NOTE: so, yeah - closures are not really fun, even in software implementations.
				// This solution stores the captured values in the VM, which means that captured Values (and their indicies etc.)
				// needs to be maintained if the Closure ever leave the VM, after it is shutdown. Right now I can not see a reason
				// why it should be at all possible to "export" a closure - maybe streaming of programs over network? For now we use the VM...
				closure_fn := if num_free == 0 {
					// No captured variables
					bc.Closure{
						fun: func as bc.Fn
					}
				} else {
					// Has captured variables
					if num_free > bc.c_closure_max_free {
						v.runtime_error('(${@FILE_LINE}) closure captures ${num_free} free variables, exceeds compile-time max ${bc.c_closure_max_free}. Bump `bc.c_closure_max_free`.')
						return .runtime_error
					}
					mut slot := bc.FreeSlot{}
					for i := 0; i < num_free; i++ {
						si := v.stack_ip - int(num_free) + i
						slot.values[i] = v.stack[si]
					}
					idx := i32(v.free_pool.len)
					v.free_pool << slot
					v.stack_ip = v.stack_ip - int(num_free)
					bc.Closure{
						fun:        func as bc.Fn
						free_index: idx
						free_count: num_free
					}
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${bc.Value(closure_fn).debug()}')
				}
				v.stack_push(closure_fn)
			}
			.call_ffi {
				ffi_fn := v.read_ffi_sym(mut frame) or { return .runtime_error }
				arg_count := frame.read_byte()
				mut args := []bc.Value{cap: i32(arg_count)}
				for _ in 0 .. arg_count {
					args.insert(0, v.stack_pop())
				}

				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${bc.Value(ffi_fn).debug()} (${args.map(it.debug())})')
				}

				ffi_value := v.ffi.call(ffi_fn, args, v.writeback_queue) or {
					v.runtime_error('(${@FILE_LINE}) error calling FFI function "${ffi_fn.name}": ${err.msg()}')
					return .runtime_error
				}
				v.stack_push(ffi_value)

				v.writeback_addr_of_entries()
			}
			.read_ffi_var {
				ffi_sym := v.read_ffi_sym(mut frame) or { return .runtime_error }
				read := v.ffi.read_var(ffi_sym) or {
					v.runtime_error('(${@FILE_LINE}) error reading FFI variable "${ffi_sym.name}": ${err.msg()}')
					return .runtime_error
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${bc.Value(ffi_sym).debug()} -> ${read.debug()}')
				}
				v.stack_push(read)
			}
			.write_ffi_var {
				ffi_sym := v.read_ffi_sym(mut frame) or { return .runtime_error }
				val_to_write := v.stack_pop()
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${bc.Value(ffi_sym).debug()} <- ${val_to_write.debug()}')
				}
				v.ffi.write_var(ffi_sym, val_to_write) or {
					v.runtime_error('(${@FILE_LINE}) error writing FFI variable "${ffi_sym.name}": ${err.msg()}')
					return .runtime_error
				}
			}
			.jump, .loop {
				address := frame.read_u32()
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} frame.ip = ${address:04}')
				}
				frame.ip = int(address)
			}
			.jump_if_false, .jump_if_true {
				index := int(frame.read_u32())
				a := v.stack_peek(0)!
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} frame.ip = ${index}')
				}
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
			// 	a := v.stack_peek(0)!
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
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)}')
				}
				v.runtime_error('(${@FILE_LINE}) unexpected .${instruction} instruction, `.${instruction}` should always be patched at compile time')
				return .runtime_error
			}
			.nil {
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << NIL')
				}
				v.stack_push(bc.c_nil)
			}
			.assert {
				value := v.stack_pop()
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${value.debug()} == true')
				}
				if value is bool {
					if !value {
						v.runtime_error('assert failed')
						return .runtime_error
					}
				} else {
					v.runtime_error('(${@FILE_LINE}) can not assert non-bool value ${value.type_name()} "${value.literal()}"')
					return .runtime_error
				}
			}
			.print {
				kind := ast.PrintKind.from(frame.read_byte()) or { ast.PrintKind.println }
				value := v.stack_pop()
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${value.debug()}')
				}
				if v.config.std.has(.out) {
					match kind {
						.println { println(value.string()) }
						.print { print(value.string()) }
						.eprintln { eprintln(value.string()) }
						.eprint { eprint(value.string()) }
					}
				}
			}
			.constant {
				value := frame.read_constant()
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()}')
				}
				v.stack_push(value)
			}
			.add, .subtract, .multiply, .divide {
				b := v.stack_pop()
				a := v.stack_pop()

				if (instruction == .add || instruction == .subtract)
					&& (a is bc.Pointer || b is bc.Pointer) {
					// Pointer arithmetic: Pointer +/- int
					result := if instruction == .add { a.add(b) } else { a.subtract(b) }
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${result.debug()} (${a.debug()} ${if instruction == .add {
							'+'
						} else {
							'-'
						}} ${b.debug()})')
					}
					v.stack_push(result)
				} else if instruction == .add && a.kind() == .string {
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${a.add(b).debug()} (${a.debug()} + ${b.debug()})')
					}
					v.stack_push(a.add(b))
				} else {
					if (a.kind() == .number || a.kind() == .string)
						&& (b.kind() == .number || b.kind() == .string) {
						if a.kind() != b.kind() {
							// TODO: move to CAT check step...
							v.runtime_error('(${@FILE_LINE}) operands must both be of the same type got "${a.literal()} + ${b.literal()}" (${a.type_name()} + ${b.type_name()})')
							return .runtime_error
						}
					} else {
						// TODO: move to CAT check step...
						// v.stack_dump()
						v.runtime_error('(${@FILE_LINE}) operands must be either number or strings got "${a.literal()} + ${b.literal()}" (${a.type_name()} + ${b.type_name()})')
						return .runtime_error
					}
					match instruction {
						.add {
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${a.add(b).debug()} (${a.debug()} + ${b.debug()})')
							}
							v.stack_push(a.add(b))
						}
						.subtract {
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${a.subtract(b).debug()} (${a.debug()} - ${b.debug()})')
							}
							v.stack_push(a.subtract(b))
						}
						.multiply {
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${a.multiply(b).debug()} (${a.debug()} * ${b.debug()})')
							}
							v.stack_push(a.multiply(b))
						}
						.divide {
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${a.divide(b).debug()} (${a.debug()} / ${b.debug()})')
							}
							v.stack_push(a.divide(b))
						}
						else {
							panic('encountering .${instruction} should never happen at this point')
						}
					}
				}
			}
			.bit_and, .bit_or, .bit_xor, .shl, .shr, .ushr, .mod {
				b := v.stack_pop()
				a := v.stack_pop()
				if a.kind() != .number || b.kind() != .number {
					v.runtime_error('(${@FILE_LINE}) operands must both be numbers for bitwise/shift/mod operation')
					return .runtime_error
				}
				match instruction {
					.bit_and { v.stack_push(a.bit_and(b)) }
					.bit_or { v.stack_push(a.bit_or(b)) }
					.bit_xor { v.stack_push(a.bit_xor(b)) }
					.shl { v.stack_push(a.shl(b)) }
					.shr { v.stack_push(a.shr(b)) }
					.ushr { v.stack_push(a.ushr(b)) }
					.mod { v.stack_push(a.remainder(b)) }
					else { panic('unexpected instruction "${instruction}"') }
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${(v.stack_peek(0) or {
						bc.c_nil
					}).debug()} (${a.debug()} .${instruction} ${b.debug()})')
				}
			}
			.bit_not {
				a := v.stack_pop()
				if a.kind() != .number {
					v.runtime_error('(${@FILE_LINE}) operand must be a number for bitwise NOT')
					return .runtime_error
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${a.bit_not().debug()} (~${a.debug()})')
				}
				v.stack_push(a.bit_not())
			}
			.not {
				a := v.stack_pop()
				if a.kind() != .bool {
					v.runtime_error('(${@FILE_LINE}) expected bool operand, got "${a.literal()}" (${a.type_name()})')
					return .runtime_error
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${a.not().debug()} (!${a.debug()})')
				}
				v.stack_push(a.not())
			}
			.negate {
				if v.stack_peek(0)!.kind() != .number {
					v.runtime_error('(${@FILE_LINE}) operand must be a number got "!${v.stack_peek(0)!.literal()}"') // location is really the instruction *before* this...
					return .runtime_error
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${v.stack_peek(0)!.negate().debug()}')
				}
				v.stack_push(v.stack_pop().negate())
			}
			.true {
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << true')
				}
				v.stack_push(true)
			}
			.false {
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << false')
				}
				v.stack_push(false)
			}
			.eq {
				b := v.stack_pop()
				a := v.stack_pop()
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${a.eq(b).debug()} (${a.debug()} == ${b.debug()})')
				}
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
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${a.lt(b).debug()} (${a.debug()} < ${b.debug()})')
					}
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
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${a.gt(b).debug()} (${a.debug()} > ${b.debug()})')
					}
					v.stack_push(a.gt(b))
				}
			}
			.pop {
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack -> ${v.stack_peek(0)!.debug()}')
				}
				v.stack_pop()
			}
			.get_global {
				index := int(frame.read_byte())
				value := v.globals[index] or {
					v.runtime_error('(${@FILE_LINE}) .${instruction} undefined global at index "${index}"')
					return .runtime_error
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()}')
				}
				v.stack_push(value)
			}
			.set_global {
				index := int(frame.read_byte())
				// TODO: CAT check step
				// if already_defined := v.globals[ident] {
				// 	v.runtime_error('(${@FILE_LINE}) ${instruction} redefinition of variable "${ident}" = "${already_defined.literal()}"')
				// 	return .runtime_error
				// }
				value := v.stack_pop().deep_copy()
				v.globals[index] = value
				$if debug_execution ? {
					eprint('${v.instruction_header(frame, instruction)}')
					for i in 0 .. index + 1 {
						eprint('[ ${i}: ')
						eprint(v.globals[i].debug())
						eprint(' ]')
					}
					eprintln('')
				}
			}
			.get_local {
				slot := frame.read_byte()
				stack_index := frame.bp + int(slot)
				local := v.stack[stack_index]
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${local.debug()} <- stack[${frame.bp}+${slot}=${stack_index}]')
				}
				if stack_index >= v.stack_ip {
					eprintln('WARNING .${instruction} invalid stack access ${stack_index} >= ${v.stack_ip}')
				}
				assert stack_index < v.stack_ip, '.${instruction} invalid stack access ${stack_index} < ${v.stack_ip}'
				v.stack_push(local)
			}
			.set_local {
				slot := frame.read_byte()
				local := v.stack_pop().deep_copy()
				stack_index := frame.bp + int(slot)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack[${frame.bp}+${slot}=${stack_index}] = ${local.debug()}')
				}
				if stack_index > v.stack_ip {
					eprintln('WARNING .${instruction} invalid stack access ${stack_index} > ${v.stack_ip}')
				}
				assert stack_index <= v.stack_ip, '.${instruction} invalid stack access ${stack_index} <= ${v.stack_ip}'
				v.stack[stack_index] = local
			}
			.addr_of {
				scope_byte := frame.read_byte()
				scope := Scope.from(scope_byte) or {
					v.runtime_error('(${@FILE_LINE}) addr_of: invalid scope byte ${scope_byte}')
					return .runtime_error
				}
				slot := frame.read_byte()
				size := bc.c_sizeof_value
				heap_slot := unsafe { vcalloc(size) }
				match scope {
					.local {
						stack_index := frame.bp + int(slot)
						current := v.stack[stack_index]
						unsafe { vmemcpy(heap_slot, &current, size) }
						v.writeback_queue << AddrOfEntry{
							ptr:         heap_slot
							stack_index: stack_index
							raw_pointer: current is bc.Pointer || current is bc.Nil
							frame_index: v.frames_index - 1
						}
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} &local[${slot}] stack[${stack_index}] -> heap:${u64(heap_slot):016x}')
						}
					}
					.global {
						current := v.globals[int(slot)] or { bc.c_nil }
						unsafe { vmemcpy(heap_slot, &current, size) }
						v.writeback_queue << AddrOfEntry{
							ptr:         heap_slot
							raw_pointer: current is bc.Pointer || current is bc.Nil
							frame_index: v.frames_index - 1
						}
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} &global[${slot}] -> heap:${u64(heap_slot):016x}')
						}
					}
					else {
						v.runtime_error('(${@FILE_LINE}) addr_of unsupported scope ${scope}')
						return .runtime_error
					}
				}
				$if vm_trace_heap ? {
					eprintln('${v.instruction_header(frame, instruction)} heap alloc ${u64(heap_slot):016x} (${size} bytes)')
				}
				v.stack_push(bc.Pointer.make(u64(heap_slot)))
			}
			.deref {
				ptr := v.stack_pop()
				if ptr is bc.Pointer {
					if ptr.addr == 0 {
						v.runtime_error('(${@FILE_LINE}) can not dereference a null pointer')
						return .runtime_error
					}
					value := if ptr.type in w.c_typed_primitives {
						read_primitive_from_c_buf(voidptr(ptr.addr), ptr.type)
					} else {
						mut blob := bc.Value(bc.c_nil)
						unsafe { vmemcpy(&blob, voidptr(ptr.addr), bc.c_sizeof_value) }
						blob
					}
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} deref ptr:${ptr.addr:016x} -> ${value.debug()}')
					}
					v.stack_push(value)
				} else {
					v.runtime_error('(${@FILE_LINE}) dereferencing expected a pointer on the stack, got ${ptr.debug()}')
					return .runtime_error
				}
			}
			.write_deref {
				value := v.stack_pop().deep_copy()
				ptr := v.stack_pop()
				if ptr is bc.Pointer {
					if ptr.addr == 0 {
						v.runtime_error('(${@FILE_LINE}) can not write to a null pointer')
						return .runtime_error
					}
					if ptr.type in w.c_typed_primitives {
						write_primitive_to_c_buf(voidptr(ptr.addr), ptr.type, value)
					} else {
						write_pointer(ptr, value)
					}
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} write_deref ptr:${ptr.addr:016x} = ${value.debug()}')
					}
				} else {
					v.runtime_error('(${@FILE_LINE}) write_deref expected a pointer on the stack, got ${ptr.debug()}')
					return .runtime_error
				}
			}
			.get_free {
				free_index := frame.read_byte()
				cl := frame.closure
				if free_index >= cl.free_count || cl.free_index < 0 {
					panic('could not get free value at index ${free_index} (count: ${cl.free_count})')
				}
				val := v.free_pool[cl.free_index].values[free_index]
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${val}')
				}
				v.stack_push(val)
			}
			.current_closure {
				current_closure := v.current_frame().closure
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${bc.Value(current_closure).debug()})')
				}
				v.stack_push(current_closure)
			}
			.get_context {
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << context')
				}
				v.stack_push(frame.context)
			}
			.set_context {
				ctx_value := v.stack_pop()
				if ctx_value is bc.Struct {
					frame.context = ctx_value
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} context = ${bc.Value(ctx_value).debug()}')
					}
				} else {
					v.runtime_error('(${@FILE_LINE}) set_context expected Struct, got ${ctx_value.type_name()}')
					return .runtime_error
				}
			}
			.context_push {
				// Save current context (clone to preserve it), continue with current as active
				frame.context_stack << bc.Struct{
					ident:  frame.context.ident
					fields: frame.context.fields.clone()
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} saved context (depth: ${frame.context_stack.len})')
				}
			}
			.context_pop {
				frame.context = frame.context_stack.pop()
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} restored context (depth: ${frame.context_stack.len})')
				}
			}
			.context_init_end {
				// No-op marker; only used by `asserts.context_init_offset` to find init end.
			}
			.member_get {
				member_val := v.stack_pop()
				left := v.stack_pop()
				if left is bc.Pointer && member_val is int {
					// Pointer index read: ptr[i] -> read u8 at ptr + i
					if left.addr == 0 {
						v.runtime_error('(${@FILE_LINE}) ${instruction} index on null pointer')
						return .runtime_error
					}
					addr := left.addr + u64(member_val as int)
					byte_val := unsafe { *(&u8(voidptr(addr))) }
					v.stack_push(u8(byte_val))
				} else if left is bc.FixedArray {
					member := member_val.wstring_to_vstring()
					if member != w.c_array_len_field {
						v.runtime_error('(${@FILE_LINE}) ${instruction} fixed-size array has no field "${member}"')
						return .runtime_error
					}
					v.stack_push(int(left.elements.len))
				} else {
					member := member_val.wstring_to_vstring()
					if left is bc.Struct {
						value := left.get_field(member) or {
							v.runtime_error('(${@FILE_LINE}) ${instruction} failed getting field value from struct: ${err.msg()}')
							return .runtime_error
						}
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()} (${left.ident}.${member})')
						}
						v.stack_push(value)
					} else if left is bc.Union {
						// Behave like a C union
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} stack << ${left.value.debug()} (${left.ident}.${member})')
						}
						v.stack_push(left.value)
					} else if left is bc.Pointer {
						heap_val := dereference_pointer(left as bc.Pointer)
						if heap_val is bc.Struct {
							value := heap_val.get_field(member) or {
								v.runtime_error('(${@FILE_LINE}) ${instruction} failed getting field from heap struct: ${err.msg()}')
								return .runtime_error
							}
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()} (*ptr.${heap_val.ident}.${member})')
							}
							v.stack_push(value)
						} else if heap_val is bc.Union {
							// Behave like a C union
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${heap_val.value.debug()} (*ptr.${heap_val.ident}.${member})')
							}
							v.stack_push(heap_val.value)
						} else {
							v.runtime_error('(${@FILE_LINE}) ${instruction} failed: pointer dereference expected struct or union, got `${heap_val.kind()}`')
							return .runtime_error
						}
					} else {
						v.runtime_error('(${@FILE_LINE}) ${instruction} failed: operator not supported for type `${left.kind()}` (${left.type_name()})')
						return .runtime_error
					}
				}
			}
			.member_set {
				value := v.stack_pop().deep_copy()
				member_val := v.stack_pop()
				mut left := v.stack_pop()
				if mut left is bc.FixedArray && member_val is int {
					idx := member_val as int
					if idx < 0 || idx >= left.elements.len {
						v.runtime_error('(${@FILE_LINE}) ${instruction} fixed-size array index ${idx} out of range 0..${left.elements.len}')
						return .runtime_error
					}
					left.elements[idx] = value
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} fa[${idx}] = ${value.debug()}')
					}
				} else if left is bc.Pointer && member_val is int {
					ptr := left as bc.Pointer
					if ptr.addr == 0 {
						v.runtime_error('(${@FILE_LINE}) ${instruction} index_set on null pointer')
						return .runtime_error
					}
					mut heap_val := dereference_pointer(ptr)
					if mut heap_val is bc.FixedArray {
						idx := member_val as int
						if idx < 0 || idx >= heap_val.elements.len {
							v.runtime_error('(${@FILE_LINE}) ${instruction} fixed-size array index ${idx} out of range 0..${heap_val.elements.len}')
							return .runtime_error
						}
						heap_val.elements[idx] = value
						write_pointer(ptr, bc.Value(heap_val))
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} (*${ptr.addr:016x}.[${idx}]) = ${value.debug()}')
						}
					} else {
						addr := ptr.addr + u64(member_val as int)
						byte_val := match value {
							u8 { u8(value) }
							int { u8(value) }
							else { panic('(${@FILE_LINE}) pointer index write: expected u8 or int value, got ${value.type_name()}') }
						}
						unsafe {
							*(&u8(voidptr(addr))) = byte_val
						}
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} ptr[${member_val}] = ${byte_val}')
						}
					}
				} else {
					member := member_val.wstring_to_vstring()
					if mut left is bc.Struct {
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} ${left.ident}.${member} = ${value.debug()}')
						}
						left.set_field(member, value)
					} else if mut left is bc.Union {
						// C union semantics: any field write sets the single value
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} ${left.ident}.${member} = ${value.debug()}')
						}
						left.value = value
					} else if left is bc.Pointer {
						ptr := left as bc.Pointer
						mut heap_val := dereference_pointer(ptr)
						if mut heap_val is bc.Struct {
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} *ptr.${heap_val.ident}.${member} = ${value.debug()}')
							}
							heap_val.set_field(member, value)
							write_pointer(ptr, bc.Value(heap_val))
						} else if mut heap_val is bc.Union {
							// Behave like a C union
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} *ptr.${heap_val.ident}.${member} = ${value.debug()}')
							}
							heap_val.value = value
							write_pointer(ptr, bc.Value(heap_val))
						} else {
							v.runtime_error('(${@FILE_LINE}) ${instruction} failed: pointer dereference expected struct or union, got `${heap_val.kind()}`')
							return .runtime_error
						}
					} else {
						v.runtime_error('(${@FILE_LINE}) ${instruction} failed: operator not supported for type `${left.kind()}` (${left.type_name()})')
						return .runtime_error
					}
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
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${bc.Value(st).debug()}')
				}
				v.stack_push(st)
			}
			.union {
				_ := int(frame.read_byte()) // consume operand
				value := v.stack_pop()
				ident := v.stack_pop().wstring_to_vstring()
				u := bc.Union{
					ident: ident
					value: value
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${bc.Value(u).debug()}')
				}
				v.stack_push(u)
			}
			.map {
				len := int(frame.read_byte()) * 2 // * 2, because 1 for key, 1 value
				hash_map := v.build_map(v.stack_ip - len, v.stack_ip)
				v.stack_ip = v.stack_ip - len
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${bc.Value(hash_map).debug()}')
				}
				v.stack_push(hash_map)
			}
			.debug {
				kind := frame.read_byte()
				value := frame.read_short()
				match kind {
					0 { frame.cur_line = int(value) }
					1 { frame.cur_col = int(value) }
					2 { frame.cur_source = w.InputId(value) }
					else {}
				}
			}
			.cast {
				target_byte := frame.read_byte()
				target := unsafe { w.Type(target_byte) }
				raw := v.stack_pop()
				if raw is bc.Pointer {
					retagged := bc.Pointer.make(raw.addr, type: target)
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${bc.Value(retagged).debug()} (&${target} retag from &${raw.type})')
					}
					v.stack_push(retagged)
					continue
				}
				val := if raw is bc.Enum { bc.Value(raw.value) } else { raw }
				if !val.is_numeric() && val !is rune {
					v.runtime_error('(${@FILE_LINE}) cast operand must be numeric, got "${val.type_name()}"')
					return .runtime_error
				}
				casted := val.cast_to(target)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${casted.debug()} (${target} from ${val.debug()})')
				}
				v.stack_push(casted)
			}
			.fixed_array {
				kind := bc.FixedArrayInitKind.from(frame.read_byte()) or {
					panic('(${@FILE_LINE}) .fixed_array unknown kind operand: ${err.msg()}')
				}
				len := int(frame.read_short())
				mut elements := []bc.Value{cap: len}
				match kind {
					.values {
						for i in 0 .. len {
							elements << v.stack[v.stack_ip - len + i]
						}
						v.stack_ip -= len
					}
					.fill {
						fill := v.stack_pop()
						for _ in 0 .. len {
							elements << fill
						}
					}
				}
				fa := bc.FixedArray{
					elements: elements
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${bc.Value(fa).debug()}')
				}
				v.stack_push(fa)
			}
		}
		$if debug_execution ? && debug_stack ? {
			eprint('        |>')
			// eprintln('${v.instruction_header(frame, instruction)}')
			for i in 0 .. v.stack_ip {
				value := v.stack[i]
				eprint('[ ')
				eprint(value.literal().replace('\n', ' '))
				eprint(' ]')
			}
			eprintln('\n        |')
		}
	}
	v.free_addr_of_entries()
	return .unknown
}

pub fn (mut v VM) execute_index_expr(left bc.Value, index bc.Value) ! {
	match left {
		bc.FixedArray {
			if index !is int {
				return error('fixed-size array index must be an integer')
			}
			idx := index as int
			if idx < 0 || idx >= left.elements.len {
				return error('fixed-size array index ${idx} out of range 0..${left.elements.len}')
			}
			v.stack_push(left.elements[idx])
			return
		}
		bc.Struct {
			if left.is_builtin_complex_type(.array) {
				if index is int {
					data_val := left.fields['data'] or {
						return error('array struct missing "data" field')
					}
					if data_val is bc.Pointer {
						if data_val.addr == 0 {
							return error('array index on null data pointer')
						}
						elem_size_val := left.fields['elem_size'] or {
							return error('array struct missing "elem_size" field')
						}
						arr_len_val := left.fields['len'] or {
							return error('array struct missing "len" field')
						}
						if elem_size_val is int && arr_len_val is int {
							idx := index
							if idx < 0 || idx >= arr_len_val {
								return error('array index ${idx} out of range 0..${arr_len_val}')
							}
							result_ptr := data_val.addr + u64(idx) * u64(elem_size_val)
							mut value := bc.Value(bc.c_nil)
							unsafe { vmemcpy(&value, voidptr(result_ptr), bc.c_sizeof_value) }
							v.stack_push(value)
							return
						}
						return error('array "elem_size" or "len" field is not an integer')
					}
					return error('array "data" field is not a pointer')
				}
				return error('array index must be an integer')
			} else {
				return error('index operator not supported for `struct` type')
			}
		}
		bc.Map {
			v.execute_hash_index(left, index)!
			return
		}
		bc.Pointer {
			if left.addr == 0 {
				return error('index on null pointer')
			}
			if index is int {
				heap_val := dereference_pointer(left)
				if heap_val is bc.FixedArray {
					idx := index as int
					if idx < 0 || idx >= heap_val.elements.len {
						return error('fixed-size array index ${idx} out of range 0..${heap_val.elements.len}')
					}
					v.stack_push(heap_val.elements[idx])
					return
				}
				addr := left.addr + u64(index)
				value := unsafe { *(&u8(voidptr(addr))) }
				v.stack_push(u8(value))
				return
			}
			return error('pointer index must be an integer')
		}
		else {}
	}
	return error('index operator not supported for type `${left.kind()}`')
}

fn (mut v VM) execute_hash_index(hash_map bc.Map, index bc.Value) ! {
	value := hash_map.get(index) or {
		return error('getting value from hash map failed: ${err.msg()}')
	}
	v.stack_push(value)
}

pub fn (v &VM) build_struct(index_start int, index_to int) bc.Struct {
	len := index_to - index_start - 1
	index_from := index_start + 1
	mut kv_pairs := []bc.Value{len: len, init: bc.Value(bc.c_nil)}
	for i := index_from; i < index_to; i++ {
		kv_pairs[i - index_from] = v.stack[i]
	}
	assert kv_pairs.len % 2 == 0
	ident_val := v.stack[index_start].wstring_to_vstring()
	return bc.Struct.create(ident_val, ...kv_pairs)
}

pub fn (v &VM) build_map(index_from int, index_to int) bc.Map {
	mut kv_pairs := []bc.Value{len: index_to - index_from, init: bc.Value(bc.c_nil)}
	for i := index_from; i < index_to; i++ {
		kv_pairs[i - index_from] = v.stack[i]
	}
	assert kv_pairs.len % 2 == 0
	return bc.Map.create(...kv_pairs)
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

pub fn (v &VM) disassemble(name string, chunk bc.Chunk) {
	eprintln('== ${name} ==')
	mut offset := 0
	for offset < chunk.code.len {
		offset = disassemble_instruction(chunk, offset)
	}
	$if !debug_execution ? {
		eprintln('(pass `-d debug_execution` for full execution traces)')
	}
}

pub fn disassemble_instruction(chunk &bc.Chunk, offset int) int {
	code := chunk.code[offset]
	instruction := bc.OpCode.from(code) or { panic('unknown bc.OpCode ${code}: ${err}') }

	line_info := '   |'

	instruction_size := bc.Chunk.instruction_size(instruction)
	match instruction {
		.loop {
			m1 := u32(chunk.code[offset + 1])
			m2 := u32(chunk.code[offset + 2])
			m3 := u32(chunk.code[offset + 3])
			m4 := u32(chunk.code[offset + 4])
			address := (m1 << 24) | (m2 << 16) | (m3 << 8) | m4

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
			b0 := u32(chunk.code[offset + 1])
			b1 := u32(chunk.code[offset + 2])
			b2 := u32(chunk.code[offset + 3])
			b3 := u32(chunk.code[offset + 4])
			constant_index := int((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)
			constant_value := chunk.constants[constant_index] or {
				panic('ERROR ${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} no constant at index ${constant_index}')
			}
			constant := constant_value.literal()
			free_variable_index := chunk.code[offset + 5]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} -> "${constant}" [${free_variable_index}]')
		}
		.call_ffi {
			b0 := u32(chunk.code[offset + 1])
			b1 := u32(chunk.code[offset + 2])
			b2 := u32(chunk.code[offset + 3])
			b3 := u32(chunk.code[offset + 4])
			constant_index := int((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)
			constant_value := chunk.constants[constant_index] or {
				panic('ERROR ${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} no constant at index ${constant_index}')
			}
			constant := constant_value.literal()
			arg_count := chunk.code[offset + 5]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} -> "${constant}" (${arg_count})')
		}
		.read_ffi_var, .write_ffi_var {
			b0 := u32(chunk.code[offset + 1])
			b1 := u32(chunk.code[offset + 2])
			b2 := u32(chunk.code[offset + 3])
			b3 := u32(chunk.code[offset + 4])
			constant_index := int((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)
			constant_value := chunk.constants[constant_index] or {
				panic('ERROR ${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} no constant at index ${constant_index}')
			}
			constant := constant_value.literal()
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} -> "${constant}"')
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
			m1 := u32(chunk.code[offset + 1])
			m2 := u32(chunk.code[offset + 2])
			m3 := u32(chunk.code[offset + 3])
			m4 := u32(chunk.code[offset + 4])
			address := (m1 << 24) | (m2 << 16) | (m3 << 8) | m4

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
		.addr_of {
			scope := Scope.from(chunk.code[offset + 1]) or {
				panic('(${@FILE_LINE}) ${@FN}: invalid scope byte ${chunk.code[offset + 1]}')
			}
			slot := chunk.code[offset + 2]
			scope_str := match scope {
				.local { 'local' }
				.global { 'global' }
				else { panic('(${@FILE_LINE}) ${@FN}: unsupported scope ${scope}') }
			}
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${u8(scope)}:${slot} &${scope_str}[${slot}]')
		}
		.get_free {
			index := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${index}')
		}
		.struct {
			fields := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} -> struct{ fields: ${fields} }')
		}
		.union {
			_ := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} -> union{}')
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
			b0 := u32(chunk.code[offset + 1])
			b1 := u32(chunk.code[offset + 2])
			b2 := u32(chunk.code[offset + 3])
			b3 := u32(chunk.code[offset + 4])
			constant_index := int((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)
			constant_value := chunk.constants[constant_index] or {
				panic('ERROR ${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} no constant at index ${constant_index}')
			}
			constant := constant_value.literal()
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${constant_index} -> "${constant}"')
		}
		.member_get, .member_set, .get_context, .set_context, .context_push, .context_pop,
		.context_init_end, .deref, .write_deref {
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}')
		}
		.get_global, .set_global {
			index := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:globals[${index}]')
			// return offset + 1 + 1
		}
		.debug {
			kind := chunk.code[offset + 1]
			value := u16((u16(chunk.code[offset + 2]) << 8) | chunk.code[offset + 3])
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} kind:${kind} value:${value}')
		}
		.print {
			kind := ast.PrintKind.from(chunk.code[offset + 1]) or { ast.PrintKind.println }
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} kind:${kind}')
		}
		.cast {
			target := unsafe { w.Type(chunk.code[offset + 1]) }
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} -> ${target}')
		}
		.fixed_array {
			kind := bc.FixedArrayInitKind.from(chunk.code[offset + 1]) or {
				panic('(${@FILE_LINE}) .fixed_array unknown kind operand: ${err.msg()}')
			}
			len := u16(u16(chunk.code[offset + 2]) << 8) | chunk.code[offset + 3]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} kind:${kind} len:${len}')
		}
		.nil, .assert, .eq, .gt, .lt, .add, .subtract, .multiply, .divide, .bit_and, .bit_or,
		.bit_xor, .bit_not, .shl, .shr, .ushr, .mod, .not, .negate, .true, .false, .pop, .index,
		.current_closure {
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}')
			// return offset + 1
		}
	}
	return offset + instruction_size
}

fn (v &VM) instruction_header(frame Frame, instruction bc.OpCode) string {
	iss := bc.Chunk.instruction_size(instruction)
	comp_or_run_time := match v.config.wtrace.stage {
		.run_time { 'RT' }
		.compile_time { 'CT' }
	}
	indent := ' '.repeat(v.config.wtrace.level)
	return '${indent}${frame.ip - iss:04} ${comp_or_run_time} | ${iss} (${int(instruction):02}).${instruction}'
}
