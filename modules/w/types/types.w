// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import w

// TypeId is the index of a type record in `Types`.
pub alias TypeId = int

// c_tid_nothing is the reserved "no type" / unknown TypeId
pub c_tid_nothing :TypeId: 0

// Prim is the primitive type kind (port of the primitive part of `w.Type`)
pub enum Prim {
	unknown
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
	char
	bool
	untyped_int
	untyped_float
	untyped_bool
	untyped_rune
}

// prim_is_integer returns `true` for integer primitives (incl. `char`, excl. untyped kinds).
@[inline]
pub fn prim_is_integer(p Prim) bool {
	return p == .i8 || p == .i16 || p == .i32 || p == .int || p == .i64 || p == .isize || p == .u8 || p == .u16 || p == .u32 || p == .u64 || p == .usize || p == .char
}

// prim_is_float returns `true` for float primitives.
@[inline]
pub fn prim_is_float(p Prim) bool {
	return p == .f32 || p == .f64
}

// prim_is_number returns `true` for integer and float primitives, untyped kinds included (the
// host's `w.is_number_kind`).
@[inline]
pub fn prim_is_number(p Prim) bool {
	return prim_is_integer(p) || prim_is_float(p) || p == .untyped_int || p == .untyped_rune || p == .untyped_float
}

// prim_is_native_scalar returns `true` for the primitive kinds stored in native (C-ABI)
// layout (the host's `w.c_native_scalar_primitives`). NOTE: `char` is not one of them, W
// carries it as a `rune` in the type system.
@[inline]
pub fn prim_is_native_scalar(p Prim) bool {
	return p == .i8 || p == .i16 || p == .i32 || p == .int || p == .i64 || p == .isize || p == .u8 || p == .u16 || p == .u32 || p == .u64 || p == .usize || p == .f32 || p == .f64 || p == .bool
}

// prim_is_untyped returns `true` for the untyped literal kinds.
@[inline]
pub fn prim_is_untyped(p Prim) bool {
	return p == .untyped_int || p == .untyped_float || p == .untyped_bool || p == .untyped_rune
}

pub c_i8_min :i64: -128
pub c_i8_max :i64: 127
pub c_i16_min :i64: -32768
pub c_i16_max :i64: 32767
pub c_i32_min :i64: -2147483648
pub c_i32_max :i64: 2147483647
pub c_i64_min :i64: -9223372036854775807 - 1
pub c_i64_max :i64: 9223372036854775807
pub c_u8_max :u64: 255
pub c_u16_max :u64: 65535
pub c_u32_max :u64: 4294967295
pub c_u64_max :u64: 18446744073709551615

// prim_integer_fits returns `true` if `signed_value` fits into the primitive type `t` value range.
pub fn prim_integer_fits(t Prim, signed_value i64, magnitude u64, negative bool) bool {
	if negative {
		return match t {
			.i8 { signed_value >= c_i8_min }
			.i16 { signed_value >= c_i16_min }
			.i32, .int { signed_value >= c_i32_min }
			.i64, .isize { true }
			.f32, .f64 { true }
			.u8, .u16, .u32, .u64, .usize, .char, .bool { false }
			else { true }
		}
	}
	return match t {
		.i8 { magnitude <= u64(c_i8_max) }
		.i16 { magnitude <= u64(c_i16_max) }
		.i32, .int { magnitude <= u64(c_i32_max) }
		.i64, .isize { magnitude <= u64(c_i64_max) }
		.u8, .char { magnitude <= c_u8_max }
		.u16 { magnitude <= c_u16_max }
		.u32 { magnitude <= c_u32_max }
		.u64, .usize { magnitude <= c_u64_max }
		.f32, .f64 { true }
		.bool { false }
		else { true }
	}
}

// prim_is_typed returns `true` for the concrete primitives.
@[inline]
pub fn prim_is_typed(p Prim) bool {
	return p != .unknown && !prim_is_untyped(p)
}

// prim_from_ident returns the primitive kind for a type name, or `Prim.unknown`.
pub fn prim_from_ident(ident string) Prim {
	if ident.len < 2 || ident.len > 5 {
		return .unknown
	}
	first := ident.str[0]
	if first != `i` && first != `u` && first != `f` && first != `c` && first != `b` {
		return .unknown
	}
	return match ident {
		'i8' { .i8 }
		'i16' { .i16 }
		'i32' { .i32 }
		'int' { .int }
		'i64' { .i64 }
		'isize' { .isize }
		'u8' { .u8 }
		'u16' { .u16 }
		'u32' { .u32 }
		'u64' { .u64 }
		'usize' { .usize }
		'f32' { .f32 }
		'f64' { .f64 }
		'char' { .char }
		'bool' { .bool }
		else { .unknown }
	}
}

// prim_name returns the W source name of `p`.
pub fn prim_name(p Prim) string {
	return match p {
		.i8 { 'i8' }
		.i16 { 'i16' }
		.i32 { 'i32' }
		.int { 'int' }
		.i64 { 'i64' }
		.isize { 'isize' }
		.u8 { 'u8' }
		.u16 { 'u16' }
		.u32 { 'u32' }
		.u64 { 'u64' }
		.usize { 'usize' }
		.f32 { 'f32' }
		.f64 { 'f64' }
		.char { 'char' }
		.bool { 'bool' }
		.untyped_int { 'untyped int' }
		.untyped_float { 'untyped float' }
		.untyped_bool { 'untyped bool' }
		.untyped_rune { 'untyped rune' }
		else { 'unknown' }
	}
}

// TypeKind is the type record kind. Mirrors the V `types.Type` sum type variants.
pub enum TypeKind {
	err
	tref
	deferred
	nil_type
	void_type
	primitive
	array
	fixed_array
	fn_type
	map_type
	string_type
	rune_type
	struct_type
	union_type
	enum_type
	alias_type
	ffi_lib
	option
	result
	poly_param
	poly_value
}

