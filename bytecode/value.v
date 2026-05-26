// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module bytecode

import w
import w.types

type Nil = u8

pub const c_nil = Nil(`\0`)
pub const c_sizeof_value = int(sizeof(Value))

// c_closure_max_free is the maximum number of captured (aka. "free") variables a single closure can hold.
pub const c_closure_max_free = 8

// FreeSlot hold the captured ("free") variables for *one* closure
pub struct FreeSlot {
pub mut:
	values [c_closure_max_free]Value
}

pub type Value = Nil
	| i8
	| i16
	| i32
	| int
	| i64
	| isize
	| u8
	| u16
	| u32
	| u64
	| usize
	| f32
	| f64
	| rune
	| bool
	| Fn
	| Closure
	| Struct
	| Union
	| Enum
	| Map
	| FixedArray
	| FFISymbol
	| Pointer

pub struct FixedArray {
pub mut:
	elements []Value
}

@[noinit]
pub struct Pointer {
pub:
	addr u64
	type w.Type = .void
}

@[params]
pub struct PointerConfig {
pub:
	type w.Type = .void
}

pub fn Pointer.make(addr u64, config PointerConfig) Pointer {
	return Pointer{
		addr: addr
		type: config.type
	}
}

// w_string returns a W string struct Value from a V string.
// The str pointer "borrows" the V string data it is thus only valid for the V string's lifetime.
pub fn w_string_value(s string) Value {
	return Value(Struct{
		ident:  w.c_builtin_string_ident
		fields: {
			'str': Value(Pointer.make(unsafe { u64(s.str) }))
			'len': Value(u32(s.len))
		}
	})
}

// wstring_to_vstring returns a V string from a W string struct Value.
pub fn (v Value) wstring_to_vstring() string {
	s := v as Struct
	assert s.ident == w.c_builtin_string_ident
	return s.wstring_to_vstring()
}

// wstring_to_vstring returns a V string from a W string Struct.
pub fn (s &Struct) wstring_to_vstring() string {
	assert s.ident == w.c_builtin_string_ident
	ptr_val := s.fields['str'] or { panic('(${@FILE_LINE}) string struct missing "str" field') }
	len_val := s.fields['len'] or { panic('(${@FILE_LINE}) string struct missing "len" field') }
	str_len := match len_val {
		u32 { int(len_val) }
		int { int(len_val) }
		else { panic('(${@FILE_LINE}) string struct "len" field has unexpected type ${len_val.type_name()}') }
	}
	return unsafe { tos(voidptr((ptr_val as Pointer).addr), str_len) }
}

pub struct Fn {
pub mut:
	arity      int // aka. "number of parameters the function expects"
	chunk      Chunk
	name       string
	num_locals int
}

// FFISymbol holds data about FFI symbols. Symbols are either functions or constants.
pub struct FFISymbol {
pub mut:
	name    string
	type    types.Type
	foreign types.Foreign
}

pub fn (f &FFISymbol) is_fn() bool {
	return f.type is types.FnType
}

pub fn FFISymbol.make_fn(name string, fn_type types.FnType) FFISymbol {
	foreign := fn_type.foreign or {
		panic('(${@FILE_LINE}) FFISymbol.make_fn("${name}"): FnType has no .foreign')
	}

	return FFISymbol{
		name:    name
		type:    fn_type
		foreign: types.Foreign{
			type:      foreign.type
			symbol:    if foreign.symbol == '' { name } else { foreign.symbol }
			is_getter: foreign.is_getter
		}
	}
}

pub fn FFISymbol.make_var(name string, type types.Type, foreign types.Foreign) FFISymbol {
	assert type !is types.FnType, '(${@FILE_LINE}) FFISymbol.make_var("${name}"): type is FnType, use FFISymbol.make_fn instead'
	return FFISymbol{
		name:    name
		type:    type
		foreign: types.Foreign{
			type:      foreign.type
			symbol:    if foreign.symbol == '' { name } else { foreign.symbol }
			is_getter: foreign.is_getter
		}
	}
}

