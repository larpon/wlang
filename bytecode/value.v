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
	type: .nil
}

// c_closure_max_free is the maximum number of captured (aka. "free") variables a single closure can hold.
pub const c_closure_max_free = 8

// FreeSlot hold the captured ("free") variables for *one* closure
pub struct FreeSlot {
pub mut:
	values [c_closure_max_free]Value
}

// ValueType represents the type of a bytcode `Value`.
//
// NOTE: Aggregates (`struct`/`union`/`string`/fixed array/`array`/`map`) are composed types that live in memory in
// C-ABI layout (`target.DataLayout`) and is referred to as `.agg`.
pub enum ValueType as u8 {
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
	ptr
	agg
	fn
	closure
	ffi_symbol
}

pub union ValueValue {
pub mut:
	nil   Nil
	i8    i8
	i16   i16
	i32   i32
	int   int
	i64   i64
	isize isize
	u8    u8
	u16   u16
	u32   u32
	u64   u64
	usize usize
	f32   f32
	f64   f64
	rune  rune
	bool  bool
	addr  u64     // `.ptr`/`.agg`
	ref   voidptr // `.fn`/`.closure`/`.ffi_symbol` (code objects with *program* lifetimes...)
}

// Value represents a full bytecode value.
// (*tagged union" to avoid V's horrible sumtype leak bugs *sigh*)
// 16 bytes. 8 byte payload with kind and runtime type id.
pub struct Value {
pub mut:
	type    ValueType
	type_id u16 // c_rt_none
	value   ValueValue
}

// is_primitive returns `true` if `t` is a primitive kind (stored inline).
@[inline]
pub fn (t ValueType) is_primitive() bool {
	return u8(t) >= u8(ValueType.i8) && u8(t) <= u8(ValueType.bool)
}

// is_code_object returns `true` if `t` refers to a code object (program lifetime, never freed).
@[inline]
pub fn (t ValueType) is_code_object() bool {
	return t in [.fn, .closure, .ffi_symbol]
}

// value_of returns the bytecode `Value` of a V value.
// NOTE: keep this allocation free
// See also: `Value.aggregate`
pub fn value_of[T](x T) Value {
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
	} $else {
		$compile_error('bytecode.value_of: unsupported payload type')
		return c_nil_value
	}
}

// Value.pointer returns a `&T` `Value`
@[inline]
pub fn Value.pointer(addr u64, type_id u16) Value {
	return Value{
		type:    .ptr
		type_id: type_id
		value:   ValueValue{
			// 32-bit host `u64(<ptr>)`/`&T(isize(-1))` sign extend
			addr: if sizeof(voidptr) == 4 { addr & 0xffffffff } else { addr }
		}
	}
}

// Value.aggregate returns the `Value` aggregate of type `type_id` at `addr`.
@[inline]
pub fn Value.aggregate(addr u64, type_id u16) Value {
	return Value{
		type:    .agg
		type_id: type_id
		value:   ValueValue{
			addr: addr
		}
	}
}

// Value.code_object returns a `.fn`/`.closure`/`.ffi_symbol` `Value` referring `ref`.
@[inline]
pub fn Value.code_object(type ValueType, ref voidptr) Value {
	return Value{
		type:  type
		value: ValueValue{
			ref: ref
		}
	}
}

// addr returns address `v` refers to.
pub fn (v Value) addr() u64 {
	return match v.type {
		.ptr, .agg { unsafe { v.value.addr } }
		.fn, .closure, .ffi_symbol { u64(unsafe { v.value.ref }) }
		.nil { u64(0) }
		else { numeric_to_u64(v) }
	}
}