// TypeField is a struct/union field
pub struct TypeField {
	ident        string
	tid          TypeId
	default_expr u32 // ast ExprId of the field default, 0 = none
}

// EnumField is one enum variant with its value
pub struct EnumField {
	ident string
	value i64
}

// ParamRec is one fn parameter
pub struct ParamRec {
	ident       string
	tid         TypeId
	is_variadic bool
}

// The `TypeData` variants below. Each carries only the fields its `kind`
// needs; `TypeRec.kind` selects the live member. `refs` is common to every kind
// (any type can be a reference) so it stays on `TypeRec`.

// PrimData is the data of a `primitive`.
pub struct PrimData {
	prim Prim
}

// TypeNameData is the name and definition scope of a tref, deferred or poly_param type.
pub struct TypeNameData {
	ident             string
	scope_id          string
	poly_args         []TypeId // `.<T, ...>` TypeIds, empty otherwise
	has_module_prefix bool
}

// PolyValueData is the data of a poly_value: a `.<4, int>` compile-time value argument.
pub struct PolyValueData {
	value int
	expr  u32 // ast ExprId, 0 = literal `value`
}

// StructData is the data of a struct_type/union_type.
pub struct StructData {
	ident      string
	scope_id   string
	fields     []TypeField
	is_foreign bool // `@[foreign]` C type
}

// EnumData is the data of an enum_type.
pub struct EnumData {
	ident       string
	scope_id    string
	enum_fields []EnumField
	as_prim     Prim = .int // backing primitive
}

// AliasData is the data of an alias_type: the alias name and its target TypeId.
pub struct AliasData {
	ident      string
	value_type TypeId
	scope_id   string
}

// WrapData is the data of an array/option/result: one wrapped value TypeId.
pub struct WrapData {
	value_type TypeId
}

// FixedArrayData is the data of a fixed_array.
pub struct FixedArrayData {
	value_type TypeId
	len        int // -1 = unresolved
	len_expr   u32 // ast ExprId of the length expression
}

// MapData is the data of a map_type.
pub struct MapData {
	key_type   TypeId
	value_type TypeId
}

// FnData is the data of a fn_type.
pub struct FnData {
	params      []ParamRec
	return_type TypeId // 0 = none ("void")
	// NOTE: port: W has no option fields, the host's `FnType.foreign ?Foreign`, `foreign.type == 0` = none
	foreign     Foreign
	is_noreturn bool // `@[noreturn]`
}

// FFIData is the data of an ffi_lib.
pub struct FFIData {
	ident    string
	ffi_user bool // `true` = user-supplied path library
}

// Foreign represents type data from the `$foreign <lib> [<symbol>]` syntax.
pub struct Foreign {
	type      TypeId // FFILib TypeId of the library variable
	symbol    string // if non-empty, this symbol identifier should be used
	is_getter bool // `true` if declared as `$foreign <lib> fn '<getter>'` // TODO: a keeper? Nice for certain C interop (like errno) :/
	lib       string // library name (`$system_library`) or path (`$library`); the port carries it inline
	is_system bool // `true` for `$system_library` bindings
}

// ErrData is the data of an err: the error message (carried in `ident`).
pub struct ErrData {
	ident string
}

// TypeData is the tagged-union data of a `TypeRec`; `TypeRec.kind` selects the
// live member. Kinds with no data (nil/void/string/rune) leave it defaulted.
pub union TypeData {
	prim      PrimData // primitive
	type_name TypeNameData // tref, deferred, poly_param
	poly      PolyValueData // poly_value
	st        StructData // struct_type, union_type
	en        EnumData // enum_type
	al        AliasData // alias_type
	wrap      WrapData // array, option, result
	fa        FixedArrayData // fixed_array
	mp        MapData // map_type
	fnt       FnData // fn_type
	ffi       FFIData // ffi_lib
	err       ErrData // err
}

// TypeRec is one type record: a `kind` tag, the common `&` depth `refs`, and a
// `TypeData` union data selected by `kind`.
pub struct TypeRec {
	kind TypeKind
	refs int // `&` depth: `T` = 0, `&T` = 1, ...
	data TypeData
}

// Types is the id-indexed type registry
pub struct Types {
	recs           []TypeRec
	interned       []string // built idents the registry owns (see `intern`), freed by `free`
	intern_pos     #[string]int // interned ident -> position in `interned` + 1
	// interned scalar records: `add_primitive`/`with_refs` are called per inference and per
	// executed cast, and appending a fresh record every time balloons the registry
	prim_tids      [256]TypeId // `<prim>` with `&` depth 0..3, indexed `prim * 4 + refs` (0 = unset)
	small_tids     [96]TypeId // data-free kinds with `&` depth 0..3, indexed `kind * 4 + refs`
	// the other kinds' `with_refs` variants, key `id * 4 + refs`; `set` clears it, a variant
	// copies the record it was made from
	ref_tids       #[int]TypeId
	arena          mem.Arena // for the arrays of records
	allocator      mem.Allocator // allocates from `arena`, every array a record holds is allocated via it
	base_allocator mem.Allocator // for the pools, the interned idents, `arena` and `Types`
}

// new_types returns a heap allocated `Types` registry with the common
// singleton types pre-registered (see the `tid_*` methods).
pub fn new_types(a mem.Allocator) &Types {
	allocator :: __pick_allocator(a, context.@allocator)
	ts := &Types{
		recs:           []TypeRec{cap: 64, @allocator: allocator}
		interned:       []string{cap: 32, @allocator: allocator}
		intern_pos:     #[string]int{@allocator: allocator}
		ref_tids:       #[int]TypeId{@allocator: allocator}
		arena:          mem.make_arena(cap: 65536, grow: true, allocator: allocator)
		base_allocator: allocator
		@allocator:     allocator
	}
	ts.allocator = ts.arena.allocator()

	// id 0 is the reserved "nothing"/unknown slot
	ts.recs << TypeRec{kind: .primitive, data: TypeData{prim: PrimData{prim: .unknown}}}
	ts.recs << TypeRec{kind: .nil_type} // id 1
	ts.recs << TypeRec{kind: .void_type} // id 2
	ts.recs << TypeRec{kind: .string_type} // id 3
	ts.recs << TypeRec{kind: .rune_type} // id 4
	return ts
}