pub fn (f &FFISymbol) fn_type() types.FnType {
	assert f.is_fn(), '(${@FILE_LINE}) FFISymbol "${f.name}" is not a fn (type: ${f.type.ident()})'
	ft := f.type as types.FnType
	if existing := ft.foreign {
		expected_symbol := if existing.symbol == '' { f.name } else { existing.symbol }
		expected_lib := (existing.type as types.FFILib).lib
		actual_lib := (f.foreign.type as types.FFILib).lib
		assert expected_symbol == f.foreign.symbol && expected_lib == actual_lib, '(${@FILE_LINE}) FFISymbol "${f.name}" peer .foreign and FnType.foreign diverged'
	}
	return ft
}

pub struct Closure {
pub mut:
	fun Fn

	free_index i32 = -1 // position in `VM.free_pool` of this closure's `FreeSlot`
	free_count u8 // NOTE: Not strictly needed but nice to guard against bugs
}

pub enum FnType {
	function
	script
}

pub struct Struct {
pub:
	ident string
pub mut:
	fields map[string]Value
}

pub fn (a Struct) == (b Struct) bool {
	if a.is_builtin_complex_type(.string) && b.is_builtin_complex_type(.string) {
		return a.wstring_to_vstring() == b.wstring_to_vstring()
	}
	return a.ident == b.ident && a.fields == b.fields
}

pub fn (s &Struct) is_builtin_complex_type(bt w.BuiltinComplexType) bool {
	return s.ident == bt.ident()
}

pub fn Struct.create(ident string, values ...Value) Struct {
	assert values.len % 2 == 0
	mut s := Struct{
		ident: ident
	}
	for i := 0; i < values.len; i += 2 {
		s.set_field(values[i].wstring_to_vstring(), values[i + 1])
	}
	return s
}

pub fn (mut s Struct) set_field(ident string, value Value) {
	s.fields[ident] = value
}

pub fn (s &Struct) get_field(ident string) !Value {
	return s.fields[ident] or { error('Struct.get_field(${ident}) not found') }
}

pub struct Union {
pub:
	ident string
pub mut:
	value Value
}

pub struct Enum {
pub:
	ident       string
	field_ident string
	value       i64
}

pub struct Map {
mut:
	m map[string]Value
}

pub fn Map.create(values ...Value) Map {
	assert values.len % 2 == 0
	mut m := Map{}
	for i := 0; i < values.len; i += 2 {
		m.set(values[i], values[i + 1])
	}
	return m
}

pub fn (mut m Map) set(key Value, value Value) {
	m.m[key.string()] = value
}

pub fn (m &Map) get(key Value) !Value {
	return m.m[key.string()] or { return error('Map.get(${key.string()}) not found') }
}

pub fn (m &Map) len() int {
	return m.m.len
}

pub enum Kind as u8 {
	nil
	pointer
	number
	bool
	rune
	string
	function
	foreign
	closure
	struct
	union
	enum
	map
	fixed_array
}

pub fn (v Value) debug() string {
	return v.string().replace('\n', ' ').replace('  ', ' ').replace('  ', ' ')
}

