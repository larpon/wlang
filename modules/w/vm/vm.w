// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import strings
$import w
$import w.ast
$import w.bytecode
$import w.facts
$import w.types

$if @d.time_vm || @d.time_vm_run || @d.time_all {
	$import time
}

$load './memory.w'
$load './frame.w'
$load './format.w'
$load './ffi.w'
$load './compiler.w'
$load './host_call.w'

c_frames_max :: 256

c_stack_max :: 8192 // NOTE: V can die on higher values with `-prod` compiles, usually it is a sign of code paths doing too much recursion somewhere

c_data_stack_size :: 8388608 // size of the frame data stack

pub alias FFIUserLibResolver = fn (lib_key string) !string

@[params]
pub struct Config {
	wtrace                     w.Trace
	std                        w.Std = .all // V: `~w.Std.zero()` (all streams)
	leave_stack_on_last_return bool // TODO: jesus.. naming is hard
	enable_backtrace           bool
	facts                      &facts.Facts = nil
	memory                     &Memory = nil // NOTE: VM allocates one if nil...
	ffi_user_lib_resolver      FFIUserLibResolver = nil // Resolve a dynamic library through this, if all else fails
	has_context                bool
	capture                    bool
	panic_as_error             bool // error instead of ending process on `panic`, `assert`, `exit` // TODO: this implementation is a bit rough on the edges...
	types_reg                  &types.Types = nil
	allocator                  mem.Allocator
}

pub struct VM {
	config            Config
	memory_ptr        &Memory = nil // for `v.memory()`
	globals           []bytecode.Value
	globals_high      int
	globals_data      &u8 = nil
	globals_data_size u32

	stack             [c_stack_max]bytecode.Value
	stack_ip          int // always point to *next free* element

	// data the frame data stack, `frames[i].dbp`
	data              &u8 = nil
	data_size         u32
	data_ip           u32 // next free byte

	frames            [c_frames_max]&Frame
	frames_index      int
	errors            []w.WError

	last_pop          bytecode.Value

	opt_res_active    bool // `true` if most recent option/result call returned `none`/`error(...)`

	cur_instruction   bytecode.OpCode

	ffi               FFI

	// Reused arg list to avoid `[]bc.Value{cap: arg_count}` every call...
	ffi_args          [16]bytecode.Value

	// captured variable "slots" for closures. See `free_*` related fields on `bytecode.Closure`
	free_pool         []bytecode.FreeSlot
	first_freed_slot  i32 = -1
	last_freed_slot   i32 = -1
	output            []string
	panic_message     string // message of first `panic`, `assert`, `exit` (see `panic_as_error`)
}

// closure_value returns a `.closure` value referring to a copy of `closure`.
pub fn (v &VM) closure_value(closure bytecode.Closure) bytecode.Value {
	if closure.free_index == i32(-1) && closure.fun.shared_closure != nil {
		return bytecode.code_object_value(.closure, closure.fun.shared_closure)
	}
	size := bytecode.sizeof_closure()
	ref := v.memory().alloc(size)
	mem.memcpy(ref, &closure, isize(size))
	return bytecode.code_object_value(.closure, ref)
}

fn (v &VM) return_aggregate(frame &Frame, value bytecode.Value) ReturnAggregateRetRes {
	if value.type != .agg {
		return ReturnAggregateRetRes{
			value: value
		}
	}
	size := v.memory().rt_types.size_of(value.type_id)
	if frame.sret != 0 {
		copy_aggregate(frame.sret, value.addr(), size)
		return ReturnAggregateRetRes{
			value: bytecode.aggregate_value(frame.sret, value.type_id)
		}
	}
	if !v.addr_in_frame_data(frame, value.addr()) {
		return ReturnAggregateRetRes{
			value: value
		}
	}
	dst := u64(v.data) + u64(frame.dbp)
	copy_aggregate(dst, value.addr(), size)
	return ReturnAggregateRetRes{
		value: bytecode.aggregate_value(dst, value.type_id)
		kept:  size
	}
}

// addr_in_frame_data returns `true` if `addr` points into `frame`'s data (released on frmae end)
@[inline]
fn (v &VM) addr_in_frame_data(frame &Frame, addr u64) bool {
	base :: u64(v.data) + u64(frame.dbp)
	return addr >= base && addr < base + u64(frame.closure.fun.data_size)
}

// frame_data_addr returns address of frame slot `slot` in data of `frame`.
@[inline]
fn (v &VM) frame_data_addr(frame &Frame, slot u32) u64 {
	return u64(v.data) + u64(frame.dbp) + u64(frame.closure.fun.frame_slots[slot].offset)
}

fn ordering_lexeme(op_code bytecode.OpCode) string {
	return match op_code {
		.lt { '<' }
		.le { '<=' }
		.gt { '>' }
		.ge { '>=' }
		else { panic('(${@code.file}:${@code.line}) "${op_code}" is not an ordering OpCode') }
	}
}

// load_value reads the value of type `type_id` at `addr`.
@[inline]
fn (v &VM) load_value(addr u64, type_id u16) bytecode.Value {
	return v.memory().load_value(addr, type_id)
}

// store_value writes `value` of type `type_id` at `addr`.
@[inline]
fn (v &VM) store_value(addr u64, type_id u16, value bytecode.Value) {
	v.memory().store_value(addr, type_id, value)
}

// TODO: name it Result
pub enum RunResult {
	ok
	compile_error
	runtime_error
	unknown
}

pub fn make(config Config) VM {
	al := __pick_allocator(config.allocator, context.@allocator)
	if config.enable_backtrace {
		assert config.facts != nil
	}
	memory_ptr :: if config.memory != nil {
		config.memory
	} else {
		new_memory(config.types_reg, al)
	}
	v := VM{
		config:     Config{
			...config
			allocator: al
		}
		memory_ptr: memory_ptr
		globals:    []bytecode.Value{cap: 65536, len: 65536, @allocator: al}
		errors:     []w.WError{@allocator: al}
		free_pool:  []bytecode.FreeSlot{cap: 64, @allocator: al}
		output:     []string{@allocator: al}
		ffi:        make_ffi(al, config.ffi_user_lib_resolver)
	}
	v.data = &u8(mem.calloc(usize(c_data_stack_size), usize(1)))
	v.data_size = u32(c_data_stack_size)
	return v
}

fn (v &VM) ensure_globals_data(size u32) {
	if size <= v.globals_data_size {
		return
	}
	if v.globals_data != nil {
		mem.free(v.globals_data)
	}
	v.globals_data = &u8(mem.malloc(u64(size)))
	mem.memset(v.globals_data, 0, isize(size))
	v.globals_data_size = size
}

pub fn (v &VM) init() {
	v.errors.clear()
	v.reset()
	v.memory().compute_globals_layout()
	v.ensure_globals_data(v.memory().globals_data_size)
}

// free_closure_values frees the copies of the captured aggregates in `free_pool[index]` (see `.closure`).
fn (v &VM) free_closure_values(index int) {
	for i := 0; i < bytecode.c_closure_max_free; i++ {
		val :: v.free_pool[index].values[i]
		if val.type == .agg {
			v.config.allocator.free(&void(val.addr()))
		}
		v.free_pool[index].values[i] = bytecode.c_nil_value
	}
}

pub fn (v &VM) reset() {
	v.stack_ip = 0
	// NOTE: cached frames stay allocated (they come from `config.allocator`); V frees them here
	v.frames_index = 0
	v.data_ip = u32(0)
	for i := 0; i < int(v.free_pool.len); i++ {
		v.free_closure_values(i)
		if v.free_pool[i].closure != nil {
			v.config.allocator.free(v.free_pool[i].closure)
		}
	}
	v.free_pool.clear()
	v.first_freed_slot = i32(-1)
	v.last_freed_slot = i32(-1)
	v.last_pop = bytecode.c_nil_value
}

