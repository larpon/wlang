// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.bytecode
$import w.types

// HostCaller calls functions of a W program loaded into a W VM from.
// Calls are made through handles like, for example, Wren.
// NOTE: All values crossing between host and VM are *copies* (and has the same layout as the equivalent host types)
// NOTE: The VM currently runs in the *calling* process
pub struct HostCaller {
	machine     &VM = nil
	program     bytecode.Closure // program closure
	context     &u8 = nil // copy of program `context` *after* globals are initialized (`nil` if unused)
	context_tid u16
	handles     []u64 // closures of call handles (`0` if released)
	allocator   mem.Allocator
}

// HostArg represents a host value passed to function of a `HostCaller.program`
// See also: `host_arg`
pub struct HostArg {
	type_name string
	kind      TypeInfoKind
	size      int
	data      &void = nil
}

// HostHandle is a fn of a `HostCaller.program`.
// See also: `make_call_handle`
// See also: `make_fn_handle`
// NOTE: HostHandle is valid until `HostCaller.release_handle` or `HostCaller.free` has been called
pub struct HostHandle {
	id u32 // `0` == no handle/invalid
}

enum Direction {
	to_host
	to_vm
}

// new_host_caller initialize globals of `program`, loaded into VM `machine`.
// NOTE: free the returned `HostCaller` instance with `HostCaller.free`
pub fn new_host_caller(machine &VM, program bytecode.Closure, a mem.Allocator) !&HostCaller {
	al := __pick_allocator(a, context.@allocator)
	c := &HostCaller{
		machine:    machine
		program:    program
		handles:    []u64{@allocator: al}
		allocator:  al
		@allocator: al
	}
	machine.stack_push(machine.closure_value(c.program))
	machine.call(&c.program, 0) or {
		c.free()
		return err
	}
	result := machine.execute() or {
		msg := c.failure_text(err.msg())
		c.free()
		return error('initializing program globals failed: ${msg}'@error)
	}
	if result == .runtime_error {
		msg := c.failure_text('')
		c.free()
		return error('initializing program globals failed: ${msg}'@error)
	}
	// frame of program is gone but `context` is still in the stack until the next call!
	program_context := machine.frames[0].context
	if program_context.type == .agg {
		size := machine.memory().rt_types.size_of(program_context.type_id)
		c.context = &u8(al.alloc(u64(size)))
		mem.memcpy(c.context, &void(program_context.addr()), isize(size))
		c.context_tid = program_context.type_id
	}
	return c
}

// free frees `c`
// NOTE: the VM of `c` is NOT freed!
pub fn (c &HostCaller) free() {
	al := c.allocator
	if c.context != nil {
		al.free(c.context)
	}
	c.handles.free()
	al.free(c)
}

// host_arg returns argument of `value` copied to the VM.
// NOTE: structs are also passed as copies which functions may take as both `T` or `&T`!
pub fn host_arg(value &$T) HostArg {
	return HostArg{
		type_name: $typeof(T).name
		kind:      $typeof(T).kind
		size:      $sizeof(T)
		data:      value
	}
}

// make_call_handle returns handle of function `fn_name`, or an error.
pub fn (c &HostCaller) make_call_handle(fn_name string) !HostHandle {
	// TODO: this is arguably slow but program functions are compiled *after* imported modules so program functions are last ...
	found := &bytecode.Fn(nil)
	for constant in c.program.fun.chunk.constants {
		if constant.type == .fn && constant.as_fn().name == fn_name {
			found = constant.as_fn()
		}
	}
	if found == nil {
		return error('program has no function `${fn_name}`'@error)
	}
	value := c.machine.closure_value(bytecode.Closure{
		fun: *found
	})
	return c.add_handle(value.addr())
}

// make_fn_handle returns handle of function `fn_value`.
// NOTE: a function value in a result of a call refers to VM code so host should only call it through a handle
pub fn (c &HostCaller) make_fn_handle(fn_value $F) !HostHandle {
	$if $typeof(F).kind != TypeInfoKind.fn {
		$error('HostCaller.make_fn_handle: argument must be a function value')
	}
	addr := u64($to.<usize>(&fn_value))
	if addr == 0 {
		return error('`nil` function value has no handle')
	}
	if !c.is_closure(addr) {
		return error('function value is not a function of the program')
	}
	return c.add_handle(addr)
}

// release_handle releases `handle`.
pub fn (c &HostCaller) release_handle(handle HostHandle) {
	if handle.id > 0 && handle.id <= u32(c.handles.len) {
		c.handles[handle.id - 1] = 0
	}
}