pub fn (v Value) string() string {
	return match v {
		i8, i16, i32, int, i64, isize, u8, u16, u32, u64, usize, f32, f64, rune, bool {
			Value(v).literal()
		}
		Fn, Nil, Closure, Union, Enum, Map, FFISymbol {
			Value(v).literal()
		}
		FixedArray {
			mut elems := []string{cap: v.elements.len}
			for e in v.elements {
				elems << e.string()
			}
			'[${elems.join(', ')}]'
		}
		Pointer {
			if v.addr == 0 {
				'&nil'
			} else {
				mut heap_val := Value(c_nil)
				unsafe { vmemcpy(&heap_val, voidptr(v.addr), c_sizeof_value) }
				// Only dereference if the heap contains a W-managed value (struct/union/enum).
				// Raw C pointers (e.g. mem.c_malloc) won't contain a valid sumtype
				if heap_val is Struct || heap_val is Union {
					'&${heap_val.string()}'
				} else {
					'0x${v.addr.hex()}'
				}
			}
		}
		Struct {
			if v.is_builtin_complex_type(.string) {
				v.wstring_to_vstring()
			} else if v.is_builtin_complex_type(.array) {
				data_val := v.fields['data'] or { Value(c_nil) }
				len_val := v.fields['len'] or { Value(c_nil) }
				elem_size_val := v.fields['elem_size'] or { Value(c_nil) }
				if data_val is Pointer && len_val is int && elem_size_val is int {
					arr_len := len_val as int
					if arr_len == 0 {
						'[]'
					} else if (data_val as Pointer).addr == 0 {
						panic('(${@FILE_LINE}) array literal: null data pointer with len ${arr_len}')
					} else {
						e_size := elem_size_val as int
						data_ptr := (data_val as Pointer).addr
						mut elems := []string{cap: arr_len}
						for i in 0 .. arr_len {
							ptr := data_ptr + u64(i) * u64(e_size)
							mut elem := Value(c_nil)
							unsafe { vmemcpy(&elem, voidptr(ptr), c_sizeof_value) }
							if elem.kind() == .string {
								elems << "'${elem.string()}'"
							} else {
								elems << elem.string()
							}
						}
						'[${elems.join(', ')}]'
					}
				} else {
					'[]'
				}
			} else {
				Value(v).literal()
			}
		}
	}
}

pub fn (v Value) literal() string {
	return match v {
		Fn {
			'<fn ${v.name}/${v.arity}>'
		}
		Closure {
			'<closure ${v.fun.name}[${v.free_count}]/${v.fun.arity}>'
		}
		FFISymbol {
			ffi_lib := v.foreign.type as types.FFILib
			if v.is_fn() {
				ft := v.type as types.FnType
				'<fn ${v.name}/${ft.params.len} (${ffi_lib.type}:${ffi_lib.lib})>'
			} else {
				getter_marker := if v.foreign.is_getter { ' getter' } else { '' }
				'<extern ${v.name}: ${v.type.ident()} (${ffi_lib.type}:${ffi_lib.lib} sym:${v.foreign.symbol}${getter_marker})>'
			}
		}
		Nil {
			'nil'
		}
		Struct {
			if v.is_builtin_complex_type(.string) {
				return "'${v.wstring_to_vstring()}'"
			}
			mut s := '${v.ident} {\n'
			for field, val in v.fields {
				s += '  ${field}: ${val.literal()}\n'
			}
			// NOTE: methods are separate FnExpr, so no need to include them here.
			s += '}'
			s // BUG: ' <- fixes (TS?) syntax highlighting :(
		}
		Union {
			'${v.ident} {\n  ${v.value.literal()}\n}'
		}
		Enum {
			'.${v.field_ident}'
		}
		i8, i16, i32, int, i64, isize, u8, u16, u32, u64, usize, f32, f64, rune, bool {
			'${v}'
		}
		Pointer {
			'0x${v.addr.hex()}'
		}
		else {
			v.str().all_after('(').all_before(')')
		}
	}
}

// deep_copy returns an independent copy of `v`.
pub fn (v Value) deep_copy() Value {
	return match v {
		Struct {
			mut new_fields := map[string]Value{}
			for k, val in v.fields {
				new_fields[k] = val.deep_copy()
			}
			Value(Struct{
				ident:  v.ident
				fields: new_fields
			})
		}
		FixedArray {
			mut new_elements := []Value{cap: v.elements.len}
			for el in v.elements {
				new_elements << el.deep_copy()
			}
			Value(FixedArray{
				elements: new_elements
			})
		}
		Union {
			Value(Union{
				ident: v.ident
				value: v.value.deep_copy()
			})
		}
		Map {
			mut new_m := map[string]Value{}
			for k, val in v.m {
				new_m[k] = val.deep_copy()
			}
			Value(Map{
				m: new_m
			})
		}
		else {
			v
		}
	}
}

