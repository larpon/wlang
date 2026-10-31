// NOTE: types_test_helpers.w is meant to help test types and scopes the W compiler registers
$import mem
$import w
$import w.code
$import w.facts
$import w.types

c_types_arena_cap :: u64(64 * 1024 * 1024)
c_main_scope_id :: '${w.c_global_ident}.${w.c_main_fn_ident}'

struct TypeCheck {
	scope_id               string = c_main_scope_id // scope the lookup starts in
	ident                  string
	expected_kind          facts.ObjKind = .var_obj
	expected_type_ident    string
	expected_hints         w.Hints = .all // checked for vars only
	expected_decl_scope_id string = c_main_scope_id
	expected_type_desc     string // not checked if empty
}

// type_desc returns `id` as W source.
fn type_desc(ts &types.Types, id types.TypeId) string {
	return type_desc_at(ts, id, false)
}

// type_desc_at is `type_desc` that describes a declared type as `tref(...)` if `is_nested`.
fn type_desc_at(ts &types.Types, id types.TypeId, is_nested bool) string {
	rec := ts.get(id)
	if is_nested {
		refs := '&'.repeat(rec.refs, context.temp_allocator)
		match rec.kind {
			.struct_type, .union_type {
				return '${refs}tref(${rec.data.st.scope_id}.${rec.data.st.ident})'@temp
			}
			.enum_type {
				return '${refs}tref(${rec.data.en.scope_id}.${rec.data.en.ident})'@temp
			}
			.alias_type {
				return '${refs}tref(${rec.data.al.scope_id}.${rec.data.al.ident})'@temp
			}
			else {}
		}
	}
	refs := ''
	for _ in 0..rec.refs {
		refs = '${refs}&'@temp
	}
	if rec.kind == .alias_type {
		return '${refs}alias ${rec.data.al.ident} = ${type_desc_at(ts, rec.data.al.value_type, true)}'@temp
	}
	if rec.kind == .tref || rec.kind == .deferred {
		kind := if rec.kind == .tref { 'tref' } else { 'deferred' }
		return '${refs}${kind}(${rec.data.type_name.scope_id}.${rec.data.type_name.ident})'@temp
	}
	if rec.kind == .struct_type || rec.kind == .union_type {
		keyword := if rec.kind == .struct_type { 'struct' } else { 'union' }
		fields := ''
		for _, f in rec.data.st.fields {
			fields = '${fields} ${f.ident} ${type_desc_at(ts, f.tid, true)}'@temp
		}
		return '${refs}${keyword} ${rec.data.st.scope_id}.${rec.data.st.ident} {${fields} }'@temp
	}
	if rec.kind == .fn_type {
		params := ''
		for i, p in rec.data.fnt.params {
			sep := if i > 0 { ', ' } else { '' }
			name := if p.ident != '' { '${p.ident} '@temp } else { '' }
			params = '${params}${sep}${name}${type_desc_at(ts, p.tid, true)}'@temp
		}
		if rec.data.fnt.return_type == types.c_tid_nothing || ts.is_void(rec.data.fnt.return_type) {
			return '${refs}fn (${params})'@temp
		}
		return '${refs}fn (${params}) ${type_desc_at(ts, rec.data.fnt.return_type, true)}'@temp
	}
	return ts.ident(id)
}

// expect_types compiles `source` and asserts every check in `checks`.
fn expect_types(source string, checks []TypeCheck) {
	arena := mem.make_arena(cap: c_types_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	compiled := code.compile(input: w.Input{source: source, type: .code}, allocator: a) or {
		panic('compile of `${source}` failed: ${err.msg()}')
	}
	defer {
		compiled.free()
	}
	f := compiled.facts
	for _, check in checks {
		ref := f.find_object(check.ident, check.scope_id)
		assert ref.found(), '`${check.ident}` not found from `${check.scope_id}` in `${source}`'
		assert f.scopes[ref.si].name == check.expected_decl_scope_id, '`${check.ident}` in `${source}`'
		obj := f.object_at(ref.si, ref.oi)
		tid := f.object_tid(ref, facts.FindConfig{}) // resolve var `tref`
		assert obj.kind == check.expected_kind, '`${check.ident}` in `${source}`'
		assert compiled.types_reg.ident(tid) == check.expected_type_ident, '`${check.ident}` in `${source}`'
		if check.expected_type_desc != '' {
			assert type_desc(compiled.types_reg, tid) == check.expected_type_desc, '`${check.ident}` in `${source}`'
		}
		if check.expected_kind == facts.ObjKind.var_obj {
			assert obj.hints == check.expected_hints, '`${check.ident}` in `${source}`'
		}
	}
}
