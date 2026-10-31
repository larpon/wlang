// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Generation of magic `.str()` methods

$import w
$import w.ast
$import w.facts
$import w.types

// gen_str_method returns generated `str()` method symbol of `tid` without references, or `none` if
// type can not have one.
fn (c &Cat) gen_str_method(tid types.TypeId) ?Sym {
	base := c.type_of_declaration(tid)
	rec := c.ts.get(base)
	if c.is_string(base) || rec.kind == .primitive || rec.kind == .rune_type || rec.kind == .void_type
		|| rec.kind == .fn_type || rec.kind == .nil_type {
		return none
	}
	key := c.gen_str_key(base)
	if key in c.gen_strs {
		return c.gen_strs[key]
	}
	scope := c.str_scope(base)
	base_name := c.type_name(base)
	source := c.str_source(base, base_name) or { return none }
	unit := c.unit_of_scope(scope)
	a := unit.code_ast
	stmts := c.parse_input(a, w.Input{source: '\$import mem\n${source}'@(c.allocator), type: .code}, scope) or {
		c.error('internal error: generated `str()` of `${base_name}` does not parse:\n${source}'@error, w.Pos{})
		return none
	}
	sym := Sym{}
	for _, sid in stmts {
		st := a.stmt(sid)
		if st.kind == .decl {
			a.body << sid
			if a == c.program.code_ast {
				c.added_fns[int(sid)] = true
			}
		}
		if st.kind == .decl && st.data.decl.value != ast.c_nothing && a.expr_kind(st.data.decl.value) == .fn_expr {
			fn_data := a.fn_data(a.expr(st.data.decl.value))
			c.declare_fn(c.unit_for_decl(unit, scope), sid, st.data.decl.value)
			str_method_key := c.method_key(facts.parent_scope_id(ast.fn_scope_id(c.ts, fn_data)), fn_data.value)
			if str_method_key in c.methods {
				sym = c.methods[str_method_key]
			}
		}
	}
	if sym.key == '' {
		return none
	}
	// also add it under instance key used by `find_method` for container methods
	if rec.kind == .array || rec.kind == .map_type || rec.kind == .fixed_array {
		instance_method_key := c.method_key('${scope}.${ast.instance_key_ident(c.ts, base)}'@(c.allocator), w.c_str_method)
		c.methods[instance_method_key] = sym
	}
	c.gen_strs[key] = sym
	c.gen_str_keys[sym.key] = true
	return sym
}

// gen_str_key returns cache key of generated `str()` of `tid`, made of its name and scope of its types.
fn (c &Cat) gen_str_key(tid types.TypeId) string {
	return '${c.ts.fqi(tid) or { '' }}|${c.type_name(tid)}|${c.str_scope(tid)}'@(c.allocator)
}

// str_scope returns scope of generated `str()` of `tid`, which is scope of `tid` or of its element type
// for containers.
fn (c &Cat) str_scope(tid types.TypeId) string {
	rec := c.ts.get(tid)
	match rec.kind {
		.struct_type, .union_type {
			return rec.data.st.scope_id
		}
		.enum_type {
			return rec.data.en.scope_id
		}
		.alias_type {
			return c.alias_decl_scope(tid)
		}
		.array, .option, .result {
			return c.str_scope(c.ts.with_refs(rec.data.wrap.value_type, 0))
		}
		.fixed_array {
			return c.str_scope(c.ts.with_refs(rec.data.fa.value_type, 0))
		}
		.map_type {
			value_scope := c.str_scope(c.ts.with_refs(rec.data.mp.value_type, 0))
			return if value_scope == w.c_global_ident { c.str_scope(c.ts.with_refs(rec.data.mp.key_type, 0)) } else { value_scope }
		}
		else {
			return w.c_global_ident
		}
	}
}