// intern returns the pooled copy of built ident `s` and takes ownership of it:
// `s` must be allocated via `base_allocator`, a pooled duplicate is freed.
// Interned idents live until `Types.free`, so callers never free them.
pub fn (ts &Types) intern(s string) string {
	pos := ts.intern_pos[s]
	if pos > 0 {
		t := ts.interned[pos - 1]
		if s.str != t.str {
			ts.base_allocator.free(s.str)
		}
		return t
	}
	ts.interned << s
	ts.intern_pos[s] = ts.interned.len
	return s
}

pub fn (ts &Types) intern_copy(s string) string {
	if s.len == 0 {
		return s
	}
	pos := ts.intern_pos[s]
	if pos > 0 {
		return ts.interned[pos - 1]
	}
	return ts.intern(s.clone(ts.base_allocator))
}

fn (ts &Types) own_rec_strings(rec TypeRec) TypeRec {
	out := rec
	if rec.kind == .tref || rec.kind == .deferred || rec.kind == .poly_param {
		out.data.type_name.ident = ts.intern_copy(rec.data.type_name.ident)
		out.data.type_name.scope_id = ts.intern_copy(rec.data.type_name.scope_id)
	} else if rec.kind == .struct_type || rec.kind == .union_type {
		out.data.st.ident = ts.intern_copy(rec.data.st.ident)
		out.data.st.scope_id = ts.intern_copy(rec.data.st.scope_id)
		for i := 0; i < out.data.st.fields.len; i++ {
			out.data.st.fields[i].ident = ts.intern_copy(out.data.st.fields[i].ident)
		}
	} else if rec.kind == .enum_type {
		out.data.en.ident = ts.intern_copy(rec.data.en.ident)
		out.data.en.scope_id = ts.intern_copy(rec.data.en.scope_id)
		for i := 0; i < out.data.en.enum_fields.len; i++ {
			out.data.en.enum_fields[i].ident = ts.intern_copy(out.data.en.enum_fields[i].ident)
		}
	} else if rec.kind == .alias_type {
		out.data.al.ident = ts.intern_copy(rec.data.al.ident)
		out.data.al.scope_id = ts.intern_copy(rec.data.al.scope_id)
	} else if rec.kind == .fn_type {
		for i := 0; i < out.data.fnt.params.len; i++ {
			out.data.fnt.params[i].ident = ts.intern_copy(out.data.fnt.params[i].ident)
		}
		out.data.fnt.foreign.symbol = ts.intern_copy(rec.data.fnt.foreign.symbol)
		out.data.fnt.foreign.lib = ts.intern_copy(rec.data.fnt.foreign.lib)
	} else if rec.kind == .ffi_lib {
		out.data.ffi.ident = ts.intern_copy(rec.data.ffi.ident)
	} else if rec.kind == .err {
		out.data.err.ident = ts.intern_copy(rec.data.err.ident)
	}
	return out
}

// free frees the registry, the arrays of the records with the arena.
pub fn (ts &Types) free() {
	ts.recs.free()
	ts.ref_tids.free()
	for _, t in ts.interned {
		ts.base_allocator.free(t.str)
	}
	ts.interned.free()
	ts.intern_pos.free()
	ts.arena.free()
	al := ts.base_allocator
	al.free(ts)
}

// tid_unknown returns the reserved unknown TypeId.
@[inline]
pub fn (ts &Types) tid_unknown() TypeId {
	return 0
}

// tid_nil returns the singleton `nil` TypeId.
@[inline]
pub fn (ts &Types) tid_nil() TypeId {
	return 1
}

// tid_void returns the singleton void TypeId.
@[inline]
pub fn (ts &Types) tid_void() TypeId {
	return 2
}

// tid_string returns the singleton `string` TypeId.
@[inline]
pub fn (ts &Types) tid_string() TypeId {
	return 3
}

// tid_rune returns the singleton `rune` TypeId.
@[inline]
pub fn (ts &Types) tid_rune() TypeId {
	return 4
}

// add appends `rec` and returns its TypeId. The arrays of `rec` are allocated via `allocator`, its strings are pooled.
@[inline]
pub fn (ts &Types) add(rec TypeRec) TypeId {
	ts.recs << ts.own_rec_strings(rec)
	return ts.recs.len - 1
}

// set replaces the record at `id` (two-phase interning of self-referential structs). The arrays of `rec` are allocated
// via `allocator`, its strings are pooled.
pub fn (ts &Types) set(id TypeId, rec TypeRec) {
	if id < 0 || id >= ts.recs.len {
		panic('Types.set: TypeId out of range')
	}
	ts.recs[id] = ts.own_rec_strings(rec)
	ts.ref_tids.clear()
}

// get returns the record for `id`.
@[inline]
pub fn (ts &Types) get(id TypeId) TypeRec {
	if id < 0 || id >= ts.recs.len {
		panic('Types.get: TypeId out of range id=${id} len=${ts.recs.len}')
	}
	return *(&TypeRec(ts.recs.data + isize(id) * isize(ts.recs.elem_size)))
}

// rec_ref returns the record of `id` without copying it, valid until a type is added.
@[inline]
pub fn (ts &Types) rec_ref(id TypeId) &TypeRec {
	if id < 0 || id >= ts.recs.len {
		panic('Types.rec_ref: TypeId out of range id=${id} len=${ts.recs.len}')
	}
	return &TypeRec(ts.recs.data + isize(id) * isize(ts.recs.elem_size))
}

