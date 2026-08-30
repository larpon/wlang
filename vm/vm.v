// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import os
import w
import w.ast
import w.facts as _ { Facts }
import w.bytecode as bc

$if time_vm ? || time_vm_run ? || time_all ? {
	import time
}

const c_frames_max = $d('frames_max', 64)

const c_stack_max = $d('stack_max', 1024) // BUG: V dies on values ~ above 2048 in `-prod` compiles :(((

const c_native_writable_value_types = [bc.ValueType.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16,
	.u32, .u64, .usize, .f32, .f64, .bool, .rune]!

@[params]
pub type FFIUserLibResolver = fn (lib_key string) !string

pub struct Config {
pub:
	wtrace                     w.Trace
	std                        w.Std = ~w.Std.zero()
	leave_stack_on_last_return bool // TODO: jesus.. naming is hard
	enable_backtrace           bool
	facts                      &Facts             = unsafe { nil }
	memory                     &Memory            = unsafe { nil } // NOTE: VM allocates one if nil...
	ffi_user_lib_resolver      FFIUserLibResolver = unsafe { nil } // Resolve a dynamic library through this, if all else fails
}

@[noinit]
pub struct VM {
pub mut:
	config       Config
	memory_ptr   &Memory    = unsafe { nil } // for `v.memory()`
	globals      []bc.Value = []bc.Value{len: 65536, cap: 65536, init: bc.c_nil_value}
	globals_high int

	stack    [$d('stack_max', 2048)]bc.Value
	stack_ip int // always point to *next free* element

	frames       [$d('frames_max', 64)]&Frame
	frames_index int
	errors       []w.WError

	last_pop bc.Value

	opt_res_active bool // `true` if most recent option/result call returned `none`/`error(...)`

	cur_instruction bc.OpCode

	ffi              FFI
	writeback_queue  []AddrOfEntry
	writeback_cursor int

	addr_of_globals map[int]AddrCell // See also `Frame.addr_of_locals`

	// Reused arg list to avoid `[]bc.Value{cap: arg_count}` every call...
	ffi_args       [16]bc.Value
	ffi_args_slice []bc.Value = []bc.Value{cap: 16}

	// captured variable "slots" for closures. See `free_*` related fields on `bytecode.Closure`
	free_pool []bc.FreeSlot = []bc.FreeSlot{cap: 64}
}

struct AddrOfEntry {
	ptr          voidptr // backing buffer (native primitive bytes), owned by `VM.memory_ptr`
	stack_index  int = -1 // v.stack index to write back to (-1 = no writeback)
	raw_pointer  bool   // `true` if original value was a Pointer/Nil
	native_wtype w.Type // primitive kind when `ptr` holds a native (C-ABI) primitive
	frame_index  int    // VM frame depth at allocation time
}

fn (e AddrOfEntry) is_native() bool {
	return e.native_wtype != .unknown
}

// dereference_pointer reads a bc.Value from the address held by a bc.Pointer.
fn dereference_pointer(ptr bc.Pointer) bc.Value {
	if ptr.type in w.c_typed_primitives {
		return bc.read_native_primitive(voidptr(ptr.addr), ptr.type)
	}
	mut val := bc.c_nil_value
	unsafe { vmemcpy(&val, voidptr(ptr.addr), bc.c_sizeof_value) }
	return val
}

// write_pointer writes a bc.Value to the address held by a bc.Pointer.
fn write_pointer(ptr bc.Pointer, val bc.Value) {
	if ptr.type in w.c_typed_primitives {
		write_primitive_to_c_buf(voidptr(ptr.addr), ptr.type, val)
		return
	}
	unsafe { vmemcpy(voidptr(ptr.addr), &val, bc.c_sizeof_value) }
}

fn (mut v VM) store_addr_of(value bc.Value, static_wtype w.Type, stack_index int) bc.Pointer {
	// NOTE: Native layout should alwaus be the compilers STATIC type, never the runtime `ValueType`
	if static_wtype in w.c_native_scalar_primitives {
		psize := primitive_c_size(static_wtype) or { bc.c_sizeof_value }
		block := v.memory().alloc(psize, c_bytes_kind)
		write_primitive_to_c_buf(block, static_wtype, value)
		v.writeback_queue << AddrOfEntry{
			ptr:          block
			stack_index:  stack_index
			native_wtype: static_wtype
			frame_index:  v.frames_index - 1
		}
		return bc.Pointer.make(u64(block), type: static_wtype)
	}
	block := v.memory().alloc(bc.c_sizeof_value, c_addr_of_kind)
	unsafe { vmemcpy(block, &value, bc.c_sizeof_value) }
	v.writeback_queue << AddrOfEntry{
		ptr:         block
		stack_index: stack_index
		raw_pointer: value.type == .pointer || value.type == .nil
		frame_index: v.frames_index - 1
	}
	return bc.Pointer.make(u64(block))
}

fn (mut v VM) make_thread_value(thread_ident string, result bc.Value) bc.Value {
	// NOTE: W's VM support the `spwan`/`thread` syntax but executes synchronously
	mut fields := [
		bc.StructField{
			name:  w.c_async_thread_handle_field
			value: v.memory().make_value(usize(0))
		},
	]
	if thread_ident != w.c_async_void_thread_ident {
		cell := v.memory().alloc(bc.c_sizeof_value, c_addr_of_kind)
		unsafe { vmemcpy(cell, &result, bc.c_sizeof_value) }
		fields << bc.StructField{
			name:  w.c_async_thread_result_field
			value: v.memory().make_value(bc.Pointer.make(u64(cell)))
		}
	}
	return v.memory().make_value(bc.Struct{
		ident:  thread_ident
		fields: fields
	})
}

fn (mut v VM) writeback_addr_of_entries() {
	if v.writeback_cursor >= v.writeback_queue.len {
		return
	}
	for i := v.writeback_cursor; i < v.writeback_queue.len; i++ {
		v.writeback_addr_of_entry(v.writeback_queue[i])
	}
	v.writeback_cursor = v.writeback_queue.len
}

