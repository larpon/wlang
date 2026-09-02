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

const c_data_stack_size = u32($d('data_stack', 1048576)) // size of the frame data stack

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
	config            Config
	memory_ptr        &Memory    = unsafe { nil } // for `v.memory()`
	globals           []bc.Value = []bc.Value{len: 65536, cap: 65536, init: bc.c_nil_value}
	globals_high      int
	globals_data      &u8 = unsafe { nil }
	globals_data_size u32

	stack    [$d('stack_max', 2048)]bc.Value
	stack_ip int // always point to *next free* element

	// data the frame data stack, `frames[i].dbp`
	data      &u8 = unsafe { nil }
	data_size u32
	data_ip   u32 // next free byte

	frames       [$d('frames_max', 64)]&Frame
	frames_index int
	errors       []w.WError

	last_pop bc.Value

	opt_res_active bool // `true` if most recent option/result call returned `none`/`error(...)`

	cur_instruction bc.OpCode

	ffi FFI

	// Reused arg list to avoid `[]bc.Value{cap: arg_count}` every call...
	ffi_args       [16]bc.Value
	ffi_args_slice []bc.Value = []bc.Value{cap: 16}

	// captured variable "slots" for closures. See `free_*` related fields on `bytecode.Closure`
	free_pool []bc.FreeSlot = []bc.FreeSlot{cap: 64}
}

// closure_value returns a `.closure` value referring to a copy of `closure`.
pub fn (v &VM) closure_value(closure bc.Closure) bc.Value {
	ref := v.memory().alloc(int(sizeof(bc.Closure)))
	unsafe { vmemcpy(ref, &closure, int(sizeof(bc.Closure))) }
	return bc.Value.code_object(.closure, ref)
}

fn (mut v VM) return_aggregate(frame &Frame, value bc.Value) (bc.Value, u32) {
	if value.type != .agg {
		return value, u32(0)
	}
	size := v.memory().rt_types.size_of(value.type_id)
	if frame.sret != 0 {
		copy_aggregate(frame.sret, value.addr(), size)
		return bc.Value.aggregate(frame.sret, value.type_id), u32(0)
	}
	if !v.addr_in_frame_data(frame, value.addr()) {
		return value, u32(0)
	}
	dst := u64(v.data) + u64(frame.dbp)
	copy_aggregate(dst, value.addr(), size)
	return bc.Value.aggregate(dst, value.type_id), size
}

// addr_in_frame_data returns `true` if `addr` points into `frame`'s data (released on frmae end)
@[inline]
fn (v &VM) addr_in_frame_data(frame &Frame, addr u64) bool {
	base := u64(v.data) + u64(frame.dbp)
	return addr >= base && addr < base + u64(frame.closure.fun.data_size)
}

// frame_data_addr returns the address of `offset` in the current frame's data.
@[inline]
fn (v &VM) frame_data_addr(frame &Frame, offset u32) u64 {
	$if !prod {
		if offset >= frame.closure.fun.data_size {
			panic('(${@FILE_LINE}) frame data offset ${offset} is outside the ${frame.closure.fun.data_size} byte region of "${frame.closure.fun.name}"')
		}
	}
	return u64(v.data) + u64(frame.dbp) + u64(offset)
}

// load_value reads the value of type `type_id` at `addr`.
fn (v &VM) load_value(addr u64, type_id u16) bc.Value {
	rt := v.memory().rt_types.get(type_id)
	if rt.kind.is_aggregate() {
		return bc.Value.aggregate(addr, type_id)
	}
	return match rt.kind {
		.ptr {
			bc.Value.pointer(unsafe { *(&u64(voidptr(addr))) }, type_id)
		}
		.rune {
			bc.value_of(rune(unsafe { *(&u32(voidptr(addr))) }))
		}
		.prim, .enum {
			mut out := bc.read_native_primitive(voidptr(addr), rt.prim)
			out.type_id = type_id
			out
		}
		.nil, .void, .none {
			bc.c_nil_value
		}
		.fn {
			ref := unsafe { *(&u64(voidptr(addr))) }
			if ref == 0 {
				bc.c_nil_value
			} else {
				bc.Value.code_object(.closure, voidptr(ref))
			}
		}
		else {
			panic('(${@FILE_LINE}) can not load a "${rt.kind}" (${rt.ident}) value')
		}
	}
}

