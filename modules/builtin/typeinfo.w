// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

pub enum TypeInfoKind {
	primitive
	pointer
	array
	fixed_array
	map
	struct
	union
	enum
	fn
	string
	rune
	void
	any
}

pub struct FieldInfo {
	name       string
	type       &TypeInfo
	offset     int
	attributes []string
}

pub struct EnumVariantInfo {
	name  string
	value i64
}

// SubTypeInfo is used to hold information about what pointer/array/fixed array/map type contains.
// NOTE: `kind` == `.void` and `name` == '', if type is unknown.
pub struct SubTypeInfo {
	kind      TypeInfoKind
	name      string
	size      int
	is_signed bool
	length    int
}

// is_unknown returns `true` if `si` is unknown to the compiler.
pub fn (si &SubTypeInfo) is_unknown() bool {
	return si.kind == TypeInfoKind.void && si.name == ''
}

// TypeInfo represents a W type, as returned by `$typeof(<T>)`
// NOTE: `fields`/`variants` are only available at compile time (via `$for`) until *runtime* TypeInfo tables are available.
pub struct TypeInfo {
	kind       TypeInfoKind
	name       string
	size       int
	is_signed  bool
	has_eq     bool // user `==` method
	fields     []FieldInfo
	variants   []EnumVariantInfo
	elem       SubTypeInfo // pointed-to/element info of pointer/array/fixed array types
	key        SubTypeInfo // key info of map types
	value      SubTypeInfo // value info of map types
	length     int
	attributes []string
}

// is_ref_to returns `true` if the type `ti` is a reference (`&T`) of type `to_type`.
pub fn (ti &TypeInfo) is_ref_to(to_type string) bool {
	return ti.kind == TypeInfoKind.pointer && ti.elem.name == to_type
}

// is_array_of returns `true` if the type `ti` is an array (`[]T`) with an element type of `of_type`.
pub fn (ti &TypeInfo) is_array_of(of_type string) bool {
	return ti.kind == TypeInfoKind.array && ti.elem.name == of_type
}

// is_map_of returns `true` if the type `ti` is a map (`#[K]V`) with key type `key_type` and value type `value_type`.
pub fn (ti &TypeInfo) is_map_of(key_type string, value_type string) bool {
	return ti.kind == TypeInfoKind.map && ti.key.name == key_type && ti.value.name == value_type
}