// call calls program function `handle` with `args`.
// call returns the result as a *copy* to the host caller as `R`.
// NOTE: functions returning `!R` or `?R` currently give the error or `none` value *as an error*
// `panic`, `assert` or VM errors insides the call is returned as source code errors so the host does not exit
// it's process on internal VM errors
pub fn (c &HostCaller) call(handle HostHandle, args ...HostArg) !$R {
	callee := bytecode.code_object_value(.closure, &void(c.closure_of(handle)!))
	name := callee.as_closure().fun.name
	out := R{}
	c.call_value(name, callee, args, &out, $typeof(R).name, $typeof(R).kind, $sizeof(R))!
	return out
}

fn (c &HostCaller) add_handle(addr u64) HostHandle {
	c.handles << addr
	return HostHandle{
		id: u32(c.handles.len)
	}
}

fn (c &HostCaller) closure_of(handle HostHandle) !u64 {
	if handle.id == 0 || handle.id > u32(c.handles.len) || c.handles[handle.id - 1] == 0 {
		return error('handle is released or not a valid handle of this caller')
	}
	return c.handles[handle.id - 1]
}

fn (c &HostCaller) is_closure(addr u64) bool {
	for block in c.machine.memory().blocks {
		if u64(block) == addr {
			return true
		}
	}
	return false
}

// failure_text returns the message of `panic` or other VM errors of failed calls, or `fallback`.
fn (c &HostCaller) failure_text(fallback string) string {
	machine := c.machine
	if machine.panic_message != '' {
		return machine.panic_message.clone(context.error_allocator)
	}
	if machine.errors.len > 0 {
		return machine.errors[machine.errors.len - 1].text.clone(context.error_allocator)
	}
	if fallback != '' {
		return fallback
	}
	return 'unknown VM error'
}

// call_value calls `callee` with `args` and copies to `result` with `result_name` of `result_size` bytes.
fn (c &HostCaller) call_value(fn_name string, callee bytecode.Value, args []HostArg, result &void, result_name string, result_kind TypeInfoKind, result_size int) ! {
	machine := c.machine
	saved_stack_ip := machine.stack_ip
	saved_frames_index := machine.frames_index
	saved_data_ip := machine.data_ip
	arg_blocks := []&void{@allocator: c.allocator}
	// sret destination should be large enough for the result and an `IError`
	ret_size := if result_size > $sizeof(IError) { result_size } else { $sizeof(IError) }
	ret_dest := c.allocator.alloc(u64(ret_size))
	mem.memset(ret_dest, 0, isize(ret_size))
	defer {
		for block in arg_blocks {
			c.allocator.free(block)
		}
		arg_blocks.free()
		c.allocator.free(ret_dest)
		machine.stack_ip = saved_stack_ip
		machine.frames_index = saved_frames_index
		machine.data_ip = saved_data_ip
		machine.opt_res_active = false
		machine.errors.clear()
		if machine.panic_message != '' {
			machine.config.allocator.free(machine.panic_message.str)
			machine.panic_message = ''
		}
	}
	values := []bytecode.Value{cap: args.len, @allocator: context.temp_allocator}
	for i, a in args {
		values << c.arg_value(a, &arg_blocks) or { return error('${fn_name}: argument ${i + 1}: ${err.msg()}'@error) }
	}
	c.push_host_frame()!
	machine.stack_push(callee)
	for value in values {
		machine.stack_push(value)
	}
	call_result := machine.call_value(callee, int(values.len), u64(ret_dest)) or {
		return error('${fn_name}: ${c.failure_text(err.msg())}'@error)
	}
	if call_result == .runtime_error {
		return error('${fn_name}: ${c.failure_text('')}'@error)
	}
	value := machine.stack_pop()
	if machine.opt_res_active {
		if value.type == .agg {
			returned := c.error_of(fn_name, value)
			return error(returned.message, code: returned.code)
		}
		return error('${fn_name} returned `none`'@error)
	}
	c.copy_result(value, result, result_name, result_kind, result_size) or {
		return error('${fn_name}: ${err.msg()}'@error)
	}
}

fn (c &HostCaller) push_host_frame() ! {
	machine := c.machine
	host := bytecode.Closure{
		fun: bytecode.Fn{
			name: '<host>'
		}
	}
	frame := machine.new_frame(&host, machine.stack_ip)!
	if c.context != nil {
		frame.context = bytecode.aggregate_value(u64(c.context), c.context_tid)
	}
	machine.frame_push(frame)
}

