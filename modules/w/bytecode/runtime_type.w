// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.target
$import w.types

pub c_rt_none :: 0

pub c_rt_max_types :: 65535

pub enum RtKind as u8 {
	none
	nil
	void
	prim
	rune
	ptr // `&T` (`c_rt_none` == `&void`)
	string // builtin `string`
	struct
	union
	fixed_array
	array // builtin `array`
	map // builtin `map`
	enum
	fn
}

// is_aggregate returns `true` if `k`'s value always resides *in memory*.
@[inline]
pub fn (k RtKind) is_aggregate() bool {
	return k in [6]RtKind{.string, .struct, .union, .fixed_array, .array, .map}
}

// RtField represents one field of a `struct`/`union` (at C-ABI byte offset).
pub struct RtField {
	name    string
	type_id u16
	offset  u32
}

// RtType represents the *runtime* description of a W type.
pub struct RtType {
	kind    RtKind
	ident   string // diagnostics and `.str()` output
	size    u32
	align   u32
	prim    types.Prim // `.prim` kind, or kind of `.enum`
	elem    u16 // element/pointee type id, value type id of `.map`
	map_key u16 // key type id of `.map`
	len     u32 // `.fixed_array` length
	fields  []RtField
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
	by_key        #[string]u16
	types         []RtType
	layout        target.DataLayout
	// resolve is a callback for turning a type reference into the type
	// TODO: Why can an entry's field be written as a `Deferred`/`TRef`? Types should be fully resolved before a VM compile?
	resolve       fn (ctx &void, tid types.TypeId, scope_id string) types.TypeId = nil
	resolve_ctx   &void = nil
	// For builtin `array`/`map` entries. A `[]T`/`#[K]V` *value* is one of these, so the table need their real field layout.
	builtin_array types.TypeId
	builtin_map   types.TypeId
	types_reg     &types.Types = nil
	allocator     mem.Allocator
}

pub fn make_rt_type_table(types_reg &types.Types, a mem.Allocator) RtTypeTable {
	allocator :: __pick_allocator(a, context.@allocator)
	rtt := RtTypeTable{
		by_key:    #[string]u16{@allocator: allocator}
		types:     []RtType{cap: 64, @allocator: allocator}
		layout:    target.host()
		types_reg: types_reg
		allocator: allocator
	}
	rtt.types << RtType{
		kind:  .none
		ident: w.c_builtin_none_ident
	}
	return rtt
}

// get returns the `RtType` for `id`.
@[inline]
pub fn (rtt &RtTypeTable) get(id u16) RtType {
	if int(id) >= rtt.types.len {
		panic('(${@code.file}:${@code.line}) runtime type id ${id} out of range (${rtt.types.len})')
	}
	return rtt.types[id]
}

// find_by_ident returns the id of `ident`'s' declared type, or `none`.
// TODO: fix this. This should not be necessary - it is only for `context`, which has a name and no `types.Type`...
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
pub fn (rtt &RtTypeTable) register_type(t types.TypeId) u16 {
	ts := rtt.types_reg
	if ts.is_unknown(t) {
		// TODO: uninferrable local (the CAT can leave some temporaries untyped) - no layout...
		return u16(c_rt_none)
	}
	rec :: ts.get(t)
	if rec.kind == .poly_param || rec.kind == .poly_value || rec.kind == .err {
		return u16(c_rt_none)
	}
	if rec.kind == .alias_type {
		return rtt.register_type(ts.unwrap_alias(t))
	}
	if rec.kind == .deferred || rec.kind == .tref {
		// A reference to a type declared elsewhere.
		looked_up := rtt.resolve_type_refs(t, scope_id_of(ts, t))
		lrec := ts.get(looked_up)
		if lrec.kind != .deferred && lrec.kind != .tref {
			return rtt.register_type(looked_up)
		}
		if rec.refs == 0 {
			// TODO: unresolvable value type have no layout - maybe this should be an error/panic?
			return u16(c_rt_none)
		}
	}
	key := rtt.type_key(t)
	if key in rtt.by_key {
		id := rtt.by_key[key]
		context.@allocator.free(key.str)
		return id
	}
	if rtt.types.len >= c_rt_max_types {
		panic('(${@code.file}:${@code.line}) program exceeds ${c_rt_max_types} runtime types')
	}
	kept := key.clone(rtt.allocator)
	context.@allocator.free(key.str)
	id :: u16(rtt.types.len)
	rtt.by_key[kept] = id
	rtt.types << RtType{
		kind:  .none
		ident: kept
	}
	built :: rtt.build_rt_type(t, kept)
	rtt.types[id] = built
	return id
}

