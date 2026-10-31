// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.types

// type_resolve returns `tid` with all parser type names in it replaced by declared types found from `scope_id`.
fn (c &Cat) type_resolve(tid types.TypeId, scope_id string, pos w.Pos) types.TypeId {
	if tid <= 0 {
		return tid
	}
	rec := c.ts.get(tid)
	match rec.kind {
		.deferred, .tref {
			type_ref := rec.data.type_name
			is_cacheable := type_ref.poly_args.len == 0 && c.poly_env == nil
			if is_cacheable && tid in c.resolved_parser_types {
				return c.resolved_parser_types[tid]
			}
			from := if type_ref.scope_id != '' { type_ref.scope_id } else { scope_id }
			found := c.find_type_by_name(type_ref, from, pos)
			if found <= 0 {
				return tid
			}
			resolved := c.ts.with_refs(found, c.ts.refs(found) + rec.refs)
			if is_cacheable {
				c.resolved_parser_types[tid] = resolved
			}
			return resolved
		}
		.poly_param {
			if poly_tid := c.poly_binding(rec.data.type_name.ident) {
				return c.ts.with_refs(poly_tid, c.ts.refs(poly_tid) + rec.refs)
			}
			return tid
		}
		.array, .option, .result {
			inner := c.type_resolve(rec.data.wrap.value_type, scope_id, pos)
			if inner == rec.data.wrap.value_type {
				return tid
			}
			return c.ts.add(types.TypeRec{
				kind: rec.kind
				refs: rec.refs
				data: types.TypeData{wrap: types.WrapData{value_type: inner}}
			})
		}
		.fixed_array {
			inner := c.type_resolve(rec.data.fa.value_type, scope_id, pos)
			length := rec.data.fa.len
			if length < 0 && rec.data.fa.len_expr != 0 {
				unit := c.unit_of_scope(scope_id)
				if c.is_array_len_from_run(unit, scope_id, ast.ExprId(rec.data.fa.len_expr)) {
					// length is known after `$run` runs, before code is checked
					deferred := c.ts.add(types.TypeRec{
						kind: .fixed_array
						refs: rec.refs
						data: types.TypeData{
							fa: types.FixedArrayData{
								value_type: inner
								len:        -1
								len_expr:   rec.data.fa.len_expr
							}
						}
					})
					c.run_array_lens << RunArrayLen{
						tid:      deferred
						unit:     unit
						scope_id: scope_id
						pos:      pos
					}
					return deferred
				}
				len_value := c.make_comptime_value_eval(unit, scope_id, rec.data.fa.len_expr, false) or {
					c.error_details('fixed-size array length is not a compile time constant'@error, pos, 'a length has to be a literal, a `::` constant, arithmetic of constants, or the `.len` of a constant')
					return 0
				}
				length = int(len_value.int_value)
				if length <= 0 {
					c.error('fixed array size must be greater than zero, got `${length}`'@error, pos)
					return 0
				}
			}
			if inner == rec.data.fa.value_type && length == rec.data.fa.len {
				return tid
			}
			return c.ts.add(types.TypeRec{
				kind: .fixed_array
				refs: rec.refs
				data: types.TypeData{
					fa: types.FixedArrayData{
						value_type: inner
						len:        length
						len_expr:   rec.data.fa.len_expr
					}
				}
			})
		}
		.map_type {
			key_tid := c.type_resolve(rec.data.mp.key_type, scope_id, pos)
			value_tid := c.type_resolve(rec.data.mp.value_type, scope_id, pos)
			if key_tid == rec.data.mp.key_type && value_tid == rec.data.mp.value_type {
				return tid
			}
			return c.ts.add(types.TypeRec{
				kind: .map_type
				refs: rec.refs
				data: types.TypeData{mp: types.MapData{key_type: key_tid, value_type: value_tid}}
			})
		}
		.fn_type {
			changed := false
			params := []types.ParamRec{cap: int(rec.data.fnt.params.len), @allocator: c.ts.allocator}
			for _, param in rec.data.fnt.params {
				param_tid := c.type_resolve(param.tid, scope_id, pos)
				changed = changed || param_tid != param.tid
				params << types.ParamRec{
					ident:       param.ident
					tid:         param_tid
					is_variadic: param.is_variadic
				}
			}
			return_tid := c.type_resolve(rec.data.fnt.return_type, scope_id, pos)
			if !changed && return_tid == rec.data.fnt.return_type {
				params.free()
				return tid
			}
			return c.ts.add_fn_like(tid, params, return_tid, rec.refs)
		}
		else {
			return tid
		}
	}
}