// kind_of returns the kind of type `id` without copying its record.
@[inline]
pub fn (ts &Types) kind_of(id TypeId) TypeKind {
	return ts.rec_ref(id).kind
}

// add_primitive registers a primitive type and returns its TypeId.
pub fn (ts &Types) add_primitive(p Prim) TypeId {
	slot := int(p) * 4
	if ts.prim_tids[slot] != 0 {
		return ts.prim_tids[slot]
	}
	id := ts.add(TypeRec{kind: .primitive, data: TypeData{prim: PrimData{prim: p}}})
	ts.prim_tids[slot] = id
	return id
}

// add_tref registers a reference to a named type and returns its TypeId.
pub fn (ts &Types) add_tref(scope_id string, ident string, refs int) TypeId {
	return ts.add(TypeRec{
		kind: .tref
		refs: refs
		data: TypeData{type_name: TypeNameData{scope_id: scope_id, ident: ident}}
	})
}

// add_deferred registers a not-yet-resolvable named type and returns its TypeId.
pub fn (ts &Types) add_deferred(scope_id string, ident string, refs int) TypeId {
	return ts.add(TypeRec{
		kind: .deferred
		refs: refs
		data: TypeData{type_name: TypeNameData{scope_id: scope_id, ident: ident}}
	})
}

// add_poly_param registers a `$T` polymorphic type parameter and returns its TypeId.
pub fn (ts &Types) add_poly_param(ident string) TypeId {
	return ts.add(TypeRec{
		kind: .poly_param
		data: TypeData{type_name: TypeNameData{ident: ident}}
	})
}

// add_array registers a `[]T` type and returns its TypeId.
pub fn (ts &Types) add_array(value_type TypeId) TypeId {
	return ts.add(TypeRec{kind: .array, data: TypeData{wrap: WrapData{value_type: value_type}}})
}

// add_fixed_array registers a `[N]T` type and returns its TypeId.
pub fn (ts &Types) add_fixed_array(value_type TypeId, len int, len_expr u32) TypeId {
	return ts.add(TypeRec{
		kind: .fixed_array
		data: TypeData{
			fa: FixedArrayData{
				value_type: value_type
				len:        len
				len_expr:   len_expr
			}
		}
	})
}

// add_map registers a `#[K]V` type and returns its TypeId.
pub fn (ts &Types) add_map(key_type TypeId, value_type TypeId) TypeId {
	return ts.add(TypeRec{
		kind: .map_type
		data: TypeData{mp: MapData{key_type: key_type, value_type: value_type}}
	})
}

// add_fn registers a `fn (params) rt` type and returns its TypeId. `return_type` is
// `c_tid_nothing` for a void fn.
pub fn (ts &Types) add_fn(params []ParamRec, return_type TypeId, refs int) TypeId {
	return ts.add(TypeRec{
		kind: .fn_type
		refs: refs
		data: TypeData{fnt: FnData{params: params, return_type: return_type}}
	})
}

// add_fn_like registers `fn (params) rt` like fn type `like` (its `foreign`, `is_noreturn`) and returns its TypeId.
// NOTE: port: the host's `FnType{...t, params: .., return_type: ..}`
pub fn (ts &Types) add_fn_like(like TypeId, params []ParamRec, return_type TypeId, refs int) TypeId {
	return ts.add(TypeRec{
		kind: .fn_type
		refs: refs
		data: TypeData{
			fnt: FnData{
				params:      params
				return_type: return_type
				foreign:     ts.get(like).data.fnt.foreign
				is_noreturn: ts.get(like).data.fnt.is_noreturn
			}
		}
	})
}

// add_err registers an error type carrying `msg` and returns its TypeId.
pub fn (ts &Types) add_err(msg string) TypeId {
	return ts.add(TypeRec{kind: .err, data: TypeData{err: ErrData{ident: msg}}})
}

// refs returns the `&` (reference) depth of `id`.
@[inline]
pub fn (ts &Types) refs(id TypeId) int {
	return ts.rec_ref(id).refs
}

// is_builtin_string returns `true` if `id` is the declaration of the builtin `string`.
pub fn (ts &Types) is_builtin_string(id TypeId) bool {
	if id < 0 || id >= ts.recs.len {
		return false
	}
	r := ts.recs[id]
	return r.kind == .struct_type && r.data.st.ident == w.c_builtin_string_ident
}

// is_ref returns `true` when `id` is a reference type (`&T`, `&&T`, ...).
@[inline]
pub fn (ts &Types) is_ref(id TypeId) bool {
	return ts.refs(id) > 0
}

@[params]
pub struct ValueTypeConfig {
	containers bool = true // `false` = exclude (fixed-size) arrays and maps
}

// is_value_type returns `true` if `id` is a value.
pub fn (ts &Types) is_value_type(id TypeId, config ValueTypeConfig) bool {
	if ts.refs(id) > 0 {
		return false
	}
	kind := ts.kind_of(id)
	if kind == .array || kind == .fixed_array || kind == .map_type {
		return config.containers
	}
	return kind == .primitive || kind == .string_type || kind == .rune_type || kind == .struct_type || kind == .union_type || kind == .enum_type
}