// str_source returns W source of `str()` method of type `tid` spelled `name`, or `none`.
fn (c &Cat) str_source(tid types.TypeId, name string) ?string {
	allocator := c.allocator
	rec := c.ts.get(tid)
	match rec.kind {
		.struct_type {
			body := "\tb := __sb_new(a)\n\t__sb_write(&b, '${rec.data.st.ident} {\\n')\n"@(allocator)
			for _, field in rec.data.st.fields {
				body = "${body}\t__sb_write(&b, '  ${field.ident}: ')\n${c.str_value_write('x.${field.ident}'@(allocator), field.tid, true)}\t__sb_write(&b, '\\n')\n"@(allocator)
			}
			body = "${body}\t__sb_write(&b, '}')\n\ts := __sb_finish(&b, a)\n\t__sb_free(&b)\n\treturn s\n"@(allocator)
			return 'fn (x &${name}) str(a mem.Allocator) string {\n${body}}\n'@(allocator)
		}
		.union_type {
			return "fn (x &${name}) str(a mem.Allocator) string {\n\treturn '${rec.data.st.ident}{...}'.clone(a)\n}\n"@(allocator)
		}
		.enum_type {
			arms := ''
			for i, field in rec.data.en.enum_fields {
				if !is_first_enum_value(rec.data.en.enum_fields, i) {
					continue
				}
				arms = "${arms}\t\t${field.value} { '.${field.ident}' }\n"@(allocator)
			}
			if rec.data.en.enum_fields.len == 0 {
				return "fn (x ${name}) str(a mem.Allocator) string {\n\treturn ''.clone(a)\n}\n"@(allocator)
			}
			return "fn (x ${name}) str(a mem.Allocator) string {\n\tn := i64(x)\n\ts := match n {\n${arms}\t\telse { '' }\n\t}\n\treturn s.clone(a)\n}\n"@(allocator)
		}
		.alias_type {
			inner := rec.data.al.value_type
			if c.type_prim(inner) != .unknown || c.ts.kind_of(inner) == .rune_type {
				return 'fn (x ${name}) str(a mem.Allocator) string {\n\treturn ${c.type_name(inner)}(x).str(a)\n}\n'@(allocator)
			}
			return none
		}
		.array, .fixed_array {
			elem_tid := c.type_of_elem(tid)
			return "fn (x ${name}) str(a mem.Allocator) string {\n\tb := __sb_new(a)\n\t__sb_write(&b, '[')\n\tfor i, e in x {\n\t\tif i > 0 {\n\t\t\t__sb_write(&b, ', ')\n\t\t}\n${c.str_value_write('e', elem_tid, false)}\t}\n\t__sb_write(&b, ']')\n\ts := __sb_finish(&b, a)\n\t__sb_free(&b)\n\treturn s\n}\n"@(allocator)
		}
		.map_type {
			key_tid := rec.data.mp.key_type
			value_tid := rec.data.mp.value_type
			return "fn (x ${name}) str(a mem.Allocator) string {\n\tb := __sb_new(a)\n\t__sb_write(&b, '#{')\n\tfirst := true\n\tfor k, v in x {\n\t\tif !first {\n\t\t\t__sb_write(&b, ', ')\n\t\t}\n\t\tfirst = false\n${c.str_value_write('k', key_tid, false)}\t\t__sb_write(&b, ': ')\n${c.str_value_write('v', value_tid, false)}\t}\n\t__sb_write(&b, '}')\n\ts := __sb_finish(&b, a)\n\t__sb_free(&b)\n\treturn s\n}\n"@(allocator)
		}
		else {
			return none
		}
	}
}

