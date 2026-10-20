// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import w
import w.bytecode as bc

pub fn (mut v VM) format_value(value bc.Value) string {
	return v.format_value_depth(value, 0)
}

fn (mut v VM) format_value_depth(value bc.Value, depth int) string {
	if depth > 32 {
		return '...'
	}
	if value.type == .agg {
		return v.format_aggregate(value, depth)
	}
	if value.type_id != bc.c_rt_none {
		rt := v.memory().rt_types.get(value.type_id)
		if rt.kind == .enum {
			return v.format_enum(rt, value)
		}
	}
	return value.literal()
}

fn (v &VM) format_enum(rt &bc.RtType, value bc.Value) string {
	number := bc.numeric_to_i64(value)
	for f in rt.fields {
		if i64(f.offset) == number {
			return '${rt.ident}.${f.name}'
		}
	}
	return number.str()
}

fn (mut v VM) format_aggregate(value bc.Value, depth int) string {
	addr := value.addr()
	if addr == 0 {
		return 'nil'
	}
	rt_kind := v.memory().rt_types.get(value.type_id).kind
	rt_ident := v.memory().rt_types.get(value.type_id).ident
	match rt_kind {
		.string {
			return v.memory().read_string(addr).clone()
		}
		.struct, .union {
			fields := v.memory().rt_types.get(value.type_id).fields.clone()
			mut parts := []string{cap: fields.len}
			for f in fields {
				fv := v.load_value(addr + u64(f.offset), f.type_id)
				parts << '${f.name}: ${v.format_value_depth(fv, depth + 1)}'
			}
			out := '${rt_ident}{${parts.join(', ')}}'
			unsafe { parts.free() }
			return out
		}
		.fixed_array {
			rt := v.memory().rt_types.get(value.type_id)
			elem := rt.elem
			len := int(rt.len)
			stride := v.elem_stride(elem)
			mut parts := []string{cap: len}
			for i in 0 .. len {
				ev := v.load_value(addr + u64(i) * u64(stride), elem)
				parts << v.format_value_depth(ev, depth + 1)
			}
			out := '[${parts.join(', ')}]'
			unsafe { parts.free() }
			return out
		}
		.array {
			rt := v.memory().rt_types.get(value.type_id)
			elem := rt.elem
			data, len, elem_size := v.array_type(addr, value.type_id) or { return '[]' }
			mut parts := []string{cap: len}
			for i in 0 .. len {
				ev := v.load_value(data + u64(i) * u64(elem_size), elem)
				parts << v.format_value_depth(ev, depth + 1)
			}
			out := '[${parts.join(', ')}]'
			unsafe { parts.free() }
			return out
		}
		else {
			return '${rt_ident}@0x${addr.hex()}'
		}
	}
}

// elem_stride returns the byte stride of an element of type `type_id`, alignment included.
@[inline]
fn (v &VM) elem_stride(type_id u16) u32 {
	rt := v.memory().rt_types.get(type_id)
	align := if rt.align > 0 { rt.align } else { u32(1) }
	return ((rt.size + align - 1) / align) * align
}

// array_type returns `(data, len, elem_size)` of the builtin `array` type at `addr`.
fn (v &VM) array_type(addr u64, type_id u16) ?(u64, int, int) {
	rt := v.memory().rt_types.get(type_id)
	data_field := rt.field(w.c_array_data_field)?
	len_field := rt.field(w.c_array_len_field)?
	elem_size_field := rt.field(w.c_array_elem_size_field)?
	unsafe {
		data := bc.read_native_ptr(voidptr(addr + data_field.offset))
		len := *(&int(voidptr(addr + len_field.offset)))
		elem_size := *(&int(voidptr(addr + elem_size_field.offset)))
		return data, len, elem_size
	}
}

const c_err_code_index_out_of_range = 1