// with_refs returns a TypeId like `id` but with reference depth `n`.
pub fn (ts &Types) with_refs(id TypeId, n int) TypeId {
	if ts.rec_ref(id).refs == n {
		return id
	}
	rec := ts.get(id)
	patched := TypeRec{
		kind: rec.kind
		refs: n
		data: rec.data
	}
	if n >= 0 && n < 4 {
		if rec.kind == .primitive {
			slot := int(rec.data.prim.prim) * 4 + n
			if ts.prim_tids[slot] != 0 {
				return ts.prim_tids[slot]
			}
			pid := ts.add(patched)
			ts.prim_tids[slot] = pid
			return pid
		}
		if rec.kind == .void_type || rec.kind == .nil_type || rec.kind == .string_type || rec.kind == .rune_type {
			slot := int(rec.kind) * 4 + n
			if ts.small_tids[slot] != 0 {
				return ts.small_tids[slot]
			}
			sid := ts.add(patched)
			ts.small_tids[slot] = sid
			return sid
		}
		key := id * 4 + n
		known := ts.ref_tids[key] // `0` if absent, type ids start at `1`
		if known > 0 {
			return known
		}
		rid := ts.add(patched)
		ts.ref_tids[key] = rid
		return rid
	}
	return ts.add(patched)
}

// unref returns `id` with reference depth decremented by one (saturating at `0`).
pub fn (ts &Types) unref(id TypeId) TypeId {
	r := ts.refs(id)
	if r == 0 {
		return id
	}
	return ts.with_refs(id, r - 1)
}

// ref_up returns `id` with reference depth incremented by one (one more `&`).
@[inline]
pub fn (ts &Types) ref_up(id TypeId) TypeId {
	return ts.with_refs(id, ts.refs(id) + 1)
}

// c_max_refs is the max amount of `&&&&`... W allows
pub c_max_refs :: 255

// ref_to returns `id` with one `&` added, or `none` if it exceeds `c_max_refs`.
pub fn (ts &Types) ref_to(id TypeId) ?TypeId {
	if ts.refs(id) >= c_max_refs {
		return none
	}
	return ts.with_refs(id, ts.refs(id) + 1)
}

// is_unresolved returns `true` if `id` is an unresolved type.
@[inline]
pub fn (ts &Types) is_unresolved(id TypeId) bool {
	kind := ts.rec_ref(id).kind
	return kind == .err || kind == .tref || kind == .deferred
}

// is_unknown returns `true` if `id` is the unknown primitive.
@[inline]
pub fn (ts &Types) is_unknown(id TypeId) bool {
	rec := ts.get(id)
	return rec.kind == .primitive && rec.data.prim.prim == .unknown
}

// is_untyped returns `true` if `id` is an untyped literal primitive.
@[inline]
pub fn (ts &Types) is_untyped(id TypeId) bool {
	rec := ts.rec_ref(id)
	return rec.kind == .primitive && prim_is_untyped(rec.data.prim.prim)
}

// default_type returns the typed form of a maybe-untyped `id`
// (`untyped int` becomes `int`, `untyped float` becomes `f64`, ...).
pub fn (ts &Types) default_type(id TypeId) TypeId {
	rec := ts.get(id)
	// `[]untyped int` -> `[]int`
	// `#[int][]untyped int` -> `#[int][]int`
	// etc.
	if rec.kind == .array {
		return ts.with_refs(ts.add_array(ts.default_type(rec.data.wrap.value_type)), rec.refs)
	}
	if rec.kind == .fixed_array {
		value_type := ts.default_type(rec.data.fa.value_type)
		return ts.with_refs(ts.add_fixed_array(value_type, rec.data.fa.len, rec.data.fa.len_expr), rec.refs)
	}
	if rec.kind == .map_type {
		key_type := ts.default_type(rec.data.mp.key_type)
		value_type := ts.default_type(rec.data.mp.value_type)
		return ts.with_refs(ts.add_map(key_type, value_type), rec.refs)
	}
	if rec.kind != .primitive {
		return id
	}
	// NOTE: the `&` depth carries over - the host's `Primitive` variant is by value and its
	// callers never hold a `&untyped int`, the port's `infer` does (`p := &b` of an untyped
	// `b`, `tests/common/addr_of_local_primitive.w`)
	if rec.data.prim.prim == .untyped_int {
		return ts.with_refs(ts.add_primitive(.int), rec.refs)
	}
	if rec.data.prim.prim == .untyped_float {
		return ts.with_refs(ts.add_primitive(.f64), rec.refs)
	}
	if rec.data.prim.prim == .untyped_bool {
		return ts.with_refs(ts.add_primitive(.bool), rec.refs)
	}
	if rec.data.prim.prim == .untyped_rune {
		return ts.with_refs(ts.tid_rune(), rec.refs)
	}
	return id
}

// unwrap_alias returns the (recursively resolved) target of an alias, or `id`.
pub fn (ts &Types) unwrap_alias(id TypeId) TypeId {
	rec := ts.rec_ref(id)
	if rec.kind == .alias_type {
		// `ts.add` of the recursion can move `rec`
		alias_refs := rec.refs
		inner := ts.unwrap_alias(rec.data.al.value_type)
		if alias_refs > 0 {
			// `&Alias` is a reference to the alias target
			return ts.with_refs(inner, ts.get(inner).refs + alias_refs)
		}
		return inner
	}
	return id
}

// unwrap_option_result returns the inner value type of an option/result, or `id`.
pub fn (ts &Types) unwrap_option_result(id TypeId) TypeId {
	rec := ts.get(id)
	if rec.kind == .option || rec.kind == .result {
		return rec.data.wrap.value_type
	}
	return id
}

@[params]
pub struct HasDeferredConfig {
	fixed_array_only bool // `true` = only report unresolved `FixedArray` sizes (ignores `Deferred`)
	deferred_only    bool // `true` = only report `Deferred`
	ignore_poly_args bool // `true` = ignore a `Deferred` with `.<...>` type arguments
}

