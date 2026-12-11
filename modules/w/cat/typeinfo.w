// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.facts
$import w.types

pub enum ComptimeForItemKind {
	field
	variant
	method
}

pub struct ComptimeForItem {
	ident  string
	kind   ComptimeForItemKind
	name   string
	tid    types.TypeId // field type or method fn type
	value  i64 // variant value
	attrs  []string
	owner  types.TypeId
	index  int // field index
	is_pub bool
}

fn (c &Cat) typeinfo_kind(tid types.TypeId) TypeInfoKind {
	if tid <= 0 || c.is_void(tid) {
		return .void
	}
	if c.unaliased_ref_count(tid) > 0 {
		return .pointer
	}
	if c.is_rune_alias(tid) {
		return .rune
	}
	unaliased := c.type_of_unaliased(tid)
	if c.is_string(unaliased) {
		return .string
	}
	rec :: c.ts.get(unaliased)
	match rec.kind {
		.primitive { return .primitive }
		.rune_type { return .rune }
		.array { return .array }
		.fixed_array { return .fixed_array }
		.map_type { return .map }
		.struct_type { return if rec.data.st.ident == w.c_builtin_any_ident { .any } else { .struct } }
		.union_type { return .union }
		.enum_type { return .enum }
		.fn_type { return .fn }
		else { return .void }
	}
}

// is_rune_alias returns `true` if `tid` is the builtin `rune` alias, or an alias of it.
fn (c &Cat) is_rune_alias(tid types.TypeId) bool {
	current := tid
	for c.ts.kind_of(current) == .alias_type {
		rec :: c.ts.get(current)
		if rec.data.al.ident == w.c_builtin_rune_ident {
			return true
		}
		current = rec.data.al.value_type
	}
	return false
}

fn (c &Cat) typeinfo_name(tid types.TypeId) string {
	if elem_tid := c.type_of_chan_elem(tid) {
		return 'chan ${c.type_name(elem_tid)}'@(c.allocator)
	}
	if c.type_ref_count(tid) == 0 && c.ts.kind_of(tid) == .alias_type
		&& (c.unaliased_ref_count(tid) > 0 || c.ts.kind_of(c.type_of_unaliased(tid)) == .fn_type) {
		return c.type_name(c.type_of_unaliased(tid))
	}
	return c.type_name(tid)
}

// type_of_chan_elem returns element type of channel `tid`, an instance of `sync.Chan.<T>`, or `none`.
fn (c &Cat) type_of_chan_elem(tid types.TypeId) ?types.TypeId {
	base :: c.type_of_declaration(tid)
	if base in c.struct_instances {
		inst := c.struct_instances[base]
		if inst.template_key.ends_with('.Chan') && inst.env.tids.len == 1 && c.type_ref_count(tid) == 0 {
			return inst.env.tids[0]
		}
	}
	return none
}

// local_typeof returns type of local `ident :: \$typeof(...)`, or `none`.
fn (c &Cat) local_typeof(unit &Unit, ident string) ?types.TypeId {
	if c.fn_ctx.unit != unit {
		return none
	}
	local_index :: c.find_local(ident)
	if local_index < 0 || c.fn_ctx.locals[local_index].comptime_value == ast.c_nothing {
		return none
	}
	value_id := c.fn_ctx.locals[local_index].comptime_value
	value :: unit.code_ast.expr(value_id)
	if value.kind != .comptime_expr || value.data.ct.ct_ident != .typeof {
		return none
	}
	return c.type_of_typeof_operand(value_id)
}

// type_of_typeof_operand returns operand type of `$typeof(...)` expression `id`, a type or type of a value.
fn (c &Cat) type_of_typeof_operand(id ast.ExprId) types.TypeId {
	if tid := c.type_of_operand(id) {
		return tid
	}
	comptime_data :: c.fn_ctx.unit.code_ast.expr(id).data.ct
	return c.to_concrete_type(comptime_data.left, c.check_expr(comptime_data.left, 0))
}