// is_null returns `true` if `v` is `nil` or null address.
@[inline]
pub fn (v Value) is_null() bool {
	return v.type == .nil || (v.type in [.ptr, .agg] && unsafe { v.value.addr } == 0)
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
pub fn (v Value) as_fn() &Fn {
	return unsafe { &Fn(v.value.ref) }
}

@[inline]
pub fn (v Value) as_closure() &Closure {
	return unsafe { &Closure(v.value.ref) }
}

@[inline]
pub fn (v Value) as_ffi_symbol() &FFISymbol {
	return unsafe { &FFISymbol(v.value.ref) }
}

// TODO: these should probably be methods...

// code_objects_equal compares `a` and `b` code object values.
fn code_objects_equal(a Value, b Value) bool {
	return match a.type {
		.fn { fns_equal(a.as_fn(), b.as_fn()) }
		.closure { fns_equal(&a.as_closure().fun, &b.as_closure().fun) }
		.ffi_symbol { ffi_symbols_equal(a.as_ffi_symbol(), b.as_ffi_symbol()) }
		else { unsafe { a.value.ref == b.value.ref } }
	}
}

fn fns_equal(x &Fn, y &Fn) bool {
	return x.name == y.name && x.arity == y.arity && x.chunk.code == y.chunk.code
}

// ffi_symbols_equal compares `x` and `y` FFI symbols.
fn ffi_symbols_equal(x &FFISymbol, y &FFISymbol) bool {
	return x.name == y.name && x.foreign.symbol == y.foreign.symbol
		&& x.foreign.is_getter == y.foreign.is_getter
}

pub fn (v Value) type_name() string {
	return '${v.type}'
}

// ParamCopy represents "pass-by-value"
pub struct ParamCopy {
pub mut:
	slot    u16 // stack slot of parameter
	offset  u32 // destination offset (in callee's frame data)
	type_id u16
}

pub struct Fn {
pub mut:
	arity      int // aka. "number of parameters the function expects"
	chunk      Chunk
	name       string
	num_locals int
	// data_size is the byte size of this function's frame data
	data_size      u32
	has_sret       bool
	uses_context   bool // `true` if the body reads or writes `context`
	context_offset u32  // offset of this frame's *own* `context` copy in data
	param_copies   []ParamCopy
}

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
	foreign := fn_type.foreign.get() or {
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
	if existing := ft.foreign.get() {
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
	array
	map
}

// read_native_ptr returns the native (pointer sized) address stored at `ptr`.
@[inline]
pub fn read_native_ptr(ptr voidptr) u64 {
	return u64(unsafe { *(&usize(ptr)) })
}

// write_native_ptr writes the address `addr` at `ptr` as a native (pointer sized) value.
@[inline]
pub fn write_native_ptr(ptr voidptr, addr u64) {
	unsafe {
		*(&usize(ptr)) = usize(addr)
	}
}

// read_native_primitive returns the primitive of kind `t` at `ptr` (C-ABI layout) as a `Value`.
pub fn read_native_primitive(ptr voidptr, t w.Type) Value {
	return unsafe {
		match t {
			.i8 { value_of(*(&i8(ptr))) }
			.i16 { value_of(*(&i16(ptr))) }
			.i32, .int { value_of(int(*(&i32(ptr)))) }
			.u8, .char { value_of(*(&u8(ptr))) }
			.u16 { value_of(*(&u16(ptr))) }
			.u32 { value_of(*(&u32(ptr))) }
			.i64 { value_of(*(&i64(ptr))) }
			.isize { value_of(*(&isize(ptr))) }
			.u64 { value_of(*(&u64(ptr))) }
			.usize { value_of(*(&usize(ptr))) }
			.f32 { value_of(*(&f32(ptr))) }
			.f64 { value_of(*(&f64(ptr))) }
			.bool { value_of(*(&u8(ptr)) != 0) }
			else { panic('(${@FILE_LINE}) unexpected "${t}" type in read_native_primitive') }
		}
	}
}

// write_native_primitive writes `v` at `ptr` as primitive kind `t` in C-ABI layout.
pub fn write_native_primitive(ptr voidptr, t w.Type, v Value) {
	unsafe {
		match t {
			.i8 { *(&i8(ptr)) = i8(numeric_to_i64(v)) }
			.i16 { *(&i16(ptr)) = i16(numeric_to_i64(v)) }
			.i32, .int { *(&i32(ptr)) = i32(numeric_to_i64(v)) }
			.u8, .char { *(&u8(ptr)) = u8(numeric_to_u64(v)) }
			.u16 { *(&u16(ptr)) = u16(numeric_to_u64(v)) }
			.u32 { *(&u32(ptr)) = u32(numeric_to_u64(v)) }
			.i64 { *(&i64(ptr)) = numeric_to_i64(v) }
			.isize { *(&isize(ptr)) = isize(numeric_to_i64(v)) }
			.u64 { *(&u64(ptr)) = numeric_to_u64(v) }
			.usize { *(&usize(ptr)) = usize(numeric_to_u64(v)) }
			.f32 { *(&f32(ptr)) = f32(numeric_to_f64(v)) }
			.f64 { *(&f64(ptr)) = numeric_to_f64(v) }
			.bool { *(&u8(ptr)) = if v.as_bool() { u8(1) } else { u8(0) } }
			else { panic('(${@FILE_LINE}) unexpected "${t}" type in write_native_primitive') }
		}
	}
}

// value_type_of returns the (primitive) `ValueType` of kind `t`.
pub fn value_type_of(t w.Type) ValueType {
	return match t {
		.i8 { .i8 }
		.i16 { .i16 }
		.i32 { .i32 }
		.int, .untyped_int { .int }
		.i64 { .i64 }
		.isize { .isize }
		.u8, .char { .u8 }
		.u16 { .u16 }
		.u32 { .u32 }
		.u64 { .u64 }
		.usize { .usize }
		.f32 { .f32 }
		.f64, .untyped_float { .f64 }
		.untyped_rune { .rune }
		.bool, .untyped_bool { .bool }
		else { panic('(${@FILE_LINE}) "${t}" is not a primitive kind') }
	}
}

// literal returns a "source-like" string of `v`.
pub fn (v Value) literal() string {
	return match v.type {
		.nil {
			w.c_builtin_nil_ident
		}
		.i8 {
			v.as_i8().str()
		}
		.i16 {
			v.as_i16().str()
		}
		.i32 {
			v.as_i32().str()
		}
		.int {
			v.as_int().str()
		}
		.i64 {
			v.as_i64().str()
		}
		.isize {
			v.as_isize().str()
		}
		.u8 {
			v.as_u8().str()
		}
		.u16 {
			v.as_u16().str()
		}
		.u32 {
			v.as_u32().str()
		}
		.u64 {
			v.as_u64().str()
		}
		.usize {
			v.as_usize().str()
		}
		.f32 {
			v.as_f32().str()
		}
		.f64 {
			v.as_f64().str()
		}
		.rune {
			v.as_rune().str()
		}
		.bool {
			v.as_bool().str()
		}
		.ptr {
			if v.addr() == 0 {
				'&nil'
			} else {
				'0x${v.addr().hex()}'
			}
		}
		.agg {
			'<aggregate@0x${v.addr().hex()}>'
		}
		.fn {
			'fn ${v.as_fn().name}()'
		}
		.closure {
			'fn ${v.as_closure().fun.name}()'
		}
		.ffi_symbol {
			'${v.as_ffi_symbol().name}'
		}
	}
}

pub fn (v Value) debug() string {
	return '${v.type}:${v.literal()}'
}

pub fn (v Value) not() Value {
	return value_of(!v.as_bool())
}

pub fn (v Value) negate() Value {
	if v.type.is_unsigned() {
		// Negating an unsigned value wraps, like C does
		return narrow_u(v.type, ~numeric_to_u64(v) + 1)
	}
	return match v.type {
		.i8 { value_of(-v.as_i8()) }
		.i16 { value_of(-v.as_i16()) }
		.i32 { value_of(-v.as_i32()) }
		.int { value_of(-v.as_int()) }
		.i64 { value_of(-v.as_i64()) }
		.isize { value_of(-v.as_isize()) }
		.f32 { value_of(-v.as_f32()) }
		.f64 { value_of(-v.as_f64()) }
		else { panic('(${@FILE_LINE}) can not negate "${v.type}"') }
	}
}

// kind returns the `Kind` of `v`.
pub fn (v Value) kind() Kind {
	return match v.type {
		.nil { .nil }
		.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32, .f64 { .number }
		.rune { .rune }
		.bool { .bool }
		.ptr { .pointer }
		.agg { .struct }
		.fn { .function }
		.closure { .closure }
		.ffi_symbol { .foreign }
	}
}

// == compares two `Value`s.
// NOTE: Aggregate `==` is rewritten to `cmp.eq` in W (`cat/rewrite_cmp.v`) so it should never reach this operator. `.agg` compares by address.
pub fn (a Value) == (b Value) bool {
	if a.type == .nil || b.type == .nil {
		return a.is_null() && b.is_null()
	}
	if a.type in [.ptr, .agg] || b.type in [.ptr, .agg] {
		return a.addr() == b.addr()
	}
	if a.type.is_code_object() || b.type.is_code_object() {
		// Two values of the same function are equal...
		return a.type == b.type && code_objects_equal(a, b)
	}
	if a.type == .bool || b.type == .bool {
		return a.type == b.type && a.as_bool() == b.as_bool()
	}
	if a.is_float() || b.is_float() {
		return numeric_to_f64(a) == numeric_to_f64(b)
	}
	if a.is_signed_negative() != b.is_signed_negative() {
		return false
	}
	return numeric_to_i64(a) == numeric_to_i64(b)
}

pub fn numeric_to_f64(v Value) f64 {
	return match v.type {
		.i8 {
			f64(v.as_i8())
		}
		.i16 {
			f64(v.as_i16())
		}
		.i32 {
			f64(v.as_i32())
		}
		.int {
			f64(v.as_int())
		}
		.i64 {
			f64(v.as_i64())
		}
		.isize {
			f64(v.as_isize())
		}
		.u8 {
			f64(v.as_u8())
		}
		.u16 {
			f64(v.as_u16())
		}
		.u32 {
			f64(v.as_u32())
		}
		.u64 {
			f64(v.as_u64())
		}
		.usize {
			f64(v.as_usize())
		}
		.f32 {
			f64(v.as_f32())
		}
		.f64 {
			v.as_f64()
		}
		.rune {
			f64(u32(v.as_rune()))
		}
		else {
			panic('(${@FILE_LINE}) "${v.type}" is not numeric')
		}
	}
}

pub fn numeric_to_u64(v Value) u64 {
	return match v.type {
		.i8 {
			u64(v.as_i8())
		}
		.i16 {
			u64(v.as_i16())
		}
		.i32 {
			u64(v.as_i32())
		}
		.int {
			u64(v.as_int())
		}
		.i64 {
			u64(v.as_i64())
		}
		.isize {
			u64(v.as_isize())
		}
		.u8 {
			u64(v.as_u8())
		}
		.u16 {
			u64(v.as_u16())
		}
		.u32 {
			u64(v.as_u32())
		}
		.u64 {
			v.as_u64()
		}
		.usize {
			u64(v.as_usize())
		}
		.f32 {
			u64(v.as_f32())
		}
		.f64 {
			u64(v.as_f64())
		}
		.rune {
			u64(u32(v.as_rune()))
		}
		.ptr, .agg {
			v.addr()
		}
		.nil {
			u64(0)
		}
		else {
			panic('(${@FILE_LINE}) "${v.type}" is not numeric')
		}
	}
}

pub fn numeric_to_i64(v Value) i64 {
	return match v.type {
		.i8 {
			i64(v.as_i8())
		}
		.i16 {
			i64(v.as_i16())
		}
		.i32 {
			i64(v.as_i32())
		}
		.int {
			i64(v.as_int())
		}
		.i64 {
			v.as_i64()
		}
		.isize {
			i64(v.as_isize())
		}
		.u8 {
			i64(v.as_u8())
		}
		.u16 {
			i64(v.as_u16())
		}
		.u32 {
			i64(v.as_u32())
		}
		.u64 {
			i64(v.as_u64())
		}
		.usize {
			i64(v.as_usize())
		}
		.f32 {
			i64(v.as_f32())
		}
		.f64 {
			i64(v.as_f64())
		}
		.rune {
			i64(u32(v.as_rune()))
		}
		.ptr, .agg {
			i64(v.addr())
		}
		.nil {
			i64(0)
		}
		else {
			panic('(${@FILE_LINE}) "${v.type}" is not numeric')
		}
	}
}

// cast_to casts`v` to primitive kind `target`.
pub fn (v Value) cast_to(target w.Type) Value {
	if target == .char {
		return value_of(u8(numeric_to_u64(v)))
	}
	return match value_type_of(target) {
		.i8 { value_of(i8(numeric_to_i64(v))) }
		.i16 { value_of(i16(numeric_to_i64(v))) }
		.i32 { value_of(i32(numeric_to_i64(v))) }
		.int { value_of(int(numeric_to_i64(v))) }
		.i64 { value_of(numeric_to_i64(v)) }
		.isize { value_of(isize(numeric_to_i64(v))) }
		.u8 { value_of(u8(numeric_to_u64(v))) }
		.u16 { value_of(u16(numeric_to_u64(v))) }
		.u32 { value_of(u32(numeric_to_u64(v))) }
		.u64 { value_of(numeric_to_u64(v)) }
		.usize { value_of(usize(numeric_to_u64(v))) }
		.f32 { value_of(f32(numeric_to_f64(v))) }
		.f64 { value_of(numeric_to_f64(v)) }
		.rune { value_of(rune(u32(numeric_to_u64(v)))) }
		.bool { value_of(numeric_to_u64(v) != 0) }
		else { panic('(${@FILE_LINE}) can not cast to "${target}"') }
	}
}

// reinterpret_to reinterprets the payload bits of `v` as primitive kind `target`.
pub fn (v Value) reinterpret_to(target w.Type) Value {
	mut out := v
	out.type = value_type_of(target)
	out.type_id = c_rt_none
	return out
}

@[inline]
pub fn (v Value) is_float() bool {
	return v.type in [.f32, .f64]
}

@[inline]
pub fn (v Value) is_numeric() bool {
	return v.type.is_primitive()
}

@[inline]
pub fn (v Value) is_integer() bool {
	return v.type.is_primitive() && !v.is_float() && v.type != .bool
}

@[inline]
pub fn (v Value) is_aggregate() bool {
	return v.type == .agg
}

// is_comparable_number returns `true` if `v` be compared to a number.
@[inline]
pub fn (v Value) is_comparable_number() bool {
	return v.is_numeric() && v.type != .bool
}

// is_signed_negative returns `true` if `v` is a signed value below zero.
pub fn (v Value) is_signed_negative() bool {
	return match v.type {
		.i8 { v.as_i8() < 0 }
		.i16 { v.as_i16() < 0 }
		.i32 { v.as_i32() < 0 }
		.int { v.as_int() < 0 }
		.i64 { v.as_i64() < 0 }
		.isize { v.as_isize() < 0 }
		.f32 { v.as_f32() < 0 }
		.f64 { v.as_f64() < 0 }
		else { false }
	}
}

// numeric_cmp returns `-1`, `0` or `1`.
// NOTE: NaN is reported as `0`
pub fn numeric_cmp(l Value, r Value) int {
	if l.is_float() || r.is_float() {
		lf := numeric_to_f64(l)
		rf := numeric_to_f64(r)
		if lf < rf {
			return -1
		}
		if lf > rf {
			return 1
		}
		return 0
	}
	l_neg := l.is_signed_negative()
	r_neg := r.is_signed_negative()
	if l_neg != r_neg {
		return if l_neg { -1 } else { 1 }
	}
	if l_neg {
		li := numeric_to_i64(l)
		ri := numeric_to_i64(r)
		return if li < ri {
			-1
		} else if li > ri {
			1
		} else {
			0
		}
	}
	lu := numeric_to_u64(l)
	ru := numeric_to_u64(r)
	return if lu < ru {
		-1
	} else if lu > ru {
		1
	} else {
		0
	}
}

// is_unsigned returns `true` if `t` is an unsigned integer kind.
@[inline]
pub fn (t ValueType) is_unsigned() bool {
	return t in [.u8, .u16, .u32, .u64, .usize]
}

// bit_width returns how many bits kind `t` holds.
pub fn (t ValueType) bit_width() u32 {
	return match t {
		.i8, .u8, .bool { 8 }
		.i16, .u16 { 16 }
		.i32, .int, .u32, .f32, .rune { 32 }
		else { 64 }
	}
}

// narrow_i returns the `Value` of `raw` as kind `t`.
fn narrow_i(t ValueType, raw i64) Value {
	return match t {
		.i8 { value_of(i8(raw)) }
		.i16 { value_of(i16(raw)) }
		.i32 { value_of(i32(raw)) }
		.int { value_of(int(raw)) }
		.i64 { value_of(raw) }
		.isize { value_of(isize(raw)) }
		.u8 { value_of(u8(raw)) }
		.u16 { value_of(u16(raw)) }
		.u32 { value_of(u32(raw)) }
		.u64 { value_of(u64(raw)) }
		.usize { value_of(usize(raw)) }
		.rune { value_of(rune(i32(raw))) }
		.bool { value_of(raw != 0) }
		else { value_of(raw) }
	}
}

// narrow_u returns the `Value` of `raw` as kind `t`.
fn narrow_u(t ValueType, raw u64) Value {
	return match t {
		.i8 { value_of(i8(raw)) }
		.i16 { value_of(i16(raw)) }
		.i32 { value_of(i32(raw)) }
		.int { value_of(int(raw)) }
		.i64 { value_of(i64(raw)) }
		.isize { value_of(isize(raw)) }
		.u8 { value_of(u8(raw)) }
		.u16 { value_of(u16(raw)) }
		.u32 { value_of(u32(raw)) }
		.u64 { value_of(raw) }
		.usize { value_of(usize(raw)) }
		.rune { value_of(rune(u32(raw))) }
		.bool { value_of(raw != 0) }
		else { value_of(i64(raw)) }
	}
}

// require_numeric panics if `l op r` is not possible.
fn require_numeric(l Value, r Value, op string) {
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@FILE_LINE}) can not apply (${l.type_name()} ${op} ${r.type_name()}) "${l.literal()}" ${op} "${r.literal()}"')
	}
}