// has_deferred returns `true` if `t` has a `Deferred` anywhere
pub fn (ts &Types) has_deferred(id TypeId, config HasDeferredConfig) bool {
	rec := ts.rec_ref(id)
	match rec.kind {
		.deferred {
			return !config.fixed_array_only && !(config.ignore_poly_args && rec.data.type_name.poly_args.len > 0)
		}
		.poly_param {
			return !config.fixed_array_only && !config.deferred_only
		}
		.array {
			return ts.has_deferred(rec.data.wrap.value_type, config)
		}
		.fixed_array {
			return (rec.data.fa.len < 0 && !config.deferred_only) || ts.has_deferred(rec.data.fa.value_type, config)
		}
		.map_type {
			return ts.has_deferred(rec.data.mp.key_type, config) || ts.has_deferred(rec.data.mp.value_type, config)
		}
		.alias_type {
			return ts.has_deferred(rec.data.al.value_type, config)
		}
		.struct_type, .union_type {
			// a declared struct or union has its fields resolved and may refer to itself
			return false
		}
		.fn_type {
			if rec.data.fnt.return_type != c_tid_nothing && ts.has_deferred(rec.data.fnt.return_type, config) {
				return true
			}
			for _, p in rec.data.fnt.params {
				if ts.has_deferred(p.tid, config) {
					return true
				}
			}
			return false
		}
		.option, .result {
			return ts.has_deferred(rec.data.wrap.value_type, config)
		}
		else {
			return false
		}
	}
}

// first_deferred returns the first `Deferred` in `id`'s tree, or `none` (host `Type.first_deferred`).
// NOTE: walks what `has_deferred` walks, keep the two in sync.
pub fn (ts &Types) first_deferred(id TypeId, config HasDeferredConfig) ?TypeId {
	if id <= 0 {
		return none
	}
	rec := ts.get(id)
	if rec.kind == .deferred {
		if config.fixed_array_only || (config.ignore_poly_args && rec.data.type_name.poly_args.len > 0) {
			return none
		}
		return id
	}
	if rec.kind == .array || rec.kind == .option || rec.kind == .result {
		return ts.first_deferred(rec.data.wrap.value_type, config)
	}
	if rec.kind == .fixed_array {
		return ts.first_deferred(rec.data.fa.value_type, config)
	}
	if rec.kind == .map_type {
		if d := ts.first_deferred(rec.data.mp.key_type, config) {
			return d
		}
		return ts.first_deferred(rec.data.mp.value_type, config)
	}
	if rec.kind == .alias_type {
		return ts.first_deferred(rec.data.al.value_type, config)
	}
	if rec.kind == .struct_type || rec.kind == .union_type {
		// a declared struct or union has its fields resolved and may refer to itself
		return none
	}
	if rec.kind == .fn_type {
		for _, p in rec.data.fnt.params {
			if d := ts.first_deferred(p.tid, config) {
				return d
			}
		}
		ret := ts.get(rec.data.fnt.return_type)
		if rec.data.fnt.return_type != c_tid_nothing && (ret.kind != .void_type || ret.refs > 0) {
			return ts.first_deferred(rec.data.fnt.return_type, config)
		}
		return none
	}
	return none
}

// first_named_ref returns the first tref/deferred TypeId in `id`'s tree, or `none`.
// References carrying `.<...>` arguments are skipped (the host's `first_deferred` with
// `ignore_poly_args`). NOTE: walks what `has_deferred` walks, keep the two in sync.
// native_scalar_prim returns the primitive kind of `id` when it is a scalar primitive stored
// in native (C-ABI) layout, `none` otherwise (the host's `Type.native_scalar_wtype`).
pub fn (ts &Types) native_scalar_prim(id TypeId) ?Prim {
	if ts.is_ref(id) {
		// NOTE: a reference is pointer sized, not the size of what it points at. The port
		// checks it up front: `default_type` answers for the primitive without its `&`
		return none
	}
	base := ts.default_type(ts.unwrap_alias(id))
	rec := ts.get(base)
	if rec.refs > 0 || rec.kind != .primitive {
		return none
	}
	if !prim_is_native_scalar(rec.data.prim.prim) {
		return none
	}
	return rec.data.prim.prim
}

// scalar_prim returns the primitive kind of `id` when it is a scalar primitive, `none`
// otherwise (the host's `Type.scalar_wtype`, any scalar primitive and not only the C-ABI
// layout ones).
pub fn (ts &Types) scalar_prim(id TypeId) ?Prim {
	base := ts.unwrap_alias(id)
	if ts.is_ref(base) {
		return none
	}
	rec := ts.get(base)
	if rec.kind != .primitive {
		return none
	}
	return rec.data.prim.prim
}

pub fn (ts &Types) first_named_ref(id TypeId) ?TypeId {
	rec := ts.get(id)
	if rec.kind == .tref || rec.kind == .deferred {
		if rec.data.type_name.poly_args.len > 0 {
			return none
		}
		return id
	}
	if rec.kind == .array || rec.kind == .option || rec.kind == .result {
		return ts.first_named_ref(rec.data.wrap.value_type)
	}
	if rec.kind == .fixed_array {
		return ts.first_named_ref(rec.data.fa.value_type)
	}
	if rec.kind == .map_type {
		if f := ts.first_named_ref(rec.data.mp.key_type) {
			return f
		}
		return ts.first_named_ref(rec.data.mp.value_type)
	}
	if rec.kind == .alias_type {
		return ts.first_named_ref(rec.data.al.value_type)
	}
	if rec.kind == .struct_type || rec.kind == .union_type {
		for _, f in rec.data.st.fields {
			if fr := ts.first_named_ref(f.tid) {
				return fr
			}
		}
		return none
	}
	if rec.kind == .fn_type {
		if rec.data.fnt.return_type != c_tid_nothing {
			if fr := ts.first_named_ref(rec.data.fnt.return_type) {
				return fr
			}
		}
		for _, p in rec.data.fnt.params {
			if fr := ts.first_named_ref(p.tid) {
				return fr
			}
		}
		return none
	}
	return none
}