// type_of_operand returns operand of compile time expression `id` if it is a type, or `none`.
fn (c &Cat) type_of_operand(id ast.ExprId) ?types.TypeId {
	unit :: c.fn_ctx.unit
	a := unit.code_ast
	comptime_data :: a.expr(id).data.ct
	if comptime_data.poly_args.len > 0 {
		return c.type_resolve(comptime_data.poly_args[0], c.cur_scope(), a.expr(id).pos)
	}
	operand := comptime_data.left
	for a.expr_kind(operand) == .group {
		operand = a.expr(operand).data.group.left
	}
	operand_expr :: a.expr(operand)
	if operand_expr.kind == .ident && c.find_local(operand_expr.data.ident.value) < 0 {
		if poly_tid := c.poly_binding(operand_expr.data.ident.value) {
			return poly_tid
		}
		if sym := c.lookup_top(c.unit_of_scope(operand_expr.data.ident.scope_id), operand_expr.data.ident.value) {
			if sym.kind == .type_decl {
				return sym.tid
			}
		}
		prim := types.prim_from_ident(operand_expr.data.ident.value)
		if prim != .unknown {
			return c.ts.add_primitive(prim)
		}
		if operand_expr.data.ident.value == w.c_builtin_string_ident {
			return c.ts.tid_string()
		}
	}
	return none
}

// check_typeof_expr replaces value `$typeof(x)` with a `TypeInfo` literal and checks it.
fn (c &Cat) check_typeof_expr(id ast.ExprId, e ast.Expr) types.TypeId {
	tid := c.type_of_typeof_operand(id)
	if tid <= 0 {
		return 0
	}
	literal_id := c.typeinfo_literal(tid, '', e.pos) or { return 0 }
	a := c.fn_ctx.unit.code_ast
	a.move_expr(literal_id, id)
	return c.check_expr_kind(id, 0)
}

fn (c &Cat) typeinfo_literal(tid types.TypeId, prefix string, pos w.Pos) ?ast.ExprId {
	c.typeinfo_size_tids.clear()
	source := c.typeinfo_source(tid, false)
	literal_id := c.parse_expr_source('${prefix}${source}'@(c.allocator), pos)?
	if c.build_env.backend == .vm {
		replaced :: c.replace_typeinfo_sizes(literal_id, 0)
		if replaced != c.typeinfo_size_tids.len {
			panic('(${@code.file}:${@code.line}) replaced ${replaced} of ${c.typeinfo_size_tids.len} sizes in `${source}`')
		}
	}
	return literal_id
}

fn (c &Cat) replace_typeinfo_sizes(id ast.ExprId, next int) int {
	a := c.fn_ctx.unit.code_ast
	e := a.expr(id)
	index := next
	if e.kind == .struct_init {
		for kv in e.data.struct_ini.kvs {
			if a.expr(kv.key).data.ident.value != 'size' {
				index = c.replace_typeinfo_sizes(kv.value, index)
				continue
			}
			// `void` and fn types have size `0` on all hosts
			tid :: c.typeinfo_size_tids[index]
			if tid > 0 {
				a.set_expr(kv.value, a.expr(c.make_sizeof_expr(tid, e.pos)))
			}
			index++
		}
	} else if e.kind == .array_init {
		for elem_id in e.data.array_ini.exprs {
			index = c.replace_typeinfo_sizes(elem_id, index)
		}
	} else if e.kind == .prefix {
		index = c.replace_typeinfo_sizes(e.data.prefix.right, index)
	}
	return index
}

// parse_expr_source parses expression `src` into AST of current unit and returns its id, or `none`.
fn (c &Cat) parse_expr_source(src string, pos w.Pos) ?ast.ExprId {
	unit :: c.fn_ctx.unit
	a := unit.code_ast
	stmts :: c.parse_input(a, w.Input{source: '__comptime_value := ${src}'@(c.allocator), type: .code}, c.cur_scope()) or {
		c.error('internal error: generated code does not parse: ${src}'@error, pos)
		return none
	}
	if stmts.len != 1 || a.stmt_kind(stmts[0]) != .decl {
		return none
	}
	return a.stmt(stmts[0]).data.decl.value
}