@[params]
pub struct ShutdownConfig {
	facts  &facts.Facts = nil
	memory bool = true
}

pub fn (v &VM) shutdown(config ShutdownConfig) {
	v.init()
	if config.memory {
		m := v.memory_ptr
		m.shutdown()
		m.allocator.free(m)
		v.memory_ptr = nil
	}
	v.globals.free()
	if v.data != nil {
		mem.free(v.data)
		v.data = nil
	}
	if v.globals_data != nil {
		mem.free(v.globals_data)
		v.globals_data = nil
	}
	for i := 0; i < int(v.free_pool.len); i++ {
		v.free_closure_values(i)
	}
	v.free_pool.free()

	v.ffi.shutdown()
	v.ffi.system_libs.free()
	v.ffi.user_libs.free()
	v.ffi.struct_type_cache.free()
	for i, frame in v.frames {
		if frame != nil {
			frame.context_stack.free()
			v.config.allocator.free(frame)
			v.frames[i] = nil
		}
	}
	v.errors.free()
	if config.facts != nil {
		config.facts.free()
	}
}

@[inline]
pub fn (v &VM) memory() &Memory {
	return v.memory_ptr
}

@[inline]
fn (v &VM) mark_global_written(index int) {
	if index >= v.globals_high {
		v.globals_high = index + 1
	}
}

pub fn (v &VM) stack_push(raw $T) {
	value := v.memory().make_value(raw)
	if v.stack_ip >= c_stack_max {
		v.stack_push_overflow(value)
		return
	}
	v.stack[v.stack_ip] = value
	v.stack_ip++
}

fn (v &VM) stack_push_overflow(value bytecode.Value) {
	v.verror('(${@code.file}:${@code.line}) VM.stack_push stack overflow (>= ${c_stack_max}) while pushing "${value.literal()}"')
}

pub fn (v &VM) stack_pop() bytecode.Value {
	v.stack_ip--
	if v.stack_ip < 0 {
		return v.stack_pop_underflow()
	}
	v.last_pop = v.stack[v.stack_ip]
	return v.last_pop
}

fn (v &VM) stack_pop_underflow() bytecode.Value {
	eprintln('stack pop out of range, returning Nil')
	v.last_pop = bytecode.c_nil_value
	return bytecode.c_nil_value
}

pub fn (v &VM) stack_top() bytecode.Value {
	if v.stack_ip <= 0 {
		eprintln('stack is empty returning nil')
		return bytecode.c_nil_value
	}
	return v.stack[v.stack_ip - 1]
}

@[inline]
pub fn (v &VM) stack_last_popped() bytecode.Value {
	return v.last_pop
	// if v.stack_ip < 0 {
	// 	eprintln('stack is empty returning nil')
	// 	return bc.c_nil_value
	// }
	// return v.stack[v.stack_ip]
}

pub fn (v &VM) stack_peek(n u8) !bytecode.Value {
	index :: v.stack_ip - 1 - int(n)
	if index < 0 || index >= v.stack_ip {
		return error('VM failed peeking ${int(n)} of ${v.stack_ip} stack values'@error)
	}
	value :: v.stack[index]
	return value
}

pub fn (v &VM) new_frame(closure &bytecode.Closure, base_pointer int) !&Frame {
	if v.frames_index == c_frames_max {
		return error('(${@code.file}:${@code.line}) new_frame stack overflow before "${closure.fun.name}". Index ${v.frames_index} of ${c_frames_max}. Too much recursion'@error)
	}
	frame := v.frames[v.frames_index]
	if frame == nil {
		frame = &Frame{
			context_stack: []bytecode.Value{cap: 4, @allocator: v.config.allocator}
			@allocator:    v.config.allocator
		}
	}
	frame.closure = *closure
	frame.ip = 0
	frame.bp = base_pointer

	frame.context = bytecode.c_nil_value
	frame.context_stack.clear()
	frame.sret = u64(0)

	frame.dbp = v.data_ip
	data_size := closure.fun.data_size
	if u64(v.data_ip) + u64(data_size) > u64(v.data_size) {
		return error('(${@code.file}:${@code.line}) new_frame data stack overflow (${v.data_size} bytes) reserving ${data_size} bytes for "${closure.fun.name}". Use `-d data_stack=<bytes>` to increase it'@error)
	}
	if data_size > u32(0) {
		mem.memset(&void(u64(v.data) + u64(v.data_ip)), 0, isize(data_size))
	}
	v.data_ip += data_size
	return frame
}

pub fn (v &VM) current_frame() &Frame {
	if v.frames_index - 1 < 0 {
		eprintln('current_frame accessing invalid frame at index ${v.frames_index - 1}. Expect a panic')
	}
	return v.frames[v.frames_index - 1]
}

@[inline]
pub fn (v &VM) frame_push(frame &Frame) {
	v.frames[v.frames_index] = frame
	v.frames_index++
}

pub fn (v &VM) frame_pop() &Frame {
	v.frames_index--
	f :: v.frames[v.frames_index]
	// Releasing the frame's data is just rewinding the data stack
	v.data_ip = f.dbp
	return f
}

// TODO: not named `error` a method named `error` makes bare `error('...')` call in the same module lose the builtin's filled-in defaults.
fn (v &VM) verror(msg string) {
	v.errors << w.WError{area: .vm, text: msg}
}

// read_ffi_sym returns a `FFISymbol` and ensures its library is loaded.
fn (v &VM) read_ffi_sym(frame &Frame) ?&bytecode.FFISymbol {
	value := frame.read_constant()
	if value.type != .ffi_symbol {
		v.runtime_error('(${@code.file}:${@code.line}) expected FFISymbol from constant, got ${value.type_name()} "${value.literal()}"'@error)
		return none
	}
	ffi_sym := value.as_ffi_symbol()
	v.ffi.ensure_access(ffi_sym) or {
		v.runtime_error('(${@code.file}:${@code.line}) error ensuring access to FFI symbol "${ffi_sym.name}": ${err.msg()}'@error)
		return none
	}
	return ffi_sym
}

pub fn (v &VM) runtime_error(msg string) {
	if v.config.enable_backtrace {
		v.verror('${msg}\n${v.stack_trace()}'@(v.config.allocator))
	} else {
		v.verror(msg)
	}
}

// w_panic reports `msg` like W's `panic` (`--- W panic ---`, the call stack with `-backtrace`) and exits with `1`.
fn (v &VM) w_panic(msg string) {
	if v.config.panic_as_error {
		// See `panic_as_error`
		v.keep_panic_message(msg)
		return
	}
	eprintln('--- W panic ---')
	eprintln(msg)
	if v.config.enable_backtrace {
		eprint(v.stack_trace())
	}
	exit(1)
}

// stack_trace returns the call stack, without the builtin `__*` fns on top of it (`__print_backtrace`, ...).
fn (v &VM) stack_trace() string {
	bt := strings.new_builder(64, v.config.allocator)
	bt.write_string('stack trace:\n')
	top := v.frames_index - 1
	for top > 0 && v.frames[top].closure.fun.name.starts_with('__') {
		top--
	}
	for i := top; i >= 0; i-- {
		frame :: v.frames[i]
		if frame.closure.fun.name == '' || frame.closure.fun.name == w.c_program_fn_ident {
			if v.config.facts != nil {
				if input := v.config.facts.get_input(frame.cur_source) {
					if input.type == .file {
						bt.write_string('in file ${os.file_name(input.source, context.temp_allocator)}:${frame.cur_line}\n'@temp)
						continue
					}
				}
			}
			bt.write_string('[line ${frame.cur_line}] in script\n'@temp)
		} else {
			bt.write_string('[line ${frame.cur_line}] in ${frame.closure.fun.name}()\n'@temp)
		}
	}
	return bt.clone(v.config.allocator)
}

