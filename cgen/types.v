// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import w
import w.ast
import w.types
import w.facts as _ { ScopeKey }

// resolve_type resolves `Deferred`/`TRef` placeholders to their concrete type via facts.
fn (g &Gen) resolve_type(t types.Type) types.Type {
	match t {
		types.Deferred {
			// TODO: this should NOT be needed:
			// panic('${@FILE_LINE} all types should be fully resolved at this point FIX ME')
			to, _ := g.facts.find_type(t.ident, ScopeKey.from_id(t.scope_id), skip_type_scopes: true)
			if rt := to {
				return g.resolve_type(rt.with_refs(t.refs))
			}
			return t
		}
		types.TRef {
			to, _ := g.facts.find_type(t.ident, ScopeKey.from_id(t.scope_id))
			if rt := to {
				return g.resolve_type(rt.with_refs(t.refs))
			}
			return t
		}
		else {
			return t
		}
	}
}

fn (g &Gen) unalias_type(t types.Type) types.Type {
	resolved := g.resolve_type(t)
	if resolved is types.Alias {
		target := g.resolve_type(resolved.target_type)
		return target.with_refs(target.refs() + resolved.refs)
	}
	return resolved
}

fn (mut g Gen) fixed_array_name(fa types.FixedArray) string {
	elem := g.unalias_type(fa.value_type)
	n := if fa.len < 0 { 0 } else { fa.len }
	name := 'w_fa_${mangle('', g.c_type(elem))}_${n}'
	if !g.emitted[name] {
		g.emitted[name] = true
		g.ensure_type_emitted(elem)
		g.types_b.writeln('typedef struct ${name} { ${g.c_type(elem)} data[${n}]; } ${name};')
	}
	return name
}

fn (mut g Gen) type_c_name(ident string) string {
	// `@[foreign]` and `@[typedef]` types keep their C name (no `w_` mangling)
	if g.foreign_types[ident] || g.typedef_types[ident] {
		g.mark_foreign_type_lib_used(ident)
		return g.foreign_c_names[ident] or { ident }
	}
	return mangle(c_prefix_type, ident)
}

fn (mut g Gen) mark_foreign_type_lib_used(ident string) {
	if lib := g.foreign_type_libs[ident] {
		g.used_foreign_libs[lib] = true
	}
}

fn (mut g Gen) collect_clashing_type_names() {
	mut scopes := map[string]map[string]bool{}
	for ai in g.all_asts {
		for sid in ai.body {
			stmt := ai.stmt(sid)
			if stmt is ast.UnionOrStructDeclStmt {
				ident := stmt.ident
				if w.is_builtin_type_ident(ident) || g.foreign_types[ident]
					|| g.typedef_types[ident] {
					continue
				}
				scopes[ident][stmt.scope_id] = true
			}
			if stmt is ast.EnumDeclStmt {
				if w.is_builtin_type_ident(stmt.ident) {
					continue
				}
				scopes[stmt.ident][stmt.scope_id] = true
			}
			if stmt is ast.AliasDeclStmt {
				if w.is_builtin_type_ident(stmt.ident) {
					continue
				}
				scopes[stmt.ident][stmt.scope_id] = true
			}
		}
	}
	for ident, scope_set in scopes {
		if scope_set.len > 1 {
			g.clashing_type_names[ident] = true
		}
	}

	for ai in g.all_asts {
		for sid in ai.body {
			stmt := ai.stmt(sid)
			if stmt is ast.UnionOrStructDeclStmt {
				if !g.clashing_type_names[stmt.ident] {
					continue
				}
				key := '${stmt.ident}|${stmt.scope_id}'
				if key !in g.clash_c_names {
					g.clash_c_names[key] = mangle(c_prefix_type, '${stmt.scope_id}.${stmt.ident}')
				}
			}
			if stmt is ast.AliasDeclStmt {
				if !g.clashing_type_names[stmt.ident] {
					continue
				}
				key := g.alias_key(stmt.ident, stmt.target_type)
				if key !in g.clash_c_names {
					g.clash_c_names[key] = mangle(c_prefix_type, '${stmt.scope_id}.${stmt.ident}')
				}
			}
		}
	}
}

