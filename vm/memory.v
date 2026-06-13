// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import w
import w.bytecode as bc

const c_gc_threshold_min = 1024

const c_addr_of_kind = bc.ValueType.pointer

const c_bytes_kind = bc.ValueType.nil

// Memory is a struct for centralizing the W VM's memory allocations.
// Currently there is a "small" garbage collector (GC) that helps the W VM to stay leak free, also when W is compiled
// with V's `v -gc none` flag.
// NOTE: W programs manage their OWN heap memory via `mem.malloc`/`mem.free` which is allocations that should NOT be
// owned by Memory/GC and the GC should never touch them...
@[heap]
pub struct Memory {
mut:
	blocks           map[u64]bc.ValueType
	marked           map[u64]bool
	allocs_since_gc  int
	gc_threshold     int = c_gc_threshold_min
	sweep_alive_data map[u64]bool
pub mut:
	cstrings map[u64]string
}

fn (m &Memory) alloc(size int, kind bc.ValueType) voidptr {
	mut memory := unsafe { m }
	p := unsafe { malloc(size) }
	memory.blocks[u64(p)] = kind
	memory.allocs_since_gc++
	return p
}

pub fn (mut m Memory) shutdown() {
	m.marked.clear()
	m.reclaim_unmarked()
	m.blocks.clear()
}

@[inline]
pub fn (m &Memory) should_gc() bool {
	return m.allocs_since_gc >= m.gc_threshold
}

@[inline]
pub fn (mut m Memory) gc_begin() {
	m.marked.clear()
}

pub fn (mut m Memory) gc_mark(v bc.Value) {
	if v.type == .pointer {
		addr := v.as_pointer().addr
		if addr != 0 && addr in m.blocks && addr !in m.marked {
			m.marked[addr] = true
			if m.blocks[addr] == c_addr_of_kind && v.as_pointer().type !in w.c_typed_primitives {
				inner := unsafe { *(&bc.Value(voidptr(addr))) }
				m.gc_mark(inner)
			}
		}
		return
	}
	if !v.type.is_boxed() {
		return
	}
	addr := u64(unsafe { v.value.ref })
	if addr == 0 || addr in m.marked {
		return
	}
	m.marked[addr] = true
	match v.type {
		.struct {
			s := v.as_struct()
			for f in s.fields {
				m.gc_mark(f.value)
			}
			if s.ident == w.c_builtin_array_ident {
				data_v := s.get_field(w.c_array_data_field) or { bc.c_nil_value }
				len_v := s.get_field(w.c_array_len_field) or { bc.c_nil_value }
				elem_size_v := s.get_field(w.c_array_elem_size_field) or { bc.c_nil_value }
				elem_type_v := s.get_field(w.c_array_elem_type_field) or { bc.c_nil_value }
				etype := bc.decode_wtype_int_value(elem_type_v)
				if data_v.type == .pointer && len_v.type == .int
					&& etype !in w.c_native_scalar_primitives {
					data_addr := data_v.as_pointer().addr
					arr_len := len_v.as_int()
					esize := if elem_size_v.type == .int {
						elem_size_v.as_int()
					} else {
						bc.c_sizeof_value
					}
					if data_addr != 0 && arr_len > 0 {
						for i := 0; i < arr_len; i++ {
							p := voidptr(data_addr + u64(i) * u64(esize))
							el := unsafe { *(&bc.Value(p)) }
							m.gc_mark(el)
						}
					}
				}
			}
		}
		.map {
			for _, vv in v.as_map().m {
				m.gc_mark(vv)
			}
		}
		.fixed_array {
			for el in v.as_fixed_array().elements {
				m.gc_mark(el)
			}
		}
		.union {
			m.gc_mark(v.as_union().value)
		}
		.fn {
			for cv in v.as_fn().chunk.constants {
				m.gc_mark(cv)
			}
		}
		.closure {
			for cv in v.as_closure().fun.chunk.constants {
				m.gc_mark(cv)
			}
		}
		else {}
	}
}

pub fn (mut m Memory) gc_end() {
	m.reclaim_unmarked()
	m.marked.clear()
	doubled := m.blocks.len * 2
	m.gc_threshold = if doubled > c_gc_threshold_min { doubled } else { c_gc_threshold_min }
	m.allocs_since_gc = 0
}