// The result of an arithmetic or bitwise operation takes the kind of the wider operand, or the left operand's kind
// if both are equally wide. A float operand makes the result a float of the left operand's kind, or of the right operand's
// kind if the left is not a float. Shifts keeps the left operand's kind.

// float_value returns `x` as the float kind of `l`, or of `r` if `l` is not a float.
pub fn float_value(l Value, r Value, x f64) Value {
	t := if l.is_float() { l.type } else { r.type }
	if t == .f32 {
		return value_of(f32(x))
	}
	return value_of(x)
}

// result_type returns the kind of `l op r` for the integer operands `l` and `r`.
pub fn result_type(l Value, r Value) ValueType {
	if r.type.bit_width() > l.type.bit_width() {
		return r.type
	}
	return l.type
}

pub fn (l Value) subtract(r Value) Value {
	if l.type == .ptr {
		return Value.pointer(l.addr() - u64(numeric_to_i64(r)), l.type_id)
	}
	require_numeric(l, r, '-')
	if l.is_float() || r.is_float() {
		return float_value(l, r, numeric_to_f64(l) - numeric_to_f64(r))
	}
	return narrow_i(result_type(l, r), numeric_to_i64(l) - numeric_to_i64(r))
}

pub fn (l Value) multiply(r Value) Value {
	require_numeric(l, r, '*')
	if l.is_float() || r.is_float() {
		return float_value(l, r, numeric_to_f64(l) * numeric_to_f64(r))
	}
	return narrow_i(result_type(l, r), numeric_to_i64(l) * numeric_to_i64(r))
}