// alias_key returns the `clash_c_names` key of an `alias`.
fn (g &Gen) alias_key(ident string, target types.Type) string {
	return '${ident}#alias:${g.resolve_type(target).ident(ptr: true)}'
}

// alias_c_name returns the C typedef name of an `alias`.
fn (mut g Gen) alias_c_name(ident string, target types.Type) string {
	if !g.clashing_type_names[ident] {
		return mangle(c_prefix_type, ident)
	}
	return g.clash_c_names[g.alias_key(ident, target)] or { mangle(c_prefix_type, ident) }
}

fn (mut g Gen) clash_safe_c_name(ident string, t types.Type) string {
	if t is types.Alias {
		return g.alias_c_name(ident, t.target_type)
	}
	if g.foreign_types[ident] || g.typedef_types[ident] {
		g.mark_foreign_type_lib_used(ident)
		return g.foreign_c_names[ident] or { ident }
	}
	resolved := g.resolve_type(t)
	if resolved is types.Enum {
		return g.enum_c_name(ident, resolved.scope_id)
	}
	if !g.clashing_type_names[ident] {
		return mangle(c_prefix_type, ident)
	}
	scope_id := match resolved {
		types.Struct { resolved.scope_id }
		types.Union { resolved.scope_id }
		else { panic('(${@FILE_LINE}) "${ident}" resolved to a "${resolved.type_name()}", not a struct or union') }
	}
	return g.clash_c_names['${ident}|${scope_id}'] or {
		panic('(${@FILE_LINE}) no C name of the clashing type "${ident}" declared in "${scope_id}"')
	}
}

// enum_c_name returns the C name of the enum `ident` declared in `scope_id`.
fn (mut g Gen) enum_c_name(ident string, scope_id string) string {
	if !g.clashing_type_names[ident] {
		return mangle(c_prefix_type, ident)
	}
	key := '${scope_id}|${ident}'
	if cached := g.enum_c_names[key] {
		return cached
	}
	mut name := mangle(c_prefix_type, ident)
	if _ := g.enum_decl_in(ident, scope_id) {
		name = mangle(c_prefix_type, '${scope_id}.${ident}')
	}
	g.enum_c_names[key] = name
	return name
}

// enum_decl_in returns the enum `ident` declared in `scope_id`.
fn (g &Gen) enum_decl_in(ident string, scope_id string) ?ast.EnumDeclStmt {
	for ai in g.all_asts {
		for sid in ai.body {
			stmt := ai.stmt(sid)
			if stmt is ast.EnumDeclStmt && stmt.ident == ident && stmt.scope_id == scope_id {
				return stmt
			}
		}
	}
	return none
}

// C99 keywords that are *valid* W field idents but *invalid* C field names
const c_field_keywords = ['auto', 'break', 'case', 'const', 'continue', 'default', 'do', 'double',
	'else', 'extern', 'float', 'for', 'goto', 'if', 'inline', 'long', 'register', 'restrict',
	'return', 'short', 'signed', 'sizeof', 'static', 'switch', 'typedef', 'unsigned', 'void',
	'volatile', 'while']!

// c_field returns the C safe field name for `ident` (e.g. `@allocator` -> `allocator`).
fn c_field(ident string) string {
	bare := ident.trim_string_left('@')
	if bare in c_field_keywords {
		return '${bare}_'
	}
	return bare
}

const c_op_mangle_words = {
	'==': '__op_eq'
	'!=': '__op_ne'
	'<':  '__op_lt'
	'<=': '__op_le'
	'>':  '__op_gt'
	'>=': '__op_ge'
}

fn mangle_op_segments(s string) string {
	mut parts := s.split('.')
	for i, part in parts {
		if word := c_op_mangle_words[part] {
			parts[i] = word
		}
	}
	return parts.join('.')
}

