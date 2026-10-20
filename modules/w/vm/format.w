// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import w
$import w.bytecode

pub fn (v &VM) format_value(value bytecode.Value) string {
	return v.format_value_depth(value, 0)
}

fn (v &VM) format_value_depth(value bytecode.Value, depth int) string {
	if depth > 32 {
		return '...'
	}
	if value.type == .agg {
		return v.format_aggregate(value, depth)
	}
	if value.type_id != u16(bytecode.c_rt_none) {
		rt := v.memory().rt_types.get(value.type_id)
		if rt.kind == .enum {
			return v.format_enum(rt, value)
		}
		if rt.kind == .prim && rt.prim == .char {
			bld := strings.new_builder(1, v.config.allocator)
			bld.write_byte(value.as_u8())
			return bld.clone(v.config.allocator)
		}
		if value.type == .ptr && rt.kind == .ptr && rt.elem != u16(bytecode.c_rt_none) && value.addr() != 0 {
			pointee := v.memory().rt_types.get(rt.elem)
			if pointee.kind == .struct || pointee.kind == .union {
				return '&${v.format_aggregate(bytecode.aggregate_value(value.addr(), rt.elem), depth)}'
			}
		}
	}
	if value.type == .ptr {
		if value.addr() == 0 {
			return 'nil'
		}
		return '<ptr>'
	}
	return value.literal()
}

fn (v &VM) format_enum(rt bytecode.RtType, value bytecode.Value) string {
	number := bytecode.numeric_to_i64(value)
	for _, f in rt.fields {
		if i64(f.offset) == number {
			return '.${f.name}'
		}
	}
	return number.str()
}

fn (v &VM) format_aggregate(value bytecode.Value, depth int) string {
	addr := value.addr()
	if addr == 0 {
		return 'nil'
	}
	rt_kind := v.memory().rt_types.get(value.type_id).kind
	rt_ident := v.memory().rt_types.get(value.type_id).ident
	match rt_kind {
		.string {
			s := v.memory().read_string(addr)
			return s.clone(v.config.allocator)
		}
		.union {
			bld := strings.new_builder(int(rt_ident.len) + 5, v.config.allocator)
			bld.write_string(rt_ident)
			bld.write_string('{...}')
			return bld.clone(v.config.allocator)
		}
		.struct {
			fields := v.memory().rt_types.get(value.type_id).fields
			bld := strings.new_builder(32, v.config.allocator)
			bld.write_string(rt_ident)
			bld.write_string(' {')
			for _, f in fields {
				bld.write_string('\n')
				for j := 0; j <= depth; j++ {
					bld.write_string('  ')
				}
				bld.write_string(f.name)
				bld.write_string(': ')
				if v.memory().rt_types.get(f.type_id).kind == .fn {
					bld.write_string('<fn>')
					continue
				}
				frt := v.memory().rt_types.get(f.type_id)
				if frt.kind == .ptr && (frt.elem == u16(bytecode.c_rt_none) || v.memory().rt_types.get(frt.elem).kind != .struct) {
					bld.write_string('<ptr>')
					continue
				}
				fv := v.load_value(addr + u64(f.offset), f.type_id)
				bld.write_string(v.format_quoted(fv, depth + 1))
			}
			bld.write_string('\n')
			for j := 0; j < depth; j++ {
				bld.write_string('  ')
			}
			bld.write_string('}')
			return bld.clone(v.config.allocator)
		}
		.fixed_array {
			rt := v.memory().rt_types.get(value.type_id)
			elem := rt.elem
			len := int(rt.len)
			stride := v.elem_stride(elem)
			bld := strings.new_builder(16, v.config.allocator)
			bld.write_string('[')
			for i in 0..len {
				if i > 0 {
					bld.write_string(', ')
				}
				ev := v.load_value(addr + u64(i) * u64(stride), elem)
				bld.write_string(v.format_quoted(ev, depth))
			}
			bld.write_string(']')
			return bld.clone(v.config.allocator)
		}
		.array {
			rt := v.memory().rt_types.get(value.type_id)
			elem := rt.elem
			at := v.array_type(addr, value.type_id) or { return '[]' }
			bld := strings.new_builder(16, v.config.allocator)
			bld.write_string('[')
			for i in 0..at.len {
				if i > 0 {
					bld.write_string(', ')
				}
				ev := v.load_value(at.data + u64(i) * u64(at.elem_size), elem)
				bld.write_string(v.format_quoted(ev, depth))
			}
			bld.write_string(']')
			return bld.clone(v.config.allocator)
		}
		else {
			return '${rt_ident}@0x${addr:x}'
		}
	}
	return ''
}