fn (mut v VM) writeback_addr_of_entry(entry AddrOfEntry) {
	if entry.stack_index < 0 {
		return
	}
	if entry.is_native() {
		v.stack[entry.stack_index] = read_primitive_from_c_buf(v.memory(), entry.ptr,
			entry.native_wtype)
	} else if entry.raw_pointer {
		updated := bc.Pointer.make(unsafe { *(&u64(entry.ptr)) })
		v.stack[entry.stack_index] = v.memory().make_value(updated)
	} else {
		v.stack[entry.stack_index] = dereference_pointer(bc.Pointer.make(u64(entry.ptr)))
	}
}

fn (mut v VM) propagate_deref_write(addr u64) {
	for i := 0; i < v.writeback_queue.len; i++ {
		if u64(v.writeback_queue[i].ptr) == addr {
			v.writeback_addr_of_entry(v.writeback_queue[i])
			return
		}
	}
}

fn (mut v VM) free_addr_of_entries() {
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
	memory_ptr := if config.memory != unsafe { nil } {
		config.memory
	} else {
		&Memory{}
	}
	return VM{
		config:     config
		memory_ptr: memory_ptr
		ffi:        FFI{
			user_lib_resolver: config.ffi_user_lib_resolver
		}
	}
}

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
	v.last_pop = bc.c_nil_value
}

@[params]
pub struct ShutdownConfig {
pub:
	facts &Facts = unsafe { nil }
}

pub fn (mut v VM) shutdown(config ShutdownConfig) {
	v.free_addr_of_entries()
	v.init()
	v.memory_ptr.shutdown()
	unsafe {
		free(v.memory_ptr)
		v.globals.free()
		v.writeback_queue.free()
		v.addr_of_globals.free()
		v.free_pool.free()
		if config.facts != nil {
			mut f := config.facts
			f.free()
		}
	}
}

pub fn (mut v VM) gc_pass() {
	mut m := v.memory_ptr
	m.gc_begin()
	for i := 0; i < v.globals_high; i++ {
		m.gc_mark(v.globals[i])
	}
	for i := 0; i < v.stack_ip; i++ {
		m.gc_mark(v.stack[i])
	}
	m.gc_mark(v.last_pop)
	for i := 0; i < v.frames_index; i++ {
		frame := v.frames[i]
		m.gc_mark(frame.context)
		for cv in frame.context_stack {
			m.gc_mark(cv)
		}
		for cv in frame.closure.fun.chunk.constants {
			m.gc_mark(cv)
		}
	}
	for slot in v.free_pool {
		for j := 0; j < slot.values.len; j++ {
			m.gc_mark(slot.values[j])
		}
	}
	for entry in v.writeback_queue {
		addr := u64(entry.ptr)
		if addr !in m.blocks {
			continue
		}
		if entry.is_native() {
			m.marked[addr] = true
			continue
		}
		m.marked[addr] = true
		inner := unsafe { *(&bc.Value(entry.ptr)) }
		m.gc_mark(inner)
	}
	m.gc_end()
}

@[inline]
pub fn (v &VM) memory() &Memory {
	return v.memory_ptr
}

fn (mut v VM) track_alloc_op(frame &Frame, result bc.Value) {
	mut m := v.memory_ptr
	bp := frame.bp
	mut owner := u64(0)
	$if gcboehm ? {
		owner = allocator_owner(v.stack[bp])
	}
	match frame.closure.fun.mem_op {
		.alloc {
			m.track_buffer(value_addr(result), value_addr(v.stack[bp + 1]), owner)
		}
		.resize {
			out := value_addr(result)
			if out != 0 {
				m.untrack_buffer(value_addr(v.stack[bp + 1]), owner)
				m.track_buffer(out, value_addr(v.stack[bp + 2]), owner)
			}
		}
		.free {
			m.untrack_buffer(value_addr(v.stack[bp + 1]), owner)
		}
		else {}
	}
}

// allocator_owner returns the `user_data` address of `Allocator` (hopefully. OMG it is hard to escape GC hell!)
fn allocator_owner(receiver bc.Value) u64 {
	if receiver.type == .struct {
		if ud := receiver.as_struct().get_field('user_data') {
			if ud.type == .pointer {
				return ud.as_pointer().addr
			}
		}
	}
	return 0
}

fn value_addr(v bc.Value) u64 {
	return match v.type {
		.pointer { v.as_pointer().addr }
		.u64 { v.as_u64() }
		.usize { u64(v.as_usize()) }
		.i64 { u64(v.as_i64()) }
		.isize { u64(v.as_isize()) }
		.int { u64(v.as_int()) }
		.u32 { u64(v.as_u32()) }
		.i32 { u64(v.as_i32()) }
		else { u64(0) }
	}
}

@[direct_array_access; inline]
fn (mut v VM) mark_global_written(index int) {
	if index >= v.globals_high {
		v.globals_high = index + 1
	}
}

@[direct_array_access; inline]
pub fn (mut v VM) stack_push[T](raw T) {
	value := v.memory().make_value(raw)
	$if debug_stack ? {
		eprintln('        | ${@FN} ${v.cur_instruction} : stack << ${value.debug()}')
	}
	if v.stack_ip >= c_stack_max {
		v.stack_push_overflow(value)
		return
	}
	v.stack[v.stack_ip] = value
	v.stack_ip++
}

fn (mut v VM) stack_push_overflow(value bc.Value) {
	v.error('(${@FILE_LINE}) VM.stack_push stack overflow (>= ${c_stack_max}) while pushing "${value}"')
}

@[direct_array_access; inline]
pub fn (mut v VM) stack_pop() bc.Value {
	v.stack_ip--
	if v.stack_ip < 0 {
		return v.stack_pop_underflow()
	}
	v.last_pop = v.stack[v.stack_ip]
	$if debug_stack ? {
		eprintln('        | ${@FN} ${v.cur_instruction} : stack[${v.stack_ip}] -> ${v.last_pop.debug().replace('\n',
			' ')}')
	}
	return v.last_pop
}

fn (mut v VM) stack_pop_underflow() bc.Value {
	eprintln('stack pop out of range, returning Nil')
	v.last_pop = bc.c_nil_value
	return bc.c_nil_value
}

