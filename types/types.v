// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module types

import w
// import w.ast

pub const c_type_nil = Type(Nil{})
pub const c_type_void = Type(Void{})
pub const c_type_unknown = Type(Primitive{
	type: .unknown
})
pub const c_type_string = Type(String{})
pub const c_type_rune = Type(Rune{})

pub type Type = Err
	| TRef
	| Deferred
	| Nil
	| Void
	| Primitive
	| Array
	| FixedArray
	| FnType
	| Map
	| String
	| Rune
	| Struct
	| Union
	| Enum
	| Alias
	| FFILib
	| OptionType
	| ResultType
	| PolyParam
	| PolyValue

pub const c_max_refs = u8(255) // should match `refs` field type (u8) in all `Type` variants

// ref_to returns `t` with one `&` added, or `none` if it exceeds `c_max_refs`.
pub fn (t Type) ref_to() ?Type {
	refs := t.refs()
	if refs >= c_max_refs {
		return none
	}
	return t.with_refs(refs + 1)
}

// is_builtin_string returns `true` if `t` is the declaration of the builtin `string`.
pub fn (t Type) is_builtin_string() bool {
	if t is Struct {
		return t.ident == w.c_builtin_string_ident
	}
	return false
}

// refs returns the `&` (reference) depth of `t` - `T` is `0`, `&T` is `1`, `&&T` is `2`, etc.
pub fn (t Type) refs() u8 {
	return match t {
		Err, TRef, Deferred, Nil, Void, Primitive, Array, FixedArray, FnType, Map, String, Rune,
		Struct, Union, Enum, Alias, FFILib, OptionType, ResultType, PolyParam, PolyValue {
			t.refs
		}
	}
}

// is_ref returns `true` when `t` is a reference type (`&T`, `&&T`, ...).
pub fn (t Type) is_ref() bool {
	return t.refs() > 0
}

@[params]
pub struct ValueTypeConfig {
pub:
	containers bool = true // `false` = excludes (fixed-size) arrays and maps
}

// is_value_type returns `true` if `t` is a value.
pub fn (t Type) is_value_type(config ValueTypeConfig) bool {
	return match t {
		Primitive, String, Rune, Struct, Union, Enum {
			true
		}
		Array, FixedArray, Map {
			config.containers
		}
		else {
			false
		}
	}
}

// with_refs returns a copy of `t` with its reference depth set to `n`.
pub fn (t Type) with_refs(n u8) Type {
	if t.refs() == n {
		return t
	}
	return match t {
		Err {
			Type(Err{
				...t
				refs: n
			})
		}
		TRef {
			Type(TRef{
				...t
				refs: n
			})
		}
		Deferred {
			Type(Deferred{
				...t
				refs: n
			})
		}
		Nil {
			Type(Nil{
				refs: n
			})
		}
		Void {
			Type(Void{
				refs: n
			})
		}
		Primitive {
			Type(Primitive{
				...t
				refs: n
			})
		}
		Array {
			Type(Array{
				...t
				refs: n
			})
		}
		FixedArray {
			Type(FixedArray{
				...t
				refs: n
			})
		}
		FnType {
			Type(FnType{
				...t
				refs: n
			})
		}
		Map {
			Type(Map{
				...t
				refs: n
			})
		}
		String {
			Type(String{
				refs: n
			})
		}
		Rune {
			Type(Rune{
				refs: n
			})
		}
		Struct {
			Type(Struct{
				...t
				refs: n
			})
		}
		Union {
			Type(Union{
				...t
				refs: n
			})
		}
		Enum {
			Type(Enum{
				...t
				refs: n
			})
		}
		Alias {
			Type(Alias{
				...t
				refs: n
			})
		}
		FFILib {
			Type(FFILib{
				...t
				refs: n
			})
		}
		OptionType {
			Type(OptionType{
				...t
				refs: n
			})
		}
		ResultType {
			Type(ResultType{
				...t
				refs: n
			})
		}
		PolyParam {
			Type(PolyParam{
				...t
				refs: n
			})
		}
		PolyValue {
			Type(PolyValue{
				...t
				refs: n
			})
		}
	}
}

