// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module bytecode

import w
import w.types
import w.target

pub const c_rt_none = u16(0)

pub const c_rt_max_types = 65535

pub enum RtKind as u8 {
	none
	nil
	void
	prim
	rune
	ptr    // `&T` (`c_rt_none` == `&void`)
	string // builtin `string`
	struct
	union
	fixed_array
	array // builtin `array`
	map   // builtin `map`
	enum
	fn
}

// is_aggregate returns `true` if `k`'s value always resides *in memory*.
@[inline]
pub fn (k RtKind) is_aggregate() bool {
	return k in [.string, .struct, .union, .fixed_array, .array, .map]
}

// RtField represents one field of a `struct`/`union` (at C-ABI byte offset).
pub struct RtField {
pub:
	name    string
	type_id u16
	offset  u32
}

// RtType represents the *runtime* description of a W type.
pub struct RtType {
pub mut:
	kind   RtKind
	ident  string // diagnostics and `.str()` output
	size   u32
	align  u32
	prim   w.Type // `.prim` kind, or kind of `.enum`
	elem   u16    // element/pointee type id
	len    u32    // `.fixed_array` length
	fields []RtField
}

// field returns `RtField` where `RtField.name` is `ident`, otherwise `none`.
pub fn (t &RtType) field(ident string) ?RtField {
	for f in t.fields {
		if f.name == ident {
			return f
		}
	}
	return none
}

// RtTypeTable represents a program's runtime types.
pub struct RtTypeTable {
mut:
	by_key map[string]u16
pub mut:
	types  []RtType = [RtType{
		kind:  .none
		ident: w.c_builtin_none_ident
	}]
	layout target.DataLayout = target.host_64
	// resolve is a callback for turning a type reference into the type
	// TODO: Why can an entry's field be written as a `Deferred`/`TRef`? Types should be fully resolved before a VM compile?
	resolve     fn (ctx voidptr, rtt types.Type, scope_id string) types.Type = unsafe { nil }
	resolve_ctx voidptr
	// For builtin `array`/`map` entries. A `[]T`/`#[K]V` *value* is one of these, so the table need their real field layout.
	builtin_array ?types.Type
	builtin_map   ?types.Type
}

// get returns the `RtType` for `id`.
@[inline]
pub fn (rtt &RtTypeTable) get(id u16) &RtType {
	if id >= u16(rtt.types.len) {
		panic('(${@FILE_LINE}) runtime type id ${id} out of range (${rtt.types.len})')
	}
	return unsafe { &rtt.types[id] }
}

// find_by_ident returns the id of `ident`'s' declared type, or `none`.
// TODO: fix this. This should not be necessary - it is only for a few places that have a name and no `types.Type` (`spawn`, `context`)...
pub fn (rtt &RtTypeTable) find_by_ident(ident string) ?u16 {
	for i, rt in rtt.types {
		if rt.ident == ident {
			return u16(i)
		}
	}
	return none
}

// size_of returns size of `id` in bytes.
@[inline]
pub fn (rtt &RtTypeTable) size_of(id u16) u32 {
	return rtt.get(id).size
}

// register_type returns the type id of `t`, adding it to the table if it is not there already
pub fn (mut rtt RtTypeTable) register_type(t types.Type) u16 {
	if t.is_unknown() {
		// TODO: uninferrable local (the CAT can leave some temporaries untyped) - no layout...
		return c_rt_none
	}
	if t is types.Deferred || t is types.TRef {
		// A reference to a type declared elsewhere.
		looked_up := rtt.resolved(t, scope_id_of(t))
		if looked_up !is types.Deferred && looked_up !is types.TRef {
			return rtt.register_type(looked_up)
		}
		if t.refs() == 0 {
			// TODO: unresolvable value type have no layout - maybe this should be an error/panic?
			return c_rt_none
		}
	}
	key := rtt.key(t)
	if id := rtt.by_key[key] {
		return id
	}
	if rtt.types.len >= c_rt_max_types {
		panic('(${@FILE_LINE}) program exceeds ${c_rt_max_types} runtime types')
	}
	id := u16(rtt.types.len)
	rtt.by_key[key] = id
	rtt.types << RtType{
		kind:  .none
		ident: key
	}
	built := rtt.build(t, key)
	rtt.types[id] = built
	return id
}

