// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.types

pub alias Nil = u8

pub c_nil_value :: Value{
	type: .nil
}

// c_closure_max_free is the maximum number of captured (aka. "free") variables a single closure can hold.
pub c_closure_max_free :: 8

// FreeSlot hold the captured ("free") variables for *one* closure
pub struct FreeSlot {
	values     [c_closure_max_free]Value
	closure    &void = nil // copy of closure values belong to
	next_freed i32 = -1 // index of slot freed after this one, `-1` if none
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

// NOTE: `int`/`bool` are C reserved words the C backends cannot emit as union member
// names, so `.int` payloads live in `i32` and `.bool` payloads live in `u8`.
pub union ValueValue {
	nil   Nil
	i8    i8
	i16   i16
	i32   i32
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
	addr  u64 // `.ptr`/`.agg`
	ref   &void // `.fn`/`.closure`/`.ffi_symbol` (code objects with *program* lifetimes...)
}

// Value represents a full bytecode value.
// (*tagged union" to avoid V's horrible sumtype leak bugs *sigh*)
// 16 bytes. 8 byte payload with kind and runtime type id.
pub struct Value {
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
	return t == .fn || t == .closure || t == .ffi_symbol
}

// value_of returns the bytecode `Value` of a V value.
// NOTE: keep this allocation free
// See also: `Value.aggregate`
pub fn value_of(x $T) Value {
	$if $typeof(T).name == 'Value' {
		return x
	} $else $if $typeof(T).name == 'i8' {
		return Value{
			type:  .i8
			value: ValueValue{
				i8: x
			}
		}
	} $else $if $typeof(T).name == 'i16' {
		return Value{
			type:  .i16
			value: ValueValue{
				i16: x
			}
		}
	} $else $if $typeof(T).name == 'i32' {
		return Value{
			type:  .i32
			value: ValueValue{
				i32: x
			}
		}
	} $else $if $typeof(T).name == 'int' {
		return Value{
			type:  .int
			value: ValueValue{
				i32: i32(x)
			}
		}
	} $else $if $typeof(T).name == 'i64' {
		return Value{
			type:  .i64
			value: ValueValue{
				i64: x
			}
		}
	} $else $if $typeof(T).name == 'isize' {
		return Value{
			type:  .isize
			value: ValueValue{
				isize: x
			}
		}
	} $else $if $typeof(T).name == 'u8' {
		return Value{
			type:  .u8
			value: ValueValue{
				u8: x
			}
		}
	} $else $if $typeof(T).name == 'u16' {
		return Value{
			type:  .u16
			value: ValueValue{
				u16: x
			}
		}
	} $else $if $typeof(T).name == 'u32' {
		return Value{
			type:  .u32
			value: ValueValue{
				u32: x
			}
		}
	} $else $if $typeof(T).name == 'u64' {
		return Value{
			type:  .u64
			value: ValueValue{
				u64: x
			}
		}
	} $else $if $typeof(T).name == 'usize' {
		return Value{
			type:  .usize
			value: ValueValue{
				usize: x
			}
		}
	} $else $if $typeof(T).name == 'f32' {
		return Value{
			type:  .f32
			value: ValueValue{
				f32: x
			}
		}
	} $else $if $typeof(T).name == 'f64' {
		return Value{
			type:  .f64
			value: ValueValue{
				f64: x
			}
		}
	} $else $if $typeof(T).name == 'rune' {
		return Value{
			type:  .rune
			value: ValueValue{
				rune: x
			}
		}
	} $else $if $typeof(T).name == 'bool' {
		return Value{
			type:  .bool
			value: ValueValue{
				u8: if x { u8(1) } else { u8(0) }
			}
		}
	} $else {
		$error('bytecode.value_of: unsupported payload type')
		return c_nil_value
	}
}

// pointer_value returns a `&T` `Value`
pub fn pointer_value(addr u64, type_id u16) Value {
	return Value{
		type:    .ptr
		type_id: type_id
		value:   ValueValue{
			// 32-bit hosts `u64(<ptr>)`/`&T(isize(-1))` sign extend
			addr: if $sizeof(&void) == 4 { addr & u64(0xffffffff) } else { addr }
		}
	}
}

// aggregate_value returns the `Value` aggregate of type `type_id` at `addr`.
pub fn aggregate_value(addr u64, type_id u16) Value {
	return Value{
		type:    .agg
		type_id: type_id
		value:   ValueValue{
			addr: addr
		}
	}
}

// code_object_value returns a `.fn`/`.closure`/`.ffi_symbol` `Value` referring `ref`.
pub fn code_object_value(type ValueType, ref &void) Value {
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
		.ptr, .agg { v.value.addr }
		.fn, .closure, .ffi_symbol { u64(v.value.ref) }
		.nil { u64(0) }
		else { v.numeric_to_u64() }
	}
}

