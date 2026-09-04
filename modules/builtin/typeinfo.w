// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// TypeInfo describes a W type, as returned by `$typeof(<T>)`
// NOTE: `fields`/`variants`/`elem`/`key`/`value` are only available at compile time
// (via `$for`) until runtime TypeInfo tables land.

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

pub struct TypeInfo {
	kind       TypeInfoKind
	name       string
	size       int
	is_signed  bool
	has_eq     bool // user `==` method
	fields     []FieldInfo
	variants   []EnumVariantInfo
	elem       &TypeInfo
	key        &TypeInfo
	value      &TypeInfo
	length     int
	attributes []string
}
