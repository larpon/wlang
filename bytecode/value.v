// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module bytecode

import w
import w.types

type Nil = u8

pub const c_nil = Nil(`\0`)
// c_sizeof_value is the byte size of a `Value` computed at runtime due to a V `sizeof` comptime bug
pub const c_sizeof_value = compute_sizeof_value()

fn compute_sizeof_value() int {
	return int(sizeof(Value))
}

pub const c_nil_value = Value{
	type:  .nil
	value: ValueValue{
		nil: c_nil
	}
}

// c_closure_max_free is the maximum number of captured (aka. "free") variables a single closure can hold.
pub const c_closure_max_free = 8

// FreeSlot hold the captured ("free") variables for *one* closure
pub struct FreeSlot {
pub mut:
	values [c_closure_max_free]Value
}

pub enum ValueType {
	nil
	i8
	i16
	i32
	int
	i64
	isize
	u8
	u16
	u32
	u64
	usize
	f32
	f64
	rune
	bool
	fn
	closure
	struct
	union
	enum
	fixed_array
	ffi_symbol
	pointer
}

pub union ValueValue {
pub mut:
	nil     Nil
	i8      i8
	i16     i16
	i32     i32
	int     int
	i64     i64
	isize   isize
	u8      u8
	u16     u16
	u32     u32
	u64     u64
	usize   usize
	f32     f32
	f64     f64
	rune    rune
	bool    bool
	pointer Pointer
	ref     voidptr
}

// Value is a custom sumtype ("tagged union") to avoid V's horrible sumtype leak bugs.
pub struct Value {
pub mut:
	type  ValueType
	value ValueValue
}

// is_boxed returns `true` if `ValueType` is a "heap box" (reached via `value.ref`).
@[inline]
pub fn (t ValueType) is_boxed() bool {
	return match t {
		.fn, .closure, .struct, .union, .enum, .fixed_array, .ffi_symbol { true }
		else { false }
	}
}

// make_value makes a W `Value` primitive from a V primitive.
// TODO: kept private - we should find a way to use the `Memory.make_value` for all this instead?
@[inline]
fn make_value[T](x T) Value {
	$if T is Value {
		return x
	} $else $if T is Nil {
		return Value{
			type:  .nil
			value: ValueValue{
				nil: x
			}
		}
	} $else $if T is i8 {
		return Value{
			type:  .i8
			value: ValueValue{
				i8: x
			}
		}
	} $else $if T is i16 {
		return Value{
			type:  .i16
			value: ValueValue{
				i16: x
			}
		}
	} $else $if T is i32 {
		return Value{
			type:  .i32
			value: ValueValue{
				i32: x
			}
		}
	} $else $if T is int {
		return Value{
			type:  .int
			value: ValueValue{
				int: x
			}
		}
	} $else $if T is i64 {
		return Value{
			type:  .i64
			value: ValueValue{
				i64: x
			}
		}
	} $else $if T is isize {
		return Value{
			type:  .isize
			value: ValueValue{
				isize: x
			}
		}
	} $else $if T is u8 {
		return Value{
			type:  .u8
			value: ValueValue{
				u8: x
			}
		}
	} $else $if T is u16 {
		return Value{
			type:  .u16
			value: ValueValue{
				u16: x
			}
		}
	} $else $if T is u32 {
		return Value{
			type:  .u32
			value: ValueValue{
				u32: x
			}
		}
	} $else $if T is u64 {
		return Value{
			type:  .u64
			value: ValueValue{
				u64: x
			}
		}
	} $else $if T is usize {
		return Value{
			type:  .usize
			value: ValueValue{
				usize: x
			}
		}
	} $else $if T is f32 {
		return Value{
			type:  .f32
			value: ValueValue{
				f32: x
			}
		}
	} $else $if T is f64 {
		return Value{
			type:  .f64
			value: ValueValue{
				f64: x
			}
		}
	} $else $if T is rune {
		return Value{
			type:  .rune
			value: ValueValue{
				rune: x
			}
		}
	} $else $if T is bool {
		return Value{
			type:  .bool
			value: ValueValue{
				bool: x
			}
		}
	} $else $if T is Pointer {
		return Value{
			type:  .pointer
			value: ValueValue{
				pointer: x
			}
		}
	} $else {
		$compile_error('make_value: this type is complex / requires heap. Use vm.Memory.make_value(x) instead')
		return Value{}
	}
}

@[inline]
pub fn (v Value) as_i8() i8 {
	return unsafe { v.value.i8 }
}

@[inline]
pub fn (v Value) as_i16() i16 {
	return unsafe { v.value.i16 }
}

@[inline]
pub fn (v Value) as_i32() i32 {
	return unsafe { v.value.i32 }
}

@[inline]
pub fn (v Value) as_int() int {
	return unsafe { v.value.int }
}

@[inline]
pub fn (v Value) as_i64() i64 {
	return unsafe { v.value.i64 }
}

@[inline]
pub fn (v Value) as_isize() isize {
	return unsafe { v.value.isize }
}

@[inline]
pub fn (v Value) as_u8() u8 {
	return unsafe { v.value.u8 }
}

@[inline]
pub fn (v Value) as_u16() u16 {
	return unsafe { v.value.u16 }
}

@[inline]
pub fn (v Value) as_u32() u32 {
	return unsafe { v.value.u32 }
}

@[inline]
pub fn (v Value) as_u64() u64 {
	return unsafe { v.value.u64 }
}

@[inline]
pub fn (v Value) as_usize() usize {
	return unsafe { v.value.usize }
}

@[inline]
pub fn (v Value) as_f32() f32 {
	return unsafe { v.value.f32 }
}

@[inline]
pub fn (v Value) as_f64() f64 {
	return unsafe { v.value.f64 }
}

