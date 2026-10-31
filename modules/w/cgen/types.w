// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import w
$import w.ast
$import w.types

// resolve_type resolves `Deferred`/`TRef` placeholders to their concrete type via facts.
fn (g &Gen) resolve_type(t types.TypeId) types.TypeId {
	rec := g.types_reg.rec_ref(t)
	match rec.kind {
		.deferred, .tref {
			// TODO: this should NOT be needed:
			// panic('${@FILE_LINE} all types should be fully resolved at this point FIX ME')
			to := g.facts.find_type(rec.data.type_name.ident, rec.data.type_name.scope_id, skip_type_scopes: true)
			if to > 0 {
				return g.resolve_type(g.types_reg.with_refs(to, rec.refs))
			}
			return t
		}
		else {
			return t
		}
	}
}

fn (g &Gen) unalias_type(t types.TypeId) types.TypeId {
	resolved := g.resolve_type(t)
	rec := g.types_reg.get(resolved)
	if rec.kind == .alias_type {
		target := g.unalias_type(rec.data.al.value_type)
		return g.types_reg.with_refs(target, g.types_reg.get(target).refs + rec.refs)
	}
	return resolved
}

// member_prefix returns C code `left` followed by `.` or `->` for a member access, dereferencing all but one ref.
fn (g &Gen) member_prefix(left string, left_t types.TypeId) string {
	al := g.allocator
	refs := g.types_reg.refs(g.unalias_type(left_t))
	if refs == 0 {
		return '(${left}).'@(al)
	}
	return '(${'*'.repeat(refs - 1, al)}(${left}))->'@(al)
}

fn (g &Gen) fixed_array_name(fa types.TypeId) string {
	al := g.allocator
	rec := g.types_reg.get(fa)
	elem := g.unalias_type(rec.data.fa.value_type)
	n := if rec.data.fa.len < 0 { 0 } else { rec.data.fa.len }
	name := 'w_fa_${mangle('', g.c_type(elem), al)}_${n}'@(al)
	if !g.emitted[name] {
		g.emitted[name] = true
		g.ensure_type_emitted(elem)
		elem_c := g.c_type(elem)
		g.types_b.writeln('typedef struct ${name} { ${elem_c} data[${n}]; } ${name};')
	}
	return name
}

fn (g &Gen) type_c_name(ident string) string {
	// `@[foreign]` and `@[typedef]` types keep their C name (no `w_` mangling)
	if g.foreign_types[ident] || g.typedef_types[ident] {
		g.mark_foreign_type_lib_used(ident)
		return g.foreign_c_names[ident] or { ident }
	}
	return g.mangled_type(ident)
}

fn (g &Gen) mark_foreign_type_lib_used(ident string) {
	if lib := g.foreign_type_libs[ident] {
		g.used_foreign_libs[lib] = true
	}
}

fn (g &Gen) collect_clashing_type_names() {
	al := g.allocator
	scopes := #[string]#[string]bool{@allocator: al}
	saved_ai_7 := g.ai
	for ai_idx_7, ai in g.all_asts {
		g.set_ai(ai_idx_7)
		for _, sid in ai.body {
			stmt := g.a.stmt(sid)
			ident := match stmt.kind {
				.struct_decl { g.a.struct_decl_data(stmt).ident }
				.enum_decl { g.a.enum_decl_data(stmt).ident }
				.alias_decl { stmt.data.alias_decl.ident }
				else { '' }
			}
			if ident == '' {
				continue
			}
			scope_id := match stmt.kind {
				.struct_decl { g.a.struct_decl_data(stmt).scope_id }
				.enum_decl { g.a.enum_decl_data(stmt).scope_id }
				else { stmt.data.alias_decl.scope_id }
			}
			if stmt.kind == .struct_decl {
				if w.is_builtin_type_ident(ident) || g.foreign_types[ident] || g.typedef_types[ident] {
					continue
				}
			} else if w.is_builtin_type_ident(ident) {
				continue
			}
			scopes[ident][scope_id] = true
		}
	}
	g.set_ai(saved_ai_7)
	for ident, scope_set in scopes {
		if scope_set.len > 1 {
			g.clashing_type_names[ident] = true
		}
	}
	for _, scope_set in scopes {
		scope_set.free()
	}
	scopes.free()

	saved_ai_8 := g.ai
	for ai_idx_8, ai in g.all_asts {
		g.set_ai(ai_idx_8)
		for _, sid in ai.body {
			stmt := g.a.stmt(sid)
			if stmt.kind == .struct_decl {
				sd := g.a.struct_decl_data(stmt)
				if !g.clashing_type_names[sd.ident] {
					continue
				}
				key := '${sd.ident}|${sd.scope_id}'@(al)
				if key !in g.clash_c_names {
					g.clash_c_names[key] = g.mangled_type('${sd.scope_id}.${sd.ident}')
				}
			}
			if stmt.kind == .alias_decl {
				ad := stmt.data.alias_decl
				if !g.clashing_type_names[ad.ident] {
					continue
				}
				key := g.alias_key(ad.ident, ad.target_tid)
				if key !in g.clash_c_names {
					g.clash_c_names[key] = g.mangled_type('${ad.scope_id}.${ad.ident}')
				}
			}
		}
	}
	g.set_ai(saved_ai_8)
}