// is_null returns `true` if `v` is `nil` or null address.
@[inline]
pub fn (v Value) is_null() bool {
	return v.type == .nil || ((v.type == .ptr || v.type == .agg) && v.value.addr == 0)
}

@[inline]
pub fn (v Value) as_i8() i8 {
	return v.value.i8
}

@[inline]
pub fn (v Value) as_i16() i16 {
	return v.value.i16
}

@[inline]
pub fn (v Value) as_i32() i32 {
	return v.value.i32
}

@[inline]
pub fn (v Value) as_int() int {
	return int(v.value.i32)
}

@[inline]
pub fn (v Value) as_i64() i64 {
	return v.value.i64
}

@[inline]
pub fn (v Value) as_isize() isize {
	return v.value.isize
}

@[inline]
pub fn (v Value) as_u8() u8 {
	return v.value.u8
}

@[inline]
pub fn (v Value) as_u16() u16 {
	return v.value.u16
}

@[inline]
pub fn (v Value) as_u32() u32 {
	return v.value.u32
}

@[inline]
pub fn (v Value) as_u64() u64 {
	return v.value.u64
}

@[inline]
pub fn (v Value) as_usize() usize {
	return v.value.usize
}

@[inline]
pub fn (v Value) as_f32() f32 {
	return v.value.f32
}

@[inline]
pub fn (v Value) as_f64() f64 {
	return v.value.f64
}

@[inline]
pub fn (v Value) as_rune() rune {
	return v.value.rune
}

@[inline]
pub fn (v Value) as_bool() bool {
	return v.value.u8 != 0
}

@[inline]
pub fn (v Value) as_fn() &Fn {
	return &Fn(v.value.ref)
}

@[inline]
pub fn (v Value) as_closure() &Closure {
	return &Closure(v.value.ref)
}

@[inline]
pub fn (v Value) as_ffi_symbol() &FFISymbol {
	return &FFISymbol(v.value.ref)
}

// TODO: these should probably be methods...

// code_objects_equal compares `a` and `b` code object values.
fn code_objects_equal(a Value, b Value) bool {
	match a.type {
		.fn {
			return fns_equal(a.as_fn(), b.as_fn())
		}
		.closure {
			ac := a.as_closure()
			bc := b.as_closure()
			return fns_equal(&ac.fun, &bc.fun)
		}
		.ffi_symbol {
			return ffi_symbols_equal(a.as_ffi_symbol(), b.as_ffi_symbol())
		}
		else {
			return a.value.ref == b.value.ref
		}
	}
	return false
}

fn fns_equal(x &Fn, y &Fn) bool {
	return x.name == y.name && x.arity == y.arity && x.chunk.code == y.chunk.code
}

// ffi_symbols_equal compares `x` and `y` FFI symbols.
fn ffi_symbols_equal(x &FFISymbol, y &FFISymbol) bool {
	return x.name == y.name && x.foreign.symbol == y.foreign.symbol && x.foreign.is_getter == y.foreign.is_getter
}

// type_name returns `v` name stripped for any leading `.`.
pub fn (v Value) type_name() string {
	return v.type.str().trim_string_left('.')
}