// find_type_by_name returns declared type of parser type name `type_ref` seen from scope `from`, or 0 after an error.
fn (c &Cat) find_type_by_name(type_ref types.TypeNameData, from string, pos w.Pos) types.TypeId {
	sym := Sym{}
	found := false
	if type_ref.poly_args.len == 0 && !type_ref.has_module_prefix {
		if poly_tid := c.poly_binding(type_ref.ident) {
			return poly_tid
		}
	}
	if type_ref.scope_id != '' {
		from = type_ref.scope_id
	}
	if type_ref.has_module_prefix || from.contains(w.c_scope_qualifier) {
		qualifier_index := from.index(w.c_scope_qualifier) or { -1 }
		if qualifier_index < 0 {
			c.error('unknown type `${type_ref.ident}`'@error, pos)
			return 0
		}
		mod := w.str_view(from, qualifier_index + 1, int(from.len))
		parent_scope := w.str_view(from, 0, qualifier_index)
		key := c.facts.module_key_of(mod, parent_scope) or {
			c.error('unknown module "${mod}", did you `\$import ${mod}`?'@error, pos)
			return 0
		}
		mod_unit := c.units[c.unit_index_by_key[key]]
		if type_ref.ident in mod_unit.syms {
			sym = mod_unit.syms[type_ref.ident]
			found = sym.kind == .type_decl
			if found && !sym.is_pub {
				c.error('`${mod}.${type_ref.ident}` is private to module `${mod}`. Make it `pub` to export it'@error, pos)
			}
		}
	} else {
		unit := c.unit_of_scope(from)
		// fns and variables with equal name like `rand.string()` are skipped
		if type_ref.ident in unit.syms && unit.syms[type_ref.ident].kind == .type_decl {
			sym = unit.syms[type_ref.ident]
			found = true
		} else if type_ref.ident in c.builtin.syms && c.builtin.syms[type_ref.ident].kind == .type_decl {
			sym = c.builtin.syms[type_ref.ident]
			found = true
		}
	}
	if !found {
		c.error('unknown ${c.unknown_type_usage} `${type_ref.ident}`${c.unknown_type_suffix}'@error, pos)
		return 0
	}
	if sym.is_poly {
		return c.poly_type_instance(sym, type_ref, from, pos)
	}
	if c.ts.kind_of(sym.tid) == .alias_type {
		c.resolve_alias(sym)
	}
	return sym.tid
}

// type_kind returns kind of `tid` with aliases followed.
@[inline]
fn (c &Cat) type_kind(tid types.TypeId) types.TypeKind {
	return c.ts.kind_of(c.type_of_unaliased(tid))
}

// type_prim returns primitive of `tid` with aliases followed, or `.unknown` for non primitives and references.
fn (c &Cat) type_prim(tid types.TypeId) types.Prim {
	if tid <= 0 {
		return .unknown
	}
	unaliased := c.type_of_unaliased(tid)
	rec := c.ts.rec_ref(unaliased)
	if rec.kind == .primitive && rec.refs == 0 {
		return rec.data.prim.prim
	}
	if rec.kind == .rune_type && rec.refs == 0 {
		return .u32
	}
	return .unknown
}