// has_field returns `true` if struct/union/enum `id` has a field named `ident`.
pub fn (ts &Types) has_field(id TypeId, ident string) bool {
	rec := ts.get(id)
	if rec.kind == .struct_type || rec.kind == .union_type {
		for _, f in rec.data.st.fields {
			if f.ident == ident {
				return true
			}
		}
		return false
	}
	if rec.kind == .enum_type {
		for _, f in rec.data.en.enum_fields {
			if f.ident == ident {
				return true
			}
		}
	}
	return false
}

// field_type returns the TypeId of struct/union field `ident`, or an err type.
pub fn (ts &Types) field_type(id TypeId, ident string) TypeId {
	rec := ts.get(id)
	for _, f in rec.data.st.fields {
		if f.ident == ident {
			return f.tid
		}
	}
	return ts.add_err('field ${rec.data.st.ident}.${ident} could not be found')
}

// enum_field_value returns the value of enum field `ident` (see `has_field` first).
pub fn (ts &Types) enum_field_value(id TypeId, ident string) i64 {
	rec := ts.get(id)
	for _, f in rec.data.en.enum_fields {
		if f.ident == ident {
			return f.value
		}
	}
	panic('Types.enum_field_value: no field')
}

// accepts_untyped returns `true` if `expected` can hold an untyped operand of kind `up`.
pub fn (ts &Types) accepts_untyped(expected TypeId, up Prim) bool {
	rec := ts.get(ts.unwrap_alias(expected))
	if rec.kind == .primitive {
		ep := rec.data.prim.prim
		if up == .untyped_int {
			return prim_is_integer(ep) || prim_is_float(ep)
		}
		if up == .untyped_float {
			return prim_is_float(ep)
		}
		if up == .untyped_bool {
			return ep == .bool
		}
		if up == .untyped_rune {
			return prim_is_integer(ep)
		}
		return false
	}
	if up == .untyped_rune {
		return rec.kind == .rune_type
	}
	return false
}

// can_be_assigned_to returns `true` if type `actual` can be assigned to `expected`.
pub fn (ts &Types) can_be_assigned_to(actual TypeId, expected TypeId) bool {
	// the builtin `alias rune = u32` is the `rune` type, `rune(<expr>)` casts to the alias
	if ts.is_rune_type(actual) && ts.is_rune_type(expected) {
		return ts.get(actual).refs == ts.get(expected).refs
	}
	exp := ts.unwrap_alias(expected)
	act := ts.unwrap_alias(actual)
	act_rec := ts.get(act)
	if act_rec.kind == .primitive && prim_is_untyped(act_rec.data.prim.prim) {
		return ts.accepts_untyped(exp, act_rec.data.prim.prim)
	}
	exp_rec := ts.get(exp)
	// `nil` is assignable to any reference-typed slot and any function type
	if act_rec.kind == .nil_type && (exp_rec.kind == .fn_type || exp_rec.refs > 0) {
		return true
	}
	if exp_rec.kind == .fn_type && act_rec.kind == .fn_type {
		return ts.fn_types_compatible(exp, act)
	}
	ei := ts.ident(exp)
	ai := ts.ident(act)
	return ei == ai
}

// is_rune_type returns `true` for the `rune` type and the builtin `rune` alias.
@[inline]
fn (ts &Types) is_rune_type(id TypeId) bool {
	rec := ts.get(id)
	return rec.kind == .rune_type || (rec.kind == .alias_type && rec.data.al.ident == w.c_builtin_rune_ident)
}

// fn_types_compatible compares two fn_type signatures.
pub fn (ts &Types) fn_types_compatible(aid TypeId, bid TypeId) bool {
	ar := ts.get(aid)
	br := ts.get(bid)
	if ar.data.fnt.params.len != br.data.fnt.params.len {
		return false
	}
	for i, ap in ar.data.fnt.params {
		if !ts.can_be_assigned_to(ap.tid, br.data.fnt.params[i].tid) {
			return false
		}
	}
	if ar.data.fnt.return_type == c_tid_nothing && br.data.fnt.return_type == c_tid_nothing {
		return true
	}
	if ar.data.fnt.return_type != c_tid_nothing && br.data.fnt.return_type != c_tid_nothing {
		return ts.can_be_assigned_to(ar.data.fnt.return_type, br.data.fnt.return_type)
	}
	return false
}

// ident returns the W source identifier of `id` including `&` prefixes.
pub fn (ts &Types) ident(id TypeId) string {
	rec := ts.get(id)
	bare := ts.bare_ident(id)
	if rec.refs == 0 {
		return bare
	}
	bld := strings.new_builder(int(bare.len) + rec.refs, ts.base_allocator)
	for _ in 0..rec.refs {
		bld.write_byte(u8(38)) // `&`
	}
	bld.write_string(bare)
	out := bld.clone(ts.base_allocator)
	bld.free()
	return ts.intern(out)
}

