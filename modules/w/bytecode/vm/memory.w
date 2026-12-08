// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.bytecode
$import w.types

// Memory owns the memory the *VM itself* needs during execution of a program.
//
// W's VM has no garbage collector. W programs manage their OWN heap memory through `mem` and
// `context` allocators.
pub struct Memory {
	blocks            []&void // program lifetime blocks, freed in `shutdown`
	// lazily registereds ids of types the VM need to build values
	string_tid        u16
	u8_ptr_tid        u16
	cstrings          #[u64]string // map cstring literal's address to text (for `wbc` serialization of `&u8` constants)
	global_slots      []bytecode.DataSlot
	globals_data_size u32 // (see `compute_globals_layout`)
	rt_types          bytecode.RtTypeTable // runtime type table
	fn_refs           []&void
	ptr_prim_tids     [64]u16
	allocator         mem.Allocator
}

// alloc returns `size` zeroed bytes (program lifetime).
pub fn (m &Memory) alloc(size int) &void {
	p := mem.malloc(u64(if size > 0 { size } else { 1 }))
	mem.memset(p, 0, isize(if size > 0 { size } else { 1 }))
	m.blocks << p
	return p
}

// shutdown frees everything the VM has allocated.
pub fn (m &Memory) shutdown() {
	freed := #[u64]bool{@allocator: m.allocator}
	for ref in m.fn_refs {
		fun := &bytecode.Fn(ref)
		key := u64(fun.chunk.code.data)
		if key != 0 && key in freed {
			continue
		}
		freed[key] = true
		fun.chunk.free()
		fun.frame_slots.free()
		fun.param_copies.free()
	}
	freed.free()
	m.fn_refs.free()
	for p in m.blocks {
		mem.free(p)
	}
	m.blocks.free()
	m.cstrings.free()
	m.global_slots.free()
	m.rt_types.free()
}

// make_value returns the `Value` of a V value. Kept as a method so the VM, the compiler and `wbc` all build values the same way
pub fn (m &Memory) make_value(x $T) bytecode.Value {
	$if $typeof(T).name == 'Closure' {
		return m.code_object_value(.closure, x)
	} $else $if $typeof(T).name == 'Fn' {
		return m.code_object_value(.fn, x)
	} $else $if $typeof(T).name == 'FFISymbol' {
		return m.code_object_value(.ffi_symbol, x)
	} $else {
		return bytecode.value_of(x)
	}
}

pub fn (v &VM) make_value(x $T) bytecode.Value {
	$if $typeof(T).name == 'Closure' {
		return v.closure_value(x)
	} $else $if $typeof(T).name == 'Fn' {
		return v.memory().code_object_value(.fn, x)
	} $else $if $typeof(T).name == 'FFISymbol' {
		return v.memory().code_object_value(.ffi_symbol, x)
	} $else {
		return bytecode.value_of(x)
	}
}

// restore_rt_types replaces the runtime type table with `entries`.
pub fn (m &Memory) restore_rt_types(entries []bytecode.RtType, keys []string) {
	m.rt_types.restore(entries, keys)
	m.rt_types.compute_layouts()
	m.string_tid = u16(bytecode.c_rt_none)
	m.u8_ptr_tid = u16(bytecode.c_rt_none)
	for i := 0; i < 64; i++ {
		m.ptr_prim_tids[i] = u16(0)
	}
}

// string_type_id returns the runtime type id of the builtin `string` type.
pub fn (m &Memory) string_type_id() u16 {
	if m.string_tid == u16(bytecode.c_rt_none) {
		ts := m.rt_types.types_reg
		m.string_tid = m.rt_types.register_type(ts.tid_string())
	}
	return m.string_tid
}

// u8_ptr_type_id returns the runtime type id of `&u8`.
pub fn (m &Memory) u8_ptr_type_id() u16 {
	if m.u8_ptr_tid == u16(bytecode.c_rt_none) {
		ts := m.rt_types.types_reg
		tid := ts.add(types.TypeRec{
			kind: .primitive
			refs: 1
			data: types.TypeData{
				prim: types.PrimData{prim: .u8}
			}
		})
		m.u8_ptr_tid = m.rt_types.register_type(tid)
	}
	return m.u8_ptr_tid
}

// ptr_type_id returns the runtime type id of `&<prim>`, for a pointer cast.
pub fn (m &Memory) ptr_type_id(prim types.Prim) u16 {
	if prim == .unknown {
		return m.u8_ptr_type_id()
	}
	pi := int(prim)
	if pi >= 0 && pi < 64 && m.ptr_prim_tids[pi] != u16(0) {
		return m.ptr_prim_tids[pi]
	}
	ts := m.rt_types.types_reg
	tid := ts.add(types.TypeRec{
		kind: .primitive
		refs: 1
		data: types.TypeData{
			prim: types.PrimData{prim: prim}
		}
	})
	out := m.rt_types.register_type(tid)
	if pi >= 0 && pi < 64 && out != u16(0) {
		m.ptr_prim_tids[pi] = out
	}
	return out
}

