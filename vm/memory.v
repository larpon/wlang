// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import w
import w.bytecode as bc
import w.types

// Memory owns the memory the *VM itself* needs during execution of a program.
//
// W's VM has no garbage collector. W programs manage their OWN heap memory through `mem` and
// `context` allocators.
@[heap]
pub struct Memory {
mut:
	blocks []voidptr // program lifetime blocks, freed in `shutdown`
	// lazily registereds ids of types the VM need to build values
	string_tid u16
	u8_ptr_tid u16
pub mut:
	cstrings          map[u64]string // map cstring literal's address to text (for `wbc` serialization of `&u8` constants)
	globals_data_size u32
	rt_types          bc.RtTypeTable // runtime type table
}

// alloc returns `size` zeroed bytes (program lifetime).
pub fn (m &Memory) alloc(size int) voidptr {
	mut memory := unsafe { m }
	p := unsafe { vcalloc(if size > 0 { size } else { 1 }) }
	memory.blocks << p
	return p
}

// shutdown frees everything the VM has allocated.
pub fn (mut m Memory) shutdown() {
	unsafe {
		for p in m.blocks {
			free(p)
		}
		m.blocks.free()
		m.cstrings.free()
		m.rt_types.free()
	}
}

// make_value returns the `Value` of a V value. Kept as a method so the VM, the compiler and `wbc` all build values the same way
@[inline]
pub fn (m &Memory) make_value[T](x T) bc.Value {
	$if T is bc.Closure {
		return m.code_object_value(.closure, x)
	} $else $if T is bc.Fn {
		return m.code_object_value(.fn, x)
	} $else $if T is bc.FFISymbol {
		return m.code_object_value(.ffi_symbol, x)
	} $else {
		return bc.value_of(x)
	}
}

@[inline]
pub fn (v &VM) make_value[T](x T) bc.Value {
	$if T is bc.Closure {
		return v.closure_value(x)
	} $else $if T is bc.Fn {
		return v.memory().code_object_value(.fn, x)
	} $else $if T is bc.FFISymbol {
		return v.memory().code_object_value(.ffi_symbol, x)
	} $else {
		return bc.value_of(x)
	}
}

// restore_rt_types replaces the runtime type table with `entries`.
pub fn (mut m Memory) restore_rt_types(entries []bc.RtType, keys []string) {
	m.rt_types.restore(entries, keys)
	m.string_tid = bc.c_rt_none
	m.u8_ptr_tid = bc.c_rt_none
}

// string_type_id returns the runtime type id of the builtin `string` type.
pub fn (m &Memory) string_type_id() u16 {
	mut memory := unsafe { m }
	if memory.string_tid == bc.c_rt_none {
		memory.string_tid = memory.rt_types.register_type(types.Type(types.String{}))
	}
	return memory.string_tid
}

// u8_ptr_type_id returns the runtime type id of `&u8`.
pub fn (m &Memory) u8_ptr_type_id() u16 {
	mut memory := unsafe { m }
	if memory.u8_ptr_tid == bc.c_rt_none {
		memory.u8_ptr_tid = memory.rt_types.register_type(types.Type(types.Primitive{
			type: .u8
			refs: 1
		}))
	}
	return memory.u8_ptr_tid
}

// ptr_type_id returns the runtime type id of `&<prim>`, for a pointer cast.
pub fn (m &Memory) ptr_type_id(prim w.Type) u16 {
	mut memory := unsafe { m }
	if prim == .void || prim == .unknown {
		return memory.u8_ptr_type_id()
	}
	return memory.rt_types.register_type(types.Type(types.Primitive{ type: prim, refs: 1 }))
}

// code_object_value copies `object` into program lifetime memory and returns a value referring to it.
pub fn (m &Memory) code_object_value[T](type bc.ValueType, object T) bc.Value {
	mut memory := unsafe { m }
	ref := memory.alloc(int(sizeof(T)))
	src := object
	unsafe { vmemcpy(ref, &src, int(sizeof(T))) }
	return bc.Value.code_object(type, ref)
}

// alloc_bytes copies `bytes` into program lifetime memory, NUL terminated, and returns its
// address. The NUL is for C interop, it is not part of the W string length.
pub fn (m &Memory) alloc_bytes(bytes []u8) u64 {
	mut memory := unsafe { m }
	buf := unsafe { &u8(memory.alloc(bytes.len + 1)) }
	if bytes.len > 0 {
		unsafe { vmemcpy(buf, bytes.data, bytes.len) }
	}
	unsafe {
		buf[bytes.len] = 0
	}
	return u64(buf)
}

// write_string_type writes the `string` type `{str, len}` at `addr`.
pub fn (m &Memory) write_string_type(addr u64, str_addr u64, len u32) {
	mut memory := unsafe { m }
	rt := memory.rt_types.get(memory.string_type_id())
	str_field := rt.field(w.c_string_str_field) or {
		panic('(${@FILE_LINE}) the builtin `string` type has no "${w.c_string_str_field}" field')
	}
	len_field := rt.field(w.c_string_len_field) or {
		panic('(${@FILE_LINE}) the builtin `string` type has no "${w.c_string_len_field}" field')
	}
	unsafe {
		bc.write_native_ptr(voidptr(addr + str_field.offset), str_addr)
		*(&u32(voidptr(addr + len_field.offset))) = len
	}
}