fn inner_data(addr u64, kind bc.ValueType) u64 {
	match kind {
		.struct {
			s := unsafe { &bc.Struct(voidptr(addr)) }
			return if s.fields.cap > 0 { u64(s.fields.data) } else { u64(0) }
		}
		.fixed_array {
			fa := unsafe { &bc.FixedArray(voidptr(addr)) }
			return if fa.elements.cap > 0 { u64(fa.elements.data) } else { u64(0) }
		}
		else {
			return 0
		}
	}
}

fn (mut m Memory) reclaim_unmarked() {
	$if !gcboehm ? {
		m.sweep_alive_data.clear()
		for addr, kind in m.blocks {
			if addr in m.marked {
				d := inner_data(addr, kind)
				if d != 0 {
					m.sweep_alive_data[d] = true
				}
			}
		}
		mut next_blocks := map[u64]bc.ValueType{}
		mut freed_count := 0
		for addr, kind in m.blocks {
			if addr in m.marked {
				next_blocks[addr] = kind
				continue
			}
			d := inner_data(addr, kind)
			if d != 0 && d !in m.sweep_alive_data {
				m.sweep_alive_data[d] = true
				unsafe { free(voidptr(d)) }
			}
			unsafe { free(voidptr(addr)) }
			freed_count++
		}
		unsafe { m.blocks.free() }
		m.blocks = next_blocks.move()
		$if vm_trace_gc ? {
			eprintln('[gc] freed ${freed_count}, live ${m.blocks.len}')
		}
	}
}

fn memory_box[T](m &Memory, x T, kind bc.ValueType) voidptr {
	p := m.alloc(int(sizeof(T)), kind)
	src := x
	unsafe { vmemcpy(p, &src, int(sizeof(T))) }
	return p
}

@[inline]
pub fn (v &VM) make_value[T](x T) bc.Value {
	return v.memory().make_value(x)
}

@[inline]
pub fn (m &Memory) make_value[T](x T) bc.Value {
	$if T is bc.Value {
		return x
	} $else $if T is bc.Nil {
		return bc.Value{
			type:  .nil
			value: bc.ValueValue{
				nil: x
			}
		}
	} $else $if T is i8 {
		return bc.Value{
			type:  .i8
			value: bc.ValueValue{
				i8: x
			}
		}
	} $else $if T is i16 {
		return bc.Value{
			type:  .i16
			value: bc.ValueValue{
				i16: x
			}
		}
	} $else $if T is i32 {
		return bc.Value{
			type:  .i32
			value: bc.ValueValue{
				i32: x
			}
		}
	} $else $if T is int {
		return bc.Value{
			type:  .int
			value: bc.ValueValue{
				int: x
			}
		}
	} $else $if T is i64 {
		return bc.Value{
			type:  .i64
			value: bc.ValueValue{
				i64: x
			}
		}
	} $else $if T is isize {
		return bc.Value{
			type:  .isize
			value: bc.ValueValue{
				isize: x
			}
		}
	} $else $if T is u8 {
		return bc.Value{
			type:  .u8
			value: bc.ValueValue{
				u8: x
			}
		}
	} $else $if T is u16 {
		return bc.Value{
			type:  .u16
			value: bc.ValueValue{
				u16: x
			}
		}
	} $else $if T is u32 {
		return bc.Value{
			type:  .u32
			value: bc.ValueValue{
				u32: x
			}
		}
	} $else $if T is u64 {
		return bc.Value{
			type:  .u64
			value: bc.ValueValue{
				u64: x
			}
		}
	} $else $if T is usize {
		return bc.Value{
			type:  .usize
			value: bc.ValueValue{
				usize: x
			}
		}
	} $else $if T is f32 {
		return bc.Value{
			type:  .f32
			value: bc.ValueValue{
				f32: x
			}
		}
	} $else $if T is f64 {
		return bc.Value{
			type:  .f64
			value: bc.ValueValue{
				f64: x
			}
		}
	} $else $if T is rune {
		return bc.Value{
			type:  .rune
			value: bc.ValueValue{
				rune: x
			}
		}
	} $else $if T is bool {
		return bc.Value{
			type:  .bool
			value: bc.ValueValue{
				bool: x
			}
		}
	} $else $if T is bc.Fn {
		return bc.Value{
			type:  .fn
			value: bc.ValueValue{
				ref: memory_box(m, x, .fn)
			}
		}
	} $else $if T is bc.Closure {
		return bc.Value{
			type:  .closure
			value: bc.ValueValue{
				ref: memory_box(m, x, .closure)
			}
		}
	} $else $if T is bc.Struct {
		return bc.Value{
			type:  .struct
			value: bc.ValueValue{
				ref: memory_box(m, x, .struct)
			}
		}
	} $else $if T is bc.Union {
		return bc.Value{
			type:  .union
			value: bc.ValueValue{
				ref: memory_box(m, x, .union)
			}
		}
	} $else $if T is bc.Enum {
		return bc.Value{
			type:  .enum
			value: bc.ValueValue{
				ref: memory_box(m, x, .enum)
			}
		}
	} $else $if T is bc.Map {
		return bc.Value{
			type:  .map
			value: bc.ValueValue{
				ref: memory_box(m, x, .map)
			}
		}
	} $else $if T is bc.FixedArray {
		return bc.Value{
			type:  .fixed_array
			value: bc.ValueValue{
				ref: memory_box(m, x, .fixed_array)
			}
		}
	} $else $if T is bc.FFISymbol {
		return bc.Value{
			type:  .ffi_symbol
			value: bc.ValueValue{
				ref: memory_box(m, x, .ffi_symbol)
			}
		}
	} $else $if T is bc.Pointer {
		return bc.Value{
			type:  .pointer
			value: bc.ValueValue{
				pointer: x
			}
		}
	} $else {
		$compile_error('Memory.make_value: unsupported payload type')
		return bc.Value{}
	}
}