// code_object_value copies `object` into program lifetime memory and returns a value referring to it.
pub fn (m &Memory) code_object_value(type bytecode.ValueType, object $T) bytecode.Value {
	ref := m.alloc($sizeof(T))
	src := object
	mem.memcpy(ref, &src, isize($sizeof(T)))
	$if $typeof(T).name == 'Fn' {
		m.fn_refs << ref
	}
	return bytecode.code_object_value(type, ref)
}

// alloc_bytes copies `bytes` into program lifetime memory, NUL terminated, and returns its
// address. The NUL is for C interop, it is not part of the W string length.
pub fn (m &Memory) alloc_bytes(bytes []u8) u64 {
	buf := &u8(m.alloc(bytes.len + 1))
	if bytes.len > 0 {
		mem.memcpy(buf, bytes.data, isize(bytes.len))
	}
	buf[bytes.len] = u8(0)
	return u64(buf)
}

// write_string_type writes the `string` type `{str, len}` at `addr`.
pub fn (m &Memory) write_string_type(addr u64, str_addr u64, len u32) {
	rt := m.rt_types.get(m.string_type_id())
	if str_field := rt.field(w.c_string_str_field) {
		bytecode.write_native_ptr(&void(addr + u64(str_field.offset)), str_addr)
	} else {
		panic('(${@code.file}:${@code.line}) the builtin `string` type has no "${w.c_string_str_field}" field')
	}
	if len_field := rt.field(w.c_string_len_field) {
		lp := &u32(addr + u64(len_field.offset))
		*lp = len
	} else {
		panic('(${@code.file}:${@code.line}) the builtin `string` type has no "${w.c_string_len_field}" field')
	}
}

// string_value returns a W `string` value built in program lifetime memory, holding a copy of
// `s`. Use for strings the VM produces (diagnostics, formatting, constants).
pub fn (m &Memory) string_value(s string) bytecode.Value {
	tid := m.string_type_id()
	addr := u64(m.alloc(int(m.rt_types.size_of(tid))))
	m.write_string_type(addr, m.alloc_string_bytes(s), u32(s.len))
	return bytecode.aggregate_value(addr, tid)
}

// read_string returns the V string of a W `string` type at `addr`.
// NOTE: bytes are NOT copied
pub fn (m &Memory) read_string(addr u64) string {
	if addr == 0 {
		return ''
	}
	rt := m.rt_types.get(m.string_type_id())
	str_field :: rt.field(w.c_string_str_field) or { return '' }
	len_field :: rt.field(w.c_string_len_field) or { return '' }
	str_addr := bytecode.read_native_ptr(&void(addr + u64(str_field.offset)))
	len :: $to.<u32>(&void(addr + u64(len_field.offset)))
	if str_addr == 0 || len == u32(0) {
		return ''
	}
	return string{
		str: &u8(str_addr)
		len: len
	}
}

// alloc_cstring returns a `&u8` value pointing at a NUL terminated copy of `s`.
pub fn (m &Memory) alloc_cstring(s string) bytecode.Value {
	addr := m.alloc_string_bytes(s)
	m.cstrings[addr] = s
	return bytecode.pointer_value(addr, m.u8_ptr_type_id())
}

// load_value reads the value of type `type_id` at `addr`.
pub fn (m &Memory) load_value(addr u64, type_id u16) bytecode.Value {
	rt := m.rt_types.get(type_id)
	if rt.kind.is_aggregate() {
		return bytecode.aggregate_value(addr, type_id)
	}
	match rt.kind {
		.ptr {
			return bytecode.pointer_value(bytecode.read_native_ptr(&void(addr)), type_id)
		}
		.rune {
			return bytecode.value_of(rune($to.<u32>(&void(addr))))
		}
		.prim, .enum {
			out := bytecode.read_native_primitive(&void(addr), rt.prim)
			out.type_id = type_id
			return out
		}
		.nil, .void, .none {
			return bytecode.c_nil_value
		}
		.fn {
			ref := bytecode.read_native_ptr(&void(addr))
			if ref == 0 {
				return bytecode.c_nil_value
			}
			return bytecode.code_object_value(.closure, &void(ref))
		}
		else {
			panic('(${@code.file}:${@code.line}) can not load a "${rt.kind}" (${rt.ident}) value')
		}
	}
	return bytecode.c_nil_value
}

