// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import w
import w.bytecode as bc

fn C.GC_add_roots(voidptr, voidptr)

fn C.GC_remove_roots(voidptr, voidptr)

fn C.GC_is_heap_ptr(voidptr) int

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
	w_buffers        map[u64]u64     // track `@[w_allocator]` activity
	w_owners         map[u64]u64     // GC Hell ... (allocator's `user_data`)
	w_regions        map[u64]WRegion // GC Hell regions of W allocators (e.g. arena buffers) by base address
pub mut:
	cstrings map[u64]string
}

struct WRegion {
	size  u64
	owner u64
}

pub fn (mut m Memory) track_buffer(addr u64, size u64, owner u64) {
	if addr != 0 && size > 0 {
		$if gcboehm ? {
			prev := m.w_buffers[addr] or { 0 }
			if prev > size {
				prev_owner := m.w_owners[addr] or { 0 }
				if prev_owner != owner {
					m.w_regions[addr] = WRegion{
						size:  prev
						owner: prev_owner
					}
					C.GC_remove_roots(voidptr(addr), voidptr(addr + prev))
				}
			}
			m.w_owners[addr] = owner
			if C.GC_is_heap_ptr(voidptr(addr)) == 0 {
				C.GC_add_roots(voidptr(addr), voidptr(addr + size))
			}
			m.w_buffers[addr] = size
			return
		}
		prev := m.w_buffers[addr] or { 0 }
		if prev <= size {
			m.w_buffers[addr] = size
		}
	}
}

pub fn (mut m Memory) untrack_buffer(addr u64, owner u64) {
	if addr != 0 {
		$if gcboehm ? {
			if region := m.w_regions[addr] {
				if region.owner == owner {
					C.GC_remove_roots(voidptr(addr), voidptr(addr + region.size))
					m.w_regions.delete(addr)
					m.w_buffers[addr] = 0 // "Tombstone"
					return
				}
			}
			size := m.w_buffers[addr] or { 0 }
			if size > 0 {
				C.GC_remove_roots(voidptr(addr), voidptr(addr + size))
			}
		}
		m.w_buffers[addr] = 0 // "Tombstone"
	}
}

fn (m &Memory) alloc(size int, kind bc.ValueType) voidptr {
	mut memory := unsafe { m }
	p := unsafe { malloc(size) }
	memory.blocks[u64(p)] = kind
	memory.allocs_since_gc++
	return p
}

pub fn (mut m Memory) shutdown() {
	$if gcboehm ? {
		for addr, size in m.w_buffers {
			if size > 0 {
				C.GC_remove_roots(voidptr(addr), voidptr(addr + size))
			}
		}
	}
	unsafe {
		m.marked.clear()
		m.reclaim_unmarked()
		m.marked.free()
		m.blocks.free()
		m.sweep_alive_data.free()
		m.w_buffers.free()
		m.w_owners.free()
		m.w_regions.free()
		m.cstrings.free()
	}
	// m.blocks.clear()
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
		if addr == 0 {
			return
		}
		if addr in m.blocks {
			if addr !in m.marked {
				if m.blocks[addr] == c_addr_of_kind {
					// `&local`/`&global` cell holds a "boxed" bc.Value, unless it is raw primitive bytes
					m.marked[addr] = true
					if v.as_pointer().type !in w.c_typed_primitives {
						inner := unsafe { *(&bc.Value(voidptr(addr))) }
						m.gc_mark(inner)
					}
				} else {
					// Pointer into a "boxed" value (`&Struct{}`, `&context`, ...) or raw byte block.
					// Mark it AND recurse its children.
					m.gc_mark_addr(addr)
				}
			}
		} else if addr in m.w_buffers {
			// Pointer into a W buffer `@[w_allocator]`
			m.gc_scan_buffer(addr)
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
	m.gc_mark_children(v.type, addr)
}

fn (mut m Memory) gc_mark_children(kind bc.ValueType, addr u64) {
	match kind {
		.struct {
			s := unsafe { &bc.Struct(voidptr(addr)) }
			for f in s.fields {
				m.gc_mark(f.value)
			}
		}
		.fixed_array {
			fa := unsafe { &bc.FixedArray(voidptr(addr)) }
			for el in fa.elements {
				m.gc_mark(el)
			}
		}
		.union {
			u := unsafe { &bc.Union(voidptr(addr)) }
			m.gc_mark(u.value)
		}
		.fn {
			f := unsafe { &bc.Fn(voidptr(addr)) }
			for cv in f.chunk.constants {
				m.gc_mark(cv)
			}
		}
		.closure {
			cl := unsafe { &bc.Closure(voidptr(addr)) }
			for cv in cl.fun.chunk.constants {
				m.gc_mark(cv)
			}
		}
		else {}
	}
}

fn (mut m Memory) gc_scan_buffer(base u64) {
	if base in m.marked {
		return
	}
	size := m.w_buffers[base]
	if size == 0 {
		// Tombstoned (freed) buffer
		return
	}
	m.marked[base] = true
	mut off := u64(0)
	for off + 8 <= size {
		word := unsafe { *(&u64(voidptr(base + off))) }
		if word != 0 {
			if word in m.blocks {
				m.gc_mark_addr(word)
			} else if word in m.w_buffers {
				m.gc_scan_buffer(word)
			}
		}
		off += 8
	}
}

fn (mut m Memory) gc_mark_addr(addr u64) {
	if addr in m.marked {
		return
	}
	m.marked[addr] = true
	kind := m.blocks[addr]
	match kind {
		.struct, .fixed_array, .union, .fn, .closure, .enum, .ffi_symbol {
			m.gc_mark_children(kind, addr)
		}
		.pointer {
			inner := unsafe { *(&bc.Value(voidptr(addr))) }
			m.gc_mark(inner)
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
		// NOTE: ease V map memory operations a bit by deleting a "batch" of dead entries.
		mut dead_addrs := []u64{}
		for addr, kind in m.blocks {
			if addr in m.marked {
				continue
			}
			d := inner_data(addr, kind)
			if d != 0 && d !in m.sweep_alive_data {
				m.sweep_alive_data[d] = true
				unsafe { free(voidptr(d)) }
			}
			unsafe { free(voidptr(addr)) }
			dead_addrs << addr
		}
		for addr in dead_addrs {
			m.blocks.delete(addr)
		}
		$if vm_trace_gc ? {
			eprintln('[gc] freed ${dead_addrs.len}, live ${m.blocks.len}')
		}
		unsafe { dead_addrs.free() }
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
				name:  w.c_string_str_field
				value: m.make_value(bc.Pointer.make(unsafe { u64(s.str) }))
			},
			bc.StructField{
				name:  w.c_string_len_field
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
			if s.is_builtin_that_should_be_passed_as_reference() {
				return v
			}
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
		else {
			// `.fn`/`.closure`/`.enum`/`.ffi_symbol` (and primitives) should work like copying a C function pointer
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