@[inline]
fn (c &Cat) type_ref_count(tid types.TypeId) int {
	if tid <= 0 {
		return 0
	}
	return c.ts.refs(tid)
}

// unaliased_ref_count returns reference count of `tid` with references of aliases added, `&PosRef` has 2.
@[inline]
fn (c &Cat) unaliased_ref_count(tid types.TypeId) int {
	return c.type_ref_count(c.type_of_unaliased(tid))
}

@[inline]
fn (c &Cat) is_untyped(tid types.TypeId) bool {
	return types.prim_is_untyped(c.type_prim(tid))
}

@[inline]
fn (c &Cat) is_string(tid types.TypeId) bool {
	if tid <= 0 {
		return false
	}
	unaliased := c.type_of_unaliased(tid)
	return c.ts.refs(unaliased) == 0 && (c.ts.kind_of(unaliased) == .string_type || c.ts.is_builtin_string(unaliased))
}

@[inline]
fn (c &Cat) is_bool(tid types.TypeId) bool {
	prim := c.type_prim(tid)
	return prim == .bool || prim == .untyped_bool
}

@[inline]
fn (c &Cat) is_integer(tid types.TypeId) bool {
	prim := c.type_prim(tid)
	return types.prim_is_integer(prim) || prim == .untyped_int || prim == .untyped_rune
}

@[inline]
fn (c &Cat) is_float(tid types.TypeId) bool {
	return c.type_ref_count(tid) == 0 && types.prim_is_float(c.type_prim(tid))
}

@[inline]
fn (c &Cat) is_number(tid types.TypeId) bool {
	return types.prim_is_number(c.type_prim(tid))
}

// type_of_default returns default type of untyped `tid`, e.g. `int` for an untyped int, otherwise `tid`.
fn (c &Cat) type_of_default(tid types.TypeId) types.TypeId {
	match c.type_prim(tid) {
		.untyped_int { return c.ts.add_primitive(.int) }
		.untyped_float { return c.ts.add_primitive(.f64) }
		.untyped_bool { return c.ts.add_primitive(.bool) }
		.untyped_rune { return c.ts.tid_rune() }
		else { return tid }
	}
}

// is_same_type returns `true` if `tid_a` and `tid_b` are equal types.
fn (c &Cat) is_same_type(tid_a types.TypeId, tid_b types.TypeId) bool {
	if tid_a == tid_b {
		return true
	}
	if tid_a <= 0 || tid_b <= 0 {
		return false
	}
	type_a := c.ts.get(tid_a)
	type_b := c.ts.get(tid_b)
	if type_a.refs != type_b.refs {
		return false
	}
	kind_a := type_a.kind
	kind_b := type_b.kind
	if (kind_a == .rune_type && kind_b == .alias_type && type_b.data.al.ident == w.c_builtin_rune_ident)
		|| (kind_b == .rune_type && kind_a == .alias_type && type_a.data.al.ident == w.c_builtin_rune_ident) {
		return true
	}
	if kind_a == .string_type && c.ts.is_builtin_string(tid_b) || kind_b == .string_type && c.ts.is_builtin_string(tid_a) {
		return true
	}
	if kind_a != kind_b {
		return false
	}
	match kind_a {
		.primitive {
			return type_a.data.prim.prim == type_b.data.prim.prim
		}
		.nil_type, .void_type, .string_type, .rune_type {
			return true
		}
		.struct_type, .union_type {
			return type_a.data.st.ident == type_b.data.st.ident && type_a.data.st.scope_id == type_b.data.st.scope_id
		}
		.enum_type {
			return type_a.data.en.ident == type_b.data.en.ident && type_a.data.en.scope_id == type_b.data.en.scope_id
		}
		.alias_type {
			return type_a.data.al.ident == type_b.data.al.ident && c.is_same_type(type_a.data.al.value_type, type_b.data.al.value_type)
		}
		.array, .option, .result {
			return c.is_same_type(type_a.data.wrap.value_type, type_b.data.wrap.value_type)
		}
		.fixed_array {
			return type_a.data.fa.len == type_b.data.fa.len && c.is_same_type(type_a.data.fa.value_type, type_b.data.fa.value_type)
		}
		.map_type {
			return c.is_same_type(type_a.data.mp.key_type, type_b.data.mp.key_type) && c.is_same_type(type_a.data.mp.value_type, type_b.data.mp.value_type)
		}
		.fn_type {
			params_a := type_a.data.fnt.params
			params_b := type_b.data.fnt.params
			if params_a.len != params_b.len
				|| !c.is_same_type_or_void(type_a.data.fnt.return_type, type_b.data.fnt.return_type) {
				return false
			}
			for i, param in params_a {
				if !c.is_same_type(param.tid, params_b[i].tid) {
					return false
				}
			}
			return true
		}
		.ffi_lib {
			return type_a.data.ffi.ident == type_b.data.ffi.ident
		}
		else {
			return false
		}
	}
}