// w_string_value returns a W string struct Value built on this `Memory`.
// NOTE: The str pointer "borrows" the V string data so it is only valid V string's lifetime...
pub fn (m &Memory) w_string_value(s string) bc.Value {
	return m.make_value(bc.Struct{
		ident:  w.c_builtin_string_ident
		fields: [
			bc.StructField{
				name:  'str'
				value: m.make_value(bc.Pointer.make(unsafe { u64(s.str) }))
			},
			bc.StructField{
				name:  'len'
				value: m.make_value(u32(s.len))
			},
		]
	})
}

// w_string_value_owned returns a W string struct Value owned by this `Memory`.
pub fn (m &Memory) w_string_value_owned(bytes []u8) bc.Value {
	buf := unsafe { &u8(m.alloc(bytes.len + 1, c_bytes_kind)) }
	if bytes.len > 0 {
		unsafe { vmemcpy(buf, bytes.data, bytes.len) }
	}
	unsafe {
		buf[bytes.len] = 0
	}
	return m.make_value(bc.Struct{
		ident:  w.c_builtin_string_ident
		fields: [
			bc.StructField{
				name:  'str'
				value: m.make_value(bc.Pointer.make(u64(buf)))
			},
			bc.StructField{
				name:  'len'
				value: m.make_value(u32(bytes.len))
			},
		]
	})
}

pub fn (m &Memory) alloc_cstring(bytes string) bc.Pointer {
	buf := unsafe { &u8(m.alloc(bytes.len + 1, c_bytes_kind)) }
	if bytes.len > 0 {
		unsafe { vmemcpy(buf, bytes.str, bytes.len) }
	}
	unsafe {
		buf[bytes.len] = 0
	}
	mut memory := unsafe { m }
	memory.cstrings[u64(buf)] = bytes
	return bc.Pointer.make(u64(buf))
}

// concat_w_strings builds a W string with the bytes are owned by `Memory`.
pub fn (m &Memory) concat_w_strings(ls string, rs string) bc.Value {
	total := ls.len + rs.len
	buf := unsafe { &u8(m.alloc(total + 1, c_bytes_kind)) }
	unsafe {
		vmemcpy(buf, ls.str, ls.len)
		vmemcpy(&buf[ls.len], rs.str, rs.len)
		buf[total] = 0
	}
	return m.w_string_value(unsafe { tos(buf, total) })
}