// ParamCopy represents "pass-by-value"
pub struct ParamCopy {
	slot      u16 // stack slot of parameter
	data_slot u32 // destination frame slot (in callee's frame data)
	type_id   u16
}

pub struct Fn {
	arity          int // aka. "number of parameters the function expects"
	chunk          Chunk
	name           string
	num_locals     int
	frame_slots    []DataSlot // frame data (see `compute_frame_layout`)
	data_size      u32 // size in bytes of this function's frame data (see `compute_frame_layout`)
	has_sret       bool
	uses_context   bool // `true` if the body reads or writes `context`
	context_slot   u32 // frame slot of this frame's *own* `context` copy
	param_copies   []ParamCopy
	shared_closure &void = nil // fn ("closure") without captured variables
}

// compute_frame_layout computes the frame data layout of `f` for the data layout of `rtt`.
pub fn (f &Fn) compute_frame_layout(rtt &RtTypeTable) {
	f.data_size = rtt.compute_slot_layout(&f.frame_slots)
}

pub struct FFISymbol {
	name    string
	type    types.TypeId
	foreign types.Foreign
}

@[inline]
pub fn (f &FFISymbol) is_fn(ts &types.Types) bool {
	return ts.kind_of(f.type) == .fn_type
}

pub fn ffi_symbol_make_fn(ts &types.Types, name string, fn_type types.TypeId) FFISymbol {
	foreign :: ts.get(fn_type).data.fnt.foreign
	if foreign.type == 0 {
		panic('(${@code.file}:${@code.line}) FFISymbol.make_fn("${name}"): FnType has no .foreign')
	}

	return FFISymbol{
		name:    name
		type:    fn_type
		foreign: types.Foreign{
			type:      foreign.type
			symbol:    if foreign.symbol == '' { name } else { foreign.symbol }
			is_getter: foreign.is_getter
			lib:       foreign.lib
			is_system: foreign.is_system
		}
	}
}

pub fn ffi_symbol_make_var(ts &types.Types, name string, type types.TypeId, foreign types.Foreign) FFISymbol {
	assert ts.kind_of(type) != .fn_type, '(${@code.file}:${@code.line}) FFISymbol.make_var("${name}"): type is FnType, use FFISymbol.make_fn instead'
	return FFISymbol{
		name:    name
		type:    type
		foreign: types.Foreign{
			type:      foreign.type
			symbol:    if foreign.symbol == '' { name } else { foreign.symbol }
			is_getter: foreign.is_getter
			lib:       foreign.lib
			is_system: foreign.is_system
		}
	}
}

pub c_closure_freed :: -2 // `Closure.free_index` of a freed closure

pub struct Closure {
	fun        Fn

	free_index i32 = -1 // position in `VM.free_pool` of this closure's `FreeSlot`, `c_closure_freed` after `f.free()`
	free_count u8 // NOTE: Not strictly needed but nice to guard against bugs
}

pub fn sizeof_fn() int {
	return $sizeof(Fn)
}

pub fn sizeof_closure() int {
	return $sizeof(Closure)
}

pub fn sizeof_ffi_symbol() int {
	return $sizeof(FFISymbol)
}