// alias_key returns the `clash_c_names` key of an `alias`.
fn (g &Gen) alias_key(ident string, target types.TypeId) string {
	return '${ident}#alias:${g.types_reg.ident(g.resolve_type(target))}'@(g.allocator)
}

// alias_c_name returns the C typedef name of an `alias`.
fn (g &Gen) alias_c_name(ident string, target types.TypeId) string {
	if !g.clashing_type_names[ident] {
		return g.mangled_type(ident)
	}
	return g.clash_c_names[g.alias_key(ident, target)] or { g.mangled_type(ident) }
}

fn (g &Gen) clash_safe_c_name(ident string, t types.TypeId) string {
	trec := g.types_reg.get(t)
	if trec.kind == .alias_type {
		return g.alias_c_name(ident, trec.data.al.value_type)
	}
	if g.foreign_types[ident] || g.typedef_types[ident] {
		g.mark_foreign_type_lib_used(ident)
		return g.foreign_c_names[ident] or { ident }
	}
	resolved := g.resolve_type(t)
	rrec := g.types_reg.get(resolved)
	if rrec.kind == .enum_type {
		return g.enum_c_name(ident, rrec.data.en.scope_id)
	}
	if !g.clashing_type_names[ident] {
		return g.mangled_type(ident)
	}
	if rrec.kind != .struct_type && rrec.kind != .union_type {
		panic('(${@code.file}:${@code.line}) "${ident}" resolved to a "${g.types_reg.ident(resolved)}", not a struct or union')
	}
	key := '${ident}|${rrec.data.st.scope_id}'
	if key !in g.clash_c_names {
		panic('(${@code.file}:${@code.line}) no C name of the clashing type "${ident}" declared in "${rrec.data.st.scope_id}"')
	}
	name := g.clash_c_names[key]
	context.@allocator.free(key.str)
	return name
}

// enum_c_name returns the C name of the enum `ident` declared in `scope_id`.
fn (g &Gen) enum_c_name(ident string, scope_id string) string {
	al := g.allocator
	if !g.clashing_type_names[ident] {
		return g.mangled_type(ident)
	}
	key := '${scope_id}|${ident}'@(al)
	if cached := g.enum_c_names[key] {
		return cached
	}
	name := g.mangled_type(ident)
	if _ := g.enum_decl_in(ident, scope_id) {
		name = g.mangled_type('${scope_id}.${ident}')
	}
	g.enum_c_names[key] = name
	return name
}

// enum_decl_in returns the enum `ident` declared in `scope_id`.
fn (g &Gen) enum_decl_in(ident string, scope_id string) ?&ast.EnumDeclData {
	saved_ai_9 := g.ai
	defer {
		g.set_ai(saved_ai_9)
	}
	for ai_idx_9, ai in g.all_asts {
		g.set_ai(ai_idx_9)
		for _, sid in ai.body {
			stmt := g.a.stmt(sid)
			if stmt.kind == .enum_decl && g.a.enum_decl_data(stmt).ident == ident
				&& g.a.enum_decl_data(stmt).scope_id == scope_id {
				return g.a.enum_decl_data(stmt)
			}
		}
	}
	g.set_ai(saved_ai_9)
	return none
}