// typeinfo_source returns `TypeInfo{...}` literal source for `tid`, with its fields if `deep`.
fn (c &Cat) typeinfo_source(tid types.TypeId, deep bool) string {
	allocator := c.allocator
	kind :: c.typeinfo_kind(tid)
	size :: if kind == .void || kind == .fn { 0 } else { c.type_layout_size(tid) }
	c.typeinfo_size_tids << if kind == .void || kind == .fn { types.TypeId(0) } else { tid }
	is_signed :: c.type_prim(tid).is_signed_integer() || c.type_prim(tid).is_float()
	out := "TypeInfo{kind: ${kind}, name: '${c.typeinfo_name(tid)}', size: ${size}, is_signed: ${is_signed}"@(allocator)
	unaliased := c.type_of_unaliased(tid)
	rec := c.ts.get(c.ts.with_refs(unaliased, 0))
	pointer_tid := if c.type_ref_count(tid) == 0 && c.type_ref_count(unaliased) > 0 { unaliased } else { tid }
	// unused sub infos are `.void`
	none_sub :: 'SubTypeInfo{kind: .void}'
	if c.type_ref_count(pointer_tid) > 0 && c.typeinfo_self > 0
		&& c.type_of_declaration(c.ts.with_refs(pointer_tid, 0)) == c.type_of_declaration(c.typeinfo_self) {
		out = '${out}, elem: ${none_sub}, key: ${none_sub}, value: ${none_sub}'@(allocator)
	} else if c.type_ref_count(pointer_tid) > 0 {
		out = '${out}, elem: ${c.subtype_source(c.ts.with_refs(pointer_tid, c.type_ref_count(pointer_tid) - 1))}, key: ${none_sub}, value: ${none_sub}'@(allocator)
	} else if rec.kind == .array || rec.kind == .fixed_array {
		out = '${out}, elem: ${c.subtype_source(c.type_of_elem(unaliased))}, key: ${none_sub}, value: ${none_sub}'@(allocator)
		if rec.kind == .fixed_array {
			out = '${out}, length: ${rec.data.fa.len}'@(allocator)
		}
	} else if rec.kind == .map_type {
		out = '${out}, elem: ${none_sub}, key: ${c.subtype_source(rec.data.mp.key_type)}, value: ${c.subtype_source(rec.data.mp.value_type)}'@(allocator)
	} else {
		out = '${out}, elem: ${none_sub}, key: ${none_sub}, value: ${none_sub}'@(allocator)
	}
	if deep && c.type_ref_count(tid) == 0 && (rec.kind == .struct_type || rec.kind == .union_type) {
		fields := ''
		for field in rec.data.st.fields {
			fields = "${fields}FieldInfo{name: '${field.ident}', type: &${c.typeinfo_source(field.tid, false)}}, "@(allocator)
		}
		if fields != '' {
			out = '${out}, fields: [${fields}]'@(allocator)
		}
	}
	if c.type_ref_count(tid) == 0 && (rec.kind == .struct_type || rec.kind == .union_type) {
		if struct_decl := c.type_struct_decl(c.ts.with_refs(unaliased, 0)) {
			attrs :: c.attr_strings(struct_decl.unit, struct_decl.attributes)
			if attrs.len > 0 {
				quoted := []string{cap: attrs.len, @allocator: allocator}
				for attr in attrs {
					quoted << "'${escape_raw(attr, allocator)}'"@(allocator)
				}
				out = '${out}, attributes: [${quoted.join(', ', allocator)}]'@(allocator)
			}
		}
	}
	if rec.kind == .struct_type || rec.kind == .union_type || rec.kind == .enum_type {
		names := ''
		for name in c.method_names(c.ts.with_refs(unaliased, 0)) {
			names = "${names}'${name}', "@(allocator)
		}
		if names != '' {
			out = '${out}, methods: [${names}]'@(allocator)
		}
	}
	if deep && c.type_ref_count(tid) == 0 && rec.kind == .enum_type {
		variants := ''
		for field in rec.data.en.enum_fields {
			variants = "${variants}EnumVariantInfo{name: '${field.ident}', value: ${field.value}}, "@(allocator)
		}
		if variants != '' {
			out = '${out}, variants: [${variants}]'@(allocator)
		}
	}
	return '${out}}'@(allocator)
}