@[inline]
fn (c &Cat) is_same_type_or_void(tid_a types.TypeId, tid_b types.TypeId) bool {
	is_void_a := tid_a <= 0 || c.ts.is_void(tid_a)
	is_void_b := tid_b <= 0 || c.ts.is_void(tid_b)
	if is_void_a || is_void_b {
		return is_void_a && is_void_b
	}
	return c.is_same_type(tid_a, tid_b)
}

// type_name returns W spelling of `tid` for error messages.
@[inline]
fn (c &Cat) type_name(tid types.TypeId) string {
	if tid <= 0 {
		return 'void'
	}
	return c.ts.ident(tid)
}

// cycle_error reports globals in `scope_id` with initializers using each other.
fn (c &Cat) cycle_error(scope_id string, pos w.Pos) {
	c.error('(${@code.file}:${@code.line}) circular dependency in "${scope_id}" is not allowed'@error, pos)
}

// type_resolve_in is `type_resolve` and reports unknown types as `unknown <usage> \`T\`<suffix>`.
fn (c &Cat) type_resolve_in(tid types.TypeId, from string, pos w.Pos, usage string, suffix string) types.TypeId {
	saved_usage := c.unknown_type_usage
	saved_suffix := c.unknown_type_suffix
	c.unknown_type_usage = usage
	c.unknown_type_suffix = suffix
	resolved := c.type_resolve(tid, from, pos)
	c.unknown_type_usage = saved_usage
	c.unknown_type_suffix = saved_suffix
	return resolved
}

// type_enum_name returns name of enum `tid`, prefixed by its module if declared in another module.
fn (c &Cat) type_enum_name(tid types.TypeId) string {
	rec := c.ts.get(c.type_of_unaliased(tid))
	scope := rec.data.en.scope_id
	if scope == c.fn_ctx.unit.scope_id || scope == w.c_global_ident || scope == '' {
		return rec.data.en.ident
	}
	return '${scope.all_after_last('.', c.allocator)}.${rec.data.en.ident}'@(c.allocator)
}

// type_source_name returns name of `tid` as written in source, e.g. `Box.<int>` or `chan int`.
fn (c &Cat) type_source_name(tid types.TypeId) string {
	if tid <= 0 {
		return 'void'
	}
	if elem := c.type_of_chan_elem(tid) {
		return 'chan ${c.type_source_name(elem)}'@(c.allocator)
	}
	base := c.type_of_declaration(tid)
	if base in c.struct_instances {
		inst := c.struct_instances[base]
		args := []string{cap: int(inst.env.tids.len), @allocator: c.allocator}
		for i, arg_tid in inst.env.tids {
			args << if inst.env.is_value[i] { '${inst.env.values[i]}'@(c.allocator) } else { c.type_source_name(arg_tid) }
		}
		refs := '&'.repeat(c.type_ref_count(tid), c.allocator)
		return '${refs}${inst.template_key.all_after_last('.', c.allocator)}.<${args.join(', ', c.allocator)}>'@(c.allocator)
	}
	return c.ts.ident(tid)
}