// store_value writes `value` of type `type_id` at `addr`.
fn (v &VM) store_value(addr u64, type_id u16, value bc.Value) {
	rt := v.memory().rt_types.get(type_id)
	if rt.kind.is_aggregate() {
		if value.type == .nil {
			unsafe { vmemset(voidptr(addr), 0, int(rt.size)) }
			return
		}
		if value.type == .ptr {
			panic('(${@FILE_LINE}) storing the pointer ${value.debug()} into a "${rt.ident}" (${rt.size} bytes): a pointer is not an aggregate value, this is a compiler bug')
		}
		if value.type !in [.agg, .ptr] {
			panic('(${@FILE_LINE}) storing ${value.debug()} into a "${rt.ident}" (${rt.size} bytes): an aggregate is stored from its address, this is a compiler bug')
		}
		copy_aggregate(addr, value.addr(), rt.size)
		return
	}
	match rt.kind {
		.ptr, .fn {
			unsafe {
				*(&u64(voidptr(addr))) = value.addr()
			}
		}
		.rune {
			unsafe {
				*(&u32(voidptr(addr))) = u32(value.as_rune())
			}
		}
		.prim, .enum {
			bc.write_native_primitive(voidptr(addr), rt.prim, value)
		}
		.nil, .void, .none {}
		else {
			panic('(${@FILE_LINE}) can not store a "${rt.kind}" (${rt.ident}) value')
		}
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
	mut memory_ptr := if config.memory != unsafe { nil } {
		config.memory
	} else {
		&Memory{}
	}
	mut v := VM{
		config:     config
		memory_ptr: memory_ptr
		ffi:        FFI{
			user_lib_resolver: config.ffi_user_lib_resolver
		}
	}
	v.data = unsafe { &u8(vcalloc(int(c_data_stack_size))) }
	v.data_size = c_data_stack_size
	return v
}

fn (mut v VM) ensure_globals_data(size u32) {
	if size <= v.globals_data_size {
		return
	}
	if v.globals_data != unsafe { nil } {
		unsafe { free(v.globals_data) }
	}
	v.globals_data = unsafe { &u8(vcalloc(int(size))) }
	v.globals_data_size = size
}

pub fn (mut v VM) init() {
	v.errors.clear()
	v.reset()
	v.ensure_globals_data(v.memory().globals_data_size)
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
	v.data_ip = 0
	v.free_pool.clear()
	v.last_pop = bc.c_nil_value
}

@[params]
pub struct ShutdownConfig {
pub:
	facts &Facts = unsafe { nil }
}

pub fn (mut v VM) shutdown(config ShutdownConfig) {
	v.init()
	v.memory_ptr.shutdown()
	unsafe {
		free(v.memory_ptr)
		v.globals.free()
		if v.data != nil {
			free(v.data)
			v.data = nil
		}
		if v.globals_data != nil {
			free(v.globals_data)
			v.globals_data = nil
		}
		v.free_pool.free()
		if config.facts != nil {
			mut f := config.facts
			f.free()
		}
	}
}

@[inline]
pub fn (v &VM) memory() &Memory {
	return v.memory_ptr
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
	frame.sret = 0

	frame.dbp = v.data_ip
	data_size := closure.fun.data_size
	if u64(v.data_ip) + u64(data_size) > u64(v.data_size) {
		return error('(${@FILE_LINE}) ${@FN} data stack overflow (${v.data_size} bytes) making room for ${data_size} bytes of "${closure.fun.name}". Use `-d data_stack=<bytes>` to increase it')
	}
	if data_size > 0 {
		unsafe { vmemset(voidptr(u64(v.data) + u64(v.data_ip)), 0, int(data_size)) }
	}
	v.data_ip += data_size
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
	mut f := v.frames[v.frames_index]
	// Releasing the frame's data is just rewinding the data stack
	v.data_ip = f.dbp
	return f
}

fn (mut v VM) error(msg string, error_config w.WErrorConfig) {
	v.errors << w.make_error(.vm, msg, error_config)
}

// read_ffi_sym returns a `FFISymbol` and ensures its library is loaded.
fn (mut v VM) read_ffi_sym(mut frame Frame) ?&bc.FFISymbol {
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
		v.disassemble('fn ${callee.fun.name}()', callee.fun.chunk)
	}
	mut frame := v.new_frame(callee, v.stack_ip - arg_count)!
	for pc in callee.fun.param_copies {
		si := frame.bp + int(pc.slot)
		if si >= v.stack_ip {
			continue
		}
		src := v.stack[si]
		dst := v.frame_data_addr(frame, pc.offset)
		if v.memory().rt_types.get(pc.type_id).kind.is_aggregate() {
			if src.is_null() {
				continue
			}
			copy_aggregate(dst, src.addr(), v.memory().rt_types.size_of(pc.type_id))
			v.stack[si] = bc.Value.aggregate(dst, pc.type_id)
		} else {
			v.store_value(dst, pc.type_id, src)
		}
	}

	// Propagate `context` from caller to callee.
	// The callee gets its own copy like any variable passed by value would in e.g. a C stack copy
	if v.config.facts != unsafe { nil } && v.config.facts.code.has_context {
		if v.frames_index > 0 {
			caller_context := v.current_frame().context
			if callee.fun.uses_context && caller_context.type == .agg {
				dst := v.frame_data_addr(frame, callee.fun.context_offset)
				copy_aggregate(dst, caller_context.addr(), v.memory().rt_types.size_of(caller_context.type_id))
				frame.context = bc.Value.aggregate(dst, caller_context.type_id)
			} else {
				frame.context = caller_context
			}
		} else if tid := v.memory().rt_types.find_by_ident(w.c_builtin_context_ident) {
			frame.context = bc.Value.aggregate(v.frame_data_addr(frame, callee.fun.context_offset),
				tid)
		} else {
			frame.context = bc.c_nil_value
		}
	} else {
		frame.context = bc.c_nil_value
	}
	v.frame_push(frame)
}