// error_of returns error `IError` value `value` of `fn_name` as a host error.
fn (c &HostCaller) error_of(fn_name string, value bytecode.Value) IError {
	rt := c.machine.memory().rt_types.get(value.type_id)
	message_field := rt.field('message') or {
		return IError{
			message: '${fn_name} returned an error'@error
		}
	}
	code_field := rt.field('code') or {
		return IError{
			message: '${fn_name} returned an error'@error
		}
	}
	message := c.machine.memory().read_string(value.addr() + u64(message_field.offset))
	return IError{
		message: message.clone(context.error_allocator)
		code:    $to.<int>(&void(value.addr() + u64(code_field.offset)))
	}
}

// arg_value returns the `a` VM value.
// NOTE: aggregates are copied into memory added to `blocks`.
fn (c &HostCaller) arg_value(a HostArg, blocks &[]&void) !bytecode.Value {
	if a.kind == .primitive || a.kind == .enum {
		return bytecode.read_native_primitive(a.data, c.prim_of(a.type_name, a.kind, a.size)!)
	}
	if a.kind == .rune {
		return bytecode.value_of(rune($to.<u32>(a.data)))
	}
	tid := c.type_id_of(a.type_name, a.size)!
	rt := c.machine.memory().rt_types.get(tid)
	if rt.kind.is_aggregate() {
		copy := c.allocator.alloc(u64(rt.size))
		blocks << copy
		c.copy_value(&u8(copy), &u8(a.data), tid, .to_vm, blocks)!
		return bytecode.aggregate_value(u64(copy), tid)
	}
	return error('type `${a.type_name}` can not be passed to the VM'@error)
}

// copy_result copies VM result `value` to `result` with `result_name` of `result_size` bytes.
fn (c &HostCaller) copy_result(value bytecode.Value, result &void, result_name string, result_kind TypeInfoKind, result_size int) ! {
	if value.type == .agg {
		rt := c.machine.memory().rt_types.get(value.type_id)
		if rt.ident != result_name || int(rt.size) != result_size {
			return error('result is a `${rt.ident}` (${rt.size} bytes), not a `${result_name}` (${result_size} bytes)'@error)
		}
		c.copy_value(&u8(result), &u8(value.addr()), value.type_id, .to_host, []&void{})!
		return
	}
	if result_kind == .fn || result_kind == .pointer {
		return error('a `${result_name}` result is not supported'@error)
	}
	if result_kind == .rune {
		*&u32(result) = u32(value.as_rune())
		return
	}
	if result_kind == .primitive || result_kind == .enum {
		bytecode.write_native_primitive(result, c.prim_of(result_name, result_kind, result_size)!, value)
		return
	}
	return error('result is not `${result_name}`'@error)
}

fn (c &HostCaller) prim_of(name string, kind TypeInfoKind, size int) !types.Prim {
	if kind == .enum {
		tid := c.type_id_of(name, size)!
		return c.machine.memory().rt_types.get(tid).prim
	}
	prim := types.prim_from_ident(name)
	if prim == .unknown {
		return error('`${name}` is not a primitive type'@error)
	}
	return prim
}

// type_id_of returns the runtime type id of host type `name` of `size` bytes in the VM.
fn (c &HostCaller) type_id_of(name string, size int) !u16 {
	rtt := &c.machine.memory().rt_types
	for i, rt in rtt.types {
		if rt.ident == name && int(rt.size) == size && rt.kind != .none {
			return u16(i)
		}
	}
	return error('program does not use type `${name}`'@error)
}