// method_names returns names of methods of type `base` that code of the unit being checked can call.
fn (c &Cat) method_names(base types.TypeId) []string {
	names := []string{@allocator: c.allocator}
	prefix := '${c.type_scope(base)}.'@(c.allocator)
	for method_key, method in c.methods {
		if c.is_listed_method(method_key, method, prefix) {
			names << facts.last_scope_segment(method_key)
		}
	}
	return names
}

// is_listed_method returns `true` if `method` is a W method of type scope `prefix` visible to the unit being checked.
fn (c &Cat) is_listed_method(method_key string, method Sym, prefix string) bool {
	return method_key.starts_with(prefix) && method.unit.code_ast.expr(method.expr).kind == .fn_expr && method.key !in c.gen_str_keys && !is_operator_ident(facts.last_scope_segment(method_key)) && c.is_method_visible(method)
}

// subtype_source returns `SubTypeInfo{...}` literal source for `tid`.
fn (c &Cat) subtype_source(tid types.TypeId) string {
	kind :: c.typeinfo_kind(tid)
	size :: if kind == .void || kind == .fn { 0 } else { c.type_layout_size(tid) }
	c.typeinfo_size_tids << if kind == .void || kind == .fn { types.TypeId(0) } else { tid }
	is_signed :: c.type_prim(tid).is_signed_integer() || c.type_prim(tid).is_float()
	length :: if c.type_kind(tid) == .fixed_array && c.type_ref_count(tid) == 0 { c.ts.get(c.type_of_unaliased(tid)).data.fa.len } else { 0 }
	return "SubTypeInfo{kind: ${kind}, name: '${c.typeinfo_name(tid)}', size: ${size}, is_signed: ${is_signed}, length: ${length}}"@(c.allocator)
}

// type_layout_size returns C ABI size of `tid`, or 0 if its layout is not known yet.
fn (c &Cat) type_layout_size(tid types.TypeId) int {
	if c.layout.array_size == 0 {
		c.layout = c.facts.data_layout()
	}
	return c.layout.size_of(c.ts, tid)
}