// unref returns `t` with its reference depth decremented by one (saturating at `0`).
// Equivalent to "dereference one level" at the type level.
pub fn (t Type) unref() Type {
	r := t.refs()
	if r == 0 {
		return t
	}
	return t.with_refs(r - 1)
}

// ref returns `t` with its reference depth incremented by one - equivalent to applying one `&`.
pub fn (t Type) ref() Type {
	return t.with_refs(t.refs() + 1)
}

@[params]
pub struct IdentOptions {
pub:
	ptr bool = true
}

pub fn (t Type) ident(ido IdentOptions) string {
	bare := match t {
		Primitive, Nil, Void, Array, FixedArray, FnType, Map, String, Rune, Struct, Union, Enum,
		Alias, Err, TRef, Deferred, FFILib, OptionType, ResultType, PolyParam, PolyValue {
			t.ident()
		}
	}
	if !ido.ptr {
		return bare
	}
	r := t.refs()
	if r == 0 {
		return bare
	}
	mut out := ''
	for _ in 0 .. r {
		out += '&'
	}
	return '${out}${bare}'
}

// fqi_of returns `<scope_id>.<ident>` or panics if either part is missing.
fn fqi_of(scope_id string, ident string) string {
	if scope_id == '' || ident == '' {
		panic('(${@FILE_LINE}) scoped type has no identity: scope_id "${scope_id}", ident "${ident}"')
	}
	return '${scope_id}.${ident}'
}

// fqi returns the full scope ident of `t` (`<declaring scope>.<ident>`), otherwise `none`.
// NOTE: `TRef`/`Deferred` is *not* resolved.
pub fn (t Type) fqi() ?string {
	match t {
		Struct {
			return fqi_of(t.scope_id, t.ident)
		}
		Union {
			return fqi_of(t.scope_id, t.ident)
		}
		Enum {
			return fqi_of(t.scope_id, t.ident)
		}
		Array {
			return '[]${t.value_type.fqi()?}'
		}
		FixedArray {
			return '[${t.len}]${t.value_type.fqi()?}'
		}
		OptionType {
			return '?${t.value_type.fqi()?}'
		}
		ResultType {
			return '!${t.value_type.fqi()?}'
		}
		Map {
			key_fqi := t.key_type.fqi() or { '' }
			value_fqi := t.value_type.fqi() or { '' }
			if key_fqi == '' && value_fqi == '' {
				return none
			}
			key := if key_fqi != '' { key_fqi } else { t.key_type.ident(ptr: true) }
			value := if value_fqi != '' { value_fqi } else { t.value_type.ident(ptr: true) }
			return '#[${key}]${value}'
		}
		else {
			return none
		}
	}
}

pub fn (t Type) debug() string {
	bare := match t {
		Primitive, Nil, Array, FixedArray, Map, String, Rune, Err, FFILib, PolyParam, PolyValue {
			t.ident()
		}
		Void, FnType, Struct, Union, Enum, Alias, TRef, Deferred, OptionType, ResultType {
			t.debug()
		}
	}
	r := t.refs()
	if r == 0 {
		return bare
	}
	mut out := ''
	for _ in 0 .. r {
		out += '&'
	}
	return '${out}${bare}'
}

// is_unresolved returns `true` if `t` is an unresolved type.
pub fn (t Type) is_unresolved() bool {
	return t is Err || t is TRef || t is Deferred
}

pub fn (t Type) is_unknown() bool {
	if t is Primitive {
		return t.type == .unknown
	}
	return false
}

// is_void returns `true` if `t` is `void` (`void`, not a `&void` pointer).
pub fn (t Type) is_void() bool {
	return t is Void && t.refs == 0
}

// is_voidptr returns `true` if `t` is a void pointer (`&void`, `&&void`, ...).
pub fn (t Type) is_voidptr() bool {
	return t is Void && t.refs > 0
}