@[inline]
pub fn (v Value) as_rune() rune {
	return unsafe { v.value.rune }
}

@[inline]
pub fn (v Value) as_bool() bool {
	return unsafe { v.value.bool }
}

@[inline]
pub fn (v Value) as_fn() Fn {
	return unsafe { *(&Fn(v.value.ref)) }
}

@[inline]
pub fn (v Value) as_closure() Closure {
	return unsafe { *(&Closure(v.value.ref)) }
}

@[inline]
pub fn (v Value) as_closure_ref() &Closure {
	return unsafe { &Closure(v.value.ref) }
}

@[inline]
pub fn (v Value) as_struct() Struct {
	return unsafe { *(&Struct(v.value.ref)) }
}

@[inline]
pub fn (v Value) as_union() Union {
	return unsafe { *(&Union(v.value.ref)) }
}

@[inline]
pub fn (v Value) as_union_ref() &Union {
	return unsafe { &Union(v.value.ref) }
}

@[inline]
pub fn (v Value) as_enum() Enum {
	return unsafe { *(&Enum(v.value.ref)) }
}

@[inline]
pub fn (v Value) as_fixed_array() FixedArray {
	return unsafe { *(&FixedArray(v.value.ref)) }
}

@[inline]
pub fn (v Value) as_ffi_symbol() FFISymbol {
	return unsafe { *(&FFISymbol(v.value.ref)) }
}

@[inline]
pub fn (v Value) as_pointer() Pointer {
	return unsafe { v.value.pointer }
}

pub fn (v Value) type_name() string {
	return v.type.str()
}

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

// wstring_to_vstring returns a V string from a W string struct Value.
pub fn (v Value) wstring_to_vstring() string {
	s := v.as_struct()
	assert s.ident == w.c_builtin_string_ident
	return s.wstring_to_vstring()
}

// wstring_to_vstring returns a V string from a W string Struct.
pub fn (s &Struct) wstring_to_vstring() string {
	assert s.ident == w.c_builtin_string_ident
	ptr_val := s.get_field(w.c_string_str_field) or {
		panic('(${@FILE_LINE}) string struct missing "${w.c_string_str_field}" field')
	}
	len_val := s.get_field(w.c_string_len_field) or {
		panic('(${@FILE_LINE}) string struct missing "${w.c_string_len_field}" field')
	}
	str_len := match len_val.type {
		.u32 { int(len_val.as_u32()) }
		.int { len_val.as_int() }
		else { panic('(${@FILE_LINE}) string struct "len" field has unexpected type ${len_val.type_name()}') }
	}
	return unsafe { tos(voidptr(ptr_val.as_pointer().addr), str_len) }
}