// type_of_struct returns struct or union type of `tid` with aliases followed, or 0.
// Strings, arrays and maps return their builtin struct types.
fn (c &Cat) type_of_struct(tid types.TypeId) types.TypeId {
	if tid <= 0 {
		return 0
	}
	base := c.ts.with_refs(c.type_of_unaliased(tid), 0)
	kind := c.ts.kind_of(base)
	if kind == .struct_type || kind == .union_type {
		return base
	}
	if kind == .string_type {
		return c.type_of_builtin('string')
	}
	if kind == .array {
		return c.type_of_builtin('array')
	}
	if kind == .map_type {
		return c.type_of_builtin('map')
	}
	return 0
}

// type_of_builtin returns type `ident` declared in builtin module, or 0.
fn (c &Cat) type_of_builtin(ident string) types.TypeId {
	if ident in c.builtin.syms {
		sym := c.builtin.syms[ident]
		if sym.kind == .type_decl {
			return sym.tid
		}
	}
	return 0
}

// type_of_field returns type of field `ident` of struct or union `struct_tid`, or `none`.
fn (c &Cat) type_of_field(struct_tid types.TypeId, ident string) ?types.TypeId {
	if struct_tid <= 0 {
		return none
	}
	// NOTE: struct copies made before fields were known have no fields, declared type has them
	rec := c.ts.get(c.type_of_declaration(struct_tid))
	for _, field in rec.data.st.fields {
		if field.ident == ident {
			return field.tid
		}
	}
	return none
}

// type_of_elem returns element type of array, fixed array, map or string `tid`, or 0.
fn (c &Cat) type_of_elem(tid types.TypeId) types.TypeId {
	unaliased := c.type_of_unaliased(tid)
	rec := c.ts.get(unaliased)
	match rec.kind {
		.array { return rec.data.wrap.value_type }
		.fixed_array { return rec.data.fa.value_type }
		.map_type { return rec.data.mp.value_type }
		.string_type { return c.ts.add_primitive(.u8) }
		else {}
	}
	if c.ts.is_builtin_string(unaliased) {
		return c.ts.add_primitive(.u8)
	}
	return 0
}

// type_fn_data returns fn type data of `tid` ignoring references, or `none` if it is not a fn type.
fn (c &Cat) type_fn_data(tid types.TypeId) ?types.FnData {
	if tid <= 0 {
		return none
	}
	unaliased := c.type_of_unaliased(tid)
	rec := c.ts.get(unaliased)
	if rec.kind != .fn_type {
		return none
	}
	return rec.data.fnt
}

// type_of_option_value returns value type of option or result `tid`, otherwise `tid`.
fn (c &Cat) type_of_option_value(tid types.TypeId) types.TypeId {
	if tid <= 0 {
		return tid
	}
	rec := c.ts.get(tid)
	if rec.kind == .option || rec.kind == .result {
		return rec.data.wrap.value_type
	}
	return tid
}

@[inline]
fn (c &Cat) is_option_or_result(tid types.TypeId) bool {
	if tid <= 0 {
		return false
	}
	kind := c.ts.kind_of(tid)
	return kind == .option || kind == .result
}

// type_identity_key returns `<kind>:<scope>.<ident>` of struct, union or enum `rec`, or `''`.
fn (c &Cat) type_identity_key(rec types.TypeRec) string {
	allocator := c.allocator
	return match rec.kind {
		.struct_type, .union_type { 's:${rec.data.st.scope_id}.${rec.data.st.ident}'@(allocator) }
		.enum_type { 'e:${rec.data.en.scope_id}.${rec.data.en.ident}'@(allocator) }
		else { '' }
	}
}