// make_comptime_value_member evaluates `x.name` at compile time, e.g. `$typeof(T).kind`, `Enum.field` or `$for` item members.
fn (c &Cat) make_comptime_value_member(unit &Unit, scope_id string, e ast.Expr) !ComptimeValue {
	a := unit.code_ast
	name := e.data.ident.value
	left := a.expr(e.data.ident.left)
	if left.kind == .comptime_expr && left.data.ct.ct_ident == .typeof {
		tid := c.type_of_typeof_operand(e.data.ident.left)
		return c.make_comptime_value_typeinfo_member(tid, name)
	}
	if left.kind == .ident {
		if item := c.comptime_for_item(left.data.ident.value) {
			return c.make_comptime_value_item_member(item, name)
		}
		if tid := c.local_typeof(unit, left.data.ident.value) {
			return c.make_comptime_value_typeinfo_member(tid, name)
		}
		if key := c.facts.module_key_of(left.data.ident.value, left.data.ident.scope_id) {
			// `::` constant of a module like `dl.c_dl_ext`
			if key in c.unit_index_by_key {
				mod_unit := c.units[c.unit_index_by_key[key]]
				if const_id := c.comptime_const_value(mod_unit, name) {
					return c.make_comptime_value_eval(mod_unit, mod_unit.scope_id, const_id, false)
				}
			}
		}
		if sym := c.lookup_top(c.unit_of_scope(left.data.ident.scope_id), left.data.ident.value) {
			if sym.kind == .type_decl && c.type_kind(sym.tid) == .enum_type {
				c.type_resolve_enum(c.type_of_unaliased(sym.tid))
				return ComptimeValue{
					kind:      .int
					int_value: c.ts.enum_field_value(c.type_of_unaliased(sym.tid), name)
				}
			}
		}
	}
	if left.kind == .member && a.expr(left.data.ident.left).kind == .ident {
		// `f.type.kind`, `m.return_type.name`, `m.params.len`
		if item := c.comptime_for_item(a.expr(left.data.ident.left).data.ident.value) {
			match left.data.ident.value {
				'type' {
					return c.make_comptime_value_typeinfo_member(item.tid, name)
				}
				'return_type' {
					return c.make_comptime_value_typeinfo_member(c.type_of_option_value(c.item_return_type(item, 'return_type')!), name)
				}
				'attributes' {
					if name == 'len' {
						return ComptimeValue{
							kind:      .int
							int_value: i64(item.attrs.len)
						}
					}
				}
				'name' {
					if name == 'len' {
						return ComptimeValue{
							kind:      .int
							int_value: i64(item.name.len)
						}
					}
				}
				'params' {
					if name == 'len' {
						fn_tid := c.item_method_tid(item, 'params')!
						return ComptimeValue{
							kind:      .int
							int_value: i64(c.ts.get(fn_tid).data.fnt.params.len) - 1
						}
					}
				}
				else {}
			}
		}
	}
	if left.kind == .member && a.expr_kind(left.data.ident.left) == .ident {
		// `mod.Enum.field`
		mod_ident :: a.expr(left.data.ident.left)
		if key := c.facts.module_key_of(mod_ident.data.ident.value, mod_ident.data.ident.scope_id) {
			if key in c.unit_index_by_key {
				mod_unit :: c.units[c.unit_index_by_key[key]]
				if left.data.ident.value in mod_unit.syms {
					sym :: mod_unit.syms[left.data.ident.value]
					if sym.kind == .type_decl && c.type_kind(sym.tid) == .enum_type {
						c.type_resolve_enum(c.type_of_unaliased(sym.tid))
						return ComptimeValue{
							kind:      .int
							int_value: c.ts.enum_field_value(c.type_of_unaliased(sym.tid), name)
						}
					}
				}
			}
		}
	}
	if name == 'len' {
		// `s.len` of a constant string
		len_left :: a.expr(e.data.ident.left)
		if len_left.kind == .ident {
			if const_id := c.comptime_const_value(unit, len_left.data.ident.value) {
				const_expr := a.expr(const_id)
				if const_expr.kind == .array_init {
					if const_expr.data.array_ini.is_fixed && const_expr.data.array_ini.tid > 0 {
						array_type := c.ts.get(c.type_resolve(const_expr.data.array_ini.tid, scope_id, const_expr.pos))
						if array_type.kind == .fixed_array && array_type.data.fa.len >= 0 {
							return ComptimeValue{
								kind:      .int
								int_value: array_type.data.fa.len
							}
						}
					}
					return ComptimeValue{
						kind:      .int
						int_value: i64(const_expr.data.array_ini.exprs.len)
					}
				}
			}
		}
		value :: c.make_comptime_value_eval(unit, scope_id, e.data.ident.left, false) or { ComptimeValue{} }
		if value.kind == .string {
			return ComptimeValue{
				kind:      .int
				int_value: i64(value.string_value.len)
			}
		}
	}
	return error('expression is not known at compile time'@error)
}

// make_comptime_value_typeinfo_member returns value of `TypeInfo` member `name` of `tid` at compile time.
fn (c &Cat) make_comptime_value_typeinfo_member(tid types.TypeId, name string) !ComptimeValue {
	match name {
		'kind' {
			return ComptimeValue{
				kind:      .int
				int_value: i64(c.typeinfo_kind(tid))
			}
		}
		'name' {
			return ComptimeValue{
				kind:         .string
				string_value: c.typeinfo_name(tid)
			}
		}
		'size' {
			return ComptimeValue{
				kind:               .int
				int_value:          c.type_layout_size(tid)
				int_value_size_tid: tid
			}
		}
		'is_signed' {
			return make_comptime_value_bool(c.type_prim(tid).is_signed_integer() || c.type_prim(tid).is_float())
		}
		'length' {
			if c.type_kind(tid) == .fixed_array {
				return ComptimeValue{
					kind:      .int
					int_value: c.ts.get(c.type_of_unaliased(tid)).data.fa.len
				}
			}
			return ComptimeValue{
				kind: .int
			}
		}
		'has_eq' {
			_ := c.find_method(tid, '==') or { return make_comptime_value_bool(false) }
			return make_comptime_value_bool(true)
		}
		else {}
	}
	return error('`\$typeof(...).${name}` is not known at compile time'@error)
}