pub fn (mut v VM) call_value(callee bc.Value, arg_count int, ret_dest u64) !Result {
	if callee.type == .closure {
		// `as_closure()` to skip V's auto cloning of `fun.chunk.code/constants`
		closure_ref := callee.as_closure()
		v.call(closure_ref, arg_count)!
		if ret_dest != 0 {
			mut callee_frame := v.current_frame()
			callee_frame.sret = ret_dest
		}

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
	v.ensure_globals_data(v.memory().globals_data_size)
	v.stack_push(v.closure_value(closure))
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
		println('=== (FRAME) fn ${frame.closure.fun.name}() ===')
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
				thread_tid := frame.read_type_id()
				arg_count := frame.read_byte()
				callee := v.stack_peek(arg_count)!
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${callee.debug()} (run at the `spawn`)')
				}
				res := v.call_value(callee, int(arg_count), 0) or {
					v.runtime_error('(${@FILE_LINE}) error calling `spawn`ed function: ${err.msg()}')
					return .runtime_error
				}
				if res == .runtime_error {
					return .runtime_error
				}
				frame = v.current_frame()
				// NOTE: call leaves the value (`nil` == void function) where the callee was
				result := v.stack_pop()
				v.stack_push(v.make_thread_value(thread_tid, result))
			}
			.call {
				arg_count := frame.read_byte()
				dest_offset := frame.read_u32()
				ret_dest := if dest_offset != 0 {
					v.frame_data_addr(frame, dest_offset)
				} else {
					u64(0)
				}
				f := v.stack_peek(arg_count)!
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${f.debug()}')
				}
				res := v.call_value(f, arg_count, ret_dest) or {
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
				mut return_value := v.stack_pop()
				mut kept := u32(0)
				return_value, kept = v.return_aggregate(frame, return_value)
				frame = v.frame_pop()
				v.data_ip += kept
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
				mut return_value := v.stack_pop()
				mut kept := u32(0)
				return_value, kept = v.return_aggregate(frame, return_value)
				frame = v.frame_pop()
				v.data_ip += kept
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
				mut return_value := v.stack_pop()
				mut kept := u32(0)
				return_value, kept = v.return_aggregate(frame, return_value)
				frame = v.frame_pop()
				v.data_ip += kept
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
				value := v.closure_value(closure_fn)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()}')
				}
				v.stack_push(value)
			}
			.call_ffi {
				ffi_fn := v.read_ffi_sym(mut frame) or { return .runtime_error }
				arg_count := frame.read_byte()
				dest_offset := frame.read_u32()
				ret_dest := if dest_offset != 0 {
					v.frame_data_addr(frame, dest_offset)
				} else {
					u64(0)
				}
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
					eprintln('${v.instruction_header(frame, instruction)} ${ffi_fn.name} (${args.map(it.debug())})')
				}

				ffi_value := v.ffi.call(v.memory(), ffi_fn, args, ret_dest) or {
					v.runtime_error('(${@FILE_LINE}) error calling FFI function "${ffi_fn.name}": ${err.msg()}')
					return .runtime_error
				}
				v.stack_push(ffi_value)
			}
			.read_ffi_var {
				ffi_sym := v.read_ffi_sym(mut frame) or { return .runtime_error }
				read := v.ffi.read_var(v.memory(), ffi_sym) or {
					v.runtime_error('(${@FILE_LINE}) error reading FFI variable "${ffi_sym.name}": ${err.msg()}')
					return .runtime_error
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${ffi_sym.name} -> ${read.debug()}')
				}
				v.stack_push(read)
			}
			.write_ffi_var {
				ffi_sym := v.read_ffi_sym(mut frame) or { return .runtime_error }
				val_to_write := v.stack_pop()
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} ${ffi_sym.name} <- ${val_to_write.debug()}')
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
					text := v.format_value(value)
					match kind {
						.println { println(text) }
						.print { print(text) }
						.eprintln { eprintln(text) }
						.eprint { eprint(text) }
					}
					unsafe { text.free() }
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
					&& (a.type == .ptr || b.type == .ptr) {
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
				} else if instruction == .add && (v.is_string(a) || v.is_string(b)) {
					// `'mon' + 'key'` is not valid W
					panic('(${@FILE_LINE}) string concatenation with `+` is not valid W ("${a.debug()}" + "${b.debug()}") this should have been caught by the CAT...')
				} else {
					// Only numbers add here, string building goes through `__str_concat` in W.
					if !a.is_numeric() || !b.is_numeric() {
						v.runtime_error('(${@FILE_LINE}) operands must both be numbers, got "${a.literal()} ${instruction} ${b.literal()}" (${a.type_name()} ${instruction} ${b.type_name()})')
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
				result := v.values_equal(a, b)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${result} (${a.debug()} == ${b.debug()})')
				}
				v.stack_push(result)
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
				index := int(frame.read_short())
				v.mark_global_written(index)
				value := v.stack_pop()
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
				slot := frame.read_short()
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
				slot := frame.read_short()
				local := v.stack_pop()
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
			.frame_addr {
				offset := frame.read_u32()
				addr := v.frame_data_addr(frame, offset)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} &frame.data[${offset}] -> 0x${addr.hex()}')
				}
				v.stack_push(bc.Value.pointer(addr, bc.c_rt_none))
			}
			.global_addr {
				offset := frame.read_u32()
				if offset >= v.globals_data_size {
					v.runtime_error('(${@FILE_LINE}) global data offset ${offset} is outside the ${v.globals_data_size} byte globals region')
					return .runtime_error
				}
				addr := u64(v.globals_data) + u64(offset)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} &globals_data[${offset}] -> 0x${addr.hex()}')
				}
				v.stack_push(bc.Value.pointer(addr, bc.c_rt_none))
			}
			.sret_addr {
				if frame.sret == 0 {
					v.runtime_error('(${@FILE_LINE}) "${frame.closure.fun.name}" returns an aggregate but the caller gave no destination')
					return .runtime_error
				}
				v.stack_push(bc.Value.pointer(frame.sret, bc.c_rt_none))
			}
			.field {
				offset := frame.read_u32()
				base := v.stack_pop()
				if base.is_null() {
					v.runtime_error('(${@FILE_LINE}) field access through a null pointer in "${frame.closure.fun.name}" at ip ${frame.ip} (offset ${offset}, stack had ${base.debug()})')
					return .runtime_error
				}
				v.stack_push(bc.Value.pointer(base.addr() + u64(offset), bc.c_rt_none))
			}
			.elem {
				stride := frame.read_u32()
				index := v.stack_pop()
				base := v.stack_pop()
				if base.is_null() {
					v.runtime_error('(${@FILE_LINE}) element access through a null pointer in "${frame.closure.fun.name}" at ip ${frame.ip}')
					return .runtime_error
				}
				v.stack_push(bc.Value.pointer(base.addr() +
					u64(bc.numeric_to_i64(index)) * u64(stride), bc.c_rt_none))
			}
			.array_index {
				elem_tid := frame.read_type_id()
				index := v.stack_pop()
				array := v.stack_pop()
				addr := v.array_elem_addr(array, int(bc.numeric_to_i64(index)), elem_tid) or {
					v.runtime_error('(${@FILE_LINE}) ${err.msg()}')
					return .runtime_error
				}
				v.stack_push(bc.Value.pointer(addr, bc.c_rt_none))
			}
			.load {
				type_id := frame.read_type_id()
				addr := v.stack_pop()
				if addr.is_null() {
					v.runtime_error('(${@FILE_LINE}) can not read through a null pointer in "${frame.closure.fun.name}" at ip ${frame.ip} (reading a "${v.memory().rt_types.get(type_id).ident}", stack had ${addr.debug()})')
					return .runtime_error
				}
				value := v.load_value(addr.addr(), type_id)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()} <- 0x${addr.addr().hex()}')
				}
				v.stack_push(value)
			}
			.store {
				type_id := frame.read_type_id()
				value := v.stack_pop()
				addr := v.stack_pop()
				if addr.is_null() {
					v.runtime_error('(${@FILE_LINE}) can not write through a null pointer in "${frame.closure.fun.name}" at ip ${frame.ip} (data=0x${u64(v.data).hex()} dbp=${frame.dbp} data_size=${frame.closure.fun.data_size} value=${value.debug()})')
					return .runtime_error
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} 0x${addr.addr().hex()} = ${value.debug()}')
				}
				v.store_value(addr.addr(), type_id, value)
			}
			.copy {
				type_id := frame.read_type_id()
				src := v.stack_pop()
				dst := v.stack_pop()
				if dst.is_null() || src.is_null() {
					v.runtime_error('(${@FILE_LINE}) can not copy through a null pointer in "${frame.closure.fun.name}" at ip ${frame.ip}')
					return .runtime_error
				}
				copy_aggregate(dst.addr(), src.addr(), v.memory().rt_types.size_of(type_id))
			}
			.zero {
				offset := frame.read_u32()
				size := frame.read_u32()
				unsafe { vmemset(voidptr(v.frame_data_addr(frame, offset)), 0, int(size)) }
			}
			.dup {
				top := v.stack_peek(0) or {
					v.runtime_error('(${@FILE_LINE}) .dup on an empty stack')
					return .runtime_error
				}
				v.stack_push(top)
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
				value := v.closure_value(v.current_frame().closure)
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()}')
				}
				v.stack_push(value)
			}
			.get_context {
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} stack << context')
				}
				v.stack_push(frame.context)
			}
			.context_push {
				save_offset := frame.read_u32()
				if frame.context.type == .agg {
					dst := v.frame_data_addr(frame, save_offset)
					copy_aggregate(dst, frame.context.addr(), v.memory().rt_types.size_of(frame.context.type_id))
					frame.context_stack << bc.Value.aggregate(dst, frame.context.type_id)
				} else {
					frame.context_stack << frame.context
				}
				$if debug_execution ? {
					eprintln('${v.instruction_header(frame, instruction)} saved context (depth: ${frame.context_stack.len})')
				}
			}
			.context_pop {
				_ := frame.read_u32()
				saved := frame.context_stack.pop()
				if saved.type == .agg && frame.context.type == .agg {
					// `push_context` restores values, storage never moves
					copy_aggregate(frame.context.addr(), saved.addr(), v.memory().rt_types.size_of(saved.type_id))
				} else {
					frame.context = saved
				}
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
				if raw.type in [.ptr, .agg] {
					if is_ref {
						ptr := bc.Value.pointer(raw.addr(), v.memory().ptr_type_id(target))
						$if debug_execution ? {
							eprintln('${v.instruction_header(frame, instruction)} stack << ${ptr.debug()} (&${target})')
						}
						v.stack_push(ptr)
						unsafe {
							goto dispatch
						}
					}
					addr_val := bc.value_of(raw.addr()).cast_to(target)
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${addr_val.debug()} (${target} from an address)')
					}
					v.stack_push(addr_val)
					unsafe {
						goto dispatch
					}
				}
				if raw.type == .nil && is_ref {
					ptr := bc.Value.pointer(0, v.memory().ptr_type_id(target))
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${ptr.debug()} (&${target} nil pointer)')
					}
					v.stack_push(ptr)
					unsafe {
						goto dispatch
					}
				}
				if is_ref && raw.is_integer() {
					ptr := bc.Value.pointer(bc.numeric_to_u64(raw), v.memory().ptr_type_id(target))
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${ptr.debug()} (&${target} from a ${raw.type} address)')
					}
					v.stack_push(ptr)
					unsafe {
						goto dispatch
					}
				}
				if is_ref && raw.type in [.closure, .fn]! {
					ptr := bc.Value.pointer(u64(unsafe { raw.value.ref }), v.memory().ptr_type_id(target))
					$if debug_execution ? {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${ptr.debug()} (&${target} from ${raw.type})')
					}
					v.stack_push(ptr)
					unsafe {
						goto dispatch
					}
				}
				// An enum value *is* its backing integer in a slot, there is nothing to unwrap.
				val := raw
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
	return .unknown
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
		.frame_addr, .global_addr, .field, .elem {
			value := chunk.read_u32_from(offset + 1)
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${value}')
		}
		.load, .store, .copy, .array_index {
			type_id := chunk.read_u16_from(offset + 1)
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} type:${type_id}')
		}
		.zero {
			data_offset := chunk.read_u32_from(offset + 1)
			size := chunk.read_u32_from(offset + 5)
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} frame.data[${data_offset}..+${size}]')
		}
		.context_push, .context_pop {
			save_offset := chunk.read_u32_from(offset + 1)
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} save:${save_offset}')
		}
		.get_free {
			index := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}:${index}')
		}
		.call {
			constant_index := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}(num args: ${constant_index})')
		}
		.spawn {
			type_id := chunk.read_u16_from(offset + 1)
			arg_count := chunk.code[offset + 3]
			eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction}(thread type: ${type_id}, num args: ${arg_count})')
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
		.get_context, .context_init_end, .builtin_end, .sret_addr, .dup {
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
		.nil, .assert, .eq, .gt, .lt, .add, .subtract, .multiply, .divide, .bit_and, .bit_or,
		.bit_xor, .bit_not, .shl, .shr, .ushr, .mod, .not, .negate, .true, .false, .pop,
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