pub fn (l Value) divide(r Value) Value {
	require_numeric(l, r, '/')
	if l.is_float() || r.is_float() {
		return float_value(l, r, numeric_to_f64(l) / numeric_to_f64(r))
	}
	t := result_type(l, r)
	if t.is_unsigned() {
		return narrow_u(t, numeric_to_u64(l) / numeric_to_u64(r))
	}
	return narrow_i(t, numeric_to_i64(l) / numeric_to_i64(r))
}

pub fn (l Value) remainder(r Value) Value {
	require_numeric(l, r, '%')
	t := result_type(l, r)
	if t.is_unsigned() {
		return narrow_u(t, numeric_to_u64(l) % numeric_to_u64(r))
	}
	return narrow_i(t, numeric_to_i64(l) % numeric_to_i64(r))
}

pub fn (l Value) bit_and(r Value) Value {
	require_numeric(l, r, '&')
	return narrow_u(result_type(l, r), numeric_to_u64(l) & numeric_to_u64(r))
}

pub fn (l Value) bit_or(r Value) Value {
	require_numeric(l, r, '|')
	return narrow_u(result_type(l, r), numeric_to_u64(l) | numeric_to_u64(r))
}

pub fn (l Value) bit_xor(r Value) Value {
	require_numeric(l, r, '^')
	return narrow_u(result_type(l, r), numeric_to_u64(l) ^ numeric_to_u64(r))
}