@[direct_array_access]
pub fn (mut v VM) stack_top() bc.Value {
	if v.stack_ip <= 0 {
		eprintln('stack is empty returning nil')
		return bc.c_nil_value
	}
	return v.stack[v.stack_ip - 1]
}

pub fn (v &VM) stack_last_popped() bc.Value {
	return v.last_pop
	// if v.stack_ip < 0 {
	// 	eprintln('stack is empty returning nil')
	// 	return bc.c_nil_value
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

pub fn (mut v VM) new_frame(closure &bc.Closure, base_pointer int) !&Frame {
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
	// NOTE: workaround to skip `frame.closure = *closure` that makes V auto clone `Fn.chunk.code/constants` each call
	unsafe { vmemcpy(&frame.closure, closure, int(sizeof(bc.Closure))) }
	frame.ip = 0
	frame.bp = base_pointer

	frame.context = bc.c_nil_value
	frame.context_stack.clear()
	if frame.addr_of_locals.len > 0 {
		frame.addr_of_locals.clear()
	}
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
	mut f := v.frames[v.frames_index]
	if f.addr_of_locals.len > 0 {
		f.addr_of_locals.clear()
	}
	return f
}

fn (mut v VM) error(msg string, error_config w.WErrorConfig) {
	v.errors << w.make_error(.vm, msg, error_config)
}

// read_ffi_sym returns a `FFISymbol` and ensures its library is loaded.
fn (mut v VM) read_ffi_sym(mut frame Frame) ?bc.FFISymbol {
	value := frame.read_constant()
	if value.type != .ffi_symbol {
		v.runtime_error('(${@FILE_LINE}) expected FFISymbol from constant, got ${value.type_name()} "${value.literal()}"')
		return none
	}
	ffi_sym := value.as_ffi_symbol()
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

pub fn (mut v VM) call(callee &bc.Closure, arg_count int) ! {
	if arg_count != callee.fun.arity {
		return error('(${@FILE_LINE}) ${@FN} expected ${callee.fun.arity} arguments but got ${arg_count} calling "${callee.fun.name}"')
	}
	$if debug_execution ? {
		v.disassemble(v.memory().make_value(*callee).debug(), callee.fun.chunk)
	}
	mut frame := v.new_frame(callee, v.stack_ip - arg_count)!
	for i in 0 .. arg_count {
		si := frame.bp + i
		val := v.stack[si]
		v.stack[si] = v.memory().deep_copy(val)
	}

	// Propagate `context` from caller to callee.
	// The callee gets its own copy like any variable passed by value would in e.g. a C stack copy
	if v.config.facts != unsafe { nil } && v.config.facts.code.has_context {
		if v.frames_index > 0 {
			caller_context := v.current_frame().context
			frame.context = if callee.fun.uses_context {
				v.memory().deep_copy(caller_context)
			} else {
				caller_context
			}
		} else {
			frame.context = v.memory().make_value(bc.Struct{
				ident: w.c_builtin_context_ident
			})
		}
	} else {
		frame.context = bc.c_nil_value
	}
	v.frame_push(frame)
}

pub fn (mut v VM) call_value(callee bc.Value, arg_count int) !Result {
	if callee.type == .closure {
		// `as_closure_ref()` to skip V's auto cloning of `fun.chunk.code/constants`
		closure_ref := callee.as_closure_ref()
		v.call(closure_ref, arg_count)!

		frame := v.current_frame()
		num_locals := closure_ref.fun.num_locals

		if frame.bp + num_locals > c_stack_max {
			return error('(${@FILE_LINE}) ${@FN} stack overflow (>= ${c_stack_max}) making room for ${num_locals} locals of "${closure_ref.fun.name}"')
		}
		for si := frame.bp + arg_count; si < frame.bp + num_locals; si++ {
			v.stack[si] = bc.c_nil_value
		}
		v.stack_ip = frame.bp + num_locals
		return v.execute()! // This is... uhm .. mind-fuckery...
	}
	return error('(${@FILE_LINE}) ${@FN} can only call closures got "${callee.debug()}"')
}

pub fn (mut v VM) run(closure bc.Closure) !Result {
	v.stack_push(closure)
	v.call(&closure, closure.fun.arity)!
	frame := v.current_frame()
	if frame.bp + closure.fun.num_locals > c_stack_max {
		return error('(${@FILE_LINE}) ${@FN} stack overflow (>= ${c_stack_max}) making room for ${closure.fun.num_locals} locals of "${closure.fun.name}"')
	}
	for si := frame.bp + closure.fun.arity; si < frame.bp + closure.fun.num_locals; si++ {
		v.stack[si] = bc.c_nil_value
	}
	return v.execute()!
}

@[direct_array_access]
pub fn (mut v VM) execute() !Result {
	mut frame := v.current_frame()

	$if time_vm_run ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${v.config.wtrace.indent('*')} vm ${@FN} closure "${frame.closure.fun.name}" took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	$if debug_execution ? && debug_frame ? {
		println('=== (FRAME) ${v.memory().make_value(frame.closure).debug()} ===')
	}
	// Optimization NOTE: the two `goto` labels instead of:
	// for frame.ip < frame.closure.fun.chunk.code.len {
	dispatch:
	if frame.ip < frame.closure.fun.chunk.code.len {
		// frame.ip++ // NOTE: this is done in frame.read_X functions

		// NOTE: VM GC is triggered only at `.call` and `.loop`/`.jump` (not every instruction)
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

		// NOTE: the unsafe to avoid ` or { ... }` in this hot path. We trust the compiler emits valid opcode bytes...
		instruction := unsafe { bc.OpCode(frame.read_byte()) }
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
			.spawn {
				// NOTE: W's VM support the `spwan`/`thread` syntax but executes synchronously
				$if !gcboehm ? {
					if v.memory_ptr.should_gc() {
						v.gc_pass()
					}
				}
				thread_ident := frame.read_constant().as_struct().wstring_to_vstring()
				arg_count := frame.read_byte()
				callee := v.stack_peek(arg_count)!
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${callee.debug()} (run at the `spawn`)')
				}
				res := v.call_value(callee, int(arg_count)) or {
					v.runtime_error('(${@FILE_LINE}) error calling `spawn`ed function: ${err.msg()}')
					return .runtime_error
				}
				if res == .runtime_error {
					return .runtime_error
				}
				frame = v.current_frame()
				// NOTE: call leaves the value (`nil` == void function) where the callee was
				result := v.stack_pop()
				v.stack_push(v.make_thread_value(thread_ident, result))
			}
			.call {
				$if !gcboehm ? {
					if v.memory_ptr.should_gc() {
						v.gc_pass()
					}
				}
				arg_count := frame.read_byte()
				f := v.stack_peek(arg_count)!
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${f.debug()}')
				}
				res := v.call_value(f, arg_count) or {
					v.runtime_error('(${@FILE_LINE}) error calling function: ${err.msg()}')
					return .runtime_error
				}
				if res == .runtime_error {
					return .runtime_error
				}
				frame = v.current_frame()
			}
			.return {
				v.opt_res_active = false
				if frame.closure.fun.mem_op != .none {
					v.track_alloc_op(frame, bc.c_nil_value)
				}
				frame = v.frame_pop()
				if frame.closure.fun.name == w.c_program_fn_ident
					&& v.config.leave_stack_on_last_return {
					// leaving last stack frame
				} else {
					v.stack_ip = frame.bp - 1
					v.stack_push(bc.c_nil_value) // void functions (call_expr) leaves a NIL on the stack like every other expr
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack ip = ${frame.bp - 1}, stack << NIL')
					}
				}
				return .ok
			}
			.return_value {
				v.opt_res_active = false
				return_value := v.stack_pop()
				if frame.closure.fun.mem_op != .none {
					v.track_alloc_op(frame, return_value)
				}
				frame = v.frame_pop()
				v.stack_ip = frame.bp - 1
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack ip = ${frame.bp - 1}, stack << ${return_value.debug()}')
				}
				v.stack_push(return_value)
				unsafe {
					goto dispatch_end
				}
			}
			.return_err {
				v.opt_res_active = true
				return_value := v.stack_pop()
				frame = v.frame_pop()
				v.stack_ip = frame.bp - 1
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} (option/result) stack ip = ${frame.bp - 1}, stack << ${return_value.debug()}')
				}
				v.stack_push(return_value)
				unsafe {
					goto dispatch_end
				}
			}
			.return_none {
				v.opt_res_active = true
				frame = v.frame_pop()
				v.stack_ip = frame.bp - 1
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} (none) stack ip = ${frame.bp - 1}, stack << NIL')
				}
				v.stack_push(bc.c_nil_value)
				unsafe {
					goto dispatch_end
				}
			}
			.return_propagate {
				return_value := v.stack_pop()
				frame = v.frame_pop()
				v.stack_ip = frame.bp - 1
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} (propagate option/result=${v.opt_res_active}) stack ip = ${frame.bp - 1}, stack << ${return_value.debug()}')
				}
				v.stack_push(return_value)
				unsafe {
					goto dispatch_end
				}
			}
			.clear_opt_res {
				v.opt_res_active = false
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} option/result cleared')
				}
			}
			.jump_if_no_opt_res {
				address := frame.read_u32()
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} option/result=${v.opt_res_active} -> ${address:04}')
				}
				if !v.opt_res_active {
					frame.ip = int(address)
				}
			}
			.closure {
				func := frame.read_constant()
				num_free := frame.read_byte()
				if func.type != .fn {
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
						fun: func.as_fn()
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
						fun:        func.as_fn()
						free_index: idx
						free_count: num_free
					}
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().make_value(closure_fn).debug()}')
				}
				v.stack_push(closure_fn)
			}
			.call_ffi {
				ffi_fn := v.read_ffi_sym(mut frame) or { return .runtime_error }
				arg_count := frame.read_byte()
				if int(arg_count) > v.ffi_args.len {
					v.runtime_error('(${@FILE_LINE}) FFI call has ${arg_count} arguments which exceeds the compile-time max ${v.ffi_args.len}. Bump `VM.ffi_args` size.')
					return .runtime_error
				}
				// TODO: this is a bit of a mess to avoid V leaks...
				// restore original order (top of stack = last arg).
				for i := int(arg_count) - 1; i >= 0; i-- {
					v.ffi_args[i] = v.stack_pop()
				}
				unsafe {
					v.ffi_args_slice.data = &v.ffi_args[0]
					v.ffi_args_slice.len = int(arg_count)
					v.ffi_args_slice.cap = int(arg_count)
					v.ffi_args_slice.element_size = bc.c_sizeof_value
				}
				args := v.ffi_args_slice
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${v.memory().make_value(ffi_fn).debug()} (${args.map(it.debug())})')
				}

				ffi_value := v.ffi.call(v.memory(), ffi_fn, args, v.writeback_queue) or {
					v.runtime_error('(${@FILE_LINE}) error calling FFI function "${ffi_fn.name}": ${err.msg()}')
					return .runtime_error
				}
				v.stack_push(ffi_value)

				v.writeback_addr_of_entries()
			}
			.read_ffi_var {
				ffi_sym := v.read_ffi_sym(mut frame) or { return .runtime_error }
				read := v.ffi.read_var(v.memory(), ffi_sym) or {
					v.runtime_error('(${@FILE_LINE}) error reading FFI variable "${ffi_sym.name}": ${err.msg()}')
					return .runtime_error
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${v.memory().make_value(ffi_sym).debug()} -> ${read.debug()}')
				}
				v.stack_push(read)
			}
			.write_ffi_var {
				ffi_sym := v.read_ffi_sym(mut frame) or { return .runtime_error }
				val_to_write := v.stack_pop()
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${v.memory().make_value(ffi_sym).debug()} <- ${val_to_write.debug()}')
				}
				v.ffi.write_var(ffi_sym, val_to_write) or {
					v.runtime_error('(${@FILE_LINE}) error writing FFI variable "${ffi_sym.name}": ${err.msg()}')
					return .runtime_error
				}
			}
			.jump, .loop {
				$if !gcboehm ? {
					if v.memory_ptr.should_gc() {
						v.gc_pass()
					}
				}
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
				b := a.as_bool()
				if instruction == .jump_if_false && !b {
					frame.ip = index
				} else if instruction == .jump_if_true && b {
					frame.ip = index
				}
			}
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
				v.stack_push(bc.c_nil_value)
			}
			.assert {
				value := v.stack_pop()
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${value.debug()} == true')
				}
				if value.type == .bool {
					if !value.as_bool() {
						v.runtime_error('assert failed in "${frame.closure.fun.name}"')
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
					&& (a.type == .pointer || b.type == .pointer) {
					// Pointer arithmetic: Pointer +/- int
					result := if instruction == .add {
						v.memory().value_add(a, b)
					} else {
						a.subtract(b)
					}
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
						eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().value_add(a,
							b).debug()} (${a.debug()} + ${b.debug()})')
					}
					v.stack_push(v.memory().value_add(a, b))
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
								eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().value_add(a,
									b).debug()} (${a.debug()} + ${b.debug()})')
							}
							v.stack_push(v.memory().value_add(a, b))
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
						bc.c_nil_value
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
				if !a.is_comparable_number() || !b.is_comparable_number() {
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
				if !a.is_comparable_number() || !b.is_comparable_number() {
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
				index := int(frame.read_short())
				mut value := v.globals[index] or {
					v.runtime_error('(${@FILE_LINE}) .${instruction} undefined global at index "${index}"')
					return .runtime_error
				}
				// NOTE: done like `in` + `unsafe { map[index] }` because V leaks on this `if x := m[k] {}`
				if v.addr_of_globals.len > 0 && index in v.addr_of_globals {
					cell := unsafe { v.addr_of_globals[index] } // NOTE: done like this to prevent V leaking...
					value = read_primitive_from_c_buf(v.memory(), cell.ptr, cell.wtype)
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()}')
				}
				v.stack_push(value)
			}
			.set_global {
				index := int(frame.read_short())
				v.mark_global_written(index)
				value := v.memory().deep_copy(v.stack_pop())
				mut handled := false
				if v.addr_of_globals.len > 0 && index in v.addr_of_globals {
					cell := unsafe { v.addr_of_globals[index] } // NOTE: done like this to prevent V leaking...
					if value.type in c_native_writable_value_types {
						write_primitive_to_c_buf(cell.ptr, cell.wtype, value)
					} else {
						v.addr_of_globals.delete(index)
						v.globals[index] = value
					}
					handled = true
				}
				if !handled {
					v.globals[index] = value
				}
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
				slot := frame.read_short()
				stack_index := frame.bp + int(slot)
				mut local := v.stack[stack_index]

				if frame.addr_of_locals.len > 0 && int(slot) in frame.addr_of_locals {
					cell := unsafe { frame.addr_of_locals[int(slot)] } // NOTE: done like this to prevent V leaking...
					local = read_primitive_from_c_buf(v.memory(), cell.ptr, cell.wtype)
				}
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
				slot := frame.read_short()
				local := v.memory().deep_copy(v.stack_pop())
				stack_index := frame.bp + int(slot)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack[${frame.bp}+${slot}=${stack_index}] = ${local.debug()}')
				}
				if stack_index > v.stack_ip {
					eprintln('WARNING .${instruction} invalid stack access ${stack_index} > ${v.stack_ip}')
				}
				assert stack_index <= v.stack_ip, '.${instruction} invalid stack access ${stack_index} <= ${v.stack_ip}'

				if frame.addr_of_locals.len > 0 && int(slot) in frame.addr_of_locals {
					cell := unsafe { frame.addr_of_locals[int(slot)] } // NOTE: done like this to prevent V leaking...
					if local.type in c_native_writable_value_types {
						write_primitive_to_c_buf(cell.ptr, cell.wtype, local)
					} else {
						frame.addr_of_locals.delete(int(slot))
						v.stack[stack_index] = local
					}
					unsafe {
						goto dispatch
					}
				}
				v.stack[stack_index] = local
			}
			.addr_of {
				scope_byte := frame.read_byte()
				scope := Scope.from(scope_byte) or {
					v.runtime_error('(${@FILE_LINE}) addr_of: invalid scope byte ${scope_byte}')
					return .runtime_error
				}
				slot := frame.read_short()
				static_wtype := unsafe { w.Type(frame.read_byte()) }

				if scope == .local && static_wtype in w.c_native_scalar_primitives {
					stack_index := frame.bp + int(slot)
					mut cell_ptr := unsafe { nil }
					if int(slot) in frame.addr_of_locals {
						cell_ptr = unsafe { frame.addr_of_locals[int(slot)] }.ptr // NOTE: done like this to prevent V leaking...
					} else {
						current := v.stack[stack_index]
						psize := primitive_c_size(static_wtype) or { bc.c_sizeof_value }
						cell_ptr = v.memory().alloc(psize, c_bytes_kind)
						write_primitive_to_c_buf(cell_ptr, static_wtype, current)
						v.stack[stack_index] = v.memory().make_value(bc.Pointer.make(u64(cell_ptr),
							type: static_wtype
						))
						frame.addr_of_locals[int(slot)] = AddrCell{
							ptr:   cell_ptr
							wtype: static_wtype
						}
					}
					ptr := bc.Pointer.make(u64(cell_ptr), type: static_wtype)
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} &local[${slot}] -> cell:${u64(cell_ptr):016x}')
					}
					v.stack_push(ptr)
					unsafe {
						goto dispatch
					}
				} else if scope == .global && static_wtype in w.c_native_scalar_primitives {
					// Same single-cell promotion as native locals, but the global slot holds the Pointer.
					index := int(slot)
					mut cell_ptr := unsafe { nil }
					if index in v.addr_of_globals {
						cell_ptr = unsafe { v.addr_of_globals[index] }.ptr // NOTE: done like this to prevent V leaking...
					} else {
						current := v.globals[index] or { bc.c_nil_value }
						psize := primitive_c_size(static_wtype) or { bc.c_sizeof_value }
						cell_ptr = v.memory().alloc(psize, c_bytes_kind)
						write_primitive_to_c_buf(cell_ptr, static_wtype, current)
						v.mark_global_written(index)
						v.globals[index] = v.memory().make_value(bc.Pointer.make(u64(cell_ptr),
							type: static_wtype
						))
						v.addr_of_globals[index] = AddrCell{
							ptr:   cell_ptr
							wtype: static_wtype
						}
					}
					ptr := bc.Pointer.make(u64(cell_ptr), type: static_wtype)
					v.stack_push(ptr)
					unsafe {
						goto dispatch
					}
				}
				mut current := bc.c_nil_value
				mut stack_index := -1
				if scope == .local {
					stack_index = frame.bp + int(slot)
					current = v.stack[stack_index]
				} else if scope == .global {
					// NOTE: `&global` gets no stack writeback
					current = v.globals[int(slot)] or { bc.c_nil_value }
				} else {
					v.runtime_error('(${@FILE_LINE}) addr_of unsupported scope ${scope}')
					return .runtime_error
				}
				ptr := v.store_addr_of(current, static_wtype, stack_index)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} &${scope}[${slot}] -> mem:${ptr.addr:016x}')
				}
				$if vm_trace_heap ? {
					eprintln('${v.instruction_header(frame, instruction)} mem alloc ${ptr.addr:016x}')
				}
				v.stack_push(ptr)
			}
			.deref {
				ptr := v.stack_pop()
				if ptr.type == .pointer {
					p := ptr.as_pointer()
					if p.addr == 0 {
						v.runtime_error('(${@FILE_LINE}) can not dereference a null pointer')
						return .runtime_error
					}
					value := if p.type in w.c_typed_primitives {
						read_primitive_from_c_buf(v.memory(), voidptr(p.addr), p.type)
					} else {
						mut blob := bc.c_nil_value
						unsafe { vmemcpy(&blob, voidptr(p.addr), bc.c_sizeof_value) }
						blob
					}
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} deref ptr:${p.addr:016x} -> ${value.debug()}')
					}
					v.stack_push(value)
				} else {
					v.runtime_error('(${@FILE_LINE}) dereferencing expected a pointer on the stack, got ${ptr.debug()}')
					return .runtime_error
				}
			}
			.write_deref {
				value := v.memory().deep_copy(v.stack_pop())
				ptr := v.stack_pop()
				if ptr.type == .pointer {
					p := ptr.as_pointer()
					if p.addr == 0 {
						v.runtime_error('(${@FILE_LINE}) can not write to a null pointer')
						return .runtime_error
					}
					if p.type in w.c_typed_primitives {
						write_primitive_to_c_buf(voidptr(p.addr), p.type, value)
					} else {
						write_pointer(p, value)
					}
					v.propagate_deref_write(p.addr)
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} write_deref ptr:${p.addr:016x} = ${value.debug()}')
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
					eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().make_value(current_closure).debug()})')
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
				if ctx_value.type == .struct {
					frame.context = ctx_value
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} context = ${ctx_value.debug()}')
					}
				} else {
					v.runtime_error('(${@FILE_LINE}) set_context expected Struct, got ${ctx_value.type_name()}')
					return .runtime_error
				}
			}
			.context_push {
				frame.context_stack << v.memory().deep_copy(frame.context)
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
				// No-op marker. Only used by `asserts.context_init_offset` to find init end
			}
			.builtin_end {
				// No-op marker. Only used by `asserts.builtin_end_offset` to find the end of builtin
			}
			.member_get {
				member_val := v.stack_pop()
				left := v.stack_pop()
				if left.type == .pointer && member_val.type == .int {
					// Pointer index read: ptr[i] -> read u8 at ptr + i
					lp := left.as_pointer()
					if lp.addr == 0 {
						v.runtime_error('(${@FILE_LINE}) ${instruction} index on null pointer')
						return .runtime_error
					}
					addr := lp.addr + u64(member_val.as_int())
					byte_val := unsafe { *(&u8(voidptr(addr))) }
					v.stack_push(u8(byte_val))
				} else if left.type == .fixed_array {
					member := member_val.wstring_to_vstring()
					if member != w.c_array_len_field {
						v.runtime_error('(${@FILE_LINE}) ${instruction} fixed-size array has no field "${member}"')
						return .runtime_error
					}
					v.stack_push(int(left.as_fixed_array().elements.len))
				} else {
					member := member_val.wstring_to_vstring()
					if left.type == .struct {
						value := left.as_struct().get_field(member) or {
							v.runtime_error('(${@FILE_LINE}) ${instruction} failed getting field value from struct: ${err.msg()}')
							return .runtime_error
						}
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()} (${left.as_struct().ident}.${member})')
						}
						v.stack_push(value)
					} else if left.type == .union {
						// Behave like a C union
						lu := left.as_union()
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} stack << ${lu.value.debug()} (${lu.ident}.${member})')
						}
						v.stack_push(lu.value)
					} else if left.type == .pointer {
						heap_val := dereference_pointer(left.as_pointer())
						if heap_val.type == .struct {
							value := heap_val.as_struct().get_field(member) or {
								v.runtime_error('(${@FILE_LINE}) ${instruction} failed getting field from heap struct: ${err.msg()}')
								return .runtime_error
							}
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()} (*ptr.${heap_val.as_struct().ident}.${member})')
							}
							v.stack_push(value)
						} else if heap_val.type == .union {
							// Behave like a C union
							hu := heap_val.as_union()
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${hu.value.debug()} (*ptr.${hu.ident}.${member})')
							}
							v.stack_push(hu.value)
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
				value := v.memory().deep_copy(v.stack_pop())
				member_val := v.stack_pop()
				mut left := v.stack_pop()
				if left.type == .fixed_array && member_val.type == .int {
					mut fa := left.as_fixed_array()
					idx := member_val.as_int()
					if idx < 0 || idx >= fa.elements.len {
						v.runtime_error('(${@FILE_LINE}) ${instruction} fixed-size array index ${idx} out of range 0..${fa.elements.len}')
						return .runtime_error
					}
					fa.elements[idx] = value
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} fa[${idx}] = ${value.debug()}')
					}
				} else if left.type == .pointer && member_val.type == .int {
					ptr := left.as_pointer()
					if ptr.addr == 0 {
						v.runtime_error('(${@FILE_LINE}) ${instruction} index_set on null pointer')
						return .runtime_error
					}
					mut heap_val := dereference_pointer(ptr)
					if heap_val.type == .fixed_array {
						mut fa := heap_val.as_fixed_array()
						idx := member_val.as_int()
						if idx < 0 || idx >= fa.elements.len {
							v.runtime_error('(${@FILE_LINE}) ${instruction} fixed-size array index ${idx} out of range 0..${fa.elements.len}')
							return .runtime_error
						}
						fa.elements[idx] = value
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} (*${ptr.addr:016x}.[${idx}]) = ${value.debug()}')
						}
					} else {
						idx := member_val.as_int()
						// Typed pointers (`&u16`, `&int`, ...) index by element size, like V/C
						// Untyped `&void` (`primitive_c_size` returns `none`) use byte access
						if esize := primitive_c_size(ptr.type) {
							addr := ptr.addr + u64(idx) * u64(esize)
							write_primitive_to_c_buf(voidptr(addr), ptr.type, value)
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} ptr[${idx}] = ${value.debug()} (&${ptr.type})')
							}
						} else {
							addr := ptr.addr + u64(idx)
							byte_val := match value.type {
								.u8 { value.as_u8() }
								.int { u8(value.as_int()) }
								else { panic('(${@FILE_LINE}) pointer index write: expected u8 or int value, got ${value.type_name()}') }
							}
							unsafe {
								*(&u8(voidptr(addr))) = byte_val
							}
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} ptr[${idx}] = ${byte_val}')
							}
						}
					}
				} else {
					member := member_val.wstring_to_vstring()
					if left.type == .struct {
						mut st := left.as_struct()
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} ${st.ident}.${member} = ${value.debug()}')
						}
						st.set_field(member, value)
					} else if left.type == .union {
						// C union behavior: any field write sets the single value.
						mut lu := left.as_union_ref()
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} ${lu.ident}.${member} = ${value.debug()}')
						}
						lu.value = value
					} else if left.type == .pointer {
						ptr := left.as_pointer()
						mut heap_val := dereference_pointer(ptr)
						if heap_val.type == .struct {
							mut st := heap_val.as_struct()
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} *ptr.${st.ident}.${member} = ${value.debug()}')
							}
							pre_data := st.fields.data
							st.set_field(member, value)
							if voidptr(st.fields.data) != pre_data {
								mut box := unsafe { &bc.Struct(voidptr(heap_val.value.ref)) }
								box.fields = st.fields
							}
						} else if heap_val.type == .union {
							// Behave like a C union: write the inner Value through the box.
							mut box := unsafe { &bc.Union(voidptr(heap_val.value.ref)) }
							box.value = value
							$if debug_execution ? {
								eprintln('${v.instruction_header(frame, instruction)} *ptr.${heap_val.as_union().ident}.${member} = ${value.debug()}')
							}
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
					eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().make_value(st).debug()}')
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
					eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().make_value(u).debug()}')
				}
				v.stack_push(u)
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
				is_ref := frame.read_byte() != 0
				target := unsafe { w.Type(target_byte) }
				raw := v.stack_pop()
				if raw.type == .pointer {
					rp := raw.as_pointer()
					if is_ref {
						ptr := bc.Pointer.make(rp.addr, type: target)
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().make_value(ptr).debug()} (&${target} type changed from &${rp.type})')
						}
						v.stack_push(ptr)
						unsafe {
							goto dispatch
						}
					}
					addr_val := v.make_value(rp.addr).cast_to(target)
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${addr_val.debug()} (${target} from address of &${rp.type})')
					}
					v.stack_push(addr_val)
					unsafe {
						goto dispatch
					}
				}
				if raw.type == .nil && is_ref {
					ptr := bc.Pointer.make(0, type: target)
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().make_value(ptr).debug()} (&${target} nil pointer)')
					}
					v.stack_push(ptr)
					unsafe {
						goto dispatch
					}
				}
				if is_ref && raw.is_integer() {
					ptr := bc.Pointer.make(bc.numeric_to_u64(raw), type: target)
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().make_value(ptr).debug()} (&${target} from ${raw.type} address)')
					}
					v.stack_push(ptr)
					unsafe {
						goto dispatch
					}
				}
				if is_ref && raw.type in [.closure, .fn]! {
					ptr := bc.Pointer.make(u64(unsafe { raw.value.ref }), type: target)
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().make_value(ptr).debug()} (&${target} from ${raw.type})')
					}
					v.stack_push(ptr)
					unsafe {
						goto dispatch
					}
				}
				val := if raw.type == .enum {
					v.memory().make_value(raw.as_enum().value)
				} else {
					raw
				}
				if !val.is_numeric() && val.type != .rune {
					v.runtime_error('(${@FILE_LINE}) cast operand must be numeric, got "${val.type_name()}"')
					return .runtime_error
				}
				casted := val.cast_to(target)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${casted.debug()} (${target} from ${val.debug()})')
				}
				v.stack_push(casted)
			}
			.reinterpret {
				target := unsafe { w.Type(frame.read_byte()) }
				raw := v.stack_pop()
				reintp_ptr := raw.reinterpret_to(target)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${reintp_ptr.debug()} (${target} reinterpret from ${raw.type})')
				}
				v.stack_push(reintp_ptr)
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
					eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().make_value(fa).debug()}')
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
		unsafe {
			goto dispatch
		}
	}
	dispatch_end:
	v.free_addr_of_entries_at_or_above(v.frames_index)
	return .unknown
}