pub fn sizeof_value() int {
	return $sizeof(Value)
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
pub fn read_native_ptr(ptr &void) u64 {
	return u64($to.<usize>(ptr))
}

// write_native_ptr writes the address `addr` at `ptr` as a native (pointer sized) value.
@[inline]
pub fn write_native_ptr(ptr &void, addr u64) {
	p := &usize(ptr)
	*p = usize(addr)
}

// read_native_primitive returns the primitive of kind `t` at `ptr` (C-ABI layout) as a `Value`.
pub fn read_native_primitive(ptr &void, t types.Prim) Value {
	match t {
		.i8 { return value_of($to.<i8>(ptr)) }
		.i16 { return value_of($to.<i16>(ptr)) }
		.i32, .int { return value_of(int($to.<i32>(ptr))) }
		.u8, .char { return value_of($to.<u8>(ptr)) }
		.u16 { return value_of($to.<u16>(ptr)) }
		.u32 { return value_of($to.<u32>(ptr)) }
		.i64 {
			x := i64(0)
			mem.memcpy(&x, ptr, 8) // ARMv7 `ldrd` or VFP load ???
			return value_of(x)
		}
		.isize { return value_of($to.<isize>(ptr)) }
		.u64 {
			x := u64(0)
			mem.memcpy(&x, ptr, 8) // ARMv7 `ldrd` or VFP load ???
			return value_of(x)
		}
		.usize { return value_of($to.<usize>(ptr)) }
		.f32 {
			x := f32(0)
			mem.memcpy(&x, ptr, 4) // ARMv7 `ldrd` or VFP load ???
			return value_of(x)
		}
		.f64 {
			x := f64(0)
			mem.memcpy(&x, ptr, 8) // ARMv7 `ldrd` or VFP load ???
			return value_of(x)
		}
		.bool { return value_of($to.<u8>(ptr) != 0) }
		else { panic('(${@code.file}:${@code.line}) unexpected "${t}" type in read_native_primitive') }
	}
	return c_nil_value
}

// write_native_primitive writes `v` at `ptr` as primitive kind `t` in C-ABI layout.
pub fn write_native_primitive(ptr &void, t types.Prim, v Value) {
	match t {
		.i8 {
			p := &i8(ptr)
			*p = i8(v.numeric_to_i64())
		}
		.i16 {
			p := &i16(ptr)
			*p = i16(v.numeric_to_i64())
		}
		.i32, .int {
			p := &i32(ptr)
			*p = i32(v.numeric_to_i64())
		}
		.u8, .char {
			p := &u8(ptr)
			*p = u8(v.numeric_to_u64())
		}
		.u16 {
			p := &u16(ptr)
			*p = u16(v.numeric_to_u64())
		}
		.u32 {
			p := &u32(ptr)
			*p = u32(v.numeric_to_u64())
		}
		.i64 {
			x := v.numeric_to_i64()
			mem.memcpy(ptr, &x, 8)
		}
		.isize {
			p := &isize(ptr)
			*p = isize(v.numeric_to_i64())
		}
		.u64 {
			x := v.numeric_to_u64()
			mem.memcpy(ptr, &x, 8)
		}
		.usize {
			p := &usize(ptr)
			*p = usize(v.numeric_to_u64())
		}
		.f32 {
			x := f32(v.numeric_to_f64())
			mem.memcpy(ptr, &x, 4)
		}
		.f64 {
			x := v.numeric_to_f64()
			mem.memcpy(ptr, &x, 8)
		}
		.bool {
			p := &u8(ptr)
			*p = if v.as_bool() { u8(1) } else { u8(0) }
		}
		else {
			panic('(${@code.file}:${@code.line}) unexpected "${t}" type in write_native_primitive')
		}
	}
}

// value_type_of returns the (primitive) `ValueType` of kind `t`.
pub fn value_type_of(t types.Prim) ValueType {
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
		else { panic('(${@code.file}:${@code.line}) "${t}" is not a primitive kind') }
	}
}

// literal returns a "source-like" string of `v`.
pub fn (v Value) literal() string {
	match v.type {
		.nil {
			return w.c_builtin_nil_ident
		}
		.i8 {
			return v.as_i8().str()
		}
		.i16 {
			return v.as_i16().str()
		}
		.i32 {
			return v.as_i32().str()
		}
		.int {
			return v.as_int().str()
		}
		.i64 {
			return v.as_i64().str()
		}
		.isize {
			return v.as_isize().str()
		}
		.u8 {
			return v.as_u8().str()
		}
		.u16 {
			return v.as_u16().str()
		}
		.u32 {
			return v.as_u32().str()
		}
		.u64 {
			return v.as_u64().str()
		}
		.usize {
			return v.as_usize().str()
		}
		.f32 {
			return v.as_f32().str()
		}
		.f64 {
			return v.as_f64().str()
		}
		.rune {
			rn := v.as_rune()
			return rn.str()
		}
		.bool {
			return v.as_bool().str()
		}
		.ptr {
			if v.addr() == 0 {
				return '&nil'
			}
			return '0x${v.addr():x}'
		}
		.agg {
			return '<aggregate@0x${v.addr():x}>'
		}
		.fn {
			return 'fn ${v.as_fn().name}()'
		}
		.closure {
			return 'fn ${v.as_closure().fun.name}()'
		}
		.ffi_symbol {
			return '${v.as_ffi_symbol().name}'
		}
	}
	return ''
}