// build builds `t` as an `RtType`.
fn (mut rtt RtTypeTable) build(t types.Type, key string) RtType {
	dl := rtt.layout
	if t.is_ref() {
		// Self referencing declarations (`next &Node` inside `Node`)
		pointee := t.unref()
		mut elem := c_rt_none
		if !pointee.is_void() && !pointee.is_unknown() && !pointee.has_deferred() {
			elem = rtt.register_type(pointee)
		}
		return RtType{
			kind:  .ptr
			ident: key
			size:  u32(dl.pointer_size)
			align: u32(dl.pointer_align)
			elem:  elem
		}
	}
	base := t.unwrap_alias().unwrap_option_result()
	if base.is_ref() {
		return rtt.build(base, key)
	}
	if base is types.TRef || base is types.Deferred {
		looked_up := rtt.resolved(base, scope_id_of(base))
		if looked_up !is types.TRef && looked_up !is types.Deferred {
			return rtt.build(looked_up, key)
		}
	}
	if base.is_builtin_string_type() {
		return rtt.build(types.Type(types.String{}), key)
	}
	return match base {
		types.Primitive {
			RtType{
				kind:  .prim
				ident: key
				size:  u32(dl.prim_size(base.type))
				align: u32(dl.align_of(types.Type(base)))
				prim:  base.type
			}
		}
		types.Rune {
			RtType{
				kind:  .rune
				ident: w.c_builtin_rune_ident
				size:  4
				align: 4
			}
		}
		types.String {
			RtType{
				kind:   .string
				ident:  w.c_builtin_string_ident
				size:   u32(dl.size_of(types.Type(base)))
				align:  u32(dl.align_of(types.Type(base)))
				fields: rtt.register_fields([
					types.Field{
						ident: w.c_string_str_field
						type:  types.Type(types.Primitive{
							type: .u8
							refs: 1
						})
					},
					types.Field{
						ident: w.c_string_len_field
						type:  types.Type(types.Primitive{
							type: .u32
						})
					},
				], w.c_global_ident)
			}
		}
		types.Struct {
			RtType{
				kind:   .struct
				ident:  base.ident
				size:   u32(dl.size_of(rtt.resolved_type(types.Type(base), base.scope_id)))
				align:  u32(dl.align_of(rtt.resolved_type(types.Type(base), base.scope_id)))
				fields: rtt.register_fields(base.fields, base.scope_id)
			}
		}
		types.Union {
			// C union, all fields is at offset 0...
			mut fields := []RtField{cap: base.fields.len}
			for f in base.fields {
				fields << RtField{
					name:    f.ident
					type_id: rtt.register_type(rtt.resolved(f.type, base.scope_id))
					offset:  0
				}
			}
			RtType{
				kind:   .union
				ident:  base.ident
				size:   u32(dl.size_of(rtt.resolved_type(types.Type(base), base.scope_id)))
				align:  u32(dl.align_of(rtt.resolved_type(types.Type(base), base.scope_id)))
				fields: fields
			}
		}
		types.Enum {
			// ... default `.int` kind
			backing := if base.as_type == .unknown { w.Type.int } else { base.as_type }
			// variants are fields, and variant value in `offset`
			mut variants := []RtField{cap: base.fields.len}
			for f in base.fields {
				variants << RtField{
					name:   f.ident
					offset: u32(f.value)
				}
			}
			RtType{
				kind:   .enum
				ident:  base.ident
				size:   u32(dl.prim_size(backing))
				align:  u32(dl.prim_size(backing))
				prim:   backing
				fields: variants
			}
		}
		types.FixedArray {
			// element is first, then size
			elem := rtt.register_type(rtt.resolved(base.value_type, scope_id_of(base.value_type)))
			elem_rt := rtt.get(elem)
			elem_align := if elem_rt.align > 0 { elem_rt.align } else { u32(1) }
			stride := ((elem_rt.size + elem_align - 1) / elem_align) * elem_align
			len := u32(if base.len > 0 { base.len } else { 0 })
			RtType{
				kind:  .fixed_array
				ident: key
				size:  stride * len
				align: elem_align
				elem:  elem
				len:   len
			}
		}
		types.Array {
			elem := rtt.register_type(base.value_type)
			mut rt := rtt.builtin_type_for(.array, key)
			rt.elem = elem
			rt
		}
		types.Map {
			mut rt := rtt.builtin_type_for(.map, key)
			rt.elem = rtt.register_type(base.value_type)
			rt
		}
		types.FnType {
			RtType{
				kind:  .fn
				ident: key
				size:  u32(dl.pointer_size)
				align: u32(dl.pointer_align)
			}
		}
		types.Nil {
			RtType{
				kind:  .nil
				ident: w.c_builtin_nil_ident
				size:  u32(dl.pointer_size)
				align: u32(dl.pointer_align)
			}
		}
		types.Void {
			RtType{
				kind:  .void
				ident: w.c_builtin_void_ident
			}
		}
		else {
			panic('(${@FILE_LINE}) can not describe "${base.debug()}" at runtime, it should have been resolved before this point')
		}
	}
}

// register_fields registers `fields` and their C-ABI offsets.
fn (mut rtt RtTypeTable) register_fields(fields []types.Field, scope_id string) []RtField {
	resolved := fields.map(rtt.resolved(it.type, scope_id))
	offsets := rtt.layout.field_offsets(resolved)
	mut out := []RtField{cap: fields.len}
	for i, f in fields {
		out << RtField{
			name:    f.ident
			type_id: rtt.register_type(resolved[i])
			offset:  u32(offsets[i])
		}
	}
	return out
}