pub fn (v Value) kind() Kind {
	return match v {
		i8, i16, i32, int, i64, isize, u8, u16, u32, u64, usize, f32, f64 {
			Kind.number
		}
		rune {
			Kind.rune
		}
		bool {
			Kind.bool
		}
		Fn {
			Kind.function
		}
		Closure {
			Kind.closure
		}
		FFISymbol {
			Kind.foreign
		}
		Struct {
			if v.is_builtin_complex_type(.string) {
				Kind.string
			} else {
				Kind.struct
			}
		}
		Union {
			Kind.union
		}
		Enum {
			Kind.enum
		}
		Map {
			Kind.map
		}
		FixedArray {
			Kind.fixed_array
		}
		Pointer {
			Kind.pointer
		}
		Nil {
			Kind.nil
		}
	}
}

pub fn (v Value) not() Value {
	return match v {
		bool {
			!bool(v)
		}
		else {
			panic('(${@FILE_LINE}) Value.not can not (! flip) non-bool value "${v.literal()}"')
		}
	}
}

pub fn (v Value) negate() Value {
	return match v {
		i8 { Value(-i8(v)) }
		i16 { Value(-i16(v)) }
		i32 { Value(-i32(v)) }
		int { Value(-int(v)) }
		i64 { Value(-i64(v)) }
		isize { Value(-isize(v)) }
		u8, u16, u32, u64, usize { Value(-i64(v)) }
		f32 { Value(-f32(v)) }
		f64 { Value(-f64(v)) }
		else { panic('(${@FILE_LINE}) Value.negate can not negate "${v.literal()}"') }
	}
}

pub fn (v Value) eq(a Value) Value {
	match v {
		bool {
			if a is bool {
				return v == a
			}
		}
		i8 {
			if a is i8 {
				return v == a
			}
		}
		i16 {
			if a is i16 {
				return v == a
			}
		}
		i32 {
			if a is i32 {
				return v == a
			}
		}
		int {
			if a is int {
				return v == a
			}
		}
		i64 {
			if a is i64 {
				return v == a
			}
		}
		isize {
			if a is isize {
				return v == a
			}
		}
		u8 {
			if a is u8 {
				return v == a
			}
		}
		u16 {
			if a is u16 {
				return v == a
			}
		}
		u32 {
			if a is u32 {
				return v == a
			}
		}
		u64 {
			if a is u64 {
				return v == a
			}
		}
		usize {
			if a is usize {
				return v == a
			}
		}
		f32 {
			if a is f32 {
				return v == a
			}
		}
		f64 {
			if a is f64 {
				return v == a
			}
		}
		rune {
			if a is rune {
				return v == a
			}
		}
		Struct {
			if v.is_builtin_complex_type(.string) {
				if a is Struct && a.is_builtin_complex_type(.string) {
					return v.wstring_to_vstring() == a.wstring_to_vstring()
				}
				return false
			}
			if a is Struct {
				if v.ident != a.ident {
					return false
				}
				if v.fields.len != a.fields.len {
					return false
				}
				for k, val in v.fields {
					a_val := a.fields[k] or { return false }
					if val.eq(a_val) != Value(true) {
						return false
					}
				}
				return true
			}
		}
		Union {
			if a is Union {
				if v.ident != a.ident {
					return false
				}
				return v.value.eq(a.value)
			}
		}
		Enum {
			if a is Enum {
				return v.value == a.value
			}
			panic('TODO: Enum == ${a.type_name()} not implemented')
		}
		Map {
			if a is Map {
				if v.len() != a.len() {
					return false
				}
				for key, value in v.m {
					res_val := a.m[key] or { return false }.eq(value)
					if res_val !is bool {
						return false
					}
					res := res_val as bool
					if !res {
						return false
					}
				}
				return true
			}
			return false
		}
		Fn {
			if a is Fn {
				return v.name == a.name && v.arity == a.arity
			}
			return false
		}
		Closure {
			if a is Closure {
				return v.fun.name == a.fun.name && v.fun.arity == a.fun.arity
			}
			return false
		}
		FFISymbol {
			if a is FFISymbol {
				return v.name == a.name && v.foreign.symbol == a.foreign.symbol
					&& v.foreign.is_getter == a.foreign.is_getter
			}
			return false
		}
		Pointer {
			if a is Pointer {
				return v.addr == a.addr
			}
			return false
		}
		Nil {
			if a is Nil {
				return true
			}
		}
		FixedArray {
			if a is FixedArray {
				if v.elements.len != a.elements.len {
					return false
				}
				for i, e in v.elements {
					eq_val := e.eq(a.elements[i])
					if eq_val !is bool || !(eq_val as bool) {
						return false
					}
				}
				return true
			}
			return false
		}
	}
	if v.is_numeric() && a.is_numeric() {
		return numeric_cmp(v, a) == 0
	}
	return false
}