// is_nil returns `true` if `t` is `nil`.
pub fn (t Type) is_nil() bool {
	return t is Nil
}

pub fn (t Type) method_receiver_ident() string {
	if t.is_ref() {
		base := t.with_refs(0)
		if base is Primitive || base is Void {
			return t.ident(ptr: true)
		}
	}
	return t.ident(ptr: false)
}

pub fn (t Type) primitive() ?w.Type {
	if t is Primitive {
		return t.type
	}
	return none
}

// is_c_byte returns `true` if `id` is `u8` or `char` C byte types.
pub fn (t Type) is_c_byte() bool {
	kind := t.primitive() or { return false }
	return kind in [w.Type.u8, .char]!
}

pub type Object = Fn | Var | Type

pub fn (obj &Object) type() Type {
	return match obj {
		Fn {
			obj.signature
		}
		Var {
			obj.type
		}
		Type {
			obj
		}
	}
}

pub struct TRef {
pub mut:
	scope_id string
	ident    string
	refs     u8
}

// Deferred represents an unknown type that needs to be resolved later.
pub struct Deferred {
pub mut:
	scope_id          string
	ident             string
	refs              u8
	poly_args         []Type // `.<T, ...>` type arguments for a polymorphic type reference (e.g. `List.<int>`)
	has_module_prefix bool
}

pub struct Err {
pub mut:
	value w.WError
	refs  u8
}

pub fn primitive(t w.Type) Primitive {
	assert t in w.c_primitives
	return Primitive{
		type: t
	}
}

pub struct Primitive {
pub:
	type w.Type
pub mut:
	refs u8
}

// is_untyped returns `true` if `t` is an untyped primitive.
// `BasicLitExpr` are all untyped / unconverted literal primitives to start out with.
// Examples: `x :: 10` <- `x` is an integer, but what *exact* type of integer, is still unknown.
pub fn (t Type) is_untyped() bool {
	return t is Primitive && w.is_untyped_kind(t.type)
}

// untyped_kind returns the untyped primitive kind of `t`, or `none` if `t` is not untyped.
pub fn (t Type) untyped_kind() ?w.Type {
	if t is Primitive && w.is_untyped_kind(t.type) {
		return t.type
	}
	return none
}

@[params]
pub struct HasDeferredConfig {
pub:
	fixed_array_only bool // `true` = only report unresolved `FixedArray` sizes (ignores `Deferred`)
	deferred_only    bool // `true` = only report `Deferred`
	ignore_poly_args bool // `true` = ignore a `Deferred` with `.<...>` type arguments
}

// has_deferred returns `true` if `t` has a `Deferred` anywhere
pub fn (t Type) has_deferred(config HasDeferredConfig) bool {
	return match t {
		Deferred {
			!config.fixed_array_only && !(config.ignore_poly_args && t.poly_args.len > 0)
		}
		PolyParam {
			!config.fixed_array_only && !config.deferred_only
		}
		Array {
			t.value_type.has_deferred(config)
		}
		FixedArray {
			(t.len < 0 && !config.deferred_only) || t.value_type.has_deferred(config)
		}
		Map {
			t.key_type.has_deferred(config) || t.value_type.has_deferred(config)
		}
		Alias {
			t.target_type.has_deferred(config)
		}
		Struct {
			t.fields.any(it.type.has_deferred(config))
		}
		Union {
			t.fields.any(it.type.has_deferred(config))
		}
		FnType {
			rt_has := if rt := t.return_type.get() { rt.has_deferred(config) } else { false }
			rt_has || t.params.any(it.type.has_deferred(config))
		}
		OptionType {
			t.value_type.has_deferred(config)
		}
		ResultType {
			t.value_type.has_deferred(config)
		}
		else {
			false
		}
	}
}

// first_deferred returns the first `Deferred` type in `t`, if `t` has any.
pub fn (t Type) first_deferred(config HasDeferredConfig) ?Deferred {
	unresolved := t.first_unresolved(HasDeferredConfig{
		...config
		deferred_only: true
	})?
	if unresolved is Deferred {
		return unresolved
	}
	return none
}

