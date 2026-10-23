// NOTE: types_test_helpers.w is meant to help test types and scopes the W compiler registers
$import mem
$import w
$import w.code
$import w.facts

c_types_arena_cap :: u64(64 * 1024 * 1024)
c_main_scope_id :: '${w.c_global_ident}.${w.c_main_fn_ident}'

struct TypeCheck {
	scope_id               string = c_main_scope_id // scope the lookup starts in
	ident                  string
	expected_kind          facts.ObjKind = .var_obj
	expected_type_ident    string
	expected_hints         w.Hints = .all // checked for vars only
	expected_decl_scope_id string = c_main_scope_id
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
		assert obj.kind == check.expected_kind, '`${check.ident}` in `${source}`'
		assert compiled.types_reg.ident(obj.tid) == check.expected_type_ident, '`${check.ident}` in `${source}`'
		if check.expected_kind == facts.ObjKind.var_obj {
			assert obj.hints == check.expected_hints, '`${check.ident}` in `${source}`'
		}
	}
}