pub fn numeric_to_f64(v Value) f64 {
	return match v {
		int {
			f64(v)
		}
		i8 {
			f64(v)
		}
		i16 {
			f64(v)
		}
		i32 {
			f64(v)
		}
		i64 {
			f64(v)
		}
		isize {
			f64(v)
		}
		u8 {
			f64(v)
		}
		u16 {
			f64(v)
		}
		u32 {
			f64(v)
		}
		u64 {
			f64(v)
		}
		usize {
			f64(v)
		}
		f32 {
			f64(v)
		}
		f64 {
			f64(v)
		}
		else {
			panic('(${@FILE_LINE}) cannot convert ${v.type_name()} to f64')
		}
	}
}

pub fn numeric_to_u64(v Value) u64 {
	return match v {
		int { u64(v) }
		i8 { u64(v) }
		i16 { u64(v) }
		i32 { u64(v) }
		i64 { u64(v) }
		isize { u64(v) }
		u8 { u64(v) }
		u16 { u64(v) }
		u32 { u64(v) }
		u64 { v }
		usize { u64(v) }
		f32 { u64(v) }
		f64 { u64(v) }
		rune { u64(u32(v)) }
		else { panic('(${@FILE_LINE}) cannot convert ${v.type_name()} to u64') }
	}
}

pub fn numeric_to_i64(v Value) i64 {
	return match v {
		int { i64(v) }
		i8 { i64(v) }
		i16 { i64(v) }
		i32 { i64(v) }
		i64 { i64(v) }
		isize { i64(v) }
		u8 { i64(v) }
		u16 { i64(v) }
		u32 { i64(v) }
		u64 { i64(v) }
		usize { i64(v) }
		f32 { i64(v) }
		f64 { i64(v) }
		rune { i64(u32(v)) }
		else { panic('(${@FILE_LINE}) cannot convert ${v.type_name()} to i64') }
	}
}

// cast_to converts a numeric Value to the given primitive `target` type.
pub fn (v Value) cast_to(target w.Type) Value {
	return match target {
		.i8 { Value(i8(numeric_to_i64(v))) }
		.i16 { Value(i16(numeric_to_i64(v))) }
		.i32 { Value(i32(numeric_to_i64(v))) }
		.int { Value(int(numeric_to_i64(v))) }
		.i64 { Value(numeric_to_i64(v)) }
		.isize { Value(isize(numeric_to_i64(v))) }
		.u8 { Value(u8(numeric_to_i64(v))) }
		.u16 { Value(u16(numeric_to_i64(v))) }
		.u32 { Value(u32(numeric_to_i64(v))) }
		.u64 { Value(u64(numeric_to_i64(v))) }
		.usize { Value(usize(numeric_to_i64(v))) }
		.f32 { Value(f32(numeric_to_f64(v))) }
		.f64 { Value(numeric_to_f64(v)) }
		.char { Value(u8(numeric_to_i64(v))) }
		else { panic('(${@FILE_LINE}) cannot cast to non-primitive type "${target}"') }
	}
}

pub fn (v Value) is_float() bool {
	return v is f32 || v is f64
}

pub fn (v Value) is_numeric() bool {
	return match v {
		int, i8, i16, i32, i64, isize, u8, u16, u32, u64, usize, f32, f64 { true }
		else { false }
	}
}