// comptime_for_item returns `$for` item of variable `ident`, or `none`.
fn (c &Cat) comptime_for_item(ident string) ?ComptimeForItem {
	for i := int(c.comptime_for_items.len) - 1; i >= 0; i-- {
		if c.comptime_for_items[i].ident == ident {
			return c.comptime_for_items[i]
		}
	}
	return none
}

// make_comptime_value_item_member returns value of member `name` of `$for` item `item` at compile time.
fn (c &Cat) make_comptime_value_item_member(item ComptimeForItem, name string) !ComptimeValue {
	match name {
		'name' {
			return ComptimeValue{
				kind:         .string
				string_value: item.name
			}
		}
		'value' {
			return ComptimeValue{
				kind:      .int
				int_value: item.value
			}
		}
		'offset' {
			return ComptimeValue{
				kind:                  .int
				int_value:             c.type_field_offset(item.owner, item.index)
				int_value_offset_tid:  item.owner
				int_value_field_index: item.index
			}
		}
		'is_pub' {
			c.item_method_tid(item, name)!
			return make_comptime_value_bool(item.is_pub)
		}
		'is_option', 'is_result' {
			return_tid := c.item_return_type(item, name)!
			expected_kind := if name == 'is_option' { types.TypeKind.option } else { .result }
			return make_comptime_value_bool(return_tid > 0 && c.ts.kind_of(return_tid) == expected_kind)
		}
		else {}
	}
	return error('`${item.ident}.${name}` is not known at compile time'@error)
}

// item_method_tid returns fn type of `$for` method `item`, or an error naming `member` for fields and variants.
fn (c &Cat) item_method_tid(item ComptimeForItem, member string) !types.TypeId {
	if item.kind != .method || c.ts.kind_of(item.tid) != .fn_type {
		return error('`${item.ident}.${member}` is only known for `\$for` methods'@error)
	}
	return item.tid
}

// item_return_type returns return type of `$for` method `item`, or an error naming `member` for fields and variants.
fn (c &Cat) item_return_type(item ComptimeForItem, member string) !types.TypeId {
	return c.ts.get(c.item_method_tid(item, member)!).data.fnt.return_type
}

// rewrite_for_item_member replaces member expression `id` of `$for` variable `x` with its value and checks it.
fn (c &Cat) rewrite_for_item_member(id ast.ExprId, item ComptimeForItem, name string, pos w.Pos) types.TypeId {
	a := c.fn_ctx.unit.code_ast
	match name {
		'name', 'value', 'offset', 'is_pub', 'is_option', 'is_result' {
			value := c.make_comptime_value_item_member(item, name) or {
				c.error(err.msg(), pos)
				return 0
			}
			a.set_expr(id, a.expr(c.comptime_member_literal(value, name, pos)))
			return c.check_expr_kind(id, 0)
		}
		'type' {
			// `elem` of a field referencing its own struct is unknown
			c.typeinfo_self = item.owner
			literal_id := c.typeinfo_literal(item.tid, '&', pos) or {
				c.typeinfo_self = 0
				return 0
			}
			c.typeinfo_self = 0
			a.move_expr(literal_id, id)
			return c.check_expr_kind(id, 0)
		}
		'attributes' {
			items := ''
			for attr in item.attrs {
				items = "${items}'${escape_raw(attr, c.allocator)}', "@(c.allocator)
			}
			string_tid := c.ts.tid_string()
			literal_id := if items != '' {
				c.parse_expr_source('[${items}]'@(c.allocator), pos) or { return 0 }
			} else {
				c.make_expr(ast.Expr{
					kind: .array_init
					pos:  pos
					data: ast.ExprData{array_ini: ast.ArrayInitData{tid: string_tid}}
				}, c.ts.add_array(string_tid))
			}
			a.move_expr(literal_id, id)
			a.expr_ref(id).data.array_ini.is_view = true
			return c.check_expr_kind(id, 0)
		}
		else {}
	}
	c.error('`${item.ident}.${name}` is not a member of a `\$for` item'@error, pos)
	return 0
}

