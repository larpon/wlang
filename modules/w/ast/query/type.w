// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.ast
$import w.types

pub enum TypeKind {
	unknown // no type
	primitive // `int`, `u8`, `f64`, `bool`, ...
	string
	rune
	array // `[]T`
	fixed_array // `[N]T`
	map // `#[K]V`
	option // `?T`
	result // `!T`
	fn // `fn (a int) string`
	ident // a type identifier, `Name` or `mod.Name`, see `Type.decl`
	poly_param // `$T`
	other // `chan T`, `thread T`, ...
}

pub struct Type {
	doc   &Doc = nil
	input int // index in `Doc.inputs`
	tid   types.TypeId // `0` for `.unknown` type
}

// kind returns the kind of type `t`.
pub fn (t &Type) kind() TypeKind {
	if t.tid == 0 {
		return .unknown
	}
	return match t.rec().kind {
		.primitive { .primitive }
		.string_type { .string }
		.rune_type { .rune }
		.array { .array }
		.fixed_array { .fixed_array }
		.map_type { .map }
		.option { .option }
		.result { .result }
		.fn_type { .fn }
		.tref, .struct_type, .union_type, .enum_type, .alias_type { .ident }
		// `chan T` and `thread T` are deferred types of the `sync` and `async` scopes
		.deferred {
			if t.rec().data.type_name.scope_id in [w.c_sync_scope_id, w.c_async_scope_id] {
				TypeKind.other
			} else {
				.ident
			}
		}
		.poly_param { .poly_param }
		.err, .void_type, .nil_type { .unknown }
		else { .other }
	}
}

// name returns name of primitive, `string`, `rune`, a type identifier as written or `T` of `$T`, or an empty string.
pub fn (t &Type) name() string {
	rec := t.rec()
	return match t.kind() {
		.primitive { rec.data.prim.prim.name() }
		.string { 'string' }
		.rune { 'rune' }
		.ident, .poly_param {
			match rec.kind {
				.struct_type, .union_type { rec.data.st.ident }
				.enum_type { rec.data.en.ident }
				.alias_type { rec.data.al.ident }
				else { rec.data.type_name.ident }
			}
		}
		else { '' }
	}
}

// refs returns the `&` depth of `t`, `0` for `T` and `1` for `&T`.
pub fn (t &Type) refs() int {
	return if t.tid == 0 { 0 } else { t.rec().refs }
}

// elem_type returns element type of an array or fixed array or the type of an option or result, else `.unknown`.
pub fn (t &Type) elem_type() Type {
	rec := t.rec()
	return match t.kind() {
		.array, .option, .result { t.with_tid(rec.data.wrap.value_type) }
		.fixed_array { t.with_tid(rec.data.fa.value_type) }
		else { t.with_tid(0) }
	}
}

// key_type returns the key type of a map, or an `.unknown` type.
pub fn (t &Type) key_type() Type {
	return if t.kind() == .map { t.with_tid(t.rec().data.mp.key_type) } else { t.with_tid(0) }
}

// value_type returns the value type of a map, or an `.unknown` type.
pub fn (t &Type) value_type() Type {
	return if t.kind() == .map { t.with_tid(t.rec().data.mp.value_type) } else { t.with_tid(0) }
}

// len returns the length of a fixed array if it is an integer literal, or `-1`.
pub fn (t &Type) len() int {
	if t.kind() != .fixed_array {
		return -1
	}
	data := t.rec().data.fa
	if data.len_expr == 0 {
		return data.len
	}
	length := Node{
		doc:   t.doc
		input: t.input
		id:    data.len_expr
	}
	return if length.kind() == .integer { length.int() } else { -1 }
}

// is_integer returns `true` for the integer primitives, `char` included.
pub fn (t &Type) is_integer() bool {
	return t.kind() == .primitive && t.rec().data.prim.prim.is_integer()
}

// is_float returns `true` for `f32` and `f64`.
pub fn (t &Type) is_float() bool {
	return t.kind() == .primitive && t.rec().data.prim.prim.is_float()
}

// is_signed returns `true` for the signed integer primitives.
pub fn (t &Type) is_signed() bool {
	return t.kind() == .primitive && t.rec().data.prim.prim in [.i8, .i16, .i32, .int, .i64, .isize]
}

// decl returns the `struct`, `union`, `enum` or `alias` declaration of an `.ident` type in the document, or `.null`.
// TODO: Types of other modules are currently not supported.
pub fn (t &Type) decl() Node {
	if t.kind() == .ident {
		found := t.doc.root().get(t.name())
		if found.kind() in [.struct_decl, .union_decl, .enum_decl, .alias_decl] {
			return found
		}
	}
	return Node{
		doc: t.doc
	}
}

// source returns `t` as W code.
pub fn (t &Type) source(a mem.Allocator) string {
	if t.tid == 0 {
		return ''
	}
	return ast.format_type(t.doc.inputs[t.input].code_ast, t.doc.types_reg, t.tid, a)
}

fn (t &Type) rec() types.TypeRec {
	return t.doc.types_reg.get(t.tid)
}

fn (t &Type) with_tid(tid types.TypeId) Type {
	return Type{
		doc:   t.doc
		input: t.input
		tid:   tid
	}
}