fn mangle(prefix string, s_in string) string {
	s := if s_in.contains_any('=!<>') { mangle_op_segments(s_in) } else { s_in }
	mut out := []u8{cap: s.len + prefix.len}
	for c in prefix {
		out << c
	}
	mut start := 0
	if s.starts_with('global.') {
		out << `g`
		start = 6
	}
	for c in s[start..] {
		if (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`) || c == `_` {
			out << c
		} else {
			out << `_`
		}
	}
	return out.bytestr()
}

// unique_fn_c_name returns the unique C name of the fn `key`.
// The returned string may have a `_<n>` suffix if another function with the same exists.
fn (mut g Gen) unique_fn_c_name(key string) string {
	if name := g.fn_c_names[key] {
		return name
	}
	base := mangle(c_prefix_fn, key)
	mut name := base
	for n := 1; name in g.fn_c_keys; n++ {
		name = '${base}_${n}'
	}
	g.fn_c_names[key] = name
	g.fn_c_keys[name] = key
	return name
}

// add_global_c_name gives the global `key` (`<scope_id>.<ident>`) a unique C name.
fn (mut g Gen) add_global_c_name(key string) {
	if key in g.global_c_names {
		return
	}
	base := mangle(c_prefix_global, key)
	mut name := base
	for n := 1; name in g.global_c_keys; n++ {
		name = '${base}_${n}'
	}
	g.global_c_names[key] = name
	g.global_c_keys[name] = key
}

fn c_prim(t w.Type) string {
	return match t {
		.void { c_ty_void }
		.bool, .untyped_bool { c_ty_bool }
		.char { c_ty_char }
		.i8 { c_ty_i8 }
		.i16 { c_ty_i16 }
		.i32, .int, .untyped_int { c_ty_i32 }
		.i64 { c_ty_i64 }
		.isize { c_ty_isize }
		.u8 { c_ty_u8 }
		.u16 { c_ty_u16 }
		.u32 { c_ty_u32 }
		.u64 { c_ty_u64 }
		.usize { c_ty_usize }
		.f32 { c_ty_f32 }
		.f64, .untyped_float { c_ty_f64 }
		.untyped_rune { c_ty_u32 }
		else { panic('(${@FILE_LINE}) no C type for primitive "${t}"') }
	}
}

fn (mut g Gen) c_type(t_in types.Type) string {
	t := g.resolve_type(t_in)
	refs := t.refs()
	mut stars := ''
	for _ in 0 .. refs {
		stars += '*'
	}
	base := t.with_refs(0)
	bare := match base {
		types.Primitive {
			c_prim(base.type)
		}
		types.Void {
			c_ty_void
		}
		types.Nil {
			c_ty_void
		}
		types.String {
			c_ty_string
		}
		types.Rune {
			c_ty_u32
		}
		types.Struct {
			g.clash_safe_c_name(base.ident, base)
		}
		types.Union {
			g.clash_safe_c_name(base.ident, base)
		}
		types.Enum {
			g.clash_safe_c_name(base.ident, base)
		}
		types.Alias {
			g.alias_c_name(base.ident, base.target_type)
		}
		types.Array {
			c_ty_array
		}
		types.Map {
			c_ty_map
		}
		types.FnType {
			// A bare function pointer type; callers needing a named declarator use c_fnptr.
			g.fnptr_type(base, '')
		}
		types.FFILib {
			c_ty_void
		}
		types.OptionType, types.ResultType {
			g.c_type(base.value_type)
		}
		types.FixedArray {
			g.fixed_array_name(base)
		}
		else {
			panic('(${@FILE_LINE}) no C type for "${base.type_name()}" ${base.debug()}')
		}
	}
	if base is types.FnType {
		return g.fnptr_type(base, stars)
	}
	return bare + stars
}

fn (mut g Gen) fnptr_type(ft types.FnType, name string) string {
	// implicit `context` is first param
	mut params := ['${c_ty_context}*']
	for p in ft.params {
		// NOTE: Should match `effective_param_type` value `array`/`map` params are (C) pointers
		pt := if p.is_variadic { p.type } else { g.promote_ref_param_type(p.type) }
		params << g.c_type(pt)
	}
	declarator := '(*${name})(${params.join(', ')})'
	rt := ft.return_type.get() or { return '${c_ty_void} ${declarator}' }
	returned := g.resolve_type(rt).unwrap_alias()
	if returned is types.FnType {
		return g.fnptr_type(returned, declarator)
	}
	if is_opt_res(returned) {
		return '${g.result_type_name(returned.unwrap_option_result())} ${declarator}'
	}
	return '${g.c_type(rt)} ${declarator}'
}

fn (mut g Gen) c_ptr_type(t_in types.Type) string {
	t := g.resolve_type(t_in)
	base := t.unwrap_alias()
	if !t.is_ref() && base is types.FnType {
		return g.fnptr_type(base, '*')
	}
	return '${g.c_type(t)}*'
}

fn (mut g Gen) c_decl(t_in types.Type, name string) string {
	t := g.resolve_type(t_in)
	base := t.unwrap_alias()
	if !t.is_ref() && base is types.FnType {
		return g.fnptr_type(base, name)
	}
	return '${g.c_type(t)} ${name}'
}

fn (mut g Gen) emit_alias(s ast.AliasDeclStmt) {
	name := g.alias_c_name(s.ident, s.target_type)
	if g.emitted[name] {
		return
	}
	g.emitted[name] = true
	tt := s.target_type
	g.ensure_type_emitted(tt)
	base := tt.unwrap_alias()
	if !tt.is_ref() && base is types.FnType {
		g.types_b.writeln('typedef ${g.fnptr_type(base, name)};')
		return
	}
	g.types_b.writeln('typedef ${g.c_type(tt)} ${name};')
}

fn (mut g Gen) emit_enum(s ast.EnumDeclStmt) {
	foreign := g.foreign_types[s.ident]
	prefix := g.enum_c_name(s.ident, s.scope_id)
	name := if foreign { s.ident } else { prefix }
	if g.emitted[prefix] {
		return
	}
	g.emitted[prefix] = true
	if foreign {
		g.mark_foreign_type_lib_used(s.ident)
	} else {
		g.types_b.writeln('typedef ${c_prim(s.as_type)} ${name};')
	}

	type_opt, _ := g.facts.find_type(s.ident, ScopeKey.from_id(s.scope_id))
	if type_obj := type_opt {
		resolved := g.facts.resolve_type(type_obj, ScopeKey.from_id(s.scope_id), alias: true)
		if resolved is types.Enum {
			for f in resolved.fields {
				g.types_b.writeln('#define ${prefix}_${f.ident} ((${name})${f.value})')
			}
			return
		}
	}
	mut next := i64(0)
	for f in s.fields {
		mut val := next
		if f.value != ast.c_nothing {
			ve := g.a.expr(f.value)
			if ve is ast.BasicLitExpr && ve.kind == .integer {
				val = ve.value.i64()
			}
		}
		g.types_b.writeln('#define ${prefix}_${f.ident} ((${name})${val})')
		next = val + 1
	}
}

fn (g &Gen) typedef_tag(ident string) string {
	return mangle(c_prefix_type, ident)
}

fn (mut g Gen) emit_struct_or_union_type(s ast.UnionOrStructDeclStmt) {
	if g.foreign_types[s.ident] {
		g.emit_foreign_layout_asserts(s)
		return
	}
	name := if g.typedef_types[s.ident] {
		g.typedef_tag(s.ident)
	} else {
		g.clash_safe_c_name(s.ident, s.type())
	}
	if g.emitted[name] {
		return
	}
	g.emitted[name] = true
	g.struct_depth++
	for f in s.fields {
		g.ensure_field_type_emitted(f.type)
	}
	keyword := if s.is_union { c_kw_union } else { c_kw_struct }
	g.types_b.writeln('${keyword} ${name} {')
	if s.fields.len == 0 {
		g.types_b.writeln('\tchar __empty;') // C forbids empty structs
	}
	for f in s.fields {
		g.types_b.writeln('\t${g.c_decl(f.type, c_field(f.ident))};')
	}
	g.types_b.writeln('};')
	g.emit_layout_asserts(s, keyword, name)
	g.struct_depth--
	if g.struct_depth == 0 {
		for g.elem_types.len > 0 {
			g.ensure_type_emitted(g.elem_types.pop())
		}
	}
}

fn (mut g Gen) ensure_field_type_emitted(t_in types.Type) {
	t := g.resolve_type(t_in)
	if !t.is_ref() {
		base := t.with_refs(0)
		if base is types.Array {
			g.elem_types << base.value_type
			g.emit_type_by_ident(w.c_builtin_array_ident, '')
			return
		}
		if base is types.Map {
			g.elem_types << base.key_type
			g.elem_types << base.value_type
			g.emit_type_by_ident(w.c_builtin_map_ident, '')
			return
		}
	}
	g.ensure_type_emitted(t)
}

// emit_layout_asserts let the C compiler check `target.DataLayout` agrees with the real C ABI.
// This is useful for checking memory layout in both the VM and C backends (C error - is likely also a VM error)
// TODO: does this need to be hidden behind `$if !prod`??
fn (mut g Gen) emit_layout_asserts(s ast.UnionOrStructDeclStmt, keyword string, name string) {
	if s.fields.len == 0 {
		return
	}
	gkey := ScopeKey.from_id(w.c_global_ident)
	mut fields := []types.Field{cap: s.fields.len}
	for f in s.fields {
		ft := g.facts.resolve_type(f.type, gkey, nested: true, alias: true, ptr: false)
		if ft.is_unknown() || ft.has_deferred() {
			return
		}
		fields << types.Field{
			ident: f.ident
			type:  ft
		}
	}
	types_type := if s.is_union {
		types.Type(types.Union{
			ident:      s.ident
			scope_id:   s.scope_id
			is_foreign: s.attributes.has(w.c_attr_foreign)
			fields:     fields
		})
	} else {
		types.Type(types.Struct{
			ident:      s.ident
			scope_id:   s.scope_id
			is_foreign: s.attributes.has(w.c_attr_foreign)
			fields:     fields
		})
	}
	g.types_b.writeln('_Static_assert(sizeof(${keyword} ${name}) == ${g.layout.size_of(types_type)}, "W DataLayout size disagrees with the C ABI for `${s.ident}`");')
	if s.is_union {
		return
	}
	offsets := g.layout.field_offsets(fields.map(it.type))
	for i, f in fields {
		g.types_b.writeln('_Static_assert(offsetof(${keyword} ${name}, ${c_field(f.ident)}) == ${offsets[i]}, "W DataLayout offset disagrees with the C ABI for `${s.ident}.${f.ident}`");')
	}
}

// emit_foreign_layout_asserts let C compiler check the `@[size]`/`@[align]` from a `@[foreign; size: X; align: Y]` attribute.
// TODO: does this need to be hidden behind `$if !prod`??
fn (mut g Gen) emit_foreign_layout_asserts(s ast.UnionOrStructDeclStmt) {
	size_attr := s.attributes.get(w.c_attr_size) or { return }
	size := ast.expr_literal_string(g.a.expr(size_attr.value)) or { return }
	name := g.type_c_name(s.ident)
	assert_key := '__layout_asserts_${s.ident}'
	if g.emitted[assert_key] {
		return
	}
	g.emitted[assert_key] = true
	g.types_b.writeln('_Static_assert(sizeof(${name}) == ${size}, "`@[${w.c_attr_size}]` disagrees with the real C size of `${s.ident}`");')
	if align_attr := s.attributes.get(w.c_attr_align) {
		if align := ast.expr_literal_string(g.a.expr(align_attr.value)) {
			g.types_b.writeln('_Static_assert(_Alignof(${name}) == ${align}, "`@[${w.c_attr_align}]` disagrees with the real C alignment of `${s.ident}`");')
		}
	}
	if s.is_union {
		return
	}
	gkey := ScopeKey.from_id(w.c_global_ident)
	mut fields := []types.Field{cap: s.fields.len}
	for f in s.fields {
		ft := g.facts.resolve_type(f.type, gkey, nested: true, alias: true, ptr: false)
		if ft.is_unknown() || ft.has_deferred() {
			return
		}
		fields << types.Field{
			ident: f.ident
			type:  ft
		}
	}
	offsets := g.layout.field_offsets(fields.map(it.type))
	for i, f in fields {
		g.types_b.writeln('_Static_assert(offsetof(${name}, ${c_field(f.ident)}) == ${offsets[i]}, "`${s.ident}.${f.ident}` is not at the offset the C type has it at - a `@[${w.c_attr_foreign}]` mirror must be a prefix of the C type");')
	}
}

fn (mut g Gen) ensure_type_emitted(t_in types.Type) {
	t := g.resolve_type(t_in)
	if t.is_ref() {
		return
	}
	base := t.with_refs(0)
	match base {
		types.Struct {
			g.emit_type_by_ident(base.ident, base.scope_id)
		}
		types.Union {
			g.emit_type_by_ident(base.ident, base.scope_id)
		}
		types.Enum {
			g.emit_enum_by_ident(base.ident, base.scope_id)
		}
		types.Alias {
			g.ensure_type_emitted(base.target_type)
			g.emit_alias_by_ident(base.ident)
		}
		types.FnType {
			if rt := base.return_type.get() {
				g.ensure_type_emitted(rt)
				// `w_res_*` typedef of fn pointer option/result return
				resolved_rt := g.resolve_type(rt).unwrap_alias()
				if is_opt_res(resolved_rt) {
					g.result_type_name(resolved_rt.unwrap_option_result())
				}
			}
			for p in base.params {
				g.ensure_type_emitted(p.type)
			}
		}
		types.Array {
			g.ensure_type_emitted(base.value_type)
			g.emit_type_by_ident(w.c_builtin_array_ident, '')
		}
		types.Map {
			g.ensure_type_emitted(base.key_type)
			g.ensure_type_emitted(base.value_type)
			g.emit_type_by_ident(w.c_builtin_map_ident, '')
		}
		types.FixedArray {
			g.ensure_type_emitted(base.value_type)
			g.fixed_array_name(base)
		}
		types.String {
			g.emit_type_by_ident(w.c_builtin_string_ident, '')
		}
		else {}
	}
}

// emit_type_by_ident emits the struct/union `ident` declared in `scope_id`.
fn (mut g Gen) emit_type_by_ident(ident string, scope_id string) {
	for scoped in [true, false]! {
		if scoped && scope_id == '' {
			continue
		}
		for i, ai in g.all_asts {
			for sid in ai.body {
				stmt := ai.stmt(sid)
				if stmt is ast.UnionOrStructDeclStmt && stmt.ident == ident
					&& (!scoped || stmt.scope_id == scope_id) {
					saved := g.a
					unsafe {
						g.a = g.all_asts[i]
					}
					g.emit_struct_or_union_type(stmt)
					unsafe {
						g.a = saved
					}
					return
				}
			}
		}
	}
}

// emit_enum_by_ident emits the enum `ident` declared in `scope_id`, see `emit_type_by_ident`.
fn (mut g Gen) emit_enum_by_ident(ident string, scope_id string) {
	for scoped in [true, false]! {
		if scoped && scope_id == '' {
			continue
		}
		for i, ai in g.all_asts {
			for sid in ai.body {
				stmt := ai.stmt(sid)
				if stmt is ast.EnumDeclStmt && stmt.ident == ident
					&& (!scoped || stmt.scope_id == scope_id) {
					saved := g.a
					unsafe {
						g.a = g.all_asts[i]
					}
					g.emit_enum(stmt)
					unsafe {
						g.a = saved
					}
					return
				}
			}
		}
	}
}

fn (mut g Gen) emit_alias_by_ident(ident string) {
	for i, ai in g.all_asts {
		for sid in ai.body {
			stmt := ai.stmt(sid)
			if stmt is ast.AliasDeclStmt && stmt.ident == ident {
				saved := g.a
				unsafe {
					g.a = g.all_asts[i]
				}
				g.emit_alias(stmt)
				unsafe {
					g.a = saved
				}
				return
			}
		}
	}
}