pub fn (v Value) debug() string {
	return '${v.type_name()}:${v.literal()}'
}

@[inline]
pub fn (v Value) not() Value {
	return value_of(!v.as_bool())
}

pub fn (v Value) negate() Value {
	if v.type.is_unsigned() {
		// Negating an unsigned value wraps, like C does
		return narrow_u(v.type, ~v.numeric_to_u64() + 1)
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
		else { panic('(${@code.file}:${@code.line}) can not negate "${v.type}"') }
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
@[inline]
pub fn (a &Value) == (b &Value) bool {
	return value_eq(a, b)
}

// value_eq is the plain-function form of the `==` operator. The VM's `values_equal` calls it
// directly (not via `a == b`) because the port compiler's cross-module user-operator dispatch is
// unreliable in the self-hosted second generation; a direct call is robust on both backends.
pub fn value_eq(a &Value, b &Value) bool {
	if a.type == .nil || b.type == .nil {
		return a.is_null() && b.is_null()
	}
	if a.type == .ptr || a.type == .agg || b.type == .ptr || b.type == .agg {
		return a.addr() == b.addr()
	}
	if a.type.is_code_object() || b.type.is_code_object() {
		// Two values of the same function are equal...
		return a.type == b.type && code_objects_equal(*a, *b)
	}
	if a.type == .bool || b.type == .bool {
		return a.type == b.type && a.as_bool() == b.as_bool()
	}
	if a.is_float() || b.is_float() {
		return (*a).numeric_to_f64() == (*b).numeric_to_f64()
	}
	if a.is_signed_negative() != b.is_signed_negative() {
		return false
	}
	return (*a).numeric_to_i64() == (*b).numeric_to_i64()
}

pub fn (v Value) numeric_to_f64() f64 {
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
			panic('(${@code.file}:${@code.line}) "${v.type}" is not numeric')
		}
	}
}

pub fn (v Value) numeric_to_u64() u64 {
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
			panic('(${@code.file}:${@code.line}) "${v.type}" is not numeric')
		}
	}
}

pub fn (v Value) numeric_to_i64() i64 {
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
			panic('(${@code.file}:${@code.line}) "${v.type}" is not numeric')
		}
	}
}

// cast_to casts`v` to primitive kind `target`.
pub fn (v Value) cast_to(target types.Prim) Value {
	if target == .char {
		return value_of(u8(v.numeric_to_u64()))
	}
	return match value_type_of(target) {
		.i8 { value_of(i8(v.numeric_to_i64())) }
		.i16 { value_of(i16(v.numeric_to_i64())) }
		.i32 { value_of(i32(v.numeric_to_i64())) }
		.int { value_of(int(v.numeric_to_i64())) }
		.i64 { value_of(v.numeric_to_i64()) }
		.isize { value_of(isize(v.numeric_to_i64())) }
		.u8 { value_of(u8(v.numeric_to_u64())) }
		.u16 { value_of(u16(v.numeric_to_u64())) }
		.u32 { value_of(u32(v.numeric_to_u64())) }
		.u64 { value_of(v.numeric_to_u64()) }
		.usize { value_of(usize(v.numeric_to_u64())) }
		.f32 { value_of(f32(v.numeric_to_f64())) }
		.f64 { value_of(v.numeric_to_f64()) }
		.rune { value_of(rune(u32(v.numeric_to_u64()))) }
		.bool { value_of(v.numeric_to_u64() != 0) }
		else { panic('(${@code.file}:${@code.line}) can not cast to "${target}"') }
	}
}