// comptime_for unrolls `$for x in $typeof(T).fields { ... }` and loops over `.variants` or `.methods`.
fn (c &Cat) comptime_for(sid ast.StmtId, st ast.Stmt) {
	unit :: c.fn_ctx.unit
	a := unit.code_ast
	for_stmt :: a.stmt(st.data.ct.stmt_body)
	for_data :: for_stmt.data.for
	iter :: a.expr(for_data.cond)
	if iter.kind != .member || a.expr_kind(iter.data.ident.left) != .comptime_expr {
		c.error('`\$for` iterates `\$typeof(T).fields`, `.variants` or `.methods`'@error, st.pos)
		return
	}
	tid := c.type_of_typeof_operand(iter.data.ident.left)
	usage :: iter.data.ident.value
	items := []ComptimeForItem{@allocator: c.allocator}
	base := c.ts.with_refs(c.type_of_unaliased(tid), 0)
	rec := c.ts.get(base)
	match usage {
		'fields' {
			if rec.kind != .struct_type && rec.kind != .union_type {
				c.error('`.fields` iteration requires a struct or union type, `${c.type_source_name(tid)}` is `${c.typeinfo_kind(tid)}`'@error, st.pos)
				return
			}
			attrs :: c.type_field_attrs(base)
			for i, field in rec.data.st.fields {
				items << ComptimeForItem{
					ident: for_data.ident
					kind:  .field
					name:  field.ident
					tid:   field.tid
					attrs: if i < int(attrs.len) { attrs[i] } else { []string{} }
					owner: base
					index: i
				}
			}
		}
		'variants' {
			if rec.kind != .enum_type {
				c.error('`.variants` iteration requires an enum type, `${c.type_source_name(tid)}` is `${c.typeinfo_kind(tid)}`'@error, st.pos)
				return
			}
			for field in rec.data.en.enum_fields {
				items << ComptimeForItem{
					ident: for_data.ident
					kind:  .variant
					name:  field.ident
					value: field.value
					owner: base
				}
			}
		}
		'methods' {
			if rec.kind != .struct_type && rec.kind != .union_type && rec.kind != .enum_type {
				c.error('(${@code.file}:${@code.line}) `.methods` iteration requires a struct, union or enum type, `${c.type_source_name(tid)}` is `${c.typeinfo_kind(tid)}`'@error, st.pos)
				return
			}
			prefix := '${c.type_scope(base)}.'@(c.allocator)
			for method_key, method in c.methods {
				if c.is_listed_method(method_key, method, prefix) {
					method_fn :: method.unit.code_ast.fn_data(method.unit.code_ast.expr(method.expr))
					items << ComptimeForItem{
						ident:  for_data.ident
						kind:   .method
						name:   facts.last_scope_segment(method_key)
						tid:    method.tid
						owner:  base
						attrs:  c.attr_strings(method.unit, method_fn.attributes)
						is_pub: method_fn.is_pub
					}
				}
			}
		}
		else {
			c.error('`\$for` iterates `\$typeof(T).fields`, `.variants` or `.methods`'@error, st.pos)
			return
		}
	}
	body := []ast.StmtId{cap: int(items.len), @allocator: a.allocator}
	for item in items {
		body_copy := a.copy_stmt(for_data.stmt_body)
		if a.stmt_kind(body_copy) == .block {
			// all unrolled bodies get own scopes so locals do not collide
			a.stmt_ref(body_copy).data.block.is_scoped = true
			body_scope :: a.stmt(body_copy).data.block.scope_id
			c.rescope_stmt(a, body_copy, Rescope{
				from: body_scope
				to:   c.facts.intern('${body_scope}#${body.len}'@(c.facts.allocator))
			})
		}
		c.comptime_for_items << item
		c.check_block(body_copy)
		c.comptime_for_items.pop()
		body << body_copy
	}
	a.set_stmt(sid, ast.Stmt{
		kind: .block
		pos:  st.pos
		data: ast.StmtData{block: ast.BlockData{body: body, is_scoped: false, scope_id: c.cur_scope()}}
	})

	a.delete_stmt(st.data.ct.stmt_body) // unrolled bodies are copies
}