pub struct Fn {
pub mut:
	arity        int // aka. "number of parameters the function expects"
	chunk        Chunk
	name         string
	num_locals   int
	mem_op       w.MemOp
	uses_context bool // `true` if the body reads or writes `context`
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

pub struct StructField {
pub mut:
	name  string
	value Value
}

pub struct Struct {
pub:
	ident string
pub mut:
	fields []StructField
}

pub fn (a Struct) == (b Struct) bool {
	if a.is_builtin_complex_type(.string) && b.is_builtin_complex_type(.string) {
		return a.wstring_to_vstring() == b.wstring_to_vstring()
	}
	if a.ident != b.ident || a.fields.len != b.fields.len {
		return false
	}
	for f in a.fields {
		bv := b.get_field(f.name) or { return false }
		if f.value != bv {
			return false
		}
	}
	return true
}

pub fn (s &Struct) is_builtin_complex_type(bt w.BuiltinComplexType) bool {
	return s.ident == bt.ident()
}

// is_builtin_that_should_be_passed_as_reference returns `true` if `s` is a builtin type that should be passed as reference (i.e. NOT copied).
pub fn (s &Struct) is_builtin_that_should_be_passed_as_reference() bool {
	return s.is_builtin_complex_type(.array) || s.is_builtin_complex_type(.map)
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
	for i in 0 .. s.fields.len {
		if s.fields[i].name == ident {
			s.fields[i].value = value
			return
		}
	}
	s.fields << StructField{
		name:  ident
		value: value
	}
}

pub fn (s &Struct) get_field(ident string) !Value {
	for f in s.fields {
		if f.name == ident {
			return f.value
		}
	}
	return error('Struct.get_field(${ident}) not found')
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
	fixed_array
}

pub fn (v Value) debug() string {
	return v.string().replace('\n', ' ').replace('  ', ' ').replace('  ', ' ')
}

// encode_wtype_int_value encodes a `w.Type` as its integer enum value.
pub fn encode_wtype_int_value(t w.Type) int {
	return int(t)
}

// decode_wtype_int_value decodes an integer `Value` back to its `w.Type` enum value.
pub fn decode_wtype_int_value(v Value) w.Type {
	if v.type == .int {
		return unsafe { w.Type(u8(v.as_int())) }
	}
	panic('(${@FILE_LINE}) decode_wtype_int_value expects an int Value, got ${v.type}')
}

// read_native_primitive returns the scalar primitive of kind `t` at `ptr` (C-ABI layout) as a `Value`.
pub fn read_native_primitive(ptr voidptr, t w.Type) Value {
	return unsafe {
		match t {
			.i8 {
				make_value(*(&i8(ptr)))
			}
			.i16 {
				make_value(*(&i16(ptr)))
			}
			.i32, .int {
				make_value(int(*(&i32(ptr))))
			}
			.u8, .char {
				make_value(*(&u8(ptr)))
			}
			.u16 {
				make_value(*(&u16(ptr)))
			}
			.u32 {
				make_value(*(&u32(ptr)))
			}
			.i64 {
				make_value(*(&i64(ptr)))
			}
			.isize {
				make_value(isize(*(&i64(ptr))))
			}
			.u64 {
				make_value(*(&u64(ptr)))
			}
			.usize {
				make_value(usize(*(&u64(ptr))))
			}
			.f32 {
				make_value(*(&f32(ptr)))
			}
			.f64 {
				make_value(*(&f64(ptr)))
			}
			.bool {
				make_value(*(&u8(ptr)) != 0)
			}
			else {
				panic('(${@FILE_LINE}) unexpected "${t}" type in read_native_primitive')
			}
		}
	}
}

pub fn (v Value) string() string {
	return match v.type {
		.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32, .f64, .rune,
		.bool {
			v.literal()
		}
		.fn, .nil, .closure, .union, .enum, .ffi_symbol {
			v.literal()
		}
		.fixed_array {
			fa := v.as_fixed_array()
			mut elems := []string{cap: fa.elements.len}
			for e in fa.elements {
				elems << e.string()
			}
			'[${elems.join(', ')}]'
		}
		.pointer {
			p := v.as_pointer()
			if p.addr == 0 {
				'&nil'
			} else if p.type in w.c_native_scalar_primitives {
				// Pointer to (C-ABI) memory for a scalar primitive.
				'&${read_native_primitive(voidptr(p.addr), p.type).string()}'
			} else {
				mut heap_val := make_value(c_nil)
				unsafe { vmemcpy(&heap_val, voidptr(p.addr), c_sizeof_value) }
				// Only dereference if the heap contains a W (managed (complex?)) value (e.g. struct/union/enum).
				if heap_val.type == .struct || heap_val.type == .union {
					'&${heap_val.string()}'
				} else {
					'0x${p.addr.hex()}'
				}
			}
		}
		.struct {
			s := v.as_struct()
			if s.is_builtin_complex_type(.string) {
				v.wstring_to_vstring()
			} else if s.is_builtin_complex_type(.array) {
				data_val := s.get_field(w.c_array_data_field) or {
					panic('(${@FILE_LINE}) unexpected at `${w.c_array_data_field}`')
				}
				len_val := s.get_field(w.c_array_len_field) or {
					panic('(${@FILE_LINE}) unexpected at `${w.c_array_len_field}`')
				}
				elem_size_val := s.get_field(w.c_array_elem_size_field) or {
					panic('(${@FILE_LINE}) unexpected at `${w.c_array_elem_size_field}`')
				}
				elem_type_val := s.get_field(w.c_array_elem_type_field) or {
					panic('(${@FILE_LINE}) unexpected at `${w.c_array_elem_type_field}`')
				}
				if data_val.type == .pointer && len_val.type == .int && elem_size_val.type == .int {
					arr_len := len_val.as_int()
					if arr_len == 0 {
						'[]'
					} else if data_val.as_pointer().addr == 0 {
						panic('(${@FILE_LINE}) array literal: null data pointer with len ${arr_len}')
					} else {
						e_size := elem_size_val.as_int()
						etype := decode_wtype_int_value(elem_type_val)
						data_ptr := data_val.as_pointer().addr
						mut elems := []string{cap: arr_len}
						for i in 0 .. arr_len {
							ptr := data_ptr + u64(i) * u64(e_size)
							elem := if etype in w.c_native_scalar_primitives {
								read_native_primitive(voidptr(ptr), etype)
							} else {
								mut blob := make_value(c_nil)
								unsafe { vmemcpy(&blob, voidptr(ptr), c_sizeof_value) }
								blob
							}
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
				v.literal()
			}
		}
	}
}

pub fn (v Value) literal() string {
	return match v.type {
		.fn {
			f := v.as_fn()
			'<fn ${f.name}/${f.arity}>'
		}
		.closure {
			c := v.as_closure()
			'<closure ${c.fun.name}[${c.free_count}]/${c.fun.arity}>'
		}
		.ffi_symbol {
			fs := v.as_ffi_symbol()
			ffi_lib := fs.foreign.type as types.FFILib
			if fs.is_fn() {
				ft := fs.type as types.FnType
				'<fn ${fs.name}/${ft.params.len} (${ffi_lib.type}:${ffi_lib.lib})>'
			} else {
				getter_marker := if fs.foreign.is_getter { ' getter' } else { '' }
				'<extern ${fs.name}: ${fs.type.ident()} (${ffi_lib.type}:${ffi_lib.lib} sym:${fs.foreign.symbol}${getter_marker})>'
			}
		}
		.nil {
			'nil'
		}
		.struct {
			s := v.as_struct()
			if s.is_builtin_complex_type(.string) {
				return "'${v.wstring_to_vstring()}'"
			}
			mut str := '${s.ident} {\n'
			for f in s.fields {
				str += '  ${f.name}: ${f.value.literal()}\n'
			}
			// NOTE: methods are separate FnExpr, so no need to include them here.
			str += '}'
			str // BUG: ' <- fixes (TS?) syntax highlighting :(
		}
		.union {
			u := v.as_union()
			'${u.ident} {\n  ${u.value.literal()}\n}'
		}
		.enum {
			e := v.as_enum()
			'.${e.field_ident}'
		}
		.i8 {
			'${v.as_i8()}'
		}
		.i16 {
			'${v.as_i16()}'
		}
		.i32 {
			'${v.as_i32()}'
		}
		.int {
			'${v.as_int()}'
		}
		.i64 {
			'${v.as_i64()}'
		}
		.isize {
			'${v.as_isize()}'
		}
		.u8 {
			'${v.as_u8()}'
		}
		.u16 {
			'${v.as_u16()}'
		}
		.u32 {
			'${v.as_u32()}'
		}
		.u64 {
			'${v.as_u64()}'
		}
		.usize {
			'${v.as_usize()}'
		}
		.f32 {
			'${v.as_f32()}'
		}
		.f64 {
			'${v.as_f64()}'
		}
		.rune {
			'${v.as_rune()}'
		}
		.bool {
			'${v.as_bool()}'
		}
		.pointer {
			'0x${v.as_pointer().addr.hex()}'
		}
		.fixed_array {
			v.string()
		}
	}
}

pub fn (v Value) kind() Kind {
	return match v.type {
		.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32, .f64 {
			Kind.number
		}
		.rune {
			Kind.rune
		}
		.bool {
			Kind.bool
		}
		.fn {
			Kind.function
		}
		.closure {
			Kind.closure
		}
		.ffi_symbol {
			Kind.foreign
		}
		.struct {
			if v.as_struct().is_builtin_complex_type(.string) {
				Kind.string
			} else {
				Kind.struct
			}
		}
		.union {
			Kind.union
		}
		.enum {
			Kind.enum
		}
		.fixed_array {
			Kind.fixed_array
		}
		.pointer {
			Kind.pointer
		}
		.nil {
			Kind.nil
		}
	}
}

pub fn (v Value) not() Value {
	if v.type == .bool {
		return make_value(!v.as_bool())
	}
	panic('(${@FILE_LINE}) Value.not can not (! flip) non-bool value "${v.literal()}"')
}

pub fn (v Value) negate() Value {
	return match v.type {
		.i8 { make_value(-v.as_i8()) }
		.i16 { make_value(-v.as_i16()) }
		.i32 { make_value(-v.as_i32()) }
		.int { make_value(-v.as_int()) }
		.i64 { make_value(-v.as_i64()) }
		.isize { make_value(-v.as_isize()) }
		.u8, .u16, .u32, .u64, .usize { make_value(-numeric_to_i64(v)) }
		.f32 { make_value(-v.as_f32()) }
		.f64 { make_value(-v.as_f64()) }
		else { panic('(${@FILE_LINE}) Value.negate can not negate "${v.literal()}"') }
	}
}

pub fn (v Value) eq(a Value) Value {
	match v.type {
		.bool {
			if a.type == .bool {
				return make_value(v.as_bool() == a.as_bool())
			}
		}
		.rune {
			if a.type == .rune {
				return make_value(v.as_rune() == a.as_rune())
			}
		}
		.struct {
			vs := v.as_struct()
			if vs.is_builtin_complex_type(.string) {
				if a.type == .struct && a.as_struct().is_builtin_complex_type(.string) {
					return make_value(v.wstring_to_vstring() == a.wstring_to_vstring())
				}
				return make_value(false)
			}
			if a.type == .struct {
				as_ := a.as_struct()
				if vs.ident != as_.ident {
					return make_value(false)
				}
				if vs.fields.len != as_.fields.len {
					return make_value(false)
				}
				for f in vs.fields {
					a_val := as_.get_field(f.name) or { return make_value(false) }
					if f.value.eq(a_val).as_bool() != true {
						return make_value(false)
					}
				}
				return make_value(true)
			}
		}
		.union {
			if a.type == .union {
				vu := v.as_union()
				au := a.as_union()
				if vu.ident != au.ident {
					return make_value(false)
				}
				return vu.value.eq(au.value)
			}
		}
		.enum {
			if a.type == .enum {
				return make_value(v.as_enum().value == a.as_enum().value)
			}
			panic('TODO: Enum == ${a.type_name()} not implemented')
		}
		.fn {
			if a.type == .fn {
				vf := v.as_fn()
				af := a.as_fn()
				return make_value(vf.name == af.name && vf.arity == af.arity)
			}
			return make_value(false)
		}
		.closure {
			if a.type == .closure {
				vc := v.as_closure()
				ac := a.as_closure()
				return make_value(vc.fun.name == ac.fun.name && vc.fun.arity == ac.fun.arity)
			}
			return make_value(false)
		}
		.ffi_symbol {
			if a.type == .ffi_symbol {
				vfs := v.as_ffi_symbol()
				afs := a.as_ffi_symbol()
				return make_value(vfs.name == afs.name && vfs.foreign.symbol == afs.foreign.symbol
					&& vfs.foreign.is_getter == afs.foreign.is_getter)
			}
			return make_value(false)
		}
		.pointer {
			if a.type == .pointer {
				return make_value(v.as_pointer().addr == a.as_pointer().addr)
			}
			if a.type == .nil {
				return make_value(v.as_pointer().addr == 0)
			}
			return make_value(false)
		}
		.nil {
			if a.type == .nil {
				return make_value(true)
			}
			if a.type == .pointer {
				return make_value(a.as_pointer().addr == 0)
			}
		}
		.fixed_array {
			if a.type == .fixed_array {
				vfa := v.as_fixed_array()
				afa := a.as_fixed_array()
				if vfa.elements.len != afa.elements.len {
					return make_value(false)
				}
				for i, e in vfa.elements {
					eq_val := e.eq(afa.elements[i])
					if eq_val.type != .bool || !eq_val.as_bool() {
						return make_value(false)
					}
				}
				return make_value(true)
			}
			return make_value(false)
		}
		else {}
	}
	if v.is_comparable_number() && a.is_comparable_number() {
		if v.is_float() || a.is_float() {
			// NOTE: IEEE: `NaN != NaN` (`numeric_cmp` reports unordered as 0/equal)
			return make_value(numeric_to_f64(v) == numeric_to_f64(a))
		}
		return make_value(numeric_cmp(v, a) == 0)
	}
	return make_value(false)
}

pub fn (a Value) == (b Value) bool {
	if a.type != b.type {
		return false
	}
	return match a.type {
		.nil {
			true
		}
		.i8 {
			a.as_i8() == b.as_i8()
		}
		.i16 {
			a.as_i16() == b.as_i16()
		}
		.i32 {
			a.as_i32() == b.as_i32()
		}
		.int {
			a.as_int() == b.as_int()
		}
		.i64 {
			a.as_i64() == b.as_i64()
		}
		.isize {
			a.as_isize() == b.as_isize()
		}
		.u8 {
			a.as_u8() == b.as_u8()
		}
		.u16 {
			a.as_u16() == b.as_u16()
		}
		.u32 {
			a.as_u32() == b.as_u32()
		}
		.u64 {
			a.as_u64() == b.as_u64()
		}
		.usize {
			a.as_usize() == b.as_usize()
		}
		.f32 {
			a.as_f32() == b.as_f32()
		}
		.f64 {
			a.as_f64() == b.as_f64()
		}
		.rune {
			a.as_rune() == b.as_rune()
		}
		.bool {
			a.as_bool() == b.as_bool()
		}
		.pointer {
			a.as_pointer() == b.as_pointer()
		}
		.struct {
			a.as_struct() == b.as_struct()
		}
		.enum {
			a.as_enum() == b.as_enum()
		}
		.fixed_array {
			a.as_fixed_array().elements == b.as_fixed_array().elements
		}
		.union {
			au := a.as_union()
			bu := b.as_union()
			au.ident == bu.ident && au.value == bu.value
		}
		.fn {
			af := a.as_fn()
			bf := b.as_fn()
			af.name == bf.name && af.arity == bf.arity
		}
		.closure {
			ac := a.as_closure()
			bc := b.as_closure()
			ac.fun.name == bc.fun.name && ac.fun.arity == bc.fun.arity
		}
		.ffi_symbol {
			afs := a.as_ffi_symbol()
			bfs := b.as_ffi_symbol()

			afs.name == bfs.name && afs.foreign.symbol == bfs.foreign.symbol
				&& afs.foreign.is_getter == bfs.foreign.is_getter
		}
	}
}

pub fn numeric_to_f64(v Value) f64 {
	return match v.type {
		.int { f64(v.as_int()) }
		.i8 { f64(v.as_i8()) }
		.i16 { f64(v.as_i16()) }
		.i32 { f64(v.as_i32()) }
		.i64 { f64(v.as_i64()) }
		.isize { f64(v.as_isize()) }
		.u8 { f64(v.as_u8()) }
		.u16 { f64(v.as_u16()) }
		.u32 { f64(v.as_u32()) }
		.u64 { f64(v.as_u64()) }
		.usize { f64(v.as_usize()) }
		.f32 { f64(v.as_f32()) }
		.f64 { v.as_f64() }
		else { panic('(${@FILE_LINE}) cannot convert ${v.type_name()} to f64') }
	}
}

pub fn numeric_to_u64(v Value) u64 {
	return match v.type {
		.int { u64(v.as_int()) }
		.i8 { u64(v.as_i8()) }
		.i16 { u64(v.as_i16()) }
		.i32 { u64(v.as_i32()) }
		.i64 { u64(v.as_i64()) }
		.isize { u64(v.as_isize()) }
		.u8 { u64(v.as_u8()) }
		.u16 { u64(v.as_u16()) }
		.u32 { u64(v.as_u32()) }
		.u64 { v.as_u64() }
		.usize { u64(v.as_usize()) }
		.f32 { u64(v.as_f32()) }
		.f64 { u64(v.as_f64()) }
		.rune { u64(u32(v.as_rune())) }
		.pointer { v.as_pointer().addr }
		.nil { u64(0) }
		else { panic('(${@FILE_LINE}) cannot convert ${v.type_name()} to u64') }
	}
}

pub fn numeric_to_i64(v Value) i64 {
	return match v.type {
		.int { i64(v.as_int()) }
		.i8 { i64(v.as_i8()) }
		.i16 { i64(v.as_i16()) }
		.i32 { i64(v.as_i32()) }
		.i64 { v.as_i64() }
		.isize { i64(v.as_isize()) }
		.u8 { i64(v.as_u8()) }
		.u16 { i64(v.as_u16()) }
		.u32 { i64(v.as_u32()) }
		.u64 { i64(v.as_u64()) }
		.usize { i64(v.as_usize()) }
		.f32 { i64(v.as_f32()) }
		.f64 { i64(v.as_f64()) }
		.rune { i64(u32(v.as_rune())) }
		.pointer { i64(v.as_pointer().addr) }
		.nil { i64(0) }
		else { panic('(${@FILE_LINE}) cannot convert ${v.type_name()} to i64') }
	}
}

// cast_to converts a numeric Value to the given primitive `target` type.
pub fn (v Value) cast_to(target w.Type) Value {
	return match target {
		.i8 { make_value(i8(numeric_to_i64(v))) }
		.i16 { make_value(i16(numeric_to_i64(v))) }
		.i32 { make_value(i32(numeric_to_i64(v))) }
		.int { make_value(int(numeric_to_i64(v))) }
		.i64 { make_value(numeric_to_i64(v)) }
		.isize { make_value(isize(numeric_to_i64(v))) }
		.u8 { make_value(u8(numeric_to_i64(v))) }
		.u16 { make_value(u16(numeric_to_i64(v))) }
		.u32 { make_value(u32(numeric_to_i64(v))) }
		.u64 { make_value(u64(numeric_to_i64(v))) }
		.usize { make_value(usize(numeric_to_i64(v))) }
		.f32 { make_value(f32(numeric_to_f64(v))) }
		.f64 { make_value(numeric_to_f64(v)) }
		.char { make_value(u8(numeric_to_i64(v))) }
		else { panic('(${@FILE_LINE}) cannot cast to non-primitive type "${target}"') }
	}
}

// reinterpret_to reinterprets `v` as `target` type to preserve bits compatibility with C (union fields).
pub fn (v Value) reinterpret_to(target w.Type) Value {
	t := match target {
		.i8 { ValueType.i8 }
		.i16 { ValueType.i16 }
		.i32 { ValueType.i32 }
		.int { ValueType.int }
		.i64 { ValueType.i64 }
		.isize { ValueType.isize }
		.u8, .char { ValueType.u8 }
		.u16 { ValueType.u16 }
		.u32 { ValueType.u32 }
		.u64 { ValueType.u64 }
		.usize { ValueType.usize }
		.f32 { ValueType.f32 }
		.f64 { ValueType.f64 }
		.bool { ValueType.bool }
		else { panic('(${@FILE_LINE}) cannot reinterpret to type "${target}" (not a primitive?)') }
	}
	return Value{
		type:  t
		value: v.value
	}
}

pub fn (v Value) is_float() bool {
	return v.type == .f32 || v.type == .f64
}

pub fn (v Value) is_numeric() bool {
	return match v.type {
		.int, .i8, .i16, .i32, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32, .f64 { true }
		else { false }
	}
}

pub fn (v Value) is_integer() bool {
	return match v.type {
		.int, .i8, .i16, .i32, .i64, .isize, .u8, .u16, .u32, .u64, .usize { true }
		else { false }
	}
}

// is_comparable_number returns `true` if `v` is numeric or `rune`.
pub fn (v Value) is_comparable_number() bool {
	return v.is_numeric() || v.type == .rune
}

// is_signed_negative returns true when `v` is a signed integer value strictly less than zero.
pub fn (v Value) is_signed_negative() bool {
	return match v.type {
		.i8 { v.as_i8() < 0 }
		.i16 { v.as_i16() < 0 }
		.i32 { v.as_i32() < 0 }
		.int { v.as_int() < 0 }
		.i64 { v.as_i64() < 0 }
		.isize { v.as_isize() < 0 }
		else { false }
	}
}

// numeric_cmp compares `l` and `r` by mathematical value.
pub fn numeric_cmp(l Value, r Value) int {
	assert l.is_comparable_number(), '(${@FILE_LINE}) numeric_cmp: left operand is not comparable, got "${l.type_name()}"'
	assert r.is_comparable_number(), '(${@FILE_LINE}) numeric_cmp: right operand is not comparable, got "${r.type_name()}"'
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
	if l.type == .u64 || r.type == .u64 {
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
	if !l.is_comparable_number() || !r.is_comparable_number() {
		panic('(${@FILE_LINE}) Value.lt can not do (${l.type_name()} < ${r.type_name()}) "${l.literal()}" < "${r.literal()}"')
	}
	return make_value(numeric_cmp(l, r) < 0)
}

pub fn (l Value) gt(r Value) Value {
	if !l.is_comparable_number() || !r.is_comparable_number() {
		panic('(${@FILE_LINE}) Value.gt can not do (${l.type_name()} > ${r.type_name()}) "${l.literal()}" > "${r.literal()}"')
	}
	return make_value(numeric_cmp(l, r) > 0)
}

pub fn (l Value) subtract(r Value) Value {
	if l.type == .pointer {
		lp := l.as_pointer()
		return make_value(Pointer.make(lp.addr - u64(numeric_to_i64(r)), type: lp.type))
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.subtract can not subtract (${l.type_name()} - ${r.type_name()}) "${l.literal()}" - "${r.literal()}"')
	}
	if l.is_float() || r.is_float() {
		return make_value(numeric_to_f64(l) - numeric_to_f64(r))
	}
	return match l.type {
		.i8 { make_value(l.as_i8() - i8(numeric_to_i64(r))) }
		.i16 { make_value(l.as_i16() - i16(numeric_to_i64(r))) }
		.i32 { make_value(l.as_i32() - i32(numeric_to_i64(r))) }
		.int { make_value(l.as_int() - int(numeric_to_i64(r))) }
		.i64 { make_value(l.as_i64() - i64(numeric_to_i64(r))) }
		.isize { make_value(l.as_isize() - isize(numeric_to_i64(r))) }
		.u8 { make_value(l.as_u8() - u8(numeric_to_i64(r))) }
		.u16 { make_value(l.as_u16() - u16(numeric_to_i64(r))) }
		.u32 { make_value(l.as_u32() - u32(numeric_to_i64(r))) }
		.u64 { make_value(l.as_u64() - u64(numeric_to_i64(r))) }
		.usize { make_value(l.as_usize() - usize(numeric_to_i64(r))) }
		else { make_value(numeric_to_i64(l) - numeric_to_i64(r)) }
	}
}

pub fn (l Value) multiply(r Value) Value {
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.multiply can not multiply (${l.type_name()} * ${r.type_name()}) "${l.literal()}" * "${r.literal()}"')
	}
	if l.is_float() || r.is_float() {
		return make_value(numeric_to_f64(l) * numeric_to_f64(r))
	}
	return match l.type {
		.i8 { make_value(l.as_i8() * i8(numeric_to_i64(r))) }
		.i16 { make_value(l.as_i16() * i16(numeric_to_i64(r))) }
		.i32 { make_value(l.as_i32() * i32(numeric_to_i64(r))) }
		.int { make_value(l.as_int() * int(numeric_to_i64(r))) }
		.i64 { make_value(l.as_i64() * i64(numeric_to_i64(r))) }
		.isize { make_value(l.as_isize() * isize(numeric_to_i64(r))) }
		.u8 { make_value(l.as_u8() * u8(numeric_to_i64(r))) }
		.u16 { make_value(l.as_u16() * u16(numeric_to_i64(r))) }
		.u32 { make_value(l.as_u32() * u32(numeric_to_i64(r))) }
		.u64 { make_value(l.as_u64() * u64(numeric_to_i64(r))) }
		.usize { make_value(l.as_usize() * usize(numeric_to_i64(r))) }
		else { make_value(numeric_to_i64(l) * numeric_to_i64(r)) }
	}
}

pub fn (l Value) divide(r Value) Value {
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.divide can not divide (${l.type_name()} / ${r.type_name()}) "${l.literal()}" / "${r.literal()}"')
	}
	if l.is_float() || r.is_float() {
		return make_value(numeric_to_f64(l) / numeric_to_f64(r))
	}
	return match l.type {
		.i8 { make_value(l.as_i8() / i8(numeric_to_i64(r))) }
		.i16 { make_value(l.as_i16() / i16(numeric_to_i64(r))) }
		.i32 { make_value(l.as_i32() / i32(numeric_to_i64(r))) }
		.int { make_value(l.as_int() / int(numeric_to_i64(r))) }
		.i64 { make_value(l.as_i64() / i64(numeric_to_i64(r))) }
		.isize { make_value(l.as_isize() / isize(numeric_to_i64(r))) }
		.u8 { make_value(l.as_u8() / u8(numeric_to_i64(r))) }
		.u16 { make_value(l.as_u16() / u16(numeric_to_i64(r))) }
		.u32 { make_value(l.as_u32() / u32(numeric_to_i64(r))) }
		.u64 { make_value(l.as_u64() / u64(numeric_to_i64(r))) }
		.usize { make_value(l.as_usize() / usize(numeric_to_i64(r))) }
		else { make_value(numeric_to_i64(l) / numeric_to_i64(r)) }
	}
}

pub fn (l Value) bit_and(r Value) Value {
	if l.type == .int && r.type == .int {
		return make_value(l.as_int() & r.as_int())
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.bit_and can not apply (${l.type_name()} & ${r.type_name()}) "${l.literal()}" & "${r.literal()}"')
	}
	return match l.type {
		.i8 { make_value(l.as_i8() & i8(numeric_to_i64(r))) }
		.i16 { make_value(l.as_i16() & i16(numeric_to_i64(r))) }
		.i32 { make_value(l.as_i32() & i32(numeric_to_i64(r))) }
		.i64 { make_value(l.as_i64() & i64(numeric_to_i64(r))) }
		.isize { make_value(l.as_isize() & isize(numeric_to_i64(r))) }
		.u8 { make_value(l.as_u8() & u8(numeric_to_u64(r))) }
		.u16 { make_value(l.as_u16() & u16(numeric_to_u64(r))) }
		.u32 { make_value(l.as_u32() & u32(numeric_to_u64(r))) }
		.u64 { make_value(l.as_u64() & numeric_to_u64(r)) }
		.usize { make_value(l.as_usize() & usize(numeric_to_u64(r))) }
		else { make_value(numeric_to_i64(l) & numeric_to_i64(r)) }
	}
}

pub fn (l Value) bit_or(r Value) Value {
	if l.type == .int && r.type == .int {
		return make_value(l.as_int() | r.as_int())
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.bit_or can not apply (${l.type_name()} | ${r.type_name()}) "${l.literal()}" | "${r.literal()}"')
	}
	return match l.type {
		.i8 { make_value(l.as_i8() | i8(numeric_to_i64(r))) }
		.i16 { make_value(l.as_i16() | i16(numeric_to_i64(r))) }
		.i32 { make_value(l.as_i32() | i32(numeric_to_i64(r))) }
		.i64 { make_value(l.as_i64() | i64(numeric_to_i64(r))) }
		.isize { make_value(l.as_isize() | isize(numeric_to_i64(r))) }
		.u8 { make_value(l.as_u8() | u8(numeric_to_u64(r))) }
		.u16 { make_value(l.as_u16() | u16(numeric_to_u64(r))) }
		.u32 { make_value(l.as_u32() | u32(numeric_to_u64(r))) }
		.u64 { make_value(l.as_u64() | numeric_to_u64(r)) }
		.usize { make_value(l.as_usize() | usize(numeric_to_u64(r))) }
		else { make_value(numeric_to_i64(l) | numeric_to_i64(r)) }
	}
}

pub fn (l Value) bit_xor(r Value) Value {
	if l.type == .int && r.type == .int {
		return make_value(l.as_int() ^ r.as_int())
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.bit_xor can not apply (${l.type_name()} ^ ${r.type_name()}) "${l.literal()}" ^ "${r.literal()}"')
	}
	return match l.type {
		.i8 { make_value(l.as_i8() ^ i8(numeric_to_i64(r))) }
		.i16 { make_value(l.as_i16() ^ i16(numeric_to_i64(r))) }
		.i32 { make_value(l.as_i32() ^ i32(numeric_to_i64(r))) }
		.i64 { make_value(l.as_i64() ^ i64(numeric_to_i64(r))) }
		.isize { make_value(l.as_isize() ^ isize(numeric_to_i64(r))) }
		.u8 { make_value(l.as_u8() ^ u8(numeric_to_u64(r))) }
		.u16 { make_value(l.as_u16() ^ u16(numeric_to_u64(r))) }
		.u32 { make_value(l.as_u32() ^ u32(numeric_to_u64(r))) }
		.u64 { make_value(l.as_u64() ^ numeric_to_u64(r)) }
		.usize { make_value(l.as_usize() ^ usize(numeric_to_u64(r))) }
		else { make_value(numeric_to_i64(l) ^ numeric_to_i64(r)) }
	}
}

pub fn (v Value) bit_not() Value {
	if !v.is_numeric() {
		panic('(${@FILE_LINE}) Value.bit_not can not apply ~"${v.literal()}"')
	}
	if v.type == .u64 {
		return make_value(~numeric_to_u64(v))
	}
	if v.type == .int {
		return make_value(~int(numeric_to_i64(v)))
	}
	return make_value(~numeric_to_i64(v))
}

pub fn (l Value) shl(r Value) Value {
	if l.type == .int && r.type == .int {
		return make_value(int(u32(l.as_int()) << u32(r.as_int())))
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.shl can not apply (${l.type_name()} << ${r.type_name()}) "${l.literal()}" << "${r.literal()}"')
	}
	n := numeric_to_u64(r)
	return match l.type {
		.i8 { make_value(i8(u8(l.as_i8()) << n)) }
		.i16 { make_value(i16(u16(l.as_i16()) << n)) }
		.i32 { make_value(i32(u32(l.as_i32()) << n)) }
		.i64 { make_value(i64(u64(l.as_i64()) << n)) }
		.isize { make_value(isize(usize(l.as_isize()) << n)) }
		.u8 { make_value(l.as_u8() << n) }
		.u16 { make_value(l.as_u16() << n) }
		.u32 { make_value(l.as_u32() << n) }
		.u64 { make_value(l.as_u64() << n) }
		.usize { make_value(l.as_usize() << n) }
		else { make_value(i64(numeric_to_u64(l) << n)) }
	}
}

pub fn (l Value) shr(r Value) Value {
	if l.type == .int && r.type == .int {
		return make_value(l.as_int() >> r.as_int())
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.shr can not apply (${l.type_name()} >> ${r.type_name()}) "${l.literal()}" >> "${r.literal()}"')
	}
	n := numeric_to_u64(r)
	return match l.type {
		.i8 { make_value(l.as_i8() >> n) }
		.i16 { make_value(l.as_i16() >> n) }
		.i32 { make_value(l.as_i32() >> n) }
		.i64 { make_value(l.as_i64() >> n) }
		.isize { make_value(l.as_isize() >> n) }
		.u8 { make_value(l.as_u8() >> n) }
		.u16 { make_value(l.as_u16() >> n) }
		.u32 { make_value(l.as_u32() >> n) }
		.u64 { make_value(l.as_u64() >> n) }
		.usize { make_value(l.as_usize() >> n) }
		else { make_value(numeric_to_i64(l) >> n) }
	}
}

pub fn (l Value) ushr(r Value) Value {
	if l.type == .int && r.type == .int {
		return make_value(int(u32(l.as_int()) >> u32(r.as_int())))
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.ushr can not apply (${l.type_name()} >>> ${r.type_name()}) "${l.literal()}" >>> "${r.literal()}"')
	}
	n := numeric_to_u64(r)
	return match l.type {
		.i8 { make_value(i8(u8(l.as_i8()) >> n)) }
		.i16 { make_value(i16(u16(l.as_i16()) >> n)) }
		.i32 { make_value(i32(u32(l.as_i32()) >> n)) }
		.i64 { make_value(i64(u64(l.as_i64()) >> n)) }
		.isize { make_value(isize(usize(l.as_isize()) >> n)) }
		.u8 { make_value(l.as_u8() >> n) }
		.u16 { make_value(l.as_u16() >> n) }
		.u32 { make_value(l.as_u32() >> n) }
		.u64 { make_value(l.as_u64() >> n) }
		.usize { make_value(l.as_usize() >> n) }
		else { make_value(i64(numeric_to_u64(l) >> n)) }
	}
}

pub fn (l Value) remainder(r Value) Value {
	if l.type == .int && r.type == .int {
		return make_value(l.as_int() % r.as_int())
	}
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) Value.remainder can not apply (${l.type_name()} % ${r.type_name()}) "${l.literal()}" % "${r.literal()}"')
	}
	return match l.type {
		.i8 { make_value(l.as_i8() % i8(numeric_to_i64(r))) }
		.i16 { make_value(l.as_i16() % i16(numeric_to_i64(r))) }
		.i32 { make_value(l.as_i32() % i32(numeric_to_i64(r))) }
		.i64 { make_value(l.as_i64() % i64(numeric_to_i64(r))) }
		.isize { make_value(l.as_isize() % isize(numeric_to_i64(r))) }
		.u8 { make_value(l.as_u8() % u8(numeric_to_u64(r))) }
		.u16 { make_value(l.as_u16() % u16(numeric_to_u64(r))) }
		.u32 { make_value(l.as_u32() % u32(numeric_to_u64(r))) }
		.u64 { make_value(l.as_u64() % numeric_to_u64(r)) }
		.usize { make_value(l.as_usize() % usize(numeric_to_u64(r))) }
		else { make_value(numeric_to_i64(l) % numeric_to_i64(r)) }
	}
}

// arg_as_int returns the element at `index` cast to `int`.
pub fn (args []Value) arg_as_int(index int) int {
	if index >= args.len {
		return 0
	}
	arg := args[index]
	return match arg.type {
		.int { arg.as_int() }
		.u64 { int(arg.as_u64()) }
		.usize { int(arg.as_usize()) }
		.i64 { int(arg.as_i64()) }
		else { 0 }
	}
}

// arg_as_isize returns the element at `index` cast to `isize`.
pub fn (args []Value) arg_as_isize(index int) isize {
	if index >= args.len {
		return 0
	}
	arg := args[index]
	return match arg.type {
		.int { isize(arg.as_int()) }
		.i32 { isize(arg.as_i32()) }
		.i64 { isize(arg.as_i64()) }
		.isize { arg.as_isize() }
		.u8 { isize(arg.as_u8()) }
		.u16 { isize(arg.as_u16()) }
		.u32 { isize(arg.as_u32()) }
		.u64 { isize(arg.as_u64()) }
		.usize { isize(arg.as_usize()) }
		else { 0 }
	}
}

// arg_as_ptr returns element `index` as a raw `u64` address from a `Pointer` or `Nil`.
pub fn (args []Value) arg_as_ptr(index int) u64 {
	if index >= args.len {
		return 0
	}
	arg := args[index]
	return match arg.type {
		.pointer { arg.as_pointer().addr }
		.nil { u64(0) }
		else { panic('(${@FILE_LINE}) invalid arguments type for arg_as_ptr') }
	}
}