// scope_id_of returns the scope id a type reference should be looked up in.
fn scope_id_of(t types.Type) string {
	match t {
		types.Deferred { return t.scope_id }
		types.TRef { return t.scope_id }
		else { return w.c_global_ident }
	}
}

// resolved returns `t` with type references resolved.
fn (rtt &RtTypeTable) resolved(t types.Type, scope_id string) types.Type {
	if rtt.resolve == unsafe { nil } {
		return t
	}
	return rtt.resolve(rtt.resolve_ctx, t, scope_id)
}

// builtin_type_for describes the builtin `array`/`map` type backing a `[]T`/`#[K]V` value.
fn (mut rtt RtTypeTable) builtin_type_for(kind RtKind, key string) RtType {
	decl := if kind == .array { rtt.builtin_array } else { rtt.builtin_map }
	types_type := decl or {
		panic('(${@FILE_LINE}) RtTypeTable.builtin_${kind} not set. Compiler should have provided this type...')
	}

	resolved := rtt.resolved_type(types_type.unwrap_alias(), w.c_global_ident)
	if resolved !is types.Struct {
		panic('(${@FILE_LINE}) builtin ${kind} type is "${resolved.debug()}", expected "struct"')
	}
	s := resolved as types.Struct
	return RtType{
		kind:   kind
		ident:  key
		size:   u32(rtt.layout.size_of(resolved))
		align:  u32(rtt.layout.align_of(resolved))
		fields: rtt.register_fields(s.fields, s.scope_id)
	}
}

// resolved_type returns the resolved type of `types_type`.
fn (rtt &RtTypeTable) resolved_type(types_type types.Type, scope_id string) types.Type {
	if rtt.resolve == unsafe { nil } {
		return types_type
	}
	match types_type {
		types.Struct {
			mut fields := []types.Field{cap: types_type.fields.len}
			for f in types_type.fields {
				fields << types.Field{
					ident: f.ident
					type:  rtt.resolve(rtt.resolve_ctx, f.type, scope_id)
				}
			}
			return types.Type(types.Struct{
				ident:      types_type.ident
				scope_id:   types_type.scope_id
				is_foreign: types_type.is_foreign
				fields:     fields
			})
		}
		types.Union {
			mut fields := []types.Field{cap: types_type.fields.len}
			for f in types_type.fields {
				fields << types.Field{
					ident: f.ident
					type:  rtt.resolve(rtt.resolve_ctx, f.type, scope_id)
				}
			}
			return types.Type(types.Union{
				ident:      types_type.ident
				scope_id:   types_type.scope_id
				is_foreign: types_type.is_foreign
				fields:     fields
			})
		}
		else {
			return types_type
		}
	}
}

// key returns the registered key of `t`.
fn (rtt &RtTypeTable) key(t types.Type) string {
	refs := t.refs()
	if refs > 0 {
		return '&'.repeat(int(refs)) + rtt.key(t.with_refs(0))
	}
	base := t.unwrap_alias().unwrap_option_result()
	if base.refs() > 0 {
		return rtt.key(base)
	}
	if base.is_builtin_string_type() {
		return w.c_builtin_string_ident
	}
	return match base {
		types.Primitive { 'p:${base.type}' }
		types.Rune { w.c_builtin_rune_ident }
		types.String { w.c_builtin_string_ident }
		types.Nil { w.c_builtin_nil_ident }
		types.Void { w.c_builtin_void_ident }
		types.Struct { types.Type(base).fqi() or { 'struct:${base.ident}' } }
		types.Union { types.Type(base).fqi() or { 'union:${base.ident}' } }
		types.Enum { types.Type(base).fqi() or { 'enum:${base.ident}' } }
		types.Array { '[]${rtt.key(base.value_type)}' }
		types.FixedArray { '[${base.len}]${rtt.key(base.value_type)}' }
		types.Map { '#[${rtt.key(base.key_type)}]${rtt.key(base.value_type)}' }
		types.FnType { 'fn:${base.params.len}' }
		else { base.debug() }
	}
}

// key_of returns the registered key of `id` (used for serialization).
pub fn (rtt &RtTypeTable) key_of(id u16) string {
	for key, i in rtt.by_key {
		if i == id {
			return key
		}
	}
	return ''
}

// restore restores the types table with `entries`, keyed by `keys` (used when loading a saved program).
pub fn (mut rtt RtTypeTable) restore(entries []RtType, keys []string) {
	rtt.types = entries.clone()
	rtt.by_key.clear()
	for i, key in keys {
		if key != '' {
			rtt.by_key[key] = u16(i)
		}
	}
}

// free frees the table resources.
pub fn (mut rtt RtTypeTable) free() {
	unsafe {
		for mut rt in rtt.types {
			rt.fields.free()
		}
		rtt.types.free()
		rtt.by_key.free()
	}
}