// str_value_write returns statements writing value `value_source` of type `tid` to string builder `b`.
// References of struct fields print as `<ptr>` if `in_struct`.
fn (c &Cat) str_value_write(value_source string, tid types.TypeId, in_struct bool) string {
	allocator := c.allocator
	if c.is_string(tid) {
		return "\t\t__sb_write(&b, '\\'')\n\t\t__sb_write(&b, ${value_source})\n\t\t__sb_write(&b, '\\'')\n"@(allocator)
	}
	if c.type_ref_count(tid) > 0 {
		base := c.ts.with_refs(tid, 0)
		kind := c.type_kind(base)
		if in_struct || (kind != .struct_type && kind != .union_type) || c.type_ref_count(tid) > 1 {
			ptr := if in_struct { '<ptr>' } else { '&' }
			if !in_struct {
				return "\t\tif ${value_source} == nil {\n\t\t\t__sb_write(&b, 'nil')\n\t\t} else {\n\t\t\t__sb_write_and_free(&b, ptr_str(${value_source}, a))\n\t\t}\n"@(allocator)
			}
			return "\t\tif ${value_source} == nil {\n\t\t\t__sb_write(&b, 'nil')\n\t\t} else {\n\t\t\t__sb_write(&b, '${ptr}')\n\t\t}\n"@(allocator)
		}
		return "\t\tif ${value_source} == nil {\n\t\t\t__sb_write(&b, 'nil')\n\t\t} else {\n\t\t\t__sb_write(&b, '&')\n\t\t\t__sb_write_and_free(&b, ${value_source}.str(a))\n\t\t}\n"@(allocator)
	}
	if c.type_kind(tid) == .fn_type {
		return "\t\t__sb_write(&b, 'fn')\n"@(allocator)
	}
	if in_struct {
		return '\t\t__sb_write_indented_and_free(&b, ${value_source}.str(a))\n'@(allocator)
	}
	return '\t\t__sb_write_and_free(&b, ${value_source}.str(a))\n'@(allocator)
}

// fmt_value returns a call formatting `id` of type `tid` by interpolation spec `fmt`, which is
// `[-][0][width][.prec][verb]`.
fn (c &Cat) fmt_value(id ast.ExprId, tid types.TypeId, fmt string, pos w.Pos) ast.ExprId {
	is_left_aligned := false
	is_zero_padded := false
	width := 0
	prec := -1
	verb := u8(0)
	i := u32(0)
	if i < fmt.len && fmt[i] == `-` {
		is_left_aligned = true
		i++
	}
	if i < fmt.len && fmt[i] == `0` {
		is_zero_padded = true
		i++
	}
	for i < fmt.len && fmt[i] >= `0` && fmt[i] <= `9` {
		width = width * 10 + int(fmt[i] - `0`)
		i++
	}
	if i < fmt.len && fmt[i] == `.` {
		i++
		prec = 0
		for i < fmt.len && fmt[i] >= `0` && fmt[i] <= `9` {
			prec = prec * 10 + int(fmt[i] - `0`)
			i++
		}
	}
	if i < fmt.len {
		verb = fmt[i]
	}
	allocator_arg := c.type_zero_value(c.allocator_type(), pos)
	width_arg := c.make_int(width, .int, pos)
	left_arg := c.make_bool(is_left_aligned, pos)
	zero_arg := c.make_bool(is_zero_padded, pos)
	is_float := types.prim_is_float(c.type_prim(tid))
	match verb {
		`x`, `X`, `o`, `b` {
			base := match verb {
				`o` { 8 }
				`b` { 2 }
				else { 16 }
			}
			uint_arg := c.make_cast(id, c.ts.add_primitive(.u64), pos)
			return c.make_builtin_call('__fmt_uint', c.make_args(uint_arg, c.make_int(base, .int, pos), c.make_bool(verb == `X`, pos), width_arg, left_arg, zero_arg, allocator_arg), pos)
		}
		`c` {
			return c.make_builtin_call('__fmt_char', c.make_args(c.make_cast(id, c.ts.add_primitive(.u32), pos), allocator_arg), pos)
		}
		`e`, `E` {
			precision := if prec < 0 { 6 } else { prec }
			return c.make_builtin_call('__fmt_f64_exp', c.make_args(c.make_cast(id, c.ts.add_primitive(.f64), pos), c.make_int(precision, .int, pos), width_arg, left_arg, zero_arg, allocator_arg), pos)
		}
		`f`, `F` {
			precision := if prec < 0 { 6 } else { prec }
			return c.make_builtin_call('__fmt_f64', c.make_args(c.make_cast(id, c.ts.add_primitive(.f64), pos), c.make_int(precision, .int, pos), width_arg, left_arg, zero_arg, allocator_arg), pos)
		}
		`d` {
			return c.make_builtin_call('__fmt_int', c.make_args(c.make_cast(id, c.ts.add_primitive(.i64), pos), width_arg, left_arg, zero_arg, allocator_arg), pos)
		}
		else {}
	}
	if is_float && prec >= 0 {
		return c.make_builtin_call('__fmt_f64', c.make_args(c.make_cast(id, c.ts.add_primitive(.f64), pos), c.make_int(prec, .int, pos), width_arg, left_arg, zero_arg, allocator_arg), pos)
	}
	if c.is_string(tid) {
		return c.make_builtin_call('__fmt_str', c.make_args(id, width_arg, left_arg, zero_arg, c.make_bool(false, pos), allocator_arg), pos)
	}
	is_num := c.is_number(tid)
	return c.make_builtin_call('__fmt_str_and_free', c.make_args(c.make_str_call(id, tid, pos), width_arg, left_arg, zero_arg, c.make_bool(is_num, pos), allocator_arg), pos)
}