// elem_stride returns the byte stride of an element of type `type_id`, alignment included.
fn (v &VM) elem_stride(type_id u16) u32 {
	rt := v.memory().rt_types.get(type_id)
	align := if rt.align > u32(0) { rt.align } else { u32(1) }
	return ((rt.size + align - u32(1)) / align) * align
}

// array_type returns `(data, len, elem_size)` of the builtin `array` type at `addr`.
// NOTE: port: W has no tuples
fn (v &VM) array_type(addr u64, type_id u16) ?ArrayTypeRetRes {
	rt := v.memory().rt_types.get(type_id)
	data_field := rt.field(w.c_array_data_field)!
	len_field := rt.field(w.c_array_len_field)!
	elem_size_field := rt.field(w.c_array_elem_size_field)!
	return ArrayTypeRetRes{
		data:      bytecode.read_native_ptr(&void(addr + u64(data_field.offset)))
		len:       int($to.<i32>(&void(addr + u64(len_field.offset))))
		elem_size: int($to.<i32>(&void(addr + u64(elem_size_field.offset))))
	}
}

c_err_code_index_out_of_range :: 1

// array_elem_addr returns the address of element `index` of the `array` value `array`.
fn (v &VM) array_elem_addr(array bytecode.Value, index int, elem_type_id u16) !u64 {
	if array.is_null() {
		return error('array index on a null array'@error)
	}
	if array.type == .ptr {
		// Index raw `&T` pointer arithmetic by element size, like C and V do.
		return array.addr() + u64(index) * u64(v.elem_stride(elem_type_id))
	}
	value_rt := v.memory().rt_types.get(array.type_id)
	if value_rt.kind == .fixed_array {
		if index < 0 || index >= int(value_rt.len) {
			return error('fixed array index ${index} out of range 0..${value_rt.len}'@error, code: c_err_code_index_out_of_range)
		}
		return array.addr() + u64(index) * u64(v.elem_stride(value_rt.elem))
	}
	at := v.array_type(array.addr(), array.type_id) or {
		return error('"${v.memory().rt_types.get(array.type_id).ident}" is not an array type'@error)
	}
	if index < 0 || index >= at.len {
		return error('array index ${index} out of range 0..${at.len}'@error, code: c_err_code_index_out_of_range)
	}
	if at.data == 0 {
		return error('array index on a null data pointer (a "${v.memory().rt_types.get(array.type_id).ident}" type with len ${at.len} and element size ${at.elem_size})'@error)
	}
	return at.data + u64(index) * u64(at.elem_size)
}

// is_string returns `true` if `value` is a `string`.
fn (v &VM) is_string(value bytecode.Value) bool {
	return value.type == .agg && v.memory().rt_types.get(value.type_id).kind == .string
}

// values_equal compares two values `a` and `b`.
// NOTE: `==` for complex/aggregate values in W code is rewritten to `cmp.eq` (`cat/rewrite_cmp.v`).
pub fn (v &VM) values_equal(a bytecode.Value, b bytecode.Value) bool {
	if a.type == .agg && b.type == .agg {
		if a.type_id == b.type_id {
			return v.aggregates_equal(a.addr(), b.addr(), a.type_id, 0)
		}
		// The two can come from different programs (a test comparing against a value it built itself etc.), so one side's type is enough to know how to compare them
		if v.is_string(a) || v.is_string(b) {
			return v.strings_equal(a.addr(), b.addr())
		}
	}
	return bytecode.value_eq(&a, &b)
}

// aggregates_equal compares two aggregates of type `type_id` by their contents.
pub fn (v &VM) aggregates_equal(a_addr u64, b_addr u64, type_id u16, depth int) bool {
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
			for _, f in rt.fields {
				if !v.members_equal(a_addr + u64(f.offset), b_addr + u64(f.offset), f.type_id, depth) {
					return false
				}
			}
			return true
		}
		.fixed_array {
			stride := v.elem_stride(rt.elem)
			for i in 0..int(rt.len) {
				off := u64(i) * u64(stride)
				if !v.members_equal(a_addr + off, b_addr + off, rt.elem, depth) {
					return false
				}
			}
			return true
		}
		.array {
			a_at := v.array_type(a_addr, type_id) or { return false }
			b_at := v.array_type(b_addr, type_id) or { return false }
			if a_at.len != b_at.len || a_at.elem_size != b_at.elem_size {
				return false
			}
			for i in 0..a_at.len {
				off := u64(i) * u64(a_at.elem_size)
				if !v.members_equal(a_at.data + off, b_at.data + off, rt.elem, depth) {
					return false
				}
			}
			return true
		}
		else {
			// `union`/`map` comparison is a CAT error...
			return mem.memcmp(&void(a_addr), &void(b_addr), isize(rt.size)) == 0
		}
	}
	return false
}