// copy_value copies VM type `tid` value from `src` to `dst`.
// Copies to the VM are added to `blocks`
// NOTE: arrays and maps currently does NOT an allocator, which means the VM code can not grow them unless they are cloned into VM memory first!
fn (c &HostCaller) copy_value(dst &u8, src &u8, tid u16, direction Direction, blocks &[]&void) ! {
	rt := c.machine.memory().rt_types.get(tid)
	match rt.kind {
		.prim, .rune, .enum, .nil, .void {
			mem.memcpy(dst, src, isize(rt.size))
		}
		.string {
			s := *&string(src)
			copy := &u8(c.alloc_for(direction, u64(s.len) + 1, blocks))
			if s.len > 0 {
				mem.memcpy(copy, s.str, isize(s.len))
			}
			copy[s.len] = u8(0)
			*&string(dst) = string{
				str: copy
				len: s.len
			}
		}
		.struct {
			for f in rt.fields {
				c.copy_value(dst + f.offset, src + f.offset, f.type_id, direction, blocks) or {
					return error('field `${f.name}` of `${rt.ident}`: ${err.msg()}'@error)
				}
			}
		}
		.fixed_array {
			if rt.len > 0 {
				stride := rt.size / rt.len
				for i := u32(0); i < rt.len; i++ {
					c.copy_value(dst + i * stride, src + i * stride, rt.elem, direction, blocks)!
				}
			}
		}
		.array {
			from := *&array(src)
			elem_size := c.machine.memory().rt_types.size_of(rt.elem)
			data := &u8(nil)
			if from.len > 0 {
				data = &u8(c.alloc_for(direction, u64(from.len) * u64(elem_size), blocks))
				for i := 0; i < from.len; i++ {
					c.copy_value(data + i * int(elem_size), &u8(from.data) + i * int(elem_size), rt.elem, direction, blocks)!
				}
			}
			*&array(dst) = array{
				data:      data
				len:       from.len
				cap:       from.len
				elem_size: from.elem_size
				elem_type: from.elem_type
				allocator: if direction == .to_host { c.allocator } else { mem.Allocator{} }
			}
		}
		.fn {
			addr := bytecode.read_native_ptr(src)
			if direction == .to_vm && addr != 0 && !c.is_closure(addr) {
				return error('a function value, that is not a function of the program, can not be passed to the VM')
			}
			bytecode.write_native_ptr(dst, addr)
		}
		.ptr {
			if bytecode.read_native_ptr(src) != 0 {
				return error('references like `${rt.ident}` can not be copied. Only `nil` can'@error)
			}
			bytecode.write_native_ptr(dst, 0)
		}
		.union {
			if c.has_references(tid) {
				return error('the types (like `${rt.ident}`) unions, strings, arrays and maps containing references and function values can not be copied'@error)
			}
			// NOTE: the active field is not known so bytes are just same for all fields
			mem.memcpy(dst, src, isize(rt.size))
		}
		.map {
			c.copy_map(dst, src, &rt, direction, blocks)!
		}
		.none {
			return error('a value of unknown type can not be copied')
		}
	}
}

// copy_map copies map `src` of VM type `rt` to `dst`, entry by entry, with copies of all keys and values.
// NOTE: A copy to the VM has its buffers added to `blocks` and no allocator so VM code can not currently add entries :(
fn (c &HostCaller) copy_map(dst &u8, src &u8, rt &bytecode.RtType, direction Direction, blocks &[]&void) ! {
	from := &map(src)
	to := __new_map_alloc(from.key_bytes, from.value_bytes, from.key_kind, c.allocator)
	key := &u8(c.allocator.alloc(u64(from.key_bytes)))
	value := &u8(c.allocator.alloc(u64(from.value_bytes)))
	defer {
		c.allocator.free(key)
		c.allocator.free(value)
	}
	for i := 0; i < __map_kv_len(from); i++ {
		if !__map_kv_has_index(from, i) {
			continue
		}
		c.copy_value(key, &u8(__map_kv_key(from, i)), rt.map_key, direction, blocks) or {
			__map_free(&to)
			return error('key of `${rt.ident}`: ${err.msg()}'@error)
		}
		c.copy_value(value, &u8(__map_kv_value(from, i)), rt.elem, direction, blocks) or {
			__map_free(&to)
			return error('value of `${rt.ident}`: ${err.msg()}'@error)
		}
		__map_set(&to, key, value)
	}
	if direction == .to_vm {
		for buffer in [&void(to.metas), to.key_values.keys, to.key_values.values, &void(to.key_values.all_deleted)] {
			if buffer != nil {
				blocks << buffer
			}
		}
		to.allocator = mem.Allocator{}
		to.key_values.allocator = mem.Allocator{}
	}
	*&map(dst) = to
}

// has_references returns `true` if a VM type `tid` value contains a reference, string, array, map or function value.
fn (c &HostCaller) has_references(tid u16) bool {
	rt := c.machine.memory().rt_types.get(tid)
	return match rt.kind {
		.prim, .rune, .enum, .nil, .void { false }
		.fixed_array { rt.len > 0 && c.has_references(rt.elem) }
		.struct, .union { c.fields_have_references(&rt) }
		else { true }
	}
}

// fields_have_references returns `true` if a field of struct or union `rt` contains a reference (see `has_references`).
fn (c &HostCaller) fields_have_references(rt &bytecode.RtType) bool {
	for f in rt.fields {
		if c.has_references(f.type_id) {
			return true
		}
	}
	return false
}

// alloc_for returns `size` bytes for a copy in `direction`. VM copies are added to `blocks`.
fn (c &HostCaller) alloc_for(direction Direction, size u64, blocks &[]&void) &void {
	block := c.allocator.alloc(size)
	if direction == .to_vm {
		blocks << block
	}
	return block
}