// first_unresolved returns the first type in `t` that is not resolved, if `t` has any.
// That is a `Deferred`, a `PolyParam` or a `FixedArray` of unknown length, as `config` allows.
// NOTE: walks what `has_deferred` walks, keep the two in sync.
fn (t Type) first_unresolved(config HasDeferredConfig) ?Type {
	match t {
		Deferred {
			if config.fixed_array_only || (config.ignore_poly_args && t.poly_args.len > 0) {
				return none
			}
			return Type(t)
		}
		PolyParam {
			if config.fixed_array_only || config.deferred_only {
				return none
			}
			return Type(t)
		}
		Array {
			return t.value_type.first_unresolved(config)
		}
		FixedArray {
			if t.len < 0 && !config.deferred_only {
				return Type(t)
			}
			return t.value_type.first_unresolved(config)
		}
		Map {
			if unresolved := t.key_type.first_unresolved(config) {
				return unresolved
			}
			return t.value_type.first_unresolved(config)
		}
		Alias {
			return t.target_type.first_unresolved(config)
		}
		Struct, Union {
			for field in t.fields {
				if unresolved := field.type.first_unresolved(config) {
					return unresolved
				}
			}
			return none
		}
		FnType {
			for param in t.params {
				if unresolved := param.type.first_unresolved(config) {
					return unresolved
				}
			}
			if return_type := t.return_type.get() {
				return return_type.first_unresolved(config)
			}
			return none
		}
		OptionType {
			return t.value_type.first_unresolved(config)
		}
		ResultType {
			return t.value_type.first_unresolved(config)
		}
		else {
			return none
		}
	}
}

// is_fn_ptr_field returns `true` if `t` is a Struct or Union containing `ident` field, whose type is a function pointer (FnType).
// This can be used for distinguishing between a method and a field that is a function pointer.
pub fn (t Type) is_fn_ptr_field(ident string) bool {
	resolved := t.unwrap_alias()
	if resolved is Struct {
		if resolved.has_field(ident) {
			return resolved.get_field_type(ident).unwrap_alias() is FnType
		}
	} else if resolved is Union {
		if resolved.has_field(ident) {
			return resolved.get_field_type(ident).unwrap_alias() is FnType
		}
	}
	return false
}

// unwrap_alias returns the type an Alias is an alias to.
pub fn (t Type) unwrap_alias() Type {
	if t is Alias {
		// TODO: decide if supporting aliases to aliases should be supported...
		return t.target_type.unwrap_alias()
	}
	return t
}

// unwrap_option_result returns the inner `value_type` of an `OptionType`/`ResultType`, or `t`.
pub fn (t Type) unwrap_option_result() Type {
	return match t {
		OptionType { t.value_type }
		ResultType { t.value_type }
		else { t }
	}
}

// scalar_wtype returns the primitive kind of `t` when it is a scalar, i.e. a primitive (typed or untyped) that is a `&`. `none` otherwise.
// TODO: Unlike `native_scalar_wtype` scalar_wtype keep `char` and the `untyped_*` kinds as is. FIXME
pub fn (t Type) scalar_wtype() ?w.Type {
	base := t.unwrap_alias()
	if base.is_ref() {
		return none
	}
	return base.primitive()
}

// native_scalar_wtype returns the primitive kind of `t` when it is a scalar primitive stored in native (C-ABI) layout. `none` otherwise.
// See also: `scalar_wtype`, for any scalar primitive and not only the C-ABI layout ones...
pub fn (t Type) native_scalar_wtype() ?w.Type {
	base := t.unwrap_alias().default_type()
	if !base.is_ref() && base is Primitive && base.type in w.c_native_scalar_primitives {
		return base.type
	}
	return none
}