// type_register_declared saves `tid` as declared type of its struct, union or enum.
fn (c &Cat) type_register_declared(tid types.TypeId) {
	key := c.type_identity_key(c.ts.get(tid))
	if key != '' {
		c.declared_types_by_key[key] = tid
	}
}

// refresh_ref_copies updates copies of declared types, like `&T` made before fields of `T` were resolved,
// with data of declared type. Alias copies get data of their declared alias.
fn (c &Cat) refresh_ref_copies() {
	for i := c.refreshed_upto; i < int(c.ts.recs.len); i++ {
		rec := c.ts.recs[i]
		if rec.kind == .alias_type {
			if rec.data.al.value_type != 0 || i in c.alias_scope {
				continue
			}
			if base := c.type_of_alias(rec.data.al.ident) {
				updated := rec
				updated.data = c.ts.recs[base].data
				c.ts.recs[i] = updated
			}
			continue
		}
		key := c.type_identity_key(rec)
		if key == '' || key !in c.declared_types_by_key {
			continue
		}
		base := c.declared_types_by_key[key]
		if base == i {
			continue
		}
		updated := rec
		updated.data = c.ts.recs[base].data
		c.ts.recs[i] = updated
	}
	c.refreshed_upto = int(c.ts.recs.len)
}

// type_of_alias returns declared alias `ident` if exactly one exists, or `none`.
fn (c &Cat) type_of_alias(ident string) ?types.TypeId {
	found := types.TypeId(-1)
	for tid, _ in c.alias_scope {
		if c.ts.recs[tid].data.al.ident == ident {
			if found >= 0 {
				return none
			}
			found = tid
		}
	}
	if found < 0 {
		return none
	}
	return found
}

// alias_decl_scope returns scope id of declaration of alias `alias_tid` or of its original.
fn (c &Cat) alias_decl_scope(alias_tid types.TypeId) string {
	rec := c.ts.get(alias_tid)
	if rec.data.al.scope_id != '' {
		return rec.data.al.scope_id
	}
	for tid, scope in c.alias_scope {
		other := c.ts.recs[tid]
		if other.data.al.ident == rec.data.al.ident && c.is_same_type(other.data.al.value_type, rec.data.al.value_type) {
			return scope
		}
	}
	return w.c_global_ident
}

// type_of_declaration returns declared type of struct, union or enum `tid`, otherwise `tid` without references.
fn (c &Cat) type_of_declaration(tid types.TypeId) types.TypeId {
	if tid <= 0 {
		return tid
	}
	if int(tid) < int(c.declared_types_by_tid.len) && c.declared_types_by_tid[int(tid)] > 0 {
		return c.declared_types_by_tid[int(tid)]
	}
	key := c.type_identity_key(c.ts.get(tid))
	if key != '' && key in c.declared_types_by_key {
		declared := c.declared_types_by_key[key]
		for int(c.declared_types_by_tid.len) <= int(tid) {
			c.declared_types_by_tid << 0
		}
		c.declared_types_by_tid[int(tid)] = declared
		return declared
	}
	return c.ts.with_refs(tid, 0)
}

// type_of_ref returns `tid` with one more reference.
@[inline]
fn (c &Cat) type_of_ref(tid types.TypeId) types.TypeId {
	return c.ts.with_refs(tid, c.type_ref_count(tid) + 1)
}

// type_of_unaliased returns `tid` with aliases followed and references kept, `&Alias` becomes `&Target`.
fn (c &Cat) type_of_unaliased(tid types.TypeId) types.TypeId {
	if tid <= 0 {
		return tid
	}
	rec := c.ts.rec_ref(tid)
	if rec.kind != .alias_type {
		return tid
	}
	inner := c.type_of_unaliased(rec.data.al.value_type)
	if rec.refs == 0 {
		return inner
	}
	return c.ts.with_refs(inner, c.type_ref_count(inner) + rec.refs)
}