// bare_ident returns the W source identifier of `id` without `&` prefixes.
pub fn (ts &Types) bare_ident(id TypeId) string {
	rec := ts.get(id)
	if rec.kind == .primitive {
		return prim_name(rec.data.prim.prim)
	}
	if rec.kind == .string_type {
		return 'string'
	}
	if rec.kind == .rune_type {
		return 'rune'
	}
	if rec.kind == .nil_type {
		return 'nil'
	}
	if rec.kind == .void_type {
		return 'void'
	}
	if rec.kind == .array {
		return ts.intern('[]${ts.ident(rec.data.wrap.value_type)}'@(ts.base_allocator))
	}
	if rec.kind == .fixed_array {
		return ts.intern('[${rec.data.fa.len}]${ts.ident(rec.data.fa.value_type)}'@(ts.base_allocator))
	}
	if rec.kind == .map_type {
		return ts.intern('#[${ts.ident(rec.data.mp.key_type)}]${ts.ident(rec.data.mp.value_type)}'@(ts.base_allocator))
	}
	if rec.kind == .option {
		if ts.kind_of(rec.data.wrap.value_type) == .void_type && ts.refs(rec.data.wrap.value_type) == 0 {
			return '?'
		}
		return ts.intern('?${ts.ident(rec.data.wrap.value_type)}'@(ts.base_allocator))
	}
	if rec.kind == .result {
		if ts.kind_of(rec.data.wrap.value_type) == .void_type && ts.refs(rec.data.wrap.value_type) == 0 {
			return '!'
		}
		return ts.intern('!${ts.ident(rec.data.wrap.value_type)}'@(ts.base_allocator))
	}
	if rec.kind == .fn_type {
		return ts.fn_type_ident(id)
	}
	if rec.kind == .ffi_lib {
		return ts.intern('ffi_lib(${rec.data.ffi.ident})'@(ts.base_allocator))
	}
	// The named kinds each carry their name in their own data variant.
	if rec.kind == .tref || rec.kind == .deferred {
		return rec.data.type_name.ident
	}
	if rec.kind == .poly_param {
		return ts.intern('$${rec.data.type_name.ident}'@(ts.base_allocator))
	}
	if rec.kind == .poly_value {
		return ts.intern('${rec.data.poly.value}'@(ts.base_allocator))
	}
	if rec.kind == .struct_type || rec.kind == .union_type {
		return rec.data.st.ident
	}
	if rec.kind == .enum_type {
		return rec.data.en.ident
	}
	if rec.kind == .alias_type {
		return rec.data.al.ident
	}
	// err carries its message in `ident`
	return rec.data.err.ident
}

// fn_type_ident builds `fn (a int, b string) rt` for a fn_type record.
pub fn (ts &Types) fn_type_ident(id TypeId) string {
	rec := ts.get(id)
	bld := strings.new_builder(32, ts.base_allocator)
	bld.write_string('fn (')
	for i, p in rec.data.fnt.params {
		if p.ident != '' {
			bld.write_string(p.ident)
			bld.write_string(' ')
		}
		bld.write_string(ts.ident(p.tid))
		if i < rec.data.fnt.params.len - 1 {
			bld.write_string(', ')
		}
	}
	bld.write_string(')')
	if rec.data.fnt.return_type != c_tid_nothing && !ts.is_void(rec.data.fnt.return_type) {
		bld.write_string(' ')
		bld.write_string(ts.ident(rec.data.fnt.return_type))
	}
	out := bld.clone(ts.base_allocator)
	bld.free()
	return ts.intern(out)
}

fn (ts &Types) fqi_of(scope_id string, ident string) string {
	if scope_id == '' || ident == '' {
		panic('(${@code.file}:${@code.line}) scoped type has no identity: scope_id "${scope_id}", ident "${ident}"')
	}
	return ts.intern('${scope_id}.${ident}'@(ts.base_allocator))
}

// fqi returns the full scope ident of `id` (`<declaring scope>.<ident>`), otherwise `none`.
// NOTE: `TRef`/`Deferred` is *not* resolved.
pub fn (ts &Types) fqi(id TypeId) ?string {
	rec := ts.get(id)
	match rec.kind {
		.struct_type, .union_type {
			return ts.fqi_of(rec.data.st.scope_id, rec.data.st.ident)
		}
		.enum_type {
			return ts.fqi_of(rec.data.en.scope_id, rec.data.en.ident)
		}
		.array {
			inner := ts.fqi(rec.data.wrap.value_type)!
			return ts.intern('[]${inner}'@(ts.base_allocator))
		}
		.fixed_array {
			inner := ts.fqi(rec.data.fa.value_type)!
			return ts.intern('[${rec.data.fa.len}]${inner}'@(ts.base_allocator))
		}
		.option {
			inner := ts.fqi(rec.data.wrap.value_type)!
			return ts.intern('?${inner}'@(ts.base_allocator))
		}
		.result {
			inner := ts.fqi(rec.data.wrap.value_type)!
			return ts.intern('!${inner}'@(ts.base_allocator))
		}
		.map_type {
			key_fqi := ts.fqi(rec.data.mp.key_type) or { '' }
			value_fqi := ts.fqi(rec.data.mp.value_type) or { '' }
			if key_fqi == '' && value_fqi == '' {
				return none
			}
			key := if key_fqi != '' { key_fqi } else { ts.ident(rec.data.mp.key_type) }
			value := if value_fqi != '' { value_fqi } else { ts.ident(rec.data.mp.value_type) }
			return ts.intern('#[${key}]${value}'@(ts.base_allocator))
		}
		else {
			return none
		}
	}
}

$load './types_promotion.w'

// is_void returns `true` if `id` is `void` (not a `&void`).
@[inline]
pub fn (ts &Types) is_void(id TypeId) bool {
	rec := ts.rec_ref(id)
	return rec.kind == .void_type && rec.refs == 0
}

// is_voidptr returns `true` if `id` is a void pointer (`&void`, `&&void`, ...).
@[inline]
pub fn (ts &Types) is_voidptr(id TypeId) bool {
	rec := ts.get(id)
	return rec.kind == .void_type && rec.refs > 0
}

// is_c_byte returns `true` if `id` is `u8` or `char` C byte types.
@[inline]
pub fn (ts &Types) is_c_byte(id TypeId) bool {
	rec := ts.get(id)
	return rec.kind == .primitive && (rec.data.prim.prim == .u8 || rec.data.prim.prim == .char)
}

// is_nil returns `true` if `id` is `nil`.
@[inline]
pub fn (ts &Types) is_nil(id TypeId) bool {
	return ts.kind_of(id) == .nil_type
}

// method_receiver_ident returns the ident the methods of `id` are declared under: a `&` primitive
// or void receiver keeps its `&` depth (`&u8`).
pub fn (ts &Types) method_receiver_ident(id TypeId) string {
	rec := ts.get(id)
	if rec.refs > 0 && (rec.kind == .primitive || rec.kind == .void_type) {
		return ts.ident(id)
	}
	return ts.bare_ident(id)
}