// TODO: make this a method and give it a better name?
// index_int returns `index` as an `int`
fn index_int(index bc.Value) ?int {
	return match index.type {
		.int, .i8, .i16, .i32, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .rune {
			int(bc.numeric_to_i64(index))
		}
		else {
			none
		}
	}
}

pub fn (mut v VM) execute_index_expr(left bc.Value, index bc.Value) ! {
	match left.type {
		.fixed_array {
			idx := index_int(index) or { return error('fixed-size array index must be an integer') }
			fa := left.as_fixed_array()
			if idx < 0 || idx >= fa.elements.len {
				return error('fixed-size array index ${idx} out of range 0..${fa.elements.len}')
			}
			v.stack_push(fa.elements[idx])
			return
		}
		.struct {
			st := left.as_struct()
			if st.is_builtin_complex_type(.array) {
				if idx_val := index_int(index) {
					data_val := st.get_field(w.c_array_data_field) or {
						return error('array struct missing "${w.c_array_data_field}" field')
					}
					if data_val.type == .pointer {
						dp := data_val.as_pointer()
						if dp.addr == 0 {
							return error('array index on null data pointer')
						}
						elem_size_val := st.get_field(w.c_array_elem_size_field) or {
							return error('array struct missing "${w.c_array_elem_size_field}" field')
						}
						elem_type_val := st.get_field(w.c_array_elem_type_field) or {
							return error('array struct missing "${w.c_array_elem_type_field}" field')
						}
						arr_len_val := st.get_field(w.c_array_len_field) or {
							return error('array struct missing "${w.c_array_len_field}" field')
						}
						if elem_size_val.type == .int && arr_len_val.type == .int {
							idx := idx_val
							if idx < 0 || idx >= arr_len_val.as_int() {
								return error('array index ${idx} out of range 0..${arr_len_val.as_int()}')
							}
							result_ptr := dp.addr + u64(idx) * u64(elem_size_val.as_int())
							etype := bc.decode_wtype_int_value(elem_type_val)
							value := if etype in w.c_native_scalar_primitives {
								// native (C-ABI) layout
								read_primitive_from_c_buf(v.memory(), voidptr(result_ptr),
									etype)
							} else {
								// `Value` element.
								mut blob := bc.c_nil_value
								unsafe { vmemcpy(&blob, voidptr(result_ptr), bc.c_sizeof_value) }
								blob
							}
							v.stack_push(value)
							return
						}
						return error('array "elem_size" or "len" field is not an integer')
					}
					return error('array "data" field is not a pointer')
				}
				return error('array index must be an integer')
			} else if st.is_builtin_complex_type(.string) {
				idx := index_int(index) or { return error('string index must be an integer') }
				ptr_val := st.get_field(w.c_string_str_field) or {
					return error('string struct missing "${w.c_string_str_field}" field')
				}
				len_val := st.get_field(w.c_string_len_field) or {
					return error('string struct missing "${w.c_string_len_field}" field')
				}
				str_len := match len_val.type {
					.u32 { int(len_val.as_u32()) }
					.int { len_val.as_int() }
					else { return error('string "len" field has unexpected type ${len_val.type_name()}') }
				}
				if idx < 0 || idx >= str_len {
					return error('string index ${idx} out of range 0..${str_len}')
				}
				sp := ptr_val.as_pointer()
				if sp.addr == 0 {
					return error('string index on null "${w.c_string_str_field}" pointer')
				}
				v.stack_push(read_primitive_from_c_buf(v.memory(), voidptr(sp.addr + u64(idx)),
					.u8))
				return
			} else {
				return error('index operator not supported for `struct` type')
			}
		}
		.pointer {
			lp := left.as_pointer()
			if lp.addr == 0 {
				return error('index on null pointer')
			}
			if idx := index_int(index) {
				heap_val := dereference_pointer(lp)
				if heap_val.type == .fixed_array {
					hfa := heap_val.as_fixed_array()
					if idx < 0 || idx >= hfa.elements.len {
						return error('fixed-size array index ${idx} out of range 0..${hfa.elements.len}')
					}
					v.stack_push(hfa.elements[idx])
					return
				}
				// Typed pointers (`&u16`, `&int`, ...) index by element size, like V/C
				// Untyped `&void` (`primitive_c_size` returns `none`) use byte access
				if esize := primitive_c_size(lp.type) {
					addr := lp.addr + u64(idx) * u64(esize)
					v.stack_push(read_primitive_from_c_buf(v.memory(), voidptr(addr),
						lp.type))
					return
				}
				addr := lp.addr + u64(idx)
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

pub fn (v &VM) build_struct(index_start int, index_to int) bc.Struct {
	ident_val := v.stack[index_start].wstring_to_vstring()
	n_fields := (index_to - index_start - 1) / 2
	assert (index_to - index_start - 1) % 2 == 0
	mut s := bc.Struct{
		ident:  ident_val
		fields: []bc.StructField{cap: n_fields}
	}
	for i := index_start + 1; i < index_to; i += 2 {
		name := v.stack[i].wstring_to_vstring()
		s.set_field(name, v.stack[i + 1])
	}
	return s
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
		.jump, .jump_if_false, .jump_if_true, .jump_if_no_opt_res {
			m1 := u32(chunk.code[offset + 1])
			m2 := u32(chunk.code[offset + 2])
			m3 := u32(chunk.code[offset + 3])
			m4 := u32(chunk.code[offset + 4])
			address := (m1 << 24) | (m2 << 16) | (m3 << 8) | m4

			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} ${offset:04} -> ${address:04}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			// return offset + 1 + 2
		}
		.return, .return_value, .return_err, .return_none, .return_propagate, .clear_opt_res,
		.loop_end, .code_end {
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}')
			// return offset + 1
		}
		.get_local, .set_local {
			direction := if instruction == .get_local { '<-' } else { '->' }
			slot := chunk.read_u16_from(offset + 1)

			slot_string := 'index:${slot}'

			// printf("%-16s %4d\n", name, slot);
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${slot} ${direction} ${slot_string}')
			// return offset + 1 + 1
		}
		.addr_of {
			scope := Scope.from(chunk.code[offset + 1]) or {
				panic('(${@FILE_LINE}) ${@FN}: invalid scope byte ${chunk.code[offset + 1]}')
			}
			slot := chunk.read_u16_from(offset + 2)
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
		.call {
			constant_index := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}(num args: ${constant_index})')
		}
		.spawn {
			arg_count := chunk.code[offset + 5]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}(num args: ${arg_count})')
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
		.context_init_end, .builtin_end, .deref, .write_deref {
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}')
		}
		.get_global, .set_global {
			index := chunk.read_u16_from(offset + 1)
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
			is_ref := chunk.code[offset + 2] != 0
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} -> ${target} is_ref:${is_ref}')
		}
		.reinterpret {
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