pub fn (v Value) bit_not() Value {
	if !v.is_numeric() {
		panic('(${@FILE_LINE}) can not apply (~${v.type_name()}) "${v.literal()}"')
	}
	return narrow_u(v.type, ~numeric_to_u64(v))
}

pub fn (l Value) shl(r Value) Value {
	require_numeric(l, r, '<<')
	return narrow_u(l.type, numeric_to_u64(l) << numeric_to_u64(r))
}

// shr keeps the sign of a signed left operand (arithmetic shift), `ushr` never does.
pub fn (l Value) shr(r Value) Value {
	require_numeric(l, r, '>>')
	if l.type.is_unsigned() {
		return narrow_u(l.type, numeric_to_u64(l) >> numeric_to_u64(r))
	}
	return narrow_i(l.type, numeric_to_i64(l) >> numeric_to_u64(r))
}

// ushr shifts the left operand as an unsigned value *of its own width*, so `int(-1) >>> 28` is 15 (and not a sign "filled" result).
pub fn (l Value) ushr(r Value) Value {
	require_numeric(l, r, '>>>')
	bits := l.type.bit_width()
	mask := if bits >= 64 { ~u64(0) } else { (u64(1) << bits) - 1 }
	return narrow_u(l.type, (numeric_to_u64(l) & mask) >> numeric_to_u64(r))
}