// C99 keywords that are *valid* W field idents but *invalid* C field names
c_field_keywords :: [29]string{
	'auto',
	'break',
	'case',
	'const',
	'continue',
	'default',
	'do',
	'double',
	'else',
	'extern',
	'float',
	'for',
	'goto',
	'if',
	'inline',
	'long',
	'register',
	'restrict',
	'return',
	'short',
	'signed',
	'sizeof',
	'static',
	'switch',
	'typedef',
	'unsigned',
	'void',
	'volatile',
	'while',
}

// c_field returns the C safe field name for `ident` (e.g. `@allocator` -> `allocator`).
fn c_field(ident string, al mem.Allocator) string {
	bare := if ident.starts_with('@') { w.str_view(ident, 1, int(ident.len)) } else { ident }
	// C keywords are short
	if bare.len <= 8 && bare in c_field_keywords {
		return '${bare}_'@(al)
	}
	return bare
}

fn mangle_op_segments(s string, al mem.Allocator) string {
	parts := s.split('.', al)
	out := strings.new_builder(int(s.len) + 8, al)
	for i, part in parts {
		if i > 0 {
			out.write_byte(`.`)
		}
		word := match part {
			'==' { '__op_eq' }
			'!=' { '__op_ne' }
			'<' { '__op_lt' }
			'<=' { '__op_le' }
			'>' { '__op_gt' }
			'>=' { '__op_ge' }
			else { part }
		}
		out.write_string(word)
	}
	for _, part in parts {
		al.free(part.str)
	}
	parts.free()
	joined := out.clone(al)
	out.free()
	return joined
}

// mangled_var is `mangle(c_prefix_var, s)`, made once per name.
fn (g &Gen) mangled_var(s string) string {
	if s in g.var_mangles {
		return g.var_mangles[s]
	}
	m := mangle(c_prefix_var, s, g.allocator)
	g.var_mangles[s] = m
	return m
}

// mangled_type is `mangle(c_prefix_type, s)`, made once per name.
fn (g &Gen) mangled_type(s string) string {
	if s in g.type_mangles {
		return g.type_mangles[s]
	}
	m := mangle(c_prefix_type, s, g.allocator)
	g.type_mangles[s] = m
	return m
}