// can_be_assigned_to returns `true` if type `actual` can be assigned to type `expected`.
pub fn (actual Type) can_be_assigned_to(expected Type) bool {
	// NOTE: TRef is for internal use, Err represents an error and should thus not be able to be assigned to anything.
	if actual.is_rune_type() && expected.is_rune_type() {
		//`rune(<expr>)` casts to builtin alias: `alias rune = u32`.
		return actual.refs() == expected.refs()
	}
	exp := expected.unwrap_alias()
	act := actual.unwrap_alias()
	if kind := act.untyped_kind() {
		return exp.accepts_untyped(kind)
	}
	// `nil` is assignable to any reference-typed slot (any `&T`) and to any function type.
	if act is Nil && (exp is FnType || exp.is_ref()) {
		return true
	}
	if exp is FnType && act is FnType {
		return exp.is_compatible_with(act)
	}
	exp_id := exp.ident()
	act_id := act.ident()
	return exp_id == act_id
}

fn (t Type) is_rune_type() bool {
	return t is Rune || (t is Alias && t.ident == w.c_builtin_rune_ident)
}

// accepts_untyped returns `true` if `expected` can hold an untyped operand of `kind` (i.e. one of the `w.Type.untyped_*` variants).
pub fn (expected Type) accepts_untyped(kind w.Type) bool {
	if exp := expected.primitive() {
		return match kind {
			.untyped_int { w.is_integer_kind(exp) || w.is_float_kind(exp) }
			.untyped_float { w.is_float_kind(exp) }
			.untyped_bool { w.is_bool_kind(exp) }
			.untyped_rune { w.is_integer_kind(exp) }
			else { false }
		}
	}
	return match kind {
		.untyped_rune { expected is Rune }
		else { false }
	}
}

// default_type returns the typed form of, a maybe untyped, `t`.
// Untyped primitives become their typed default(s).
pub fn (t Type) default_type() Type {
	match t {
		Primitive {
			return match t.type {
				.untyped_int { Type(primitive(.int)) }
				.untyped_float { Type(primitive(.f64)) }
				.untyped_bool { Type(primitive(.bool)) }
				.untyped_rune { c_type_rune }
				else { t }
			}
		}
		// `[]untyped int` -> `[]int`
		// `#[int][]untyped int` -> `#[int][]int`
		// etc.
		Array {
			return Type(Array{
				value_type: t.value_type.default_type()
				refs:       t.refs
			})
		}
		FixedArray {
			return Type(FixedArray{
				value_type: t.value_type.default_type()
				len:        t.len
				len_expr:   t.len_expr
				refs:       t.refs
			})
		}
		Map {
			return Type(Map{
				key_type:   t.key_type.default_type()
				value_type: t.value_type.default_type()
				refs:       t.refs
			})
		}
		else {
			return t
		}
	}
}

pub fn (p Primitive) as_type() Type {
	return Type(p)
}

pub struct Array {
pub:
	value_type Type
pub mut:
	refs u8
}

// FixedArray represents a stack-allocated `[<length expr>]<Type>` value type with compile-time known length.
// `len_expr` is the raw `ast.ExprId` of the length expression. `len < 0` means unresolved.
pub struct FixedArray {
pub mut:
	value_type Type
	len        int = -1
	len_expr   u32 // ast.ExprId of the length expression
	refs       u8
}

pub struct Parameter {
pub:
	ident       string
	type        Type
	is_variadic bool // `true` for `ident ...Type` (vararg parameter). NOTE: Quirk: `type` is a `FixedArray` of element <type>...
}

// Foreign represents type data from the `$foreign <lib> [<symbol>]` syntax.
pub struct Foreign {
pub:
	type      Type   // FFILib type of the library variable
	symbol    string // use this symbol if present (!= '')
	is_getter bool   // `true` if declared as `$foreign <lib> fn '<getter>'` // TODO: a keeper? Nice for certain C interop (like errno) :/
}

// OptType is a `?Type` field.
pub struct OptType {
pub:
	present bool
	value   Type = c_type_void
}

// opt_type returns `t` as an `OptType`.
pub fn opt_type(t ?Type) OptType {
	if value := t {
		return OptType{
			present: true
			value:   value
		}
	}
	return OptType{}
}