// array_elem_addr returns the address of element `index` of the `array` value `array`.
fn (v &VM) array_elem_addr(array bc.Value, index int, elem_type_id u16) !u64 {
	if array.is_null() {
		return error('array index on a null array')
	}
	if array.type == .ptr {
		// Index raw `&T` pointer arithmetic by element size, like C and V do.
		return array.addr() + u64(index) * u64(v.elem_stride(elem_type_id))
	}
	value_rt := v.memory().rt_types.get(array.type_id)
	if value_rt.kind == .fixed_array {
		if index < 0 || index >= int(value_rt.len) {
			return error_with_code('fixed array index ${index} out of range 0..${value_rt.len}',
				c_err_code_index_out_of_range)
		}
		return array.addr() + u64(index) * u64(v.elem_stride(value_rt.elem))
	}
	data, len, elem_size := v.array_type(array.addr(), array.type_id) or {
		return error('"${v.memory().rt_types.get(array.type_id).ident}" is not an array type')
	}
	if index < 0 || index >= len {
		return error_with_code('array index ${index} out of range 0..${len}', c_err_code_index_out_of_range)
	}
	if data == 0 {
		return error('array index on a null data pointer (a "${v.memory().rt_types.get(array.type_id).ident}" type with len ${len} and element size ${elem_size})')
	}
	return data + u64(index) * u64(elem_size)
}

// is_string returns `true` if `value` is a `string`.
@[inline]
fn (v &VM) is_string(value bc.Value) bool {
	return value.type == .agg && v.memory().rt_types.get(value.type_id).kind == .string
}

// values_equal compares two values `a` and `b`.
// NOTE: `==` for complex/aggregate values in W code is rewritten to `cmp.eq` (`cat/rewrite_cmp.v`).
pub fn (mut v VM) values_equal(a bc.Value, b bc.Value) bool {
	if a.type == .agg && b.type == .agg {
		if a.type_id == b.type_id {
			return v.aggregates_equal(a.addr(), b.addr(), a.type_id, 0)
		}
		// The two can come from different programs (a test comparing against a value it built itself etc.), so one side's type is enough to know how to compare them
		if v.is_string(a) || v.is_string(b) {
			return v.strings_equal(a.addr(), b.addr())
		}
	}
	return a == b
}

// aggregates_equal compares two aggregates of type `type_id` by their contents.
pub fn (mut v VM) aggregates_equal(a_addr u64, b_addr u64, type_id u16, depth int) bool {
	if a_addr == b_addr {
		return true
	}
	if a_addr == 0 || b_addr == 0 || depth > 32 {
		return false
	}
	rt := v.memory().rt_types.get(type_id)
	match rt.kind {
		.string {
			return v.strings_equal(a_addr, b_addr)
		}
		.struct {
			fields := rt.fields.clone()
			defer {
				unsafe { fields.free() }
			}
			for f in fields {
				if !v.members_equal(a_addr + u64(f.offset), b_addr + u64(f.offset), f.type_id,
					depth) {
					return false
				}
			}
			return true
		}
		.fixed_array {
			stride := v.elem_stride(rt.elem)
			for i in 0 .. int(rt.len) {
				off := u64(i) * u64(stride)
				if !v.members_equal(a_addr + off, b_addr + off, rt.elem, depth) {
					return false
				}
			}
			return true
		}
		.array {
			a_data, a_len, a_elem_size := v.array_type(a_addr, type_id) or { return false }
			b_data, b_len, b_elem_size := v.array_type(b_addr, type_id) or { return false }
			if a_len != b_len || a_elem_size != b_elem_size {
				return false
			}
			for i in 0 .. a_len {
				off := u64(i) * u64(a_elem_size)
				if !v.members_equal(a_data + off, b_data + off, rt.elem, depth) {
					return false
				}
			}
			return true
		}
		else {
			// `union`/`map` comparison is a CAT error...
			return unsafe { vmemcmp(voidptr(a_addr), voidptr(b_addr), int(rt.size)) } == 0
		}
	}
}