fn (v &VM) keep_panic_message(msg string) {
	// See `panic_as_error`
	if v.panic_message == '' {
		v.panic_message = msg.clone(v.config.allocator)
	}
}

// string_arg returns the `string` argument at `index` of a call with `arg_count` arguments on the stack.
fn (v &VM) string_arg(arg_count int, index int) string {
	return v.memory().read_string(v.stack[v.stack_ip - arg_count + index].addr())
}

// panic_call_message returns the message of a call of the builtin `panic` or `__assert_failed`, or `''` for other functions...
fn (v &VM) panic_call_message(callee &bytecode.Closure, arg_count int) string {
	// See `panic_as_error`
	if callee.fun.name == 'panic' && arg_count == 1 {
		return 'panic: ${v.string_arg(arg_count, 0)}'@error
	}
	if callee.fun.name == w.c_assert_failed_fn && arg_count == 6 {
		msg := v.string_arg(arg_count, 5)
		left := v.string_arg(arg_count, 3)
		right := v.string_arg(arg_count, 4)
		text := '${v.string_arg(arg_count, 0)}: assert ${v.string_arg(arg_count, 2)} failed'@error
		if left != '' || right != '' {
			text = '${text}, left value: ${left}, right value: ${right}'@error
		}
		if msg != '' {
			text = '${text}, message: ${msg}'@error
		}
		return text
	}
	return ''
}

pub fn (v &VM) call(callee &bytecode.Closure, arg_count int) ! {
	if callee.free_index == i32(bytecode.c_closure_freed) {
		v.w_panic('closure called after it was freed')
		return error('closure called after it was freed')
	}
	if v.config.panic_as_error {
		msg := v.panic_call_message(callee, arg_count)
		if msg != '' {
			v.keep_panic_message(msg)
			return error(msg)
		}
	}
	if arg_count != callee.fun.arity {
		return error('(${@code.file}:${@code.line}) call expected ${callee.fun.arity} arguments but got ${arg_count} calling "${callee.fun.name}"'@error)
	}
	$if @d.debug_execution {
		v.disassemble('fn ${callee.fun.name}()'@temp, callee.fun.chunk)
	}
	frame := v.new_frame(callee, v.stack_ip - arg_count)!
	for pc in callee.fun.param_copies {
		si :: frame.bp + int(pc.slot)
		if si >= v.stack_ip {
			continue
		}
		src := v.stack[si]
		dst := v.frame_data_addr(frame, pc.data_slot)
		if v.memory().rt_types.get(pc.type_id).kind.is_aggregate() {
			if src.is_null() {
				continue
			}
			copy_aggregate(dst, src.addr(), v.memory().rt_types.size_of(pc.type_id))
			v.stack[si] = bytecode.aggregate_value(dst, pc.type_id)
		} else {
			v.store_value(dst, pc.type_id, src)
		}
	}

	// Propagate `context` from caller to callee.
	// NOTE: like temp/error arenas in `thread`s, callee gets its own copy like any variable passed by value would in e.g. a C stack copy
	if (v.config.facts != nil && v.config.facts.code.has_context) || v.config.has_context {
		if v.frames_index > 0 {
			caller :: v.current_frame()
			caller_context := caller.context
			if callee.fun.uses_context && caller_context.type == .agg {
				dst := v.frame_data_addr(frame, callee.fun.context_slot)
				copy_aggregate(dst, caller_context.addr(), v.memory().rt_types.size_of(caller_context.type_id))
				frame.context = bytecode.aggregate_value(dst, caller_context.type_id)
			} else {
				frame.context = caller_context
			}
		} else {
			// NOTE: W has no `else if x := f()` unwrap, so the option nests (V chains it)
			if tid := v.memory().rt_types.find_by_ident(w.c_builtin_context_ident) {
				frame.context = bytecode.aggregate_value(v.frame_data_addr(frame, callee.fun.context_slot), tid)
			} else {
				frame.context = bytecode.c_nil_value
			}
		}
	} else {
		frame.context = bytecode.c_nil_value
	}
	v.frame_push(frame)
}

pub fn (v &VM) call_value(callee bytecode.Value, arg_count int, ret_dest u64) !RunResult {
	if callee.type == .closure {
		// `as_closure()` to skip V's auto cloning of `fun.chunk.code/constants`
		closure_ref := callee.as_closure()
		v.call(closure_ref, arg_count)!
		if ret_dest != 0 {
			callee_frame := v.current_frame()
			callee_frame.sret = ret_dest
		}

		frame :: v.current_frame()
		num_locals :: closure_ref.fun.num_locals

		if frame.bp + num_locals > c_stack_max {
			return error('(${@code.file}:${@code.line}) call_value stack overflow (>= ${c_stack_max}) reserving ${num_locals} locals for "${closure_ref.fun.name}"'@error)
		}
		for si := frame.bp + arg_count; si < frame.bp + num_locals; si++ {
			v.stack[si] = bytecode.c_nil_value
		}
		v.stack_ip = frame.bp + num_locals
		return v.execute()! // This is... uhm .. mind-fuckery...
	}
	return error('(${@code.file}:${@code.line}) call_value can only call closures got "${callee.debug()}"'@error)
}

pub fn (v &VM) run(closure bytecode.Closure) !RunResult {
	v.memory().compute_globals_layout()
	v.ensure_globals_data(v.memory().globals_data_size)
	v.stack_push(v.closure_value(closure))
	v.call(&closure, closure.fun.arity)!
	frame :: v.current_frame()
	if frame.bp + closure.fun.num_locals > c_stack_max {
		return error('(${@code.file}:${@code.line}) run stack overflow (>= ${c_stack_max}) reserving ${closure.fun.num_locals} locals for "${closure.fun.name}"'@error)
	}
	for si := frame.bp + closure.fun.arity; si < frame.bp + closure.fun.num_locals; si++ {
		v.stack[si] = bytecode.c_nil_value
	}
	return v.execute()!
}