// is_signed_negative returns true when `v` is a signed integer value strictly less than zero.
pub fn (v Value) is_signed_negative() bool {
	return match v {
		i8 { v < 0 }
		i16 { v < 0 }
		i32 { v < 0 }
		int { v < 0 }
		i64 { v < 0 }
		isize { v < 0 }
		else { false }
	}
}

// numeric_cmp compares `l` and `r` by mathematical value.
pub fn numeric_cmp(l Value, r Value) int {
	assert l.is_numeric(), '(${@FILE_LINE}) numeric_cmp: left operand is not numeric, got "${l.type_name()}"'
	assert r.is_numeric(), '(${@FILE_LINE}) numeric_cmp: right operand is not numeric, got "${r.type_name()}"'
	if l.is_float() || r.is_float() {
		a := numeric_to_f64(l)
		b := numeric_to_f64(r)
		return if a < b {
			-1
		} else if a > b {
			1
		} else {
			0
		}
	}
	l_neg := l.is_signed_negative()
	r_neg := r.is_signed_negative()
	if l_neg && !r_neg {
		return -1
	}
	if !l_neg && r_neg {
		return 1
	}
	if l is u64 || r is u64 {
		// Both operands are non-negative here (l_neg == r_neg == false).
		a := numeric_to_u64(l)
		b := numeric_to_u64(r)
		return if a < b {
			-1
		} else if a > b {
			1
		} else {
			0
		}
	}
	a := numeric_to_i64(l)
	b := numeric_to_i64(r)
	return if a < b {
		-1
	} else if a > b {
		1
	} else {
		0
	}
}

pub fn (l Value) lt(r Value) Value {
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.lt can not do (${l.type_name()} < ${r.type_name()}) "${l.literal()}" < "${r.literal()}"')
	}
	return Value(numeric_cmp(l, r) < 0)
}

pub fn (l Value) gt(r Value) Value {
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.gt can not do (${l.type_name()} > ${r.type_name()}) "${l.literal()}" > "${r.literal()}"')
	}
	return Value(numeric_cmp(l, r) > 0)
}

pub fn (l Value) add(r Value) Value {
	if l is Pointer {
		lp := l as Pointer
		return Value(Pointer.make(lp.addr + u64(numeric_to_i64(r)), type: lp.type))
	}
	if r is Pointer {
		rp := r as Pointer
		return Value(Pointer.make(u64(numeric_to_i64(l)) + rp.addr, type: rp.type))
	}
	if l is Struct && (l as Struct).is_builtin_complex_type(.string) {
		ls := (l as Struct).wstring_to_vstring()
		rs := if r is Struct && r.is_builtin_complex_type(.string) {
			r.wstring_to_vstring()
		} else {
			r.string()
		}
		return w_string_value('${ls}${rs}')
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.add can not add (${l.type_name()} + ${r.type_name()}) "${l.literal()}" + "${r.literal()}"')
	}
	if l.is_float() || r.is_float() {
		return numeric_to_f64(l) + numeric_to_f64(r)
	}
	return match l {
		i8 { Value(l + i8(numeric_to_i64(r))) }
		i16 { Value(l + i16(numeric_to_i64(r))) }
		i32 { Value(l + i32(numeric_to_i64(r))) }
		int { Value(l + int(numeric_to_i64(r))) }
		i64 { Value(l + i64(numeric_to_i64(r))) }
		isize { Value(l + isize(numeric_to_i64(r))) }
		u8 { Value(l + u8(numeric_to_i64(r))) }
		u16 { Value(l + u16(numeric_to_i64(r))) }
		u32 { Value(l + u32(numeric_to_i64(r))) }
		u64 { Value(l + u64(numeric_to_i64(r))) }
		usize { Value(l + usize(numeric_to_i64(r))) }
		else { Value(numeric_to_i64(l) + numeric_to_i64(r)) }
	}
}