// type_field_attrs returns attribute strings of all fields of struct `struct_tid`.
fn (c &Cat) type_field_attrs(struct_tid types.TypeId) [][]string {
	out := [][]string{@allocator: c.allocator}
	struct_data :: c.ts.get(struct_tid).data.st
	key :: c.type_identity_key(c.ts.get(struct_tid))
	if key == '' {
		return out
	}
	sym :: c.lookup_top(c.unit_of_scope(struct_data.scope_id), struct_data.ident) or { return out }
	a := sym.unit.code_ast
	if a.stmt_kind(sym.stmt) != .struct_decl {
		return out
	}
	struct_decl :: a.struct_decl_data(a.stmt(sym.stmt))
	for field in struct_decl.struct_fields {
		out << c.attr_strings(sym.unit, field.attributes)
	}
	return out
}

// type_field_offset returns C ABI offset of field `index` of struct `struct_tid`.
fn (c &Cat) type_field_offset(struct_tid types.TypeId, index int) int {
	if c.layout.array_size == 0 {
		c.layout = c.facts.data_layout()
	}
	rec :: c.ts.get(c.type_of_declaration(struct_tid))
	if rec.kind == .union_type {
		return 0
	}
	offsets :: c.layout.field_offsets(c.ts, rec.data.st.fields, c.allocator)
	if index < int(offsets.len) {
		return offsets[index]
	}
	return 0
}

// offsetof_value returns field offset of `$offsetof(Type.field)` expression `id`.
fn (c &Cat) offsetof_value(id ast.ExprId) !int {
	field :: c.offsetof_field(id)!
	return c.type_field_offset(field.struct_tid, field.index)
}

struct OffsetofField {
	struct_tid types.TypeId
	index      int
}

// offsetof_field returns struct type and field of `$offsetof(Type.field)` expression `id`.
fn (c &Cat) offsetof_field(id ast.ExprId) !OffsetofField {
	unit :: c.fn_ctx.unit
	a := unit.code_ast
	comptime_data :: a.expr(id).data.ct
	operand := comptime_data.left
	for a.expr_kind(operand) == .group {
		operand = a.expr(operand).data.group.left
	}
	member :: a.expr(operand)
	if member.kind != .member {
		return error('(${@code.file}:${@code.line}) `\$offsetof` expects `<TypeIdent>.<field>`, got ${ast.expr_type_name(member.kind)}'@error)
	}
	tid := types.TypeId(0)
	left :: a.expr(member.data.ident.left)
	if left.kind == .ident {
		if poly_tid := c.poly_binding(left.data.ident.value) {
			tid = poly_tid
		} else {
			if sym := c.lookup_top(c.unit_of_scope(left.data.ident.scope_id), left.data.ident.value) {
				if sym.kind == .type_decl {
					tid = sym.tid
				}
			}
		}
	}
	if tid <= 0 {
		tid = c.check_expr(member.data.ident.left, 0)
	}
	struct_tid := c.type_of_struct(tid)
	if struct_tid <= 0 {
		return error('(${@code.file}:${@code.line}) `\$offsetof`: "${c.type_source_name(tid)}" has no field "${member.data.ident.value}"'@error)
	}
	for i, field in c.ts.get(c.type_of_declaration(struct_tid)).data.st.fields {
		if field.ident == member.data.ident.value {
			return OffsetofField{
				struct_tid: struct_tid
				index:      i
			}
		}
	}
	return error('(${@code.file}:${@code.line}) `\$offsetof`: "${c.type_source_name(tid)}" has no field "${member.data.ident.value}"'@error)
}

// attr_strings returns `attrs` as written in source, `name` or `name: value`.
fn (c &Cat) attr_strings(unit &Unit, attrs [4]ast.Attribute) []string {
	out := []string{cap: 4, @allocator: c.allocator}
	for attr in attrs {
		if attr.ident == '' {
			break
		}
		if attr.value != ast.c_nothing {
			value_expr :: unit.code_ast.expr(attr.value)
			text :: if value_expr.kind == .ident {
				value_expr.data.ident.value
			} else {
				c.comptime_value_string(c.make_comptime_value_eval(unit, unit.scope_id, attr.value, false) or { ComptimeValue{kind: .string, string_value: ''} })
			}
			out << '${attr.ident}: ${text}'@(c.allocator)
		} else {
			out << attr.ident
		}
	}
	return out
}