// get returns the type, or `none`.
pub fn (o OptType) get() ?Type {
	if o.present {
		return o.value
	}
	return none
}

// Instead of `?Foreign` field
pub struct OptForeign {
pub:
	present bool
	value   Foreign
}

// opt_foreign returns ("converts") `f` to `OptForeign`.
pub fn opt_foreign(f ?Foreign) OptForeign {
	if value := f {
		return OptForeign{
			present: true
			value:   value
		}
	}
	return OptForeign{}
}

// get returns `Foreign`, or `none`.
pub fn (o OptForeign) get() ?Foreign {
	if o.present {
		return o.value
	}
	return none
}

pub struct FnType {
pub:
	params []Parameter
	// captures    []string
	return_type OptType
	foreign     OptForeign
pub mut:
	refs u8
}

pub struct Map {
pub:
	key_type   Type
	value_type Type
pub mut:
	refs u8
}

// `?<Type>`
pub struct OptionType {
pub:
	value_type Type
pub mut:
	refs u8
}

pub fn (o OptionType) ident() string {
	if o.value_type is Void && o.value_type.refs == 0 {
		return '?'
	}
	return '?' + o.value_type.ident()
}

pub fn (o OptionType) debug() string {
	if o.value_type is Void && o.value_type.refs == 0 {
		return '?'
	}
	return '?' + o.value_type.debug()
}

// `!<Type>`
pub struct ResultType {
pub:
	value_type Type
pub mut:
	refs u8
}

pub fn (r ResultType) ident() string {
	if r.value_type is Void && r.value_type.refs == 0 {
		return '!'
	}
	return '!' + r.value_type.ident()
}

pub fn (r ResultType) debug() string {
	if r.value_type is Void && r.value_type.refs == 0 {
		return '!'
	}
	return '!' + r.value_type.debug()
}

pub struct Field {
pub:
	ident string
	type  Type
pub mut:
	default_expr u32 // ast.ExprId of the field default; 0 if no default declared.
}

pub struct Struct {
pub:
	ident      string
	scope_id   string // declared scope_id
	is_foreign bool   // `@[foreign]` C type
pub mut:
	fields []Field
	refs   u8
}

pub fn (s Struct) get_field_type(ident string) Type {
	for field in s.fields {
		if field.ident == ident {
			return field.type
		}
	}
	return Err{
		value: w.WError{
			area: .types
			text: '(${@FILE_LINE}) struct field ${s.ident}.${ident} could not be found'
		}
	}
}

pub fn (s Struct) has_field(ident string) bool {
	for field in s.fields {
		if field.ident == ident {
			return true
		}
	}
	return false
}

pub struct Union {
pub:
	ident      string
	scope_id   string // declared scope_id
	is_foreign bool   // `@[foreign]` C type
pub mut:
	fields []Field
	refs   u8
}

pub fn (u Union) get_field_type(ident string) Type {
	for field in u.fields {
		if field.ident == ident {
			return field.type
		}
	}
	return Err{
		value: w.WError{
			area: .types
			text: '(${@FILE_LINE}) union field ${u.ident}.${ident} could not be found'
		}
	}
}

pub fn (u Union) has_field(ident string) bool {
	for field in u.fields {
		if field.ident == ident {
			return true
		}
	}
	return false
}

pub fn (u Union) ident() string {
	return u.ident
}

pub fn (u Union) debug() string {
	mut s := '${u.ident}{'
	for field in u.fields {
		s += ' ${field.ident}, '
	}
	s = s.trim_right(' ,')
	s += ' }'
	return s
}

// FFILib represents an external C library declared via `$system_library 'name'` or `$library './path/to/lib.so'`.
pub struct FFILib {
pub:
	lib  string // system lib name (e.g. 'libm') or user-supplied path (e.g. './libSDL3.so')
	type w.FFILibType
pub mut:
	refs u8
}

pub fn (f FFILib) ident() string {
	// TODO: proper ident representation for FFI libraries
	return 'ffi_lib(${f.lib})'
}