// reinterpret_to reinterprets the payload bits of `v` as primitive kind `target`.
pub fn (v Value) reinterpret_to(target types.Prim) Value {
	out := v
	out.type = value_type_of(target)
	out.type_id = u16(c_rt_none)
	return out
}

@[inline]
pub fn (v Value) is_float() bool {
	return v.type == .f32 || v.type == .f64
}

@[inline]
pub fn (v Value) is_numeric() bool {
	return v.type.is_primitive()
}

// is_number_or_rune returns `true` if `v` is a number or a rune.
@[inline]
pub fn (v Value) is_number_or_rune() bool {
	return v.kind() == .number || v.kind() == .rune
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
pub fn (l Value) numeric_cmp(r Value) int {
	if l.is_float() || r.is_float() {
		lf :: l.numeric_to_f64()
		rf :: r.numeric_to_f64()
		if lf < rf {
			return -1
		}
		if lf > rf {
			return 1
		}
		return 0
	}
	l_neg :: l.is_signed_negative()
	r_neg :: r.is_signed_negative()
	if l_neg != r_neg {
		return if l_neg { -1 } else { 1 }
	}
	if l_neg {
		li :: l.numeric_to_i64()
		ri :: r.numeric_to_i64()
		return if li < ri {
			-1
		} else if li > ri {
			1
		} else {
			0
		}
	}
	lu :: l.numeric_to_u64()
	ru :: r.numeric_to_u64()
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
	return t == .u8 || t == .u16 || t == .u32 || t == .u64 || t == .usize
}

// bit_width returns how many bits kind `t` holds.
pub fn (t ValueType) bit_width() u32 {
	return match t {
		.i8, .u8, .bool { u32(8) }
		.i16, .u16 { u32(16) }
		.i32, .int, .u32, .f32, .rune { u32(32) }
		else { u32(64) }
	}
}

// narrow_i returns the `Value` of `raw` as kind `t`.
fn narrow_i(t ValueType, raw i64) Value {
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
		.u64 { value_of(u64(raw)) }
		.usize { value_of(usize(raw)) }
		.rune { value_of(rune(i32(raw))) }
		.bool { value_of(raw != 0) }
		else { value_of(i64(raw)) }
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
		.u64 { value_of(u64(raw)) }
		.usize { value_of(usize(raw)) }
		.rune { value_of(rune(u32(raw))) }
		.bool { value_of(raw != 0) }
		else { value_of(i64(raw)) }
	}
}

// require_numeric panics if `l op r` is not possible.
fn require_numeric(l Value, r Value, op string) {
	if !l.is_numeric() || !r.is_numeric() {
		panic('(${@code.file}:${@code.line}) can not apply (${l.type_name()} ${op} ${r.type_name()}) "${l.literal()}" ${op} "${r.literal()}"')
	}
}

// The result of an arithmetic or bitwise operation takes the kind of the wider operand, or the left operand's kind
// if both are equally wide. A float operand makes the result a float of the left operand's kind, or of the right operand's
// kind if the left is not a float. Shifts keeps the left operand's kind.

// float_value returns `x` as the float kind of `l`, or of `r` if `l` is not a float.
pub fn float_value(l Value, r Value, x f64) Value {
	t :: if l.is_float() { l.type } else { r.type }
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
		return pointer_value(l.addr() - u64(r.numeric_to_i64()), l.type_id)
	}
	require_numeric(l, r, '-')
	if l.is_float() || r.is_float() {
		return float_value(l, r, l.numeric_to_f64() - r.numeric_to_f64())
	}
	return narrow_i(result_type(l, r), l.numeric_to_i64() - r.numeric_to_i64())
}

pub fn (l Value) multiply(r Value) Value {
	require_numeric(l, r, '*')
	if l.is_float() || r.is_float() {
		return float_value(l, r, l.numeric_to_f64() * r.numeric_to_f64())
	}
	return narrow_i(result_type(l, r), l.numeric_to_i64() * r.numeric_to_i64())
}