// store_value writes `value` of type `type_id` at `addr`.
pub fn (m &Memory) store_value(addr u64, type_id u16, value bytecode.Value) {
	rt := m.rt_types.get(type_id)
	if rt.kind.is_aggregate() {
		if value.type == .nil {
			mem.memset(&void(addr), 0, isize(rt.size))
			return
		}
		if value.type == .ptr {
			panic('(${@code.file}:${@code.line}) storing the pointer ${value.debug()} into a "${rt.ident}" (${rt.size} bytes): a pointer is not an aggregate value, this is a compiler bug')
		}
		if value.type != .agg {
			panic('(${@code.file}:${@code.line}) storing ${value.debug()} into a "${rt.ident}" (${rt.size} bytes): an aggregate is stored from its address, this is a compiler bug')
		}
		copy_aggregate(addr, value.addr(), rt.size)
		return
	}
	match rt.kind {
		.ptr, .fn {
			bytecode.write_native_ptr(&void(addr), value.addr())
		}
		.rune {
			p := &u32(addr)
			*p = u32(value.as_rune())
		}
		.prim, .enum {
			bytecode.write_native_primitive(&void(addr), rt.prim, value)
		}
		.nil, .void, .none {}
		else {
			panic('(${@code.file}:${@code.line}) can not store a "${rt.kind}" (${rt.ident}) value')
		}
	}
}

// copy_aggregate copies `size` bytes from `src` to `dst`.
@[inline]
pub fn copy_aggregate(dst u64, src u64, size u32) {
	if size > u32(0) && dst != src {
		mem.memmove(&void(dst), &void(src), isize(size))
	}
}

// value_add returns `l + r` for pointer arithmetic and numbers.
pub fn (m &Memory) value_add(l bytecode.Value, r bytecode.Value) bytecode.Value {
	if l.type == .ptr {
		return bytecode.pointer_value(l.addr() + u64(r.numeric_to_i64()), l.type_id)
	}
	if r.type == .ptr {
		return bytecode.pointer_value(u64(l.numeric_to_i64()) + r.addr(), r.type_id)
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@code.file}:${@code.line}) Memory.value_add can not add (${l.type_name()} + ${r.type_name()}) "${l.literal()}" + "${r.literal()}"')
	}
	if bytecode.result_type(l, r) != l.type {
		return m.value_add(r, l)
	}
	if l.is_float() || r.is_float() {
		return bytecode.float_value(l, r, l.numeric_to_f64() + r.numeric_to_f64())
	}
	return match l.type {
		.i8 { bytecode.value_of(i8(l.as_i8() + i8(r.numeric_to_i64()))) }
		.i16 { bytecode.value_of(i16(l.as_i16() + i16(r.numeric_to_i64()))) }
		.i32 { bytecode.value_of(i32(l.as_i32() + i32(r.numeric_to_i64()))) }
		.int { bytecode.value_of(int(l.as_int() + int(r.numeric_to_i64()))) }
		.i64 { bytecode.value_of(i64(l.as_i64() + r.numeric_to_i64())) }
		.isize { bytecode.value_of(isize(l.as_isize() + isize(r.numeric_to_i64()))) }
		.u8 { bytecode.value_of(u8(l.as_u8() + u8(r.numeric_to_i64()))) }
		.u16 { bytecode.value_of(u16(l.as_u16() + u16(r.numeric_to_i64()))) }
		.u32 { bytecode.value_of(u32(l.as_u32() + u32(r.numeric_to_i64()))) }
		.u64 { bytecode.value_of(u64(l.as_u64() + u64(r.numeric_to_i64()))) }
		.usize { bytecode.value_of(usize(l.as_usize() + usize(r.numeric_to_i64()))) }
		else { bytecode.value_of(i64(l.numeric_to_i64() + r.numeric_to_i64())) }
	}
}

pub fn new_memory(types_reg &types.Types, allocator mem.Allocator) &Memory {
	alloc :: __pick_allocator(allocator, context.@allocator)
	return &Memory{
		blocks:       []&void{cap: 32, @allocator: alloc}
		fn_refs:      []&void{cap: 32, @allocator: alloc}
		cstrings:     #[u64]string{@allocator: alloc}
		global_slots: []bytecode.DataSlot{@allocator: alloc}
		rt_types:     bytecode.make_rt_type_table(types_reg, alloc)
		allocator:    alloc
		@allocator:   alloc
	}
}

// add_global_slot returns the new global slot for a value of type `type_id`.
pub fn (m &Memory) add_global_slot(type_id u16) u32 {
	m.global_slots << bytecode.DataSlot{
		type_id: type_id
	}
	return u32(m.global_slots.len - 1)
}

// compute_globals_layout computes the globals data layout for the data layout of `m.rt_types`.
pub fn (m &Memory) compute_globals_layout() {
	m.globals_data_size = m.rt_types.compute_slot_layout(&m.global_slots)
}

fn (m &Memory) alloc_string_bytes(s string) u64 {
	buf := &u8(m.alloc(int(s.len) + 1))
	if int(s.len) > 0 {
		mem.memcpy(buf, s.str, isize(s.len))
	}
	buf[s.len] = u8(0)
	return u64(buf)
}