pub fn (v &VM) execute() !RunResult {
	frame := v.current_frame()

	$if @d.time_vm_run || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${v.config.wtrace.indent('*')} vm execute closure "${frame.closure.fun.name}" took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}

	// NOTE: the V host uses two `goto` labels here; W has no `goto`, so the dispatch is a
	// `for` loop - `continue` is V's `goto dispatch`, `return .unknown` is `goto dispatch_end`
	$if @d.debug_execution && @d.debug_frame {
		println('=== (FRAME) fn ${frame.closure.fun.name}() ==='@temp)
	}
	for frame.ip < frame.closure.fun.chunk.code.len {
		// frame.ip++ // NOTE: this is done in frame.read_X functions

		$if @d.debug_execution && @d.debug_stack {
			eprint('        |<')
			v.debug_print_stack()
			eprintln('')
		}
		$if @d.debug_execution && @d.debug_frame {
			disassemble_instruction(&frame.closure.fun.chunk, frame.ip)
		}
		instruction := bytecode.OpCode(frame.read_byte())
		match instruction {
			.spawn {
				// NOTE: W's VM support the `spwan`/`thread` syntax but executes synchronously
				thread_tid := frame.read_type_id()
				arg_count := frame.read_byte()
				callee := v.stack_peek(arg_count)!
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} ${callee.debug()} (run at the `spawn`)'@temp)
				}
				res := v.call_value(callee, int(arg_count), u64(0)) or {
					v.runtime_error('(${@code.file}:${@code.line}) error calling `spawn`ed function: ${err.msg()}'@error)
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
				dest_slot := frame.read_u32()
				ret_dest := if dest_slot != bytecode.c_no_frame_slot {
					v.frame_data_addr(frame, dest_slot)
				} else {
					u64(0)
				}
				fv := v.stack_peek(arg_count)!
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} ${fv.debug()}'@temp)
				}
				res := v.call_value(fv, int(arg_count), ret_dest) or {
					v.runtime_error('(${@code.file}:${@code.line}) error calling function: ${err.msg()}'@error)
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
				if frame.closure.fun.name == w.c_program_fn_ident && v.config.leave_stack_on_last_return {
					// leaving last stack frame
				} else {
					v.stack_ip = frame.bp - 1
					v.stack_push(bytecode.c_nil_value) // void functions (call_expr) leaves a NIL on the stack like every other expr
					$if @d.debug_execution {
						eprintln('${v.instruction_header(frame, instruction)} stack ip = ${frame.bp - 1}, stack << NIL'@temp)
					}
				}
				return .ok
			}
			.return_value {
				v.opt_res_active = false
				ra := v.return_aggregate(frame, v.stack_pop())
				frame = v.frame_pop()
				v.data_ip += ra.kept
				v.stack_ip = frame.bp - 1
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack ip = ${frame.bp - 1}, stack << ${ra.value.debug()}'@temp)
				}
				v.stack_push(ra.value)
				return .unknown
			}
			.return_err {
				v.opt_res_active = true
				ra := v.return_aggregate(frame, v.stack_pop())
				frame = v.frame_pop()
				v.data_ip += ra.kept
				v.stack_ip = frame.bp - 1
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} (option/result) stack ip = ${frame.bp - 1}, stack << ${ra.value.debug()}'@temp)
				}
				v.stack_push(ra.value)
				return .unknown
			}
			.return_none {
				v.opt_res_active = true
				frame = v.frame_pop()
				v.stack_ip = frame.bp - 1
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} (none) stack ip = ${frame.bp - 1}, stack << NIL'@temp)
				}
				v.stack_push(bytecode.c_nil_value)
				return .unknown
			}
			.return_propagate {
				ra := v.return_aggregate(frame, v.stack_pop())
				frame = v.frame_pop()
				v.data_ip += ra.kept
				v.stack_ip = frame.bp - 1
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} (propagate option/result=${v.opt_res_active}) stack ip = ${frame.bp - 1}, stack << ${ra.value.debug()}'@temp)
				}
				v.stack_push(ra.value)
				return .unknown
			}
			.clear_opt_res {
				v.opt_res_active = false
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} option/result cleared'@temp)
				}
			}
			.jump_if_no_opt_res {
				address := frame.read_u32()
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} option/result=${v.opt_res_active} -> ${address:04}'@temp)
				}
				if !v.opt_res_active {
					frame.ip = int(address)
				}
			}
			.closure {
				func := frame.read_constant()
				num_free := frame.read_byte()
				if func.type != .fn {
					v.runtime_error('(${@code.file}:${@code.line}) expected function constant, got ${func.type_name()} "${func.literal()}"'@error)
					return .runtime_error
				}

				// NOTE: so, yeah - closures are not really fun, even in software implementations.
				// This solution stores the captured values in the VM, which means that captured Values (and their indicies etc.)
				// needs to be maintained if the Closure ever leave the VM, after it is shutdown. Right now I can not see a reason
				// why it should be at all possible to "export" a closure - maybe streaming of programs over network? For now we use the VM...
				value := bytecode.c_nil_value
				if num_free == u8(0) {
					// No captured variables
					fun := func.as_fn()
					if fun.shared_closure == nil {
						// closure *without* captured variables can be "shared"
						fun.shared_closure = v.memory().alloc(bytecode.sizeof_closure())
						shared := bytecode.Closure{
							fun: *fun
						}
						mem.memcpy(fun.shared_closure, &shared, isize(bytecode.sizeof_closure()))
					}
					value = bytecode.code_object_value(.closure, fun.shared_closure)
				} else {
					// Has captured variables
					if int(num_free) > bytecode.c_closure_max_free {
						v.runtime_error('(${@code.file}:${@code.line}) closure captures ${int(num_free)} free variables, exceeds compile-time max ${bytecode.c_closure_max_free}. Bump `bytecode.c_closure_max_free`.'@error)
						return .runtime_error
					}
					slot := bytecode.FreeSlot{}
					for i := 0; i < int(num_free); i++ {
						si :: v.stack_ip - int(num_free) + i
						val := v.stack[si]
						if val.type == .agg {
							// closure stuff ... *sigh*
							size := v.memory().rt_types.size_of(val.type_id)
							copy := u64(v.config.allocator.alloc(u64(if size > 0 { size } else { 1 })))
							copy_aggregate(copy, val.addr(), size)
							val = bytecode.aggregate_value(copy, val.type_id)
						}
						slot.values[i] = val
					}
					v.stack_ip = v.stack_ip - int(num_free)
					index := v.first_freed_slot
					if index >= i32(0) {
						v.first_freed_slot = v.free_pool[index].next_freed
						if v.first_freed_slot < i32(0) {
							v.last_freed_slot = i32(-1)
						}
						slot.closure = v.free_pool[index].closure
						v.free_pool[index] = slot
					} else {
						index = i32(v.free_pool.len)
						slot.closure = v.config.allocator.alloc(u64(bytecode.sizeof_closure()))
						v.free_pool << slot
					}
					fun :: func.as_fn()
					closure := bytecode.Closure{
						fun:        *fun
						free_index: index
						free_count: num_free
					}
					mem.memcpy(slot.closure, &closure, isize(bytecode.sizeof_closure()))
					value = bytecode.code_object_value(.closure, slot.closure)
				}
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()}'@temp)
				}
				v.stack_push(value)
			}
			.call_ffi {
				ffi_fn := v.read_ffi_sym(frame) or { return .runtime_error }
				arg_count := frame.read_byte()
				dest_slot := frame.read_u32()
				if v.config.panic_as_error && ffi_fn.name == 'exit' {
					v.keep_panic_message('exit(${v.stack_peek(u8(0))!.numeric_to_i64()}) called'@error)
					return .runtime_error
				} else if ffi_fn.name == w.c_print_backtrace_fn {
					// builtin `__print_backtrace`
					if v.config.enable_backtrace {
						eprint(v.stack_trace())
					}
					v.stack_push(bytecode.c_nil_value)
				} else {
					ret_dest := if dest_slot != bytecode.c_no_frame_slot {
						v.frame_data_addr(frame, dest_slot)
					} else {
						u64(0)
					}
					if int(arg_count) > v.ffi_args.len {
						v.runtime_error('(${@code.file}:${@code.line}) FFI call has ${int(arg_count)} arguments which exceeds the compile-time max ${v.ffi_args.len}. Bump `VM.ffi_args` size.'@error)
						return .runtime_error
					}
					// restore original order (top of stack = last arg).
					for i := int(arg_count) - 1; i >= 0; i-- {
						v.ffi_args[i] = v.stack_pop()
					}
					$if @d.debug_execution {
						args := []string{@allocator: context.temp_allocator}
						for i in 0..int(arg_count) {
							args << v.ffi_args[i].debug()
						}
						eprintln('${v.instruction_header(frame, instruction)} ${ffi_fn.name} (${args})'@temp)
					}

					ffi_value := v.ffi.call(v.memory(), ffi_fn, &v.ffi_args, int(arg_count), ret_dest) or {
						v.runtime_error('(${@code.file}:${@code.line}) error calling FFI function "${ffi_fn.name}": ${err.msg()}'@error)
						return .runtime_error
					}
					v.stack_push(ffi_value)
				}
			}
			.c_callback {
				sig := v.memory().read_string(frame.read_constant().addr())
				callee := v.stack_pop()
				code := v.ffi.c_callback(v, callee, sig) or {
					v.runtime_error('(${@code.file}:${@code.line}) error making a C callback of ${callee.debug()}: ${err.msg()}'@error)
					return .runtime_error
				}
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} ${callee.debug()} -> C fn ${code}'@temp)
				}
				v.stack_push(bytecode.pointer_value(u64(code), v.memory().ptr_type_id(.unknown)))
			}
			.call_c_ptr {
				ffi_fn := v.read_ffi_sym(frame) or { return .runtime_error }
				arg_count := int(frame.read_byte())
				dest_slot := frame.read_u32()
				ret_dest := if dest_slot != bytecode.c_no_frame_slot { v.frame_data_addr(frame, dest_slot) } else { u64(0) }
				if arg_count > v.ffi_args.len {
					v.runtime_error('(${@code.file}:${@code.line}) C fn pointer call has ${arg_count} arguments which exceeds the max ${v.ffi_args.len}'@error)
					return .runtime_error
				}
				for i := arg_count - 1; i >= 0; i-- {
					v.ffi_args[i] = v.stack_pop()
				}
				callee := v.stack_pop()
				if callee.addr() == 0 {
					v.runtime_error('(${@code.file}:${@code.line}) call of a `nil` C fn pointer'@error)
					return .runtime_error
				}
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} ${callee.debug()} (${arg_count} args)'@temp)
				}
				result := v.ffi.call_ptr(v.memory(), ffi_fn, &void(callee.addr()), &v.ffi_args, arg_count, ret_dest) or {
					v.runtime_error('(${@code.file}:${@code.line}) error calling C fn pointer ${callee.debug()}: ${err.msg()}'@error)
					return .runtime_error
				}
				v.stack_push(result)
			}
			.read_ffi_var {
				ffi_sym := v.read_ffi_sym(frame) or { return .runtime_error }
				read := v.ffi.read_var(v.memory(), ffi_sym) or {
					v.runtime_error('(${@code.file}:${@code.line}) error reading FFI variable "${ffi_sym.name}": ${err.msg()}'@error)
					return .runtime_error
				}
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} ${ffi_sym.name} -> ${read.debug()}'@temp)
				}
				v.stack_push(read)
			}
			.write_ffi_var {
				ffi_sym := v.read_ffi_sym(frame) or { return .runtime_error }
				val_to_write := v.stack_pop()
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} ${ffi_sym.name} <- ${val_to_write.debug()}'@temp)
				}
				v.ffi.write_var(v.memory(), ffi_sym, val_to_write) or {
					v.runtime_error('(${@code.file}:${@code.line}) error writing FFI variable "${ffi_sym.name}": ${err.msg()}'@error)
					return .runtime_error
				}
			}
			.jump, .loop {
				address := frame.read_u32()
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} frame.ip = ${address:04}'@temp)
				}
				frame.ip = int(address)
			}
			.jump_if_false, .jump_if_true {
				index := int(frame.read_u32())
				a := v.stack_peek(u8(0))!
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} frame.ip = ${index}'@temp)
				}
				if a.kind() != .bool {
					v.runtime_error('(${@code.file}:${@code.line}) expected bool operand, got ${a.type_name()} "${a.literal()}"'@error)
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
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)}'@temp)
				}
				v.runtime_error('(${@code.file}:${@code.line}) unexpected ${instruction} instruction, it should always be patched at compile time'@error)
				return .runtime_error
			}
			.nil {
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << NIL'@temp)
				}
				v.stack_push(bytecode.c_nil_value)
			}
			.print {
				kind := ast.PrintKind(frame.read_byte())
				value := v.stack_pop()
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} ${value.debug()}'@temp)
				}
				text := v.format_value(value)
				if v.config.capture {
					v.output << text
				} else if v.config.std.has(.out) {
					match kind {
						.println { println(text) }
						.print { print(text) }
						.eprintln { eprintln(text) }
						.eprint { eprint(text) }
					}
				}
			}
			.constant {
				value := frame.read_constant()
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()}'@temp)
				}
				v.stack_push(value)
			}
			.add, .subtract, .multiply, .divide {
				b := v.stack_pop()
				a := v.stack_pop()

				if (instruction == .add || instruction == .subtract) && (a.type == .ptr || b.type == .ptr) {
					// Pointer arithmetic: Pointer +/- int
					result := if instruction == .add {
						v.memory().value_add(a, b)
					} else {
						a.subtract(b)
					}
					$if @d.debug_execution {
						op := if instruction == .add { '+' } else { '-' }
						eprintln('${v.instruction_header(frame, instruction)} stack << ${result.debug()} (${a.debug()} ${op} ${b.debug()})'@temp)
					}
					v.stack_push(result)
				} else if instruction == .add && (v.is_string(a) || v.is_string(b)) {
					// `'mon' + 'key'` is not valid W
					panic('(${@code.file}:${@code.line}) string concatenation with `+` is not valid W ("${a.debug()}" + "${b.debug()}") this should have been caught by the CAT...')
				} else {
					// Only numbers add here, string building goes through `__str_concat` in W.
					if !a.is_numeric() || !b.is_numeric() {
						op :: instruction.str().trim_string_left('.')
						v.runtime_error('(${@code.file}:${@code.line}) operands must both be numbers, got "${a.literal()} ${op} ${b.literal()}" (${a.type_name()} ${op} ${b.type_name()})'@error)
						return .runtime_error
					}
					match instruction {
						.add {
							$if @d.debug_execution {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${v.memory().value_add(a, b).debug()} (${a.debug()} + ${b.debug()})'@temp)
							}
							v.stack_push(v.memory().value_add(a, b))
						}
						.subtract {
							$if @d.debug_execution {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${a.subtract(b).debug()} (${a.debug()} - ${b.debug()})'@temp)
							}
							v.stack_push(a.subtract(b))
						}
						.multiply {
							$if @d.debug_execution {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${a.multiply(b).debug()} (${a.debug()} * ${b.debug()})'@temp)
							}
							v.stack_push(a.multiply(b))
						}
						.divide {
							$if @d.debug_execution {
								eprintln('${v.instruction_header(frame, instruction)} stack << ${a.divide(b).debug()} (${a.debug()} / ${b.debug()})'@temp)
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
				if !a.is_number_or_rune() || !b.is_number_or_rune() {
					v.runtime_error('(${@code.file}:${@code.line}) operands must both be numbers for bitwise/shift/mod operation'@error)
					return .runtime_error
				}
				match instruction {
					.bit_and { v.stack_push(a.bit_and(b)) }
					.bit_or { v.stack_push(a.bit_or(b)) }
					.bit_xor { v.stack_push(a.bit_xor(b)) }
					.shl { v.stack_push(a.shl(b)) }
					.shr { v.stack_push(a.shr(b)) }
					.ushr { v.stack_push(a.ushr(b)) }
					.mod {
						// float `%` has no host semantic to match; reject it
						if a.is_float() || b.is_float() {
							v.runtime_error('modulo needs integer operands')
							return .runtime_error
						}
						v.stack_push(a.remainder(b))
					}
					else { panic('unexpected instruction "${instruction}"') }
				}
				$if @d.debug_execution {
					top := v.stack_peek(u8(0)) or { bytecode.c_nil_value }
					eprintln('${v.instruction_header(frame, instruction)} stack << ${top.debug()} (${a.debug()} ${instruction} ${b.debug()})'@temp)
				}
			}
			.bit_not {
				a := v.stack_pop()
				if !a.is_number_or_rune() {
					v.runtime_error('(${@code.file}:${@code.line}) operand must be a number for bitwise NOT'@error)
					return .runtime_error
				}
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${a.bit_not().debug()} (~${a.debug()})'@temp)
				}
				v.stack_push(a.bit_not())
			}
			.not {
				a := v.stack_pop()
				if a.kind() != .bool {
					v.runtime_error('(${@code.file}:${@code.line}) expected bool operand, got "${a.literal()}" (${a.type_name()})'@error)
					return .runtime_error
				}
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${a.not().debug()} (!${a.debug()})'@temp)
				}
				v.stack_push(a.not())
			}
			.negate {
				if v.stack_peek(u8(0))!.kind() != .number {
					v.runtime_error('(${@code.file}:${@code.line}) operand must be a number got "!${v.stack_peek(u8(0))!.literal()}"'@error) // location is really the instruction *before* this...
					return .runtime_error
				}
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${v.stack_peek(u8(0))!.negate().debug()}'@temp)
				}
				v.stack_push(v.stack_pop().negate())
			}
			.true {
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << true'@temp)
				}
				v.stack_push(true)
			}
			.false {
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << false'@temp)
				}
				v.stack_push(false)
			}
			.eq {
				b := v.stack_pop()
				a := v.stack_pop()
				result := v.values_equal(a, b)
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${result} (${a.debug()} == ${b.debug()})'@temp)
				}
				v.stack_push(result)
			}
			.lt, .le, .gt, .ge {
				b := v.stack_pop()
				a := v.stack_pop()
				lexeme :: ordering_lexeme(instruction)
				if v.is_string(a) && v.is_string(b) {
					res :: v.strings_compare(a.addr(), b.addr())
					result := match instruction {
						.lt { res < 0 }
						.le { res <= 0 }
						.gt { res > 0 }
						.ge { res >= 0 }
						else { panic('(${@code.file}:${@code.line}) unexpected ordering OpCode "${instruction}"') }
					}
					$if @d.debug_execution {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${result} (${a.debug()} ${lexeme} ${b.debug()})'@temp)
					}
					v.stack_push(bytecode.value_of_bool(result))
				} else if !a.is_comparable_number() || !b.is_comparable_number() {
					// TODO: figure out if we should allow different types?
					v.runtime_error('(${@code.file}:${@code.line}) operands must both be numbers, got "${a.type_name()} ${lexeme} ${b.type_name()}"'@error)
					return .runtime_error
					// v.stack_push(Value(false))
				} else {
					result := match instruction {
						.lt { a.lt(b) }
						.le { a.le(b) }
						.gt { a.gt(b) }
						.ge { a.ge(b) }
						else { panic('(${@code.file}:${@code.line}) unexpected ordering OpCode "${instruction}"') }
					}
					$if @d.debug_execution {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${result.debug()} (${a.debug()} ${lexeme} ${b.debug()})'@temp)
					}
					v.stack_push(result)
				}
			}
			.pop {
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack -> ${v.stack_peek(u8(0))!.debug()}'@temp)
				}
				v.stack_pop()
			}
			.get_global {
				index := int(frame.read_short())
				value := v.globals[index]
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()}'@temp)
				}
				v.stack_push(value)
			}
			.set_global {
				index := int(frame.read_short())
				v.mark_global_written(index)
				value := v.stack_pop()
				v.globals[index] = value
				$if @d.debug_execution {
					eprint('${v.instruction_header(frame, instruction)}'@temp)
					for i in 0..index + 1 {
						eprint('[ ${i}: '@temp)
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
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${local.debug()} <- stack[${frame.bp}+${slot}=${stack_index}]'@temp)
				}
				if stack_index >= v.stack_ip {
					eprintln('WARNING .${instruction} invalid stack access ${stack_index} >= ${v.stack_ip}')
				}
				v.stack_push(local)
			}
			.set_local {
				slot := frame.read_short()
				local := v.stack_pop()
				stack_index :: frame.bp + int(slot)
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack[${frame.bp}+${slot}=${stack_index}] = ${local.debug()}'@temp)
				}
				if stack_index > v.stack_ip {
					eprintln('WARNING .${instruction} invalid stack access ${stack_index} > ${v.stack_ip}')
				}
				v.stack[stack_index] = local
			}
			.frame_addr {
				slot := frame.read_u32()
				addr := v.frame_data_addr(frame, slot)
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} &frame slot ${slot} -> 0x${addr.hex()}'@temp)
				}
				v.stack_push(bytecode.pointer_value(addr, u16(bytecode.c_rt_none)))
			}
			.global_addr {
				slot := frame.read_u32()
				global_slots :: v.memory().global_slots
				if slot >= u32(global_slots.len) || global_slots[slot].offset >= v.globals_data_size {
					v.runtime_error('(${@code.file}:${@code.line}) global slot ${slot} is outside the ${v.globals_data_size} byte globals region'@error)
					return .runtime_error
				}
				addr := u64(v.globals_data) + u64(global_slots[slot].offset)
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} &global slot ${slot} -> 0x${addr.hex()}'@temp)
				}
				v.stack_push(bytecode.pointer_value(addr, u16(bytecode.c_rt_none)))
			}
			.sret_addr {
				if frame.sret == 0 {
					v.runtime_error('(${@code.file}:${@code.line}) "${frame.closure.fun.name}" returns an aggregate but the caller gave no destination'@error)
					return .runtime_error
				}
				v.stack_push(bytecode.pointer_value(frame.sret, u16(bytecode.c_rt_none)))
			}
			.field {
				type_id := frame.read_type_id()
				offset := v.memory().rt_types.types[type_id].fields[frame.read_short()].offset
				base := v.stack_pop()
				if base.is_null() {
					v.runtime_error('(${@code.file}:${@code.line}) field access through a null pointer in "${frame.closure.fun.name}" at ip ${frame.ip} (offset ${offset}, stack had ${base.debug()})'@error)
					return .runtime_error
				}
				v.stack_push(bytecode.pointer_value(base.addr() + u64(offset), u16(bytecode.c_rt_none)))
			}
			.elem {
				stride := v.memory().rt_types.stride_of(frame.read_type_id())
				index := v.stack_pop()
				base := v.stack_pop()
				if base.is_null() {
					v.runtime_error('(${@code.file}:${@code.line}) element access through a null pointer in "${frame.closure.fun.name}" at ip ${frame.ip}'@error)
					return .runtime_error
				}
				v.stack_push(bytecode.pointer_value(base.addr() + u64(index.numeric_to_i64()) * u64(stride), u16(bytecode.c_rt_none)))
			}
			.size_of {
				v.stack_push(bytecode.value_of(int(v.memory().rt_types.types[frame.read_type_id()].size)))
			}
			.offset_of {
				type_id := frame.read_type_id()
				field_offset := v.memory().rt_types.types[type_id].fields[frame.read_short()].offset
				v.stack_push(bytecode.value_of(int(field_offset)))
			}
			.array_index {
				elem_tid := frame.read_type_id()
				index := v.stack_pop()
				arr := v.stack_pop()
				addr := v.array_elem_addr(arr, int(index.numeric_to_i64()), elem_tid) or {
					if err.code == c_err_code_index_out_of_range {
						v.w_panic(err.msg())
					}
					v.runtime_error('(${@code.file}:${@code.line}) ${err.msg()}'@error)
					return .runtime_error
				}
				v.stack_push(bytecode.pointer_value(addr, u16(bytecode.c_rt_none)))
			}
			.load {
				type_id := frame.read_type_id()
				addr := v.stack_pop()
				if addr.is_null() {
					v.runtime_error('(${@code.file}:${@code.line}) can not read through a null pointer in "${frame.closure.fun.name}" at ip ${frame.ip} (reading a "${v.memory().rt_types.get(type_id).ident}", stack had ${addr.debug()})'@error)
					return .runtime_error
				}
				value := v.load_value(addr.addr(), type_id)
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()} <- 0x${addr.addr().hex()}'@temp)
				}
				v.stack_push(value)
			}
			.store {
				type_id := frame.read_type_id()
				value := v.stack_pop()
				addr := v.stack_pop()
				if addr.is_null() {
					v.runtime_error('(${@code.file}:${@code.line}) can not write through a null pointer in "${frame.closure.fun.name}" at ip ${frame.ip} (dbp=${frame.dbp} data_size=${frame.closure.fun.data_size} value=${value.debug()})'@error)
					return .runtime_error
				}
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} 0x${addr.addr().hex()} = ${value.debug()}'@temp)
				}
				v.store_value(addr.addr(), type_id, value)
			}
			.copy {
				type_id := frame.read_type_id()
				src := v.stack_pop()
				dst := v.stack_pop()
				if dst.is_null() || src.is_null() {
					v.runtime_error('(${@code.file}:${@code.line}) can not copy through a null pointer in "${frame.closure.fun.name}" at ip ${frame.ip}'@error)
					return .runtime_error
				}
				copy_aggregate(dst.addr(), src.addr(), v.memory().rt_types.size_of(type_id))
			}
			.zero {
				slot := frame.read_u32()
				mem.memset(&void(v.frame_data_addr(frame, slot)), 0, isize(frame.closure.fun.frame_slots[slot].size))
			}
			.dup {
				top := v.stack_peek(u8(0)) or {
					v.runtime_error('(${@code.file}:${@code.line}) .dup on an empty stack'@error)
					return .runtime_error
				}
				v.stack_push(top)
			}
			.get_free {
				free_index := frame.read_byte()
				cl :: frame.closure
				if int(free_index) >= int(cl.free_count) || cl.free_index < i32(0) {
					panic('could not get free value at index ${int(free_index)} (count: ${int(cl.free_count)})')
				}
				val := v.free_pool[cl.free_index].values[free_index]
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${val}'@temp)
				}
				v.stack_push(val)
			}
			.set_free {
				free_index := frame.read_byte()
				cl :: frame.closure
				if int(free_index) >= int(cl.free_count) || cl.free_index < i32(0) {
					panic('could not set free value at index ${int(free_index)} (count: ${int(cl.free_count)})')
				}
				val := v.stack_pop()
				old :: v.free_pool[cl.free_index].values[free_index]
				if old.type == .agg {
					// closure owns memory of captured aggregate (see `.closure`)
					copy_aggregate(old.addr(), val.addr(), v.memory().rt_types.size_of(old.type_id))
				} else {
					v.free_pool[cl.free_index].values[free_index] = val
				}
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} free[${int(free_index)}] = ${val}'@temp)
				}
			}
			.closure_free {
				val := v.stack_pop()
				if val.type == .closure {
					cl := val.as_closure()
					if cl.free_index == i32(bytecode.c_closure_freed) {
						v.w_panic('closure freed twice')
					}
					if cl.free_index >= i32(0) {
						index :: cl.free_index
						v.free_closure_values(int(index))
						cl.free_index = i32(bytecode.c_closure_freed)
						if v.last_freed_slot >= i32(0) {
							v.free_pool[v.last_freed_slot].next_freed = index
						} else {
							v.first_freed_slot = index
						}
						v.last_freed_slot = index
					}
				}
			}
			.current_closure {
				cur :: v.current_frame()
				value := v.closure_value(cur.closure)
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${value.debug()}'@temp)
				}
				v.stack_push(value)
			}
			.get_context {
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << context'@temp)
				}
				v.stack_push(frame.context)
			}
			.context_push {
				save_slot := frame.read_u32()
				if frame.context.type == .agg {
					dst := v.frame_data_addr(frame, save_slot)
					copy_aggregate(dst, frame.context.addr(), v.memory().rt_types.size_of(frame.context.type_id))
					frame.context_stack << bytecode.aggregate_value(dst, frame.context.type_id)
				} else {
					frame.context_stack << frame.context
				}
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} saved context (depth: ${frame.context_stack.len})'@temp)
				}
			}
			.context_pop {
				_ = frame.read_u32()
				saved := frame.context_stack.pop()
				if saved.type == .agg && frame.context.type == .agg {
					// `push_context` restores values, storage never moves
					copy_aggregate(frame.context.addr(), saved.addr(), v.memory().rt_types.size_of(saved.type_id))
				} else {
					frame.context = saved
				}
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} restored context (depth: ${frame.context_stack.len})'@temp)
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
				match int(kind) {
					0 { frame.cur_line = int(value) }
					1 { frame.cur_col = int(value) }
					2 { frame.cur_source = w.InputId(value) }
					else {}
				}
			}
			.cast {
				target_byte := frame.read_byte()
				is_ref := frame.read_byte() != u8(0)
				target := types.Prim(target_byte)
				raw := v.stack_pop()
				if raw.type == .ptr || raw.type == .agg {
					if is_ref {
						ptr := bytecode.pointer_value(raw.addr(), v.memory().ptr_type_id(target))
						$if @d.debug_execution {
							eprintln('${v.instruction_header(frame, instruction)} stack << ${ptr.debug()} (&${target.str().trim_string_left('.')})'@temp)
						}
						v.stack_push(ptr)
						continue
					}
					addr_val := bytecode.value_of(u64(raw.addr())).cast_to(target)
					$if @d.debug_execution {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${addr_val.debug()} (${target.str().trim_string_left('.')} from an address)'@temp)
					}
					v.stack_push(addr_val)
					continue
				}
				if raw.type == .nil && is_ref {
					ptr := bytecode.pointer_value(u64(0), v.memory().ptr_type_id(target))
					$if @d.debug_execution {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${ptr.debug()} (&${target.str().trim_string_left('.')} nil pointer)'@temp)
					}
					v.stack_push(ptr)
					continue
				}
				if is_ref && raw.is_integer() {
					ptr := bytecode.pointer_value(raw.numeric_to_u64(), v.memory().ptr_type_id(target))
					$if @d.debug_execution {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${ptr.debug()} (&${target.str().trim_string_left('.')} from a ${raw.type_name()} address)'@temp)
					}
					v.stack_push(ptr)
					continue
				}
				if is_ref && (raw.type == .closure || raw.type == .fn) {
					ptr := bytecode.pointer_value(raw.addr(), v.memory().ptr_type_id(target))
					$if @d.debug_execution {
						eprintln('${v.instruction_header(frame, instruction)} stack << ${ptr.debug()} (&${target.str().trim_string_left('.')} from ${raw.type_name()})'@temp)
					}
					v.stack_push(ptr)
					continue
				}
				// An enum value *is* its backing integer in a slot, there is nothing to unwrap.
				val := raw
				if !val.is_numeric() && val.type != .rune {
					v.runtime_error('(${@code.file}:${@code.line}) cast operand must be numeric, got "${val.type_name()}"'@error)
					return .runtime_error
				}
				casted := val.cast_to(target)
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${casted.debug()} (${target.str().trim_string_left('.')} from ${val.debug()})'@temp)
				}
				v.stack_push(casted)
			}
			.reinterpret {
				target := types.Prim(frame.read_byte())
				raw := v.stack_pop()
				reintp_ptr := raw.reinterpret_to(target)
				$if @d.debug_execution {
					eprintln('${v.instruction_header(frame, instruction)} stack << ${reintp_ptr.debug()} (${target.str().trim_string_left('.')} reinterpret from ${raw.type_name()})'@temp)
				}
				v.stack_push(reintp_ptr)
			}
		}
		$if @d.debug_execution && @d.debug_stack {
			eprint('        |>')
			v.debug_print_stack()
			eprintln('\n        |')
		}
	}
	return .unknown
}