// string_value returns a W `string` value built in program lifetime memory, holding a copy of
// `s`. Use for strings the VM produces (diagnostics, formatting, constants).
pub fn (m &Memory) string_value(s string) bc.Value {
	mut memory := unsafe { m }
	tid := memory.string_type_id()
	addr := u64(memory.alloc(int(memory.rt_types.size_of(tid))))
	memory.write_string_type(addr, memory.alloc_bytes(s.bytes()), u32(s.len))
	return bc.Value.aggregate(addr, tid)
}

// read_string returns the V string of a W `string` type at `addr`.
// NOTE: bytes are NOT copied
pub fn (m &Memory) read_string(addr u64) string {
	if addr == 0 {
		return ''
	}
	mut memory := unsafe { m }
	rt := memory.rt_types.get(memory.string_type_id())
	str_field := rt.field(w.c_string_str_field) or { return '' }
	len_field := rt.field(w.c_string_len_field) or { return '' }
	unsafe {
		str_addr := bc.read_native_ptr(voidptr(addr + str_field.offset))
		len := *(&u32(voidptr(addr + len_field.offset)))
		if str_addr == 0 || len == 0 {
			return ''
		}
		return tos(&u8(voidptr(str_addr)), int(len))
	}
}

// alloc_cstring returns a `&u8` value pointing at a NUL terminated copy of `s`.
pub fn (m &Memory) alloc_cstring(s string) bc.Value {
	mut memory := unsafe { m }
	addr := memory.alloc_bytes(s.bytes())
	memory.cstrings[addr] = s
	return bc.Value.pointer(addr, memory.u8_ptr_type_id())
}

// load_value reads the value of type `type_id` at `addr`.
pub fn (m &Memory) load_value(addr u64, type_id u16) bc.Value {
	rt := m.rt_types.get(type_id)
	if rt.kind.is_aggregate() {
		return bc.Value.aggregate(addr, type_id)
	}
	return match rt.kind {
		.ptr {
			bc.Value.pointer(bc.read_native_ptr(voidptr(addr)), type_id)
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
			ref := bc.read_native_ptr(voidptr(addr))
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
pub fn (m &Memory) store_value(addr u64, type_id u16, value bc.Value) {
	rt := m.rt_types.get(type_id)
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
			bc.write_native_ptr(voidptr(addr), value.addr())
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

// copy_aggregate copies `size` bytes from `src` to `dst`.
@[inline]
pub fn copy_aggregate(dst u64, src u64, size u32) {
	if size > 0 && dst != src {
		unsafe { vmemmove(voidptr(dst), voidptr(src), int(size)) }
	}
}

// value_add returns `l + r` for pointer arithmetic and numbers.
pub fn (m &Memory) value_add(l bc.Value, r bc.Value) bc.Value {
	if l.type == .ptr {
		return bc.Value.pointer(l.addr() + u64(bc.numeric_to_i64(r)), l.type_id)
	}
	if r.type == .ptr {
		return bc.Value.pointer(u64(bc.numeric_to_i64(l)) + r.addr(), r.type_id)
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Memory.value_add can not add (${l.type_name()} + ${r.type_name()}) "${l.literal()}" + "${r.literal()}"')
	}
	if bc.result_type(l, r) != l.type {
		return m.value_add(r, l)
	}
	if l.is_float() || r.is_float() {
		return bc.float_value(l, r, bc.numeric_to_f64(l) + bc.numeric_to_f64(r))
	}
	return match l.type {
		.i8 { bc.value_of(l.as_i8() + i8(bc.numeric_to_i64(r))) }
		.i16 { bc.value_of(l.as_i16() + i16(bc.numeric_to_i64(r))) }
		.i32 { bc.value_of(l.as_i32() + i32(bc.numeric_to_i64(r))) }
		.int { bc.value_of(l.as_int() + int(bc.numeric_to_i64(r))) }
		.i64 { bc.value_of(l.as_i64() + i64(bc.numeric_to_i64(r))) }
		.isize { bc.value_of(l.as_isize() + isize(bc.numeric_to_i64(r))) }
		.u8 { bc.value_of(l.as_u8() + u8(bc.numeric_to_i64(r))) }
		.u16 { bc.value_of(l.as_u16() + u16(bc.numeric_to_i64(r))) }
		.u32 { bc.value_of(l.as_u32() + u32(bc.numeric_to_i64(r))) }
		.u64 { bc.value_of(l.as_u64() + u64(bc.numeric_to_i64(r))) }
		.usize { bc.value_of(l.as_usize() + usize(bc.numeric_to_i64(r))) }
		else { bc.value_of(bc.numeric_to_i64(l) + bc.numeric_to_i64(r)) }
	}
}