pub fn (l Value) subtract(r Value) Value {
	if l is Pointer {
		lp := l as Pointer
		return Value(Pointer.make(lp.addr - u64(numeric_to_i64(r)), type: lp.type))
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.subtract can not subtract (${l.type_name()} - ${r.type_name()}) "${l.literal()}" - "${r.literal()}"')
	}
	if l.is_float() || r.is_float() {
		return numeric_to_f64(l) - numeric_to_f64(r)
	}
	return match l {
		i8 { Value(l - i8(numeric_to_i64(r))) }
		i16 { Value(l - i16(numeric_to_i64(r))) }
		i32 { Value(l - i32(numeric_to_i64(r))) }
		int { Value(l - int(numeric_to_i64(r))) }
		i64 { Value(l - i64(numeric_to_i64(r))) }
		isize { Value(l - isize(numeric_to_i64(r))) }
		u8 { Value(l - u8(numeric_to_i64(r))) }
		u16 { Value(l - u16(numeric_to_i64(r))) }
		u32 { Value(l - u32(numeric_to_i64(r))) }
		u64 { Value(l - u64(numeric_to_i64(r))) }
		usize { Value(l - usize(numeric_to_i64(r))) }
		else { Value(numeric_to_i64(l) - numeric_to_i64(r)) }
	}
}

pub fn (l Value) multiply(r Value) Value {
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.multiply can not multiply (${l.type_name()} * ${r.type_name()}) "${l.literal()}" * "${r.literal()}"')
	}
	if l.is_float() || r.is_float() {
		return numeric_to_f64(l) * numeric_to_f64(r)
	}
	return match l {
		i8 { Value(l * i8(numeric_to_i64(r))) }
		i16 { Value(l * i16(numeric_to_i64(r))) }
		i32 { Value(l * i32(numeric_to_i64(r))) }
		int { Value(l * int(numeric_to_i64(r))) }
		i64 { Value(l * i64(numeric_to_i64(r))) }
		isize { Value(l * isize(numeric_to_i64(r))) }
		u8 { Value(l * u8(numeric_to_i64(r))) }
		u16 { Value(l * u16(numeric_to_i64(r))) }
		u32 { Value(l * u32(numeric_to_i64(r))) }
		u64 { Value(l * u64(numeric_to_i64(r))) }
		usize { Value(l * usize(numeric_to_i64(r))) }
		else { Value(numeric_to_i64(l) * numeric_to_i64(r)) }
	}
}

pub fn (l Value) divide(r Value) Value {
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.divide can not divide (${l.type_name()} / ${r.type_name()}) "${l.literal()}" / "${r.literal()}"')
	}
	if l.is_float() || r.is_float() {
		return numeric_to_f64(l) / numeric_to_f64(r)
	}
	return match l {
		i8 { Value(l / i8(numeric_to_i64(r))) }
		i16 { Value(l / i16(numeric_to_i64(r))) }
		i32 { Value(l / i32(numeric_to_i64(r))) }
		int { Value(l / int(numeric_to_i64(r))) }
		i64 { Value(l / i64(numeric_to_i64(r))) }
		isize { Value(l / isize(numeric_to_i64(r))) }
		u8 { Value(l / u8(numeric_to_i64(r))) }
		u16 { Value(l / u16(numeric_to_i64(r))) }
		u32 { Value(l / u32(numeric_to_i64(r))) }
		u64 { Value(l / u64(numeric_to_i64(r))) }
		usize { Value(l / usize(numeric_to_i64(r))) }
		else { Value(numeric_to_i64(l) / numeric_to_i64(r)) }
	}
}

pub fn (l Value) bit_and(r Value) Value {
	if l is int && r is int {
		return l & r
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.bit_and can not apply (${l.type_name()} & ${r.type_name()}) "${l.literal()}" & "${r.literal()}"')
	}
	if l is u64 || r is u64 {
		return numeric_to_u64(l) & numeric_to_u64(r)
	}
	return numeric_to_i64(l) & numeric_to_i64(r)
}

pub fn (l Value) bit_or(r Value) Value {
	if l is int && r is int {
		return l | r
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.bit_or can not apply (${l.type_name()} | ${r.type_name()}) "${l.literal()}" | "${r.literal()}"')
	}
	if l is u64 || r is u64 {
		return numeric_to_u64(l) | numeric_to_u64(r)
	}
	return numeric_to_i64(l) | numeric_to_i64(r)
}