// members_equal compares the two values of type `type_id` at `a_addr` and `b_addr`.
fn (v &VM) members_equal(a_addr u64, b_addr u64, type_id u16, depth int) bool {
	if v.memory().rt_types.get(type_id).kind.is_aggregate() {
		return v.aggregates_equal(a_addr, b_addr, type_id, depth + 1)
	}
	return v.load_value(a_addr, type_id) == v.load_value(b_addr, type_id)
}

// strings_equal compares two W `string` values by their bytes.
fn (v &VM) strings_equal(a_addr u64, b_addr u64) bool {
	if a_addr == b_addr {
		return true
	}
	rt := v.memory().rt_types.get(v.memory_ptr.string_type_id())
	str_field := rt.field(w.c_string_str_field) or { return false }
	len_field := rt.field(w.c_string_len_field) or { return false }
	a_len := $to.<u32>(&void(a_addr + u64(len_field.offset)))
	b_len := $to.<u32>(&void(b_addr + u64(len_field.offset)))
	if a_len != b_len {
		return false
	}
	if a_len == u32(0) {
		return true
	}
	a_str := bytecode.read_native_ptr(&void(a_addr + u64(str_field.offset)))
	b_str := bytecode.read_native_ptr(&void(b_addr + u64(str_field.offset)))
	if a_str == 0 || b_str == 0 {
		return a_str == b_str
	}
	return mem.memcmp(&void(a_str), &void(b_str), isize(a_len)) == 0
}

// strings_compare compares two W `string` values by their bytes, returning <0, 0 or >0.
fn (v &VM) strings_compare(a_addr u64, b_addr u64) int {
	if a_addr == b_addr {
		return 0
	}
	rt := v.memory().rt_types.get(v.memory_ptr.string_type_id())
	str_field := rt.field(w.c_string_str_field) or { return 0 }
	len_field := rt.field(w.c_string_len_field) or { return 0 }
	a_len := $to.<u32>(&void(a_addr + u64(len_field.offset)))
	b_len := $to.<u32>(&void(b_addr + u64(len_field.offset)))
	n := if a_len < b_len { a_len } else { b_len }
	if n > u32(0) {
		a_str := bytecode.read_native_ptr(&void(a_addr + u64(str_field.offset)))
		b_str := bytecode.read_native_ptr(&void(b_addr + u64(str_field.offset)))
		res := mem.memcmp(&void(a_str), &void(b_str), isize(n))
		if res != 0 {
			return res
		}
	}
	return int(a_len) - int(b_len)
}

// make_thread_value returns the `Thread` type for a `spawn` expression.
fn (v &VM) make_thread_value(tid u16, result bytecode.Value) bytecode.Value {
	memory := v.memory_ptr
	rt := memory.rt_types.get(tid)
	addr := u64(memory.alloc(int(rt.size)))
	if handle := rt.field(w.c_async_thread_handle_field) {
		bytecode.write_native_ptr(&void(addr + u64(handle.offset)), u64(0))
	}
	if ret := rt.field(w.c_async_thread_result_field) {
		// The result outlives this frame, so it goes in program lifetime memory.
		// Currently `Thread.wait` only frees on the C backend, where a real thread allocated it.
		ret_rt := memory.rt_types.get(ret.type_id)
		result_tid := if ret_rt.kind == .ptr && ret_rt.elem != u16(bytecode.c_rt_none) {
			ret_rt.elem
		} else {
			result.type_id
		}
		size := if result_tid != u16(bytecode.c_rt_none) {
			int(memory.rt_types.size_of(result_tid))
		} else {
			8
		}
		cell := u64(memory.alloc(if size > 0 { size } else { 8 }))
		if result_tid != u16(bytecode.c_rt_none) {
			v.store_value(cell, result_tid, result)
		}
		bytecode.write_native_ptr(&void(addr + u64(ret.offset)), cell)
	}
	return bytecode.aggregate_value(addr, tid)
}

fn (v &VM) format_quoted(value bytecode.Value, depth int) string {
	if value.type == .agg && v.memory().rt_types.get(value.type_id).kind == .string {
		s := v.memory().read_string(value.addr())
		bld := strings.new_builder(int(s.len) + 2, v.config.allocator)
		bld.write_byte(u8(`'`))
		bld.write_string(s)
		bld.write_byte(u8(`'`))
		return bld.clone(v.config.allocator)
	}
	return v.format_value_depth(value, depth)
}

struct ArrayTypeRetRes {
	data      u64
	len       int
	elem_size int
}