fn (v &VM) debug_print_stack() {
	for i in 0..v.stack_ip {
		eprint('[ ')
		eprint(v.stack[i].literal().replace('\n', ' ', context.temp_allocator))
		eprint(' ]')
	}
}

pub fn (v &VM) stack_dump() {
	println('=== stack dump ===')
	for i in 0..v.stack_ip {
		value := v.stack[i]
		print('[ ')
		print(value.literal())
		print(' ]')
	}
	println('===')
}

pub fn (v &VM) disassemble(name string, chunk bytecode.Chunk) {
	eprintln('== ${name} ==')
	offset := 0
	for offset < chunk.code.len {
		offset = disassemble_instruction(&chunk, offset)
	}
	$if !@d.debug_execution {
		eprintln('(pass `-d debug_execution` for full execution traces)')
	}
}

pub fn disassemble_instruction(chunk &bytecode.Chunk, offset int) int {
	code := chunk.code[offset]
	instruction := bytecode.OpCode(code)

	line_info :: '   |'

	iss :: bytecode.instruction_size(instruction)
	match instruction {
		.loop {
			address := chunk.read_u32_from(offset + 1)
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction} ${offset:04} -> ${address:04}')
			// sign := -1
			// mut jump := u16(u16(chunk.code[offset + 1]) << 8)
			// jump |= chunk.code[offset + 2]
			// eprintln('${offset:04} ${line_info} ${instruction_size} (${code:02}).${instruction} ${offset} -> ${
			// 	offset + 3 + sign * jump}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			// return offset + 1 + 2
		}
		.closure {
			constant_index := int(chunk.read_u32_from(offset + 1))
			constant_value := chunk.constants[constant_index]
			constant := constant_value.literal()
			free_variable_index := chunk.code[offset + 5]
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}:${constant_index} -> "${constant}" [${int(free_variable_index)}]')
		}
		.call_ffi, .call_c_ptr {
			constant_index := int(chunk.read_u32_from(offset + 1))
			constant_value := chunk.constants[constant_index]
			constant := constant_value.literal()
			arg_count := chunk.code[offset + 5]
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}:${constant_index} -> "${constant}" (${int(arg_count)})')
		}
		.read_ffi_var, .write_ffi_var {
			constant_index := int(chunk.read_u32_from(offset + 1))
			constant_value := chunk.constants[constant_index]
			constant := constant_value.literal()
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}:${constant_index} -> "${constant}"')
		}
		.jump, .jump_if_false, .jump_if_true, .jump_if_no_opt_res {
			address :: chunk.read_u32_from(offset + 1)
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction} ${offset:04} -> ${address:04}')
			// printf('%-16s %4d -> %d\n', name, offset, offset + 3 + sign * jump)
			// return offset + 1 + 2
		}
		.return, .return_value, .return_err, .return_none, .return_propagate, .clear_opt_res, .loop_end, .code_end {
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}')
			// return offset + 1
		}
		.get_local, .set_local {
			direction :: if instruction == .get_local { '<-' } else { '->' }
			slot := chunk.read_u16_from(offset + 1)

			// printf("%-16s %4d\n", name, slot);
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}:${slot} ${direction} index:${slot}')
			// return offset + 1 + 1
		}
		.frame_addr, .global_addr, .c_callback {
			value := chunk.read_u32_from(offset + 1)
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}:${value}')
		}
		.field, .offset_of {
			type_id := chunk.read_u16_from(offset + 1)
			field_index := chunk.read_u16_from(offset + 3)
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction} type:${type_id} field:${field_index}')
		}
		.load, .store, .copy, .array_index, .elem, .size_of {
			type_id := chunk.read_u16_from(offset + 1)
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction} type:${type_id}')
		}
		.zero {
			slot :: chunk.read_u32_from(offset + 1)
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction} frame slot ${slot}')
		}
		.context_push, .context_pop {
			save_slot :: chunk.read_u32_from(offset + 1)
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction} save:${save_slot}')
		}
		.get_free, .set_free {
			index := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}:${int(index)}')
		}
		.call {
			constant_index := chunk.code[offset + 1]
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}(num args: ${int(constant_index)})')
		}
		.spawn {
			type_id :: chunk.read_u16_from(offset + 1)
			arg_count := chunk.code[offset + 3]
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}(thread type: ${type_id}, num args: ${int(arg_count)})')
		}
		.constant {
			constant_index :: int(chunk.read_u32_from(offset + 1))
			constant_value := chunk.constants[constant_index]
			constant :: constant_value.literal()
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}:${constant_index} -> "${constant}"')
		}
		.get_context, .context_init_end, .builtin_end, .sret_addr, .dup {
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}')
		}
		.get_global, .set_global {
			index :: chunk.read_u16_from(offset + 1)
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}:globals[${index}]')
			// return offset + 1 + 1
		}
		.debug {
			kind := chunk.code[offset + 1]
			value :: u16((u16(chunk.code[offset + 2]) << 8) | chunk.code[offset + 3])
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction} kind:${int(kind)} value:${value}')
		}
		.print {
			kind :: ast.PrintKind(chunk.code[offset + 1])
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction} kind:${kind}')
		}
		.cast {
			target := types.Prim(chunk.code[offset + 1])
			is_ref :: chunk.code[offset + 2] != u8(0)
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction} -> ${target} is_ref:${is_ref}')
		}
		.reinterpret {
			target :: types.Prim(chunk.code[offset + 1])
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction} -> ${target}')
		}
		.nil, .eq, .gt, .lt, .le, .ge, .add, .subtract, .multiply, .divide, .bit_and, .bit_or, .bit_xor, .bit_not, .shl, .shr, .ushr, .mod, .not, .negate, .true, .false, .pop, .current_closure, .closure_free {
			eprintln('${offset:04} ${line_info} ${iss} (${int(code):02}).${instruction}')
			// return offset + 1
		}
	}
	return offset + iss
}

fn (v &VM) instruction_header(frame &Frame, instruction bytecode.OpCode) string {
	iss :: bytecode.instruction_size(instruction)
	comp_or_run_time :: match v.config.wtrace.stage {
		.run_time { 'RT' }
		.compile_time { 'CT' }
	}
	indent :: ' '.repeat(int(v.config.wtrace.level))
	return '${indent}${frame.ip - iss:04} ${comp_or_run_time} | ${iss} (${int(instruction):02})${instruction}'
}

struct ReturnAggregateRetRes {
	value bytecode.Value
	kept  u32
}