pub fn (l Value) bit_xor(r Value) Value {
	if l is int && r is int {
		return l ^ r
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.bit_xor can not apply (${l.type_name()} ^ ${r.type_name()}) "${l.literal()}" ^ "${r.literal()}"')
	}
	if l is u64 || r is u64 {
		return numeric_to_u64(l) ^ numeric_to_u64(r)
	}
	return numeric_to_i64(l) ^ numeric_to_i64(r)
}

pub fn (v Value) bit_not() Value {
	if !v.is_numeric() {
		panic('(${@FILE_LINE}) Value.bit_not can not apply ~"${v.literal()}"')
	}
	if v is u64 {
		return ~numeric_to_u64(v)
	}
	// Preserve the `int` variant so callers comparing Value variants (and tests
	// asserting `Value(-6)` from `~5`) see int back, not a widened i64.
	if v is int {
		return ~int(numeric_to_i64(v))
	}
	return ~numeric_to_i64(v)
}

pub fn (l Value) shl(r Value) Value {
	if l is int && r is int {
		return int(u32(l) << u32(r))
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.shl can not apply (${l.type_name()} << ${r.type_name()}) "${l.literal()}" << "${r.literal()}"')
	}
	n := numeric_to_u64(r)
	if l is u64 {
		return l << n
	}
	return i64(numeric_to_u64(l) << n)
}

pub fn (l Value) shr(r Value) Value {
	if l is int && r is int {
		return l >> r
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.shr can not apply (${l.type_name()} >> ${r.type_name()}) "${l.literal()}" >> "${r.literal()}"')
	}
	n := numeric_to_u64(r)
	if l is u64 {
		return l >> n
	}
	return numeric_to_i64(l) >> n
}

pub fn (l Value) ushr(r Value) Value {
	if l is int && r is int {
		return int(u32(l) >> u32(r))
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.ushr can not apply (${l.type_name()} >>> ${r.type_name()}) "${l.literal()}" >>> "${r.literal()}"')
	}
	n := numeric_to_u64(r)
	if l is u64 {
		return l >> n
	}
	return i64(numeric_to_u64(l) >> n)
}

pub fn (l Value) remainder(r Value) Value {
	if l is int && r is int {
		return l % r
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.remainder can not apply (${l.type_name()} % ${r.type_name()}) "${l.literal()}" % "${r.literal()}"')
	}
	if l is u64 || r is u64 {
		return numeric_to_u64(l) % numeric_to_u64(r)
	}
	return numeric_to_i64(l) % numeric_to_i64(r)
}

// arg_as_int returns the element at `index` cast to `int`.
pub fn (args []Value) arg_as_int(index int) int {
	if index >= args.len {
		return 0
	}
	arg := args[index]
	return match arg {
		int { arg }
		u64 { int(arg) }
		usize { int(arg) }
		i64 { int(arg) }
		else { 0 }
	}
}

// arg_as_isize returns the element at `index` cast to `isize`.
pub fn (args []Value) arg_as_isize(index int) isize {
	if index >= args.len {
		return 0
	}
	arg := args[index]
	return match arg {
		int { isize(int(arg)) }
		i32 { isize(i32(arg)) }
		i64 { isize(i64(arg)) }
		isize { isize(arg) }
		u8 { isize(u8(arg)) }
		u16 { isize(u16(arg)) }
		u32 { isize(u32(arg)) }
		u64 { isize(u64(arg)) }
		usize { isize(usize(arg)) }
		else { 0 }
	}
}

// arg_as_ptr returns element `index` as a raw `u64` address from a `Pointer` or `Nil`.
pub fn (args []Value) arg_as_ptr(index int) u64 {
	if index >= args.len {
		return 0
	}
	arg := args[index]
	return match arg {
		Pointer { arg.addr }
		Nil { u64(0) }
		else { panic('(${@FILE_LINE}) invalid arguments type for arg_as_ptr') }
	}
}