// deep_copy returns an independent copy of `v` allocated in this `Memory.
pub fn (m &Memory) deep_copy(v bc.Value) bc.Value {
	return match v.type {
		.struct {
			s := v.as_struct()
			mut new_fields := []bc.StructField{cap: s.fields.len}
			for f in s.fields {
				new_fields << bc.StructField{
					name:  f.name
					value: m.deep_copy(f.value)
				}
			}
			m.make_value(bc.Struct{
				ident:  s.ident
				fields: new_fields
			})
		}
		.fixed_array {
			fa := v.as_fixed_array()
			mut new_elements := []bc.Value{cap: fa.elements.len}
			for el in fa.elements {
				new_elements << m.deep_copy(el)
			}
			m.make_value(bc.FixedArray{
				elements: new_elements
			})
		}
		.union {
			u := v.as_union()
			m.make_value(bc.Union{
				ident: u.ident
				value: m.deep_copy(u.value)
			})
		}
		.map {
			hm := v.as_map()
			mut new_m := map[string]bc.Value{}
			for k, val in hm.m {
				new_m[k] = m.deep_copy(val)
			}
			m.make_value(bc.Map{
				m: new_m
			})
		}
		.fn {
			m.make_value(v.as_fn())
		}
		.closure {
			m.make_value(v.as_closure())
		}
		.enum {
			m.make_value(v.as_enum())
		}
		.ffi_symbol {
			m.make_value(v.as_ffi_symbol())
		}
		else {
			v
		}
	}
}

// value_add returns `l + r`. It handles pointer arithmetic, string concat and numeric add.
// NOTE: string concat's are owned by this `Memory`.
pub fn (m &Memory) value_add(l bc.Value, r bc.Value) bc.Value {
	if l.type == .pointer {
		lp := l.as_pointer()
		return m.make_value(bc.Pointer.make(lp.addr + u64(bc.numeric_to_i64(r)), type: lp.type))
	}
	if r.type == .pointer {
		rp := r.as_pointer()
		return m.make_value(bc.Pointer.make(u64(bc.numeric_to_i64(l)) + rp.addr, type: rp.type))
	}
	if l.type == .struct && l.as_struct().is_builtin_complex_type(.string) {
		ls := l.as_struct().wstring_to_vstring()
		if r.type == .struct && r.as_struct().is_builtin_complex_type(.string) {
			return m.concat_w_strings(ls, r.as_struct().wstring_to_vstring())
		}
		rs := r.string()
		// TODO: 'mon' + 'key' will/should be invalid W ASAP
		result := m.concat_w_strings(ls, rs)
		unsafe { rs.free() }
		return result
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Memory.value_add can not add (${l.type_name()} + ${r.type_name()}) "${l.literal()}" + "${r.literal()}"')
	}
	if l.is_float() || r.is_float() {
		return m.make_value(bc.numeric_to_f64(l) + bc.numeric_to_f64(r))
	}
	return match l.type {
		.i8 { m.make_value(l.as_i8() + i8(bc.numeric_to_i64(r))) }
		.i16 { m.make_value(l.as_i16() + i16(bc.numeric_to_i64(r))) }
		.i32 { m.make_value(l.as_i32() + i32(bc.numeric_to_i64(r))) }
		.int { m.make_value(l.as_int() + int(bc.numeric_to_i64(r))) }
		.i64 { m.make_value(l.as_i64() + i64(bc.numeric_to_i64(r))) }
		.isize { m.make_value(l.as_isize() + isize(bc.numeric_to_i64(r))) }
		.u8 { m.make_value(l.as_u8() + u8(bc.numeric_to_i64(r))) }
		.u16 { m.make_value(l.as_u16() + u16(bc.numeric_to_i64(r))) }
		.u32 { m.make_value(l.as_u32() + u32(bc.numeric_to_i64(r))) }
		.u64 { m.make_value(l.as_u64() + u64(bc.numeric_to_i64(r))) }
		.usize { m.make_value(l.as_usize() + usize(bc.numeric_to_i64(r))) }
		else { m.make_value(bc.numeric_to_i64(l) + bc.numeric_to_i64(r)) }
	}
}