// is_unordered returns `true` if `l` or `r` is a float NaN.
@[inline]
fn is_unordered(l Value, r Value) bool {
	if !l.is_float() && !r.is_float() {
		return false
	}
	lf := numeric_to_f64(l)
	rf := numeric_to_f64(r)
	return lf != lf || rf != rf
}

// lt returns `l < r`.
pub fn (l Value) lt(r Value) Value {
	if is_unordered(l, r) {
		return value_of(false)
	}
	return value_of(numeric_cmp(l, r) < 0)
}

// gt returns `l > r`.
pub fn (l Value) gt(r Value) Value {
	if is_unordered(l, r) {
		return value_of(false)
	}
	return value_of(numeric_cmp(l, r) > 0)
}

// le returns `l <= r`.
pub fn (l Value) le(r Value) Value {
	if is_unordered(l, r) {
		return value_of(false)
	}
	return value_of(numeric_cmp(l, r) <= 0)
}

// ge returns `l >= r`.
pub fn (l Value) ge(r Value) Value {
	if is_unordered(l, r) {
		return value_of(false)
	}
	return value_of(numeric_cmp(l, r) >= 0)
}

// arg_as_int returns the element at `index` cast to `int`.
pub fn (args []Value) arg_as_int(index int) int {
	if index >= args.len {
		return 0
	}
	return int(numeric_to_i64(args[index]))
}