pub struct String {
pub mut:
	refs u8
}

pub struct Rune {
pub mut:
	refs u8
}

pub struct Void {
pub mut:
	refs u8
}

pub struct Nil {
pub mut:
	refs u8
}

pub fn (tr TRef) ident() string {
	return tr.ident
}

pub fn (tr TRef) debug() string {
	return '${tr.scope_id}.${tr.ident}'
}

pub fn (d Deferred) ident() string {
	return d.ident
}

pub fn (d Deferred) debug() string {
	return 'deferred(${d.scope_id}.${d.ident})'
}

// PolyParam repesents a polymorphic parameter (`$T`) in a template fn signature
pub struct PolyParam {
pub mut:
	ident string // "T"
	refs  u8
}

pub fn (tp PolyParam) ident() string {
	return '\$${tp.ident}'
}

// PolyValue represents `$N` inside a `.<...>` list (e.g. the `4` in `List.<4, int>`)
pub struct PolyValue {
pub mut:
	value int = -1 // resolved comptime integer (-1 = unresolved)
	expr  u32 // ast.ExprId of value expression (0 = none/c_nothing)
	refs  u8
}

pub fn (pv PolyValue) ident() string {
	return '${pv.value}'
}

// has_poly_param returns `true` if `t` has a `PolyParam` anywhere in its tree.
pub fn (t Type) has_poly_param() bool {
	return match t {
		PolyParam {
			true
		}
		Deferred {
			t.poly_args.any(it.has_poly_param())
		}
		Array, OptionType, ResultType {
			t.value_type.has_poly_param()
		}
		FixedArray {
			t.value_type.has_poly_param()
		}
		Map {
			t.key_type.has_poly_param() || t.value_type.has_poly_param()
		}
		Alias {
			t.target_type.has_poly_param()
		}
		FnType {
			rt_has := if rt := t.return_type.get() { rt.has_poly_param() } else { false }
			rt_has || t.params.any(it.type.has_poly_param())
		}
		else {
			false
		}
	}
}

pub fn (t Type) has_poly_arg_ref() bool {
	return match t {
		Deferred {
			t.poly_args.len > 0 || t.poly_args.any(it.has_poly_arg_ref())
		}
		Array, OptionType, ResultType {
			t.value_type.has_poly_arg_ref()
		}
		FixedArray {
			t.value_type.has_poly_arg_ref()
		}
		Map {
			t.key_type.has_poly_arg_ref() || t.value_type.has_poly_arg_ref()
		}
		Alias {
			t.target_type.has_poly_arg_ref()
		}
		FnType {
			rt_has := if rt := t.return_type.get() { rt.has_poly_arg_ref() } else { false }
			rt_has || t.params.any(it.type.has_poly_arg_ref())
		}
		else {
			false
		}
	}
}

pub fn (e Err) ident() string {
	return e.value.text
}

pub fn (p Primitive) ident() string {
	return match p.type {
		.untyped_bool {
			'untyped bool'
		}
		.untyped_int {
			'untyped int'
		}
		.untyped_rune {
			'untyped rune'
		}
		.untyped_float {
			'untyped float'
		}
		.unknown {
			'unknown'
		}
		.i8 {
			'i8'
		}
		.i16 {
			'i16'
		}
		.i32 {
			'i32'
		}
		.int {
			'int'
		}
		.i64 {
			'i64'
		}
		.isize {
			'isize'
		}
		.u8 {
			'u8'
		}
		.u16 {
			'u16'
		}
		.u32 {
			'u32'
		}
		.u64 {
			'u64'
		}
		.usize {
			'usize'
		}
		.f32 {
			'f32'
		}
		.f64 {
			'f64'
		}
		.char {
			'char'
		}
		.bool {
			'bool'
		}
		else {
			panic('(${@FILE_LINE}) invalid or unimplemented for "${p.type}"')
		}
	}
}

pub fn (a Array) ident() string {
	return '[]${a.value_type.ident()}'
}