pub fn (l Value) divide(r Value) Value {
	require_numeric(l, r, '/')
	if l.is_float() || r.is_float() {
		return float_value(l, r, l.numeric_to_f64() / r.numeric_to_f64())
	}
	t := result_type(l, r)
	if t.is_unsigned() {
		return narrow_u(t, l.numeric_to_u64() / r.numeric_to_u64())
	}
	return narrow_i(t, l.numeric_to_i64() / r.numeric_to_i64())
}

pub fn (l Value) remainder(r Value) Value {
	require_numeric(l, r, '%')
	t := result_type(l, r)
	if t.is_unsigned() {
		return narrow_u(t, l.numeric_to_u64() % r.numeric_to_u64())
	}
	return narrow_i(t, l.numeric_to_i64() % r.numeric_to_i64())
}

@[inline]
pub fn (l Value) bit_and(r Value) Value {
	require_numeric(l, r, '&')
	return narrow_u(result_type(l, r), l.numeric_to_u64() & r.numeric_to_u64())
}

@[inline]
pub fn (l Value) bit_or(r Value) Value {
	require_numeric(l, r, '|')
	return narrow_u(result_type(l, r), l.numeric_to_u64() | r.numeric_to_u64())
}

@[inline]
pub fn (l Value) bit_xor(r Value) Value {
	require_numeric(l, r, '^')
	return narrow_u(result_type(l, r), l.numeric_to_u64() ^ r.numeric_to_u64())
}

pub fn (v Value) bit_not() Value {
	if !v.is_numeric() {
		panic('(${@code.file}:${@code.line}) can not apply (~${v.type_name()}) "${v.literal()}"')
	}
	return narrow_u(v.type, ~v.numeric_to_u64())
}

@[inline]
pub fn (l Value) shl(r Value) Value {
	require_numeric(l, r, '<<')
	return narrow_u(l.type, l.numeric_to_u64() << r.numeric_to_u64())
}

// shr keeps the sign of a signed left operand (arithmetic shift), `ushr` never does.
pub fn (l Value) shr(r Value) Value {
	require_numeric(l, r, '>>')
	if l.type.is_unsigned() {
		return narrow_u(l.type, l.numeric_to_u64() >> r.numeric_to_u64())
	}
	return narrow_i(l.type, l.numeric_to_i64() >> r.numeric_to_u64())
}

// ushr shifts the left operand as an unsigned value *of its own width*, so `int(-1) >>> 28` is 15 (and not a sign "filled" result).
pub fn (l Value) ushr(r Value) Value {
	require_numeric(l, r, '>>>')
	bits := l.type.bit_width()
	mask := if bits >= 64 { ~u64(0) } else { (u64(1) << bits) - 1 }
	return narrow_u(l.type, (l.numeric_to_u64() & mask) >> r.numeric_to_u64())
}

// is_unordered returns `true` if `l` or `r` is a float NaN.
fn is_unordered(l Value, r Value) bool {
	if !l.is_float() && !r.is_float() {
		return false
	}
	lf :: l.numeric_to_f64()
	rf :: r.numeric_to_f64()
	return lf != lf || rf != rf
}

// lt returns `l < r`.
pub fn (l Value) lt(r Value) Value {
	if is_unordered(l, r) {
		return value_of(false)
	}
	return value_of(l.numeric_cmp(r) < 0)
}

// gt returns `l > r`.
pub fn (l Value) gt(r Value) Value {
	if is_unordered(l, r) {
		return value_of(false)
	}
	return value_of(l.numeric_cmp(r) > 0)
}

// le returns `l <= r`.
pub fn (l Value) le(r Value) Value {
	if is_unordered(l, r) {
		return value_of(false)
	}
	return value_of(l.numeric_cmp(r) <= 0)
}

// ge returns `l >= r`.
pub fn (l Value) ge(r Value) Value {
	if is_unordered(l, r) {
		return value_of(false)
	}
	return value_of(l.numeric_cmp(r) >= 0)
}

// arg_as_int returns the element at `index` cast to `int`.
pub fn arg_as_int(args []Value, index int) int {
	if index >= args.len {
		return 0
	}
	return int(args[index].numeric_to_i64())
}