fn mangle(prefix string, s_in string, al mem.Allocator) string {
	s := if s_in.contains('=') || s_in.contains('!') || s_in.contains('<') || s_in.contains('>') {
		mangle_op_segments(s_in, al)
	} else {
		s_in
	}
	out := strings.new_builder(int(s.len) + int(prefix.len), al)
	out.write_string(prefix)
	start := 0
	if s.starts_with('global.') {
		out.write_byte(`g`)
		start = 6
	}
	for i := start; i < int(s.len); i++ {
		c := s.at(i)
		if (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`) || c == `_` {
			out.write_byte(c)
		} else {
			out.write_byte(`_`)
		}
	}
	mangled := out.clone(al)
	out.free()
	return mangled
}

// add_global_c_name gives the global `key` (`<scope_id>.<ident>`) a unique C name.
fn (g &Gen) add_global_c_name(key string) {
	if key in g.global_c_names {
		return
	}
	al := g.allocator
	base := mangle(c_prefix_global, key, al)
	name := base
	for n := 1; name in g.global_c_keys; n++ {
		name = '${base}_${n}'@(al)
	}
	g.global_c_names[key] = name
	g.global_idents[key.all_after_last('.', g.allocator)] = true
	g.global_c_keys[name] = key
}

// unique_fn_c_name returns the unique C name of the fn `key`.
// The returned string may have a `_<n>` suffix if another function with the same exists.
fn (g &Gen) unique_fn_c_name(key string) string {
	if key in g.fn_c_names {
		return g.fn_c_names[key]
	}
	al := g.allocator
	base := mangle(c_prefix_fn, key, al)
	name := base
	for n := 1; name in g.fn_c_keys; n++ {
		name = '${base}_${n}'@(al)
	}
	k := key.clone(al)
	g.fn_c_names[k] = name
	g.fn_c_keys[name] = k
	return name
}

fn c_prim(t types.Prim) string {
	return match t {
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
		else { panic('(${@code.file}:${@code.line}) no C type for primitive "${types.prim_name(t)}"') }
	}
}

fn (g &Gen) c_type(t_in types.TypeId) string {
	al := g.allocator
	t := g.resolve_type(t_in)
	refs := g.types_reg.refs(t)
	stars := '*'.repeat(refs, al)
	base := g.types_reg.with_refs(t, 0)
	rec := g.types_reg.get(base)
	bare := match rec.kind {
		.primitive {
			c_prim(rec.data.prim.prim)
		}
		.void_type {
			c_ty_void
		}
		.nil_type {
			c_ty_void
		}
		.string_type {
			c_ty_string
		}
		.rune_type {
			c_ty_u32
		}
		.struct_type, .union_type {
			g.clash_safe_c_name(rec.data.st.ident, base)
		}
		.enum_type {
			g.clash_safe_c_name(rec.data.en.ident, base)
		}
		.alias_type {
			g.alias_c_name(rec.data.al.ident, rec.data.al.value_type)
		}
		.array {
			c_ty_array
		}
		.map_type {
			c_ty_map
		}
		.fn_type {
			// A bare function pointer type; callers needing a named declarator use c_fnptr.
			g.fnptr_type(base, '')
		}
		.ffi_lib {
			c_ty_void
		}
		.option, .result {
			g.c_type(rec.data.wrap.value_type)
		}
		.fixed_array {
			g.fixed_array_name(base)
		}
		else {
			panic('(${@code.file}:${@code.line}) no C type for "${g.types_reg.ident(base)}" kind ${int(rec.kind)}')
		}
	}
	if rec.kind == .fn_type {
		return g.fnptr_type(base, stars)
	}
	if refs == 0 {
		return bare
	}
	return '${bare}${stars}'@(al)
}

fn (g &Gen) fnptr_type(ft types.TypeId, name string) string {
	al := g.allocator
	rec := g.types_reg.get(ft)
	// implicit `context` is first param
	params := strings.new_builder(64, al)
	params.write_string('${c_ty_context}*')
	for _, p in rec.data.fnt.params {
		// NOTE: Should match `effective_param_type` value `array`/`map` params are (C) pointers
		pt := if p.is_variadic { p.tid } else { g.promote_ref_param_type(p.tid) }
		params.write_string(', ')
		params.write_string(g.c_type(pt))
	}
	declarator := '(*${name})(${params.clone(al)})'@(al)
	params.free()
	rt := rec.data.fnt.return_type
	if rt == types.c_tid_nothing {
		return '${c_ty_void} ${declarator}'@(al)
	}
	returned := g.types_reg.unwrap_alias(g.resolve_type(rt))
	if g.types_reg.kind_of(returned) == .fn_type {
		return g.fnptr_type(returned, declarator)
	}
	if is_opt_res(g.types_reg, returned) {
		return '${g.result_type_name(g.types_reg.unwrap_option_result(returned))} ${declarator}'@(al)
	}
	return '${g.c_type(rt)} ${declarator}'@(al)
}

fn (g &Gen) c_ptr_type(t_in types.TypeId) string {
	t := g.resolve_type(t_in)
	base := g.types_reg.unwrap_alias(t)
	if !g.types_reg.is_ref(t) && g.types_reg.kind_of(base) == .fn_type {
		return g.fnptr_type(base, '*')
	}
	return '${g.c_type(t)}*'@(g.allocator)
}

fn (g &Gen) c_decl(t_in types.TypeId, name string) string {
	t := g.resolve_type(t_in)
	base := g.types_reg.unwrap_alias(t)
	if !g.types_reg.is_ref(t) && g.types_reg.kind_of(base) == .fn_type {
		return g.fnptr_type(base, name)
	}
	return '${g.c_type(t)} ${name}'@(g.allocator)
}

fn (g &Gen) emit_alias(s ast.Stmt) {
	ad := s.data.alias_decl
	name := g.alias_c_name(ad.ident, ad.target_tid)
	if g.emitted[name] {
		return
	}
	g.emitted[name] = true
	tt := ad.target_tid
	g.ensure_type_emitted(tt)
	base := g.types_reg.unwrap_alias(g.resolve_type(tt))
	if !g.types_reg.is_ref(tt) && g.types_reg.kind_of(base) == .fn_type {
		decl := g.fnptr_type(base, name)
		g.types_b.writeln('typedef ${decl};')
		return
	}
	target_c := g.c_type(tt)
	g.types_b.writeln('typedef ${target_c} ${name};')
}

fn (g &Gen) emit_enum(s ast.Stmt) {
	al := g.allocator
	ed := g.a.enum_decl_data(s)
	foreign := g.foreign_types[ed.ident]
	prefix := g.enum_c_name(ed.ident, ed.scope_id)
	name := if foreign { ed.ident } else { prefix }
	if g.emitted[prefix] {
		return
	}
	g.emitted[prefix] = true
	if foreign {
		g.mark_foreign_type_lib_used(ed.ident)
	} else {
		g.types_b.writeln('typedef ${c_prim(ed.as_prim)} ${name};')
	}

	type_obj := g.facts.find_type(ed.ident, ed.scope_id)
	if type_obj > 0 {
		resolved := g.facts.resolve_type(type_obj, ed.scope_id, ptr: false, alias: true)
		rrec := g.types_reg.get(resolved)
		if rrec.kind == .enum_type {
			for _, f in rrec.data.en.enum_fields {
				g.types_b.writeln('#define ${prefix}_${f.ident} ((${name})${f.value})')
			}
			return
		}
	}
	next := i64(0)
	for _, f in ed.enum_fields {
		val := next
		if f.value_id != ast.c_nothing {
			ve := g.a.expr(f.value_id)
			if ve.kind == .basic_lit && ve.data.lit.lit_kind == .integer {
				val = ve.data.lit.value.i64()
			}
		}
		g.types_b.writeln('#define ${prefix}_${f.ident} ((${name})${val})')
		next = val + 1
	}
	_ = al
}

fn (g &Gen) typedef_tag(ident string) string {
	return g.mangled_type(ident)
}

fn (g &Gen) emit_struct_or_union_type(s ast.Stmt) {
	sd := g.a.struct_decl_data(s)
	if g.foreign_types[sd.ident] {
		g.emit_foreign_layout_asserts(s)
		return
	}
	name := if g.typedef_types[sd.ident] {
		g.typedef_tag(sd.ident)
	} else {
		g.clash_safe_c_name(sd.ident, ast.struct_decl_type(g.types_reg, sd))
	}
	if g.emitted[name] {
		return
	}
	g.emitted[name] = true
	g.struct_depth++
	for _, f in sd.struct_fields {
		g.ensure_field_type_emitted(f.tid)
	}
	keyword := if sd.is_union { c_kw_union } else { c_kw_struct }
	g.types_b.writeln('${keyword} ${name} {')
	if sd.struct_fields.len == 0 {
		g.types_b.writeln('\tchar __empty;') // C forbids empty structs
	}
	for _, f in sd.struct_fields {
		decl := g.c_decl(f.tid, c_field(f.ident, g.allocator))
		g.types_b.writeln('\t${decl};')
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

fn (g &Gen) ensure_field_type_emitted(t_in types.TypeId) {
	t := g.resolve_type(t_in)
	if !g.types_reg.is_ref(t) {
		rec := g.types_reg.get(g.types_reg.with_refs(t, 0))
		if rec.kind == .array {
			g.elem_types << rec.data.wrap.value_type
			g.emit_type_by_ident(w.c_builtin_array_ident, '')
			return
		}
		if rec.kind == .map_type {
			g.elem_types << rec.data.mp.key_type
			g.elem_types << rec.data.mp.value_type
			g.emit_type_by_ident(w.c_builtin_map_ident, '')
			return
		}
	}
	g.ensure_type_emitted(t)
}

// emit_layout_asserts let the C compiler check `target.DataLayout` agrees with the real C ABI.
// This is useful for checking memory layout in both the VM and C backends (C error - is likely also a VM error)
// TODO: does this need to be hidden behind `$if !prod`??
fn (g &Gen) emit_layout_asserts(s ast.Stmt, keyword string, name string) {
	sd := g.a.struct_decl_data(s)
	if sd.struct_fields.len == 0 {
		return
	}
	al := g.allocator
	fields := []types.TypeField{cap: sd.struct_fields.len, @allocator: g.types_reg.allocator}
	for _, f in sd.struct_fields {
		ft := g.facts.resolve_type(f.tid, w.c_global_ident, ptr: false, alias: true, nested: true)
		if g.types_reg.is_unknown(ft) || g.types_reg.has_deferred(ft) {
			return
		}
		fields << types.TypeField{
			ident: f.ident
			tid:   ft
		}
	}
	// NOTE: port: the host builds a by-value `types.Struct`/`types.Union` here
	types_type := g.types_reg.add(types.TypeRec{
		kind: if sd.is_union { types.TypeKind.union_type } else { types.TypeKind.struct_type }
		data: types.TypeData{
			st: types.StructData{
				ident:    sd.ident
				scope_id: sd.scope_id
				fields:   fields
			}
		}
	})
	g.types_b.writeln('_Static_assert(sizeof(${keyword} ${name}) == ${g.layout.size_of(g.types_reg, types_type)}, "W DataLayout size disagrees with the C ABI for `${sd.ident}`");')
	if sd.is_union {
		return
	}
	offsets := g.layout.field_offsets(g.types_reg, fields, al)
	for i, f in fields {
		g.types_b.writeln('_Static_assert(offsetof(${keyword} ${name}, ${c_field(f.ident, al)}) == ${offsets[i]}, "W DataLayout offset disagrees with the C ABI for `${sd.ident}.${f.ident}`");')
	}
}

// emit_foreign_layout_asserts let C compiler check the `@[size]`/`@[align]` from a `@[foreign; size: X; align: Y]` attribute.
// TODO: does this need to be hidden behind `$if !prod`??
fn (g &Gen) emit_foreign_layout_asserts(s ast.Stmt) {
	al := g.allocator
	sd := g.a.struct_decl_data(s)
	size_attr := sd.attributes.get(w.c_attr_size) or { return }
	size := ast.expr_literal_string(g.a.expr(size_attr.value)) or { return }
	name := g.type_c_name(sd.ident)
	assert_key := '__layout_asserts_${sd.ident}'@(al)
	if g.emitted[assert_key] {
		return
	}
	g.emitted[assert_key] = true
	g.types_b.writeln('_Static_assert(sizeof(${name}) == ${size}, "`@[${w.c_attr_size}]` disagrees with the real C size of `${sd.ident}`");')
	if align_attr := sd.attributes.get(w.c_attr_align) {
		if align := ast.expr_literal_string(g.a.expr(align_attr.value)) {
			g.types_b.writeln('_Static_assert(_Alignof(${name}) == ${align}, "`@[${w.c_attr_align}]` disagrees with the real C alignment of `${sd.ident}`");')
		}
	}
	if sd.is_union {
		return
	}
	fields := []types.TypeField{cap: sd.struct_fields.len, @allocator: g.types_reg.allocator}
	for _, f in sd.struct_fields {
		ft := g.facts.resolve_type(f.tid, w.c_global_ident, ptr: false, alias: true, nested: true)
		if g.types_reg.is_unknown(ft) || g.types_reg.has_deferred(ft) {
			return
		}
		fields << types.TypeField{
			ident: f.ident
			tid:   ft
		}
	}
	offsets := g.layout.field_offsets(g.types_reg, fields, al)
	for i, f in fields {
		g.types_b.writeln('_Static_assert(offsetof(${name}, ${c_field(f.ident, al)}) == ${offsets[i]}, "`${sd.ident}.${f.ident}` is not at the offset the C type has it at - a `@[${w.c_attr_foreign}]` mirror must be a prefix of the C type");')
	}
}

fn (g &Gen) ensure_type_emitted(t_in types.TypeId) {
	t := g.resolve_type(t_in)
	if g.types_reg.is_ref(t) {
		return
	}
	base := g.types_reg.with_refs(t, 0)
	rec := g.types_reg.get(base)
	match rec.kind {
		.struct_type, .union_type {
			g.emit_type_by_ident(rec.data.st.ident, rec.data.st.scope_id)
		}
		.enum_type {
			g.emit_enum_by_ident(rec.data.en.ident, rec.data.en.scope_id)
		}
		.alias_type {
			g.ensure_type_emitted(rec.data.al.value_type)
			g.emit_alias_by_ident(rec.data.al.ident)
		}
		.fn_type {
			if rec.data.fnt.return_type != types.c_tid_nothing {
				g.ensure_type_emitted(rec.data.fnt.return_type)
				// `w_res_*` typedef of fn pointer option/result return
				resolved_rt := g.types_reg.unwrap_alias(g.resolve_type(rec.data.fnt.return_type))
				if is_opt_res(g.types_reg, resolved_rt) {
					g.result_type_name(g.types_reg.unwrap_option_result(resolved_rt))
				}
			}
			for _, p in rec.data.fnt.params {
				g.ensure_type_emitted(p.tid)
			}
		}
		.array {
			g.ensure_type_emitted(rec.data.wrap.value_type)
			g.emit_type_by_ident(w.c_builtin_array_ident, '')
		}
		.map_type {
			g.ensure_type_emitted(rec.data.mp.key_type)
			g.ensure_type_emitted(rec.data.mp.value_type)
			g.emit_type_by_ident(w.c_builtin_map_ident, '')
		}
		.fixed_array {
			g.ensure_type_emitted(rec.data.fa.value_type)
			_ = g.fixed_array_name(base)
		}
		.string_type {
			g.emit_type_by_ident(w.c_builtin_string_ident, '')
		}
		else {}
	}
}

// emit_type_by_ident emits the struct/union `ident` declared in `scope_id`.
fn (g &Gen) emit_type_by_ident(ident string, scope_id string) {
	for _, scoped in [2]bool{true, false} {
		if scoped && scope_id == '' {
			continue
		}
		saved_ai_10 := g.ai
		defer {
			g.set_ai(saved_ai_10)
		}
		for i, ai in g.all_asts {
			g.set_ai(i)
			for _, sid in ai.body {
				if g.a.stmt_kind(sid) != .struct_decl {
					continue
				}
				sref := g.a.stmt_ref(sid)
				if g.a.struct_decl_data(*sref).ident == ident && (!scoped || g.a.struct_decl_data(*sref).scope_id == scope_id) {
					stmt := *sref
					saved := g.ai
					g.set_ai(i)
					g.emit_struct_or_union_type(stmt)
					g.set_ai(saved)
					return
				}
			}
		}
		g.set_ai(saved_ai_10)
	}
}

// emit_enum_by_ident emits the enum `ident` declared in `scope_id`, see `emit_type_by_ident`.
fn (g &Gen) emit_enum_by_ident(ident string, scope_id string) {
	for _, scoped in [2]bool{true, false} {
		if scoped && scope_id == '' {
			continue
		}
		saved_ai_11 := g.ai
		defer {
			g.set_ai(saved_ai_11)
		}
		for i, ai in g.all_asts {
			g.set_ai(i)
			for _, sid in ai.body {
				stmt := g.a.stmt(sid)
				if stmt.kind == .enum_decl && g.a.enum_decl_data(stmt).ident == ident
					&& (!scoped || g.a.enum_decl_data(stmt).scope_id == scope_id) {
					saved := g.ai
					g.set_ai(i)
					g.emit_enum(stmt)
					g.set_ai(saved)
					return
				}
			}
		}
		g.set_ai(saved_ai_11)
	}
}

fn (g &Gen) emit_alias_by_ident(ident string) {
	saved_ai_12 := g.ai
	defer {
		g.set_ai(saved_ai_12)
	}
	for i, ai in g.all_asts {
		g.set_ai(i)
		for _, sid in ai.body {
			stmt := g.a.stmt(sid)
			if stmt.kind == .alias_decl && stmt.data.alias_decl.ident == ident {
				saved := g.ai
				g.set_ai(i)
				g.emit_alias(stmt)
				g.set_ai(saved)
				return
			}
		}
	}
	g.set_ai(saved_ai_12)
}