// members_equal compares the two values of type `type_id` at `a_addr` and `b_addr`.
fn (mut v VM) members_equal(a_addr u64, b_addr u64, type_id u16, depth int) bool {
	if v.memory().rt_types.get(type_id).kind.is_aggregate() {
		return v.aggregates_equal(a_addr, b_addr, type_id, depth + 1)
	}
	return v.load_value(a_addr, type_id) == v.load_value(b_addr, type_id)
}

// strings_equal compares two W `string` values by their bytes.
fn (mut v VM) strings_equal(a_addr u64, b_addr u64) bool {
	if a_addr == b_addr {
		return true
	}
	rt := v.memory().rt_types.get(v.memory_ptr.string_type_id())
	str_field := rt.field(w.c_string_str_field) or { return false }
	len_field := rt.field(w.c_string_len_field) or { return false }
	unsafe {
		a_len := *(&u32(voidptr(a_addr + len_field.offset)))
		b_len := *(&u32(voidptr(b_addr + len_field.offset)))
		if a_len != b_len {
			return false
		}
		if a_len == 0 {
			return true
		}
		a_str := bc.read_native_ptr(voidptr(a_addr + str_field.offset))
		b_str := bc.read_native_ptr(voidptr(b_addr + str_field.offset))
		if a_str == 0 || b_str == 0 {
			return a_str == b_str
		}
		return vmemcmp(voidptr(a_str), voidptr(b_str), int(a_len)) == 0
	}
}

// strings_compare compares two W `string` values by their bytes, returning <0, 0 or >0.
fn (mut v VM) strings_compare(a_addr u64, b_addr u64) int {
	if a_addr == b_addr {
		return 0
	}
	rt := v.memory().rt_types.get(v.memory_ptr.string_type_id())
	str_field := rt.field(w.c_string_str_field) or { return 0 }
	len_field := rt.field(w.c_string_len_field) or { return 0 }
	unsafe {
		a_len := *(&u32(voidptr(a_addr + len_field.offset)))
		b_len := *(&u32(voidptr(b_addr + len_field.offset)))
		n := if a_len < b_len { a_len } else { b_len }
		if n > 0 {
			a_str := bc.read_native_ptr(voidptr(a_addr + str_field.offset))
			b_str := bc.read_native_ptr(voidptr(b_addr + str_field.offset))
			res := vmemcmp(voidptr(a_str), voidptr(b_str), int(n))
			if res != 0 {
				return res
			}
		}
		return int(a_len) - int(b_len)
	}
}

// make_thread_value returns the `Thread` type for a `spawn` expression.
fn (mut v VM) make_thread_value(tid u16, result bc.Value) bc.Value {
	mut memory := v.memory_ptr
	rt := memory.rt_types.get(tid)
	addr := u64(memory.alloc(int(rt.size)))
	if handle := rt.field(w.c_async_thread_handle_field) {
		unsafe {
			bc.write_native_ptr(voidptr(addr + handle.offset), 0)
		}
	}
	if ret := rt.field(w.c_async_thread_result_field) {
		// The result outlives this frame, so it goes in program lifetime memory.
		// Currently `Thread.wait` only frees on the C backend, where a real thread allocated it.
		ret_rt := memory.rt_types.get(ret.type_id)
		result_tid := if ret_rt.kind == .ptr && ret_rt.elem != bc.c_rt_none {
			ret_rt.elem
		} else {
			result.type_id
		}
		size := if result_tid != bc.c_rt_none {
			int(memory.rt_types.size_of(result_tid))
		} else {
			8
		}
		cell := u64(memory.alloc(if size > 0 { size } else { 8 }))
		if result_tid != bc.c_rt_none {
			v.store_value(cell, result_tid, result)
		}
		unsafe {
			bc.write_native_ptr(voidptr(addr + ret.offset), cell)
		}
	}
	return bc.Value.aggregate(addr, tid)
}