// enum_from_int_fn returns generated fn symbol `__enum_from_int_<Enum>(n i64) Enum` of enum `enum_tid`, or `none`.
fn (c &Cat) enum_from_int_fn(enum_tid types.TypeId) ?Sym {
	enum_data := c.ts.get(enum_tid).data.en
	name := '__enum_from_int_${enum_data.ident}'@(c.allocator)
	key := c.facts.intern('${enum_data.scope_id}.${name}'@(c.facts.allocator))
	if key in c.gen_strs {
		return c.gen_strs[key]
	}
	allocator := c.allocator
	arms := ''
	for i, field in enum_data.enum_fields {
		if !is_first_enum_value(enum_data.enum_fields, i) {
			continue
		}
		arms = '${arms}\t\t${field.value} { return ${enum_data.ident}.${field.ident} }\n'@(allocator)
	}
	source := "fn ${name}(n i64) ${enum_data.ident} {\n\tmatch n {\n${arms}\t\telse {}\n\t}\n\tpanic('invalid value for enum ${enum_data.ident} cast')\n}\n"@(allocator)
	unit := c.unit_of_scope(enum_data.scope_id)
	a := unit.code_ast
	stmts := c.parse_input(a, w.Input{source: source, type: .code}, enum_data.scope_id) or { return none }
	decl_unit := c.unit_for_decl(unit, enum_data.scope_id)
	for _, sid in stmts {
		st := a.stmt(sid)
		if st.kind == .decl {
			a.body << sid
			if a == c.program.code_ast {
				c.added_fns[int(sid)] = true
			}
			c.declare_fn(decl_unit, sid, st.data.decl.value)
		}
	}
	sym := decl_unit.syms[name] or { return none }
	c.gen_strs[key] = sym
	c.use_decl(sym)
	return sym
}

// is_first_enum_value returns `true` if no field before `fields[index]` has its value.
fn is_first_enum_value(fields []types.EnumField, index int) bool {
	for i := 0; i < index; i++ {
		if fields[i].value == fields[index].value {
			return false
		}
	}
	return true
}

// comptime_string_error reports a `'...'@comptime` string with parts not known at compile time.
fn (c &Cat) comptime_string_error(pos w.Pos) {
	c.error('(${@code.file}:${@code.line}) compile time `\${...}` only supports literals and `::` constants'@error, pos)
}