// build_rt_type builds `t` as an `RtType`.
fn (rtt &RtTypeTable) build_rt_type(t types.TypeId, key string) RtType {
	ts := rtt.types_reg
	dl := rtt.layout
	if ts.is_ref(t) {
		// Self referencing declarations (`next &Node` inside `Node`)
		pointee := rtt.resolve_type_refs(ts.unref(t), scope_id_of(ts, t))
		elem := u16(c_rt_none)
		prec := ts.get(ts.unwrap_alias(pointee))
		if !(prec.kind == .void_type && prec.refs == 0) && !ts.is_unknown(pointee) && prec.kind != .deferred
			&& prec.kind != .tref {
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
	base := ts.unwrap_alias(ts.unwrap_option_result(ts.unwrap_alias(t)))
	if ts.is_ref(base) {
		return rtt.build_rt_type(base, key)
	}
	brec := ts.get(base)
	if brec.kind == .tref || brec.kind == .deferred {
		looked_up := rtt.resolve_type_refs(base, scope_id_of(ts, base))
		lkind := ts.kind_of(looked_up)
		if lkind != .tref && lkind != .deferred {
			return rtt.build_rt_type(looked_up, key)
		}
	}
	if brec.kind == .struct_type && brec.data.st.ident == w.c_builtin_string_ident {
		return rtt.build_rt_type(ts.tid_string(), key)
	}
	rec :: ts.get(base)
	match rec.kind {
		.primitive {
			return RtType{
				kind:  .prim
				ident: key
				size:  u32(dl.prim_size(rec.data.prim.prim))
				align: u32(dl.align_of(ts, base))
				prim:  rec.data.prim.prim
			}
		}
		.rune_type {
			return RtType{
				kind:  .rune
				ident: w.c_builtin_rune_ident
				size:  4
				align: 4
			}
		}
		.string_type {
			return RtType{
				kind:   .string
				ident:  w.c_builtin_string_ident
				size:   u32(dl.size_of(ts, base))
				align:  u32(dl.align_of(ts, base))
				fields: rtt.register_string_fields()
			}
		}
		.struct_type {
			return RtType{
				kind:   .struct
				ident:  rec.data.st.ident
				size:   u32(dl.size_of(ts, rtt.resolved_type(base, rec.data.st.scope_id)))
				align:  u32(dl.align_of(ts, rtt.resolved_type(base, rec.data.st.scope_id)))
				fields: rtt.register_fields(rec.data.st.fields, rec.data.st.scope_id)
			}
		}
		.union_type {
			// C union, all fields is at offset 0...
			fields := []RtField{cap: rec.data.st.fields.len, @allocator: rtt.allocator}
			for f in rec.data.st.fields {
				fields << RtField{
					name:    f.ident
					type_id: rtt.register_type(rtt.resolve_type_refs(f.tid, rec.data.st.scope_id))
					offset:  0
				}
			}
			return RtType{
				kind:   .union
				ident:  rec.data.st.ident
				size:   u32(dl.size_of(ts, rtt.resolved_type(base, rec.data.st.scope_id)))
				align:  u32(dl.align_of(ts, rtt.resolved_type(base, rec.data.st.scope_id)))
				fields: fields
			}
		}
		.enum_type {
			// ... default `.int` kind
			backing := if rec.data.en.as_prim == .unknown { types.Prim.int } else { rec.data.en.as_prim }
			// variants are fields, and variant value in `offset`
			variants := []RtField{cap: rec.data.en.enum_fields.len, @allocator: rtt.allocator}
			for f in rec.data.en.enum_fields {
				variants << RtField{
					name:   f.ident
					offset: u32(f.value)
				}
			}
			return RtType{
				kind:   .enum
				ident:  rec.data.en.ident
				size:   u32(dl.prim_size(backing))
				align:  u32(dl.prim_size(backing))
				prim:   backing
				fields: variants
			}
		}
		.fixed_array {
			// element is first, then size
			elem := rtt.register_type(rtt.resolve_type_refs(rec.data.fa.value_type, scope_id_of(ts, rec.data.fa.value_type)))
			elem_rt :: rtt.get(elem)
			elem_align := if elem_rt.align > 0 { elem_rt.align } else { u32(1) }
			stride :: ((elem_rt.size + elem_align - 1) / elem_align) * elem_align
			len :: if rec.data.fa.len > 0 { u32(rec.data.fa.len) } else { u32(0) }
			return RtType{
				kind:  .fixed_array
				ident: key
				size:  stride * len
				align: elem_align
				elem:  elem
				len:   len
			}
		}
		.array {
			elem :: rtt.register_type(rec.data.wrap.value_type)
			rt := rtt.builtin_type_for(.array, key)
			rt.ident = ts.ident(base) // `[]T` like `$typeof` i.e. not the type
			rt.elem = elem
			return rt
		}
		.map_type {
			rt := rtt.builtin_type_for(.map, key)
			rt.ident = ts.ident(base) // `#[K]V` like `$typeof` i.e. not the type
			rt.elem = rtt.register_type(rec.data.mp.value_type)
			rt.map_key = rtt.register_type(rec.data.mp.key_type)
			return rt
		}
		.fn_type {
			if rec.data.fnt.is_c_abi {
				// `@[c_abi]` C function pointer (no `context`)
				return RtType{
					kind:  .ptr
					ident: key
					size:  u32(dl.pointer_size)
					align: u32(dl.pointer_align)
				}
			}
			return RtType{
				kind:  .fn
				ident: key
				size:  u32(dl.pointer_size)
				align: u32(dl.pointer_align)
			}
		}
		.nil_type {
			return RtType{
				kind:  .nil
				ident: w.c_builtin_nil_ident
				size:  u32(dl.pointer_size)
				align: u32(dl.pointer_align)
			}
		}
		.void_type {
			return RtType{
				kind:  .void
				ident: w.c_builtin_void_ident
			}
		}
		else {
			panic('(${@code.file}:${@code.line}) can not describe "${ts.ident(base)}" at runtime, it should have been resolved before this point')
		}
	}
	return RtType{}
}

fn (rtt &RtTypeTable) register_string_fields() []RtField {
	sf := rtt.string_fields()
	out :: rtt.register_fields(sf, w.c_global_ident)
	sf.free()
	return out
}

fn (rtt &RtTypeTable) string_fields() []types.TypeField {
	ts := rtt.types_reg
	str_tid :: ts.add(types.TypeRec{
		kind: .primitive
		refs: 1
		data: types.TypeData{
			prim: types.PrimData{prim: .u8}
		}
	})
	len_tid :: ts.add_primitive(.u32)
	fields := []types.TypeField{cap: 2, @allocator: rtt.allocator}
	fields << types.TypeField{ident: w.c_string_str_field, tid: str_tid}
	fields << types.TypeField{ident: w.c_string_len_field, tid: len_tid}
	return fields
}

// register_fields registers `fields` and their C-ABI offsets.
fn (rtt &RtTypeTable) register_fields(fields []types.TypeField, scope_id string) []RtField {
	ts := rtt.types_reg
	resolved := []types.TypeField{cap: fields.len, @allocator: rtt.allocator}
	for f in fields {
		resolved << types.TypeField{
			ident: f.ident
			tid:   rtt.resolve_type_refs(f.tid, scope_id)
		}
	}
	offsets := rtt.layout.field_offsets(ts, resolved, rtt.allocator)
	out := []RtField{cap: fields.len, @allocator: rtt.allocator}
	for i, f in fields {
		out << RtField{
			name:    f.ident
			type_id: rtt.register_type(resolved[i].tid)
			offset:  u32(offsets[i])
		}
	}
	resolved.free()
	offsets.free()
	return out
}

// scope_id_of returns the scope id a type reference should be looked up in.
fn scope_id_of(ts &types.Types, t types.TypeId) string {
	rec :: ts.get(t)
	if rec.kind == .deferred || rec.kind == .tref {
		return rec.data.type_name.scope_id
	}
	return w.c_global_ident
}

// resolve_type_refs returns `t` with type references resolved.
fn (rtt &RtTypeTable) resolve_type_refs(t types.TypeId, scope_id string) types.TypeId {
	if rtt.resolve == nil {
		return t
	}
	return rtt.resolve(rtt.resolve_ctx, t, scope_id)
}

// builtin_type_for describes the builtin `array`/`map` type backing a `[]T`/`#[K]V` value.
fn (rtt &RtTypeTable) builtin_type_for(kind RtKind, key string) RtType {
	ts := rtt.types_reg
	decl := if kind == .array { rtt.builtin_array } else { rtt.builtin_map }
	if decl == 0 {
		panic('(${@code.file}:${@code.line}) RtTypeTable.builtin_${kind} not set. Compiler should have provided this type...')
	}

	resolved := rtt.resolved_type(ts.unwrap_alias(decl), w.c_global_ident)
	rrec :: ts.get(resolved)
	if rrec.kind != .struct_type {
		panic('(${@code.file}:${@code.line}) builtin ${kind} type is "${ts.ident(resolved)}", expected "struct"')
	}
	return RtType{
		kind:   kind
		ident:  key
		size:   u32(rtt.layout.size_of(ts, resolved))
		align:  u32(rtt.layout.align_of(ts, resolved))
		fields: rtt.register_fields(rrec.data.st.fields, rrec.data.st.scope_id)
	}
}

// resolved_type returns the resolved type of `types_type`.
fn (rtt &RtTypeTable) resolved_type(types_type types.TypeId, scope_id string) types.TypeId {
	if rtt.resolve == nil {
		return types_type
	}
	ts := rtt.types_reg
	rec :: ts.get(types_type)
	if rec.kind == .struct_type || rec.kind == .union_type {
		fields := []types.TypeField{cap: rec.data.st.fields.len, @allocator: rtt.types_reg.allocator}
		for f in rec.data.st.fields {
			fields << types.TypeField{
				ident: f.ident
				tid:   rtt.resolve(rtt.resolve_ctx, f.tid, scope_id)
			}
		}
		return ts.add(types.TypeRec{
			kind: rec.kind
			data: types.TypeData{
				st: types.StructData{
					ident:    rec.data.st.ident
					scope_id: rec.data.st.scope_id
					fields:   fields
				}
			}
		})
	}
	return types_type
}

// type_key returns the registered key of `t`.
fn (rtt &RtTypeTable) type_key(t types.TypeId) string {
	ts := rtt.types_reg
	al := context.@allocator
	refs := ts.refs(t)
	if refs > 0 {
		amp :: '&'.repeat(refs, al)
		inner := rtt.type_key(ts.with_refs(t, 0))
		r := '${amp}${inner}'@(al)
		al.free(amp.str)
		al.free(inner.str)
		return r
	}
	base := ts.unwrap_alias(ts.unwrap_option_result(ts.unwrap_alias(t)))
	if ts.refs(base) > 0 {
		return rtt.type_key(base)
	}
	rec := ts.get(base)
	match rec.kind {
		.primitive {
			return 'p:${rec.data.prim.prim.name()}'@(al)
		}
		.rune_type {
			return w.c_builtin_rune_ident.clone(al)
		}
		.string_type {
			return w.c_builtin_string_ident.clone(al)
		}
		.nil_type {
			return w.c_builtin_nil_ident.clone(al)
		}
		.void_type {
			return w.c_builtin_void_ident.clone(al)
		}
		.struct_type {
			if rec.data.st.scope_id != '' {
				return '${rec.data.st.scope_id}.${rec.data.st.ident}'@(al)
			}
			return 'struct:${rec.data.st.ident}'@(al)
		}
		.union_type {
			if rec.data.st.scope_id != '' {
				return '${rec.data.st.scope_id}.${rec.data.st.ident}'@(al)
			}
			return 'union:${rec.data.st.ident}'@(al)
		}
		.enum_type {
			if rec.data.en.scope_id != '' {
				return '${rec.data.en.scope_id}.${rec.data.en.ident}'@(al)
			}
			return 'enum:${rec.data.en.ident}'@(al)
		}
		.array {
			inner := rtt.type_key(rec.data.wrap.value_type)
			r := '[]${inner}'@(al)
			al.free(inner.str)
			return r
		}
		.fixed_array {
			inner :: rtt.type_key(rec.data.fa.value_type)
			r := '[${rec.data.fa.len}]${inner}'@(al)
			al.free(inner.str)
			return r
		}
		.map_type {
			kk :: rtt.type_key(rec.data.mp.key_type)
			vk :: rtt.type_key(rec.data.mp.value_type)
			r :: '#[${kk}]${vk}'@(al)
			al.free(kk.str)
			al.free(vk.str)
			return r
		}
		.fn_type {
			if rec.data.fnt.is_c_abi {
				return 'c_fn:${rec.data.fnt.params.len}'@(al)
			}
			return 'fn:${rec.data.fnt.params.len}'@(al)
		}
		else {
			return ts.ident(base).clone(al)
		}
	}
	return ts.ident(base).clone(al)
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
pub fn (rtt &RtTypeTable) restore(entries []RtType, keys []string) {
	rtt.types.free()
	rtt.types = entries.clone(rtt.allocator)
	for key, _ in rtt.by_key {
		if key.len > 0 {
			rtt.allocator.free(key.str)
		}
	}
	rtt.by_key.clear()
	for i, key in keys {
		if key != '' {
			rtt.by_key[key.clone(rtt.allocator)] = u16(i)
		}
	}
}

// free frees the table resources.
pub fn (rtt &RtTypeTable) free() {
	for rt in rtt.types {
		rt.fields.free()
	}
	rtt.types.free()
	for key, _ in rtt.by_key {
		if key.len > 0 {
			rtt.allocator.free(key.str)
		}
	}
	rtt.by_key.free()
	if rtt.resolve_ctx == nil {
		rtt.layout.foreign.free()
	}
}

pub fn (rtt &RtTypeTable) set_builtin_types(array_tid types.TypeId, map_tid types.TypeId) {
	rtt.builtin_array = array_tid
	rtt.builtin_map = map_tid
	rtt.layout.set_builtin_types(rtt.types_reg, array_tid, map_tid)
}