pub fn (fa FixedArray) ident() string {
	return '[${fa.len}]${fa.value_type.ident()}'
}

pub fn (ft FnType) ident() string {
	mut ident := 'fn ('
	for i, param in ft.params {
		if param.ident != '' {
			ident += '${param.ident} '
		}
		ident += param.type.ident()
		if i < ft.params.len - 1 {
			ident += ', '
		}
	}
	mut return_type_ident := ''
	if rt := ft.return_type.get() {
		if !rt.is_void() {
			return_type_ident = rt.ident()
		}
	}
	ident += ') ${return_type_ident}'.trim_space()

	return ident
}

pub fn (ft FnType) debug() string {
	mut ident := ft.ident()
	mut foreign_type_str := ''
	if foreign := ft.foreign.get() {
		ffi_lib := foreign.type as FFILib
		sym_suffix := if foreign.symbol != '' { ' "${foreign.symbol}"' } else { '' }
		foreign_type_str = ' (FFI ${ffi_lib.type} -> ${ffi_lib.lib}${sym_suffix})'
	}
	ident += '${foreign_type_str}'.trim_space_right()
	return ident
}

// is_compatible_with compares two `FnType` signatures.
pub fn (a FnType) is_compatible_with(b FnType) bool {
	if a.params.len != b.params.len {
		return false
	}
	for i, ap in a.params {
		if !ap.type.can_be_assigned_to(b.params[i].type) {
			return false
		}
	}
	if !a.return_type.present && !b.return_type.present {
		return true
	}
	if ar := a.return_type.get() {
		if br := b.return_type.get() {
			return ar.can_be_assigned_to(br)
		}
	}
	return false
}

pub fn (m Map) ident() string {
	return '#[${m.key_type.ident()}]${m.value_type.ident()}'
}

pub fn (s String) ident() string {
	return w.c_builtin_string_ident
}

pub fn (r Rune) ident() string {
	return w.c_builtin_rune_ident
}

pub fn (n Nil) ident() string {
	return 'nil'
}

pub fn (v Void) ident() string {
	return w.c_builtin_void_ident
}

pub fn (v Void) debug() string {
	return w.c_builtin_void_ident
}

pub fn (s Struct) ident() string {
	return s.ident
}

pub fn (s Struct) debug() string {
	mut ident := '${s.ident}{'
	for field in s.fields {
		ident += ' ${field.ident}, '
	}
	ident = ident.trim_right(' ,')
	ident += ' }'
	return ident
}

pub struct Alias {
pub:
	ident string
pub mut:
	target_type Type
	refs        u8
}

pub fn (a Alias) ident() string {
	return a.ident
}

pub fn (a Alias) debug() string {
	return '${a.ident} = ${a.target_type.ident()}'
}

pub struct EnumField {
pub:
	ident string
	value i64
}

pub struct Enum {
pub:
	ident    string
	scope_id string // declared scope_id, `Enum` idents are not unique across modules
	as_type  w.Type // default .int; only integer primitives allowed
pub mut:
	fields []EnumField
	refs   u8
}

pub fn (e Enum) ident() string {
	return e.ident
}

pub fn (e Enum) debug() string {
	mut s := '${e.ident}{'
	for field in e.fields {
		s += ' ${field.ident}=${field.value},'
	}
	s = s.trim_right(',')
	return s + ' }'
}

pub fn (e Enum) get_field(ident string) ?EnumField {
	for field in e.fields {
		if field.ident == ident {
			return field
		}
	}
	return none
}

pub fn (e Enum) has_field(ident string) bool {
	for field in e.fields {
		if field.ident == ident {
			return true
		}
	}
	return false
}

// Objects

pub struct Fn {
pub:
	ident     string
	signature Type
}

pub struct Var {
pub:
	// pos   token.Pos
	ident string
	hints w.Hints
pub mut:
	type    Type
	foreign OptForeign // set when the var is bound to an FFI extern symbol via `$foreign <lib> '<sym>'`
}
