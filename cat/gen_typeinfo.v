// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.types
import w.facts as _ { ScopeKey }

// TInfo is the CAT type description behind `$typeof`, `$for` and `$sizeof`
struct TInfo {
mut:
	kind     string // `TypeInfoKind` e.g. 'primitive', 'struct'
	name     string
	size     int
	align    int
	signed   bool
	has_eq   bool // `true`: type has user `==` method defined
	length   int  // fixed array length
	fields   []TInfoField
	variants []TInfoVariant
	// TODO: these could be fixed-size / stack?
	attributes        []string // `@[...]` attributes
	elem              []TInfo  // pointer/array/fixed array element info, 0 or 1 items (recursive stack value fields are not allowed)
	key               []TInfo  // map key info, 0 or 1 items
	value             []TInfo  // map value info, 0 or 1 items
	decl_ast_scope_id string   // AST scope id
}

struct TInfoField {
	name       string
	offset     int
	info       TInfo
	attributes []string // `@[...]` attributes
}

struct TInfoVariant {
	name  string
	value i64
}

struct TInfoMethod {
	name        string
	attributes  []string // `@[...]` attributes
	is_pub      bool
	is_option   bool // returns `?T`, `return_type` is `T`
	is_result   bool // returns `!T`, `return_type` is `T`
	params      int  // number of parameters excl. receiver
	return_type TInfo
}

struct SubstValue {
	path     []string // member after the loop variable e.g. ['type', 'name']
	kind     ast.BasicLitKind = .integer
	value    string
	is_enum  bool // `value` is `TypeInfoKind`
	is_array bool // substitute with `[]string{...}` literal built from `array`...
	array    []string
mut:
	view string
}

const c_tmp_comptime_for_view_prefix = '__ct_for_view_'

// typeinfo_attr_strings returns the attribute idents of `@[x: y]` as `x: y`.
fn typeinfo_attr_strings(code_ast &ast.AST, attrs [4]ast.Attribute) []string {
	mut out := []string{}
	for attribute in attrs {
		if attribute.ident == '' {
			continue
		}
		if attribute.value == ast.c_nothing {
			out << attribute.ident
			continue
		}
		value := code_ast.expr(attribute.value)
		match value {
			ast.BasicLitExpr {
				out << '${attribute.ident}: ${value.value}'
			}
			ast.IdentExpr {
				out << '${attribute.ident}: ${value.value}'
			}
			else {
				out << attribute.ident
			}
		}
	}
	return out
}

// align_up rounds `offset` up to the nearest multiple of `align`
fn align_up(offset int, align int) int {
	if align <= 1 {
		return offset
	}
	return (offset + align - 1) / align * align
}

// typeinfo_primitive returns the `TInfo` of primitive type identifiers.
fn (c &Cat) typeinfo_primitive(ident string) ?TInfo {
	mut ti := TInfo{
		kind: w.c_typeinfo_kind_primitive
		name: ident
	}
	ti.size = match ident {
		'i8', 'u8', 'bool', 'char' { 1 }
		'i16', 'u16' { 2 }
		'i32', 'int', 'u32', 'f32' { 4 }
		'i64', 'u64', 'f64' { 8 }
		'isize', 'usize' { int(c.layout.pointer_size) }
		else { return none }
	}
	ti.align = ti.size
	ti.signed = ident in ['i8', 'i16', 'i32', 'int', 'i64', 'isize']
	return ti
}

// typeinfo_literal_i64 returns the compile time integer value of `expr`, if it is a literal.
fn typeinfo_literal_i64(code_ast &ast.AST, expr ast.Expr) ?i64 {
	if expr is ast.BasicLitExpr {
		if expr.kind == .integer {
			return expr.value.i64()
		}
	}
	if expr is ast.PrefixExpr {
		if expr.operator.kind == .dash {
			inner := code_ast.expr(expr.right)
			if inner is ast.BasicLitExpr {
				if inner.kind == .integer {
					return -inner.value.i64()
				}
			}
		}
	}
	return none
}

// typeinfo_from_ident resolves a type identifier (e.g. `int`, `string`, `Point`) to its `TInfo`.
fn (c &Cat) typeinfo_from_ident(code_ast &ast.AST, ident string) !TInfo {
	if ti := c.typeinfo_primitive(ident) {
		return ti
	}
	if ident == w.c_builtin_rune_ident {
		return TInfo{
			kind:  w.c_typeinfo_kind_rune
			name:  w.c_builtin_rune_ident
			size:  4
			align: 4
		}
	}
	if ident == w.c_builtin_string_ident {
		// layout of the builtin `string` struct, but kind/name stay `string`
		st := c.typeinfo_from_decl_ident(code_ast, '', w.c_builtin_string_ident, []) or {
			TInfo{
				size:  16
				align: 8
			}
		}
		return TInfo{
			kind:  w.c_typeinfo_kind_string
			name:  w.c_builtin_string_ident
			size:  st.size
			align: st.align
		}
	}
	return c.typeinfo_from_decl_ident(code_ast, '', ident, [])
}

fn typeinfo_find_decl_id(code_ast &ast.AST, ident string) ?ast.StmtId {
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.UnionOrStructDeclStmt, ast.EnumDeclStmt, ast.AliasDeclStmt {
				if stmt.ident == ident {
					return stmt_id
				}
			}
			else {}
		}
	}
	return none
}

// typeinfo_ast_of_scope returns the AST that declares `scope_id`, otherwise `none`.
fn (c &Cat) typeinfo_ast_of_scope(scope_id string) ?&ast.AST {
	if c.baking_ast != unsafe { nil } && c.baking_ast.scope_id == scope_id {
		return c.baking_ast
	}
	for alias in c.facts.modules.keys() {
		mod_ast := c.facts.modules[alias] or { continue }
		if mod_ast.scope_id == scope_id {
			return &mod_ast
		}
	}
	if c.program_ast != unsafe { nil } && c.program_ast.scope_id == scope_id {
		return c.program_ast
	}
	return none
}

fn (c &Cat) typeinfo_from_decl_ident(code_ast &ast.AST, scope_id string, ident string, visited []string) !TInfo {
	plain := ident.all_after_last('.')
	if plain in visited {
		return error('recursive value type "${plain}", use a reference (`&${plain}`) instead')
	}
	// a type declared in another module is looked up in that module first...
	if scope_id != '' && scope_id != code_ast.scope_id {
		if decl_ast := c.typeinfo_ast_of_scope(scope_id) {
			if stmt_id := typeinfo_find_decl_id(decl_ast, plain) {
				return c.typeinfo_from_decl(decl_ast, stmt_id, visited)
			}
		}
	}
	if stmt_id := typeinfo_find_decl_id(code_ast, plain) {
		return c.typeinfo_from_decl(code_ast, stmt_id, visited)
	}
	if c.baking_ast != unsafe { nil } && c.baking_ast.scope_id != code_ast.scope_id {
		if stmt_id := typeinfo_find_decl_id(c.baking_ast, plain) {
			return c.typeinfo_from_decl(c.baking_ast, stmt_id, visited)
		}
	}
	for alias in c.facts.modules.keys() {
		mod_ast := c.facts.modules[alias] or { continue }
		if mod_ast.scope_id == code_ast.scope_id {
			// NOTE: `code_ast` may *be* this module
			continue
		}
		if c.baking_ast != unsafe { nil } && mod_ast.scope_id == c.baking_ast.scope_id {
			// a stale copy of the module being baked
			continue
		}
		if stmt_id := typeinfo_find_decl_id(&mod_ast, plain) {
			return c.typeinfo_from_decl(&mod_ast, stmt_id, visited)
		}
	}
	if c.program_ast != unsafe { nil } && c.program_ast != code_ast {
		if stmt_id := typeinfo_find_decl_id(c.program_ast, plain) {
			return c.typeinfo_from_decl(c.program_ast, stmt_id, visited)
		}
	}
	return error('unknown type "${ident}", type introspection supports primitives, `string` and declared struct/union/enum/alias types')
}

// typeinfo_from_struct_decl returns the `TInfo` of `stmt`, computing C-ABI field offsets and sizes.
fn (c &Cat) typeinfo_from_struct_decl(code_ast &ast.AST, stmt ast.UnionOrStructDeclStmt, fields []ast.StructField, visited []string) !TInfo {
	mut vis := visited.clone()
	vis << stmt.ident
	mut ti := TInfo{
		kind:              if stmt.is_union {
			w.c_typeinfo_kind_union
		} else {
			w.c_typeinfo_kind_struct
		}
		name:              stmt.ident
		align:             1
		has_eq:            c.user_op_idents[stmt.ident]['==']
		attributes:        typeinfo_attr_strings(code_ast, stmt.attributes)
		decl_ast_scope_id: code_ast.scope_id
	}
	mut offset := 0
	for field in fields {
		fti := c.typeinfo_from_type(code_ast, field.type, vis, true)!
		falign := if fti.align > 0 { fti.align } else { 1 }
		foffset := if stmt.is_union { 0 } else { align_up(offset, falign) }
		ti.fields << TInfoField{
			name:       field.ident
			offset:     foffset
			info:       fti
			attributes: typeinfo_attr_strings(code_ast, field.attributes)
		}
		if falign > ti.align {
			ti.align = falign
		}
		if stmt.is_union {
			if fti.size > offset {
				offset = fti.size
			}
		} else {
			offset = foffset + fti.size
		}
	}
	ti.size = align_up(offset, ti.align)
	if cl := c.layout.foreign['${stmt.scope_id}.${stmt.ident}'] {
		// `@[foreign; size: X; align: Y]` *declared* C layout
		ti.size = cl.size
		if cl.align > 0 {
			ti.align = cl.align
		}
	} else if stmt.attributes.has(w.c_attr_foreign) {
		kind := if stmt.is_union { 'union' } else { 'struct' }
		return error('`${stmt.ident}` is a `@[${w.c_attr_foreign}]` C ${kind} without `@[${w.c_attr_size}: <bytes>]`, so its C size is unknown')
	}
	return ti
}

// typeinfo_from_decl returns `TInfo` of a struct/union/enum/alias declaration, computing C-ABI field offsets and sizes.
fn (c &Cat) typeinfo_from_decl(code_ast &ast.AST, stmt_id ast.StmtId, visited []string) !TInfo {
	stmt := code_ast.stmt(stmt_id)
	match stmt {
		ast.UnionOrStructDeclStmt {
			return c.typeinfo_from_struct_decl(code_ast, stmt, stmt.fields, visited)
		}
		ast.EnumDeclStmt {
			backing := c.typeinfo_primitive('${stmt.as_type}') or {
				TInfo{
					size:   4
					align:  4
					signed: true
				}
			}
			mut ti := TInfo{
				kind:              w.c_typeinfo_kind_enum
				name:              stmt.ident
				size:              backing.size
				align:             backing.align
				signed:            backing.signed
				decl_ast_scope_id: code_ast.scope_id
			}
			mut next := i64(0)
			for field in stmt.fields {
				mut value := next
				if field.value != ast.c_nothing {
					value = typeinfo_literal_i64(code_ast, code_ast.expr(field.value)) or {
						return error('enum "${stmt.ident}" variant "${field.ident}" has a non-literal value, not supported by type introspection yet')
					}
				}
				ti.variants << TInfoVariant{
					name:  field.ident
					value: value
				}
				next = value + 1
			}
			return ti
		}
		ast.AliasDeclStmt {
			return c.typeinfo_from_type(code_ast, stmt.target_type, visited, true)
		}
		else {
			return error('(${@FILE_LINE}) unexpected declaration ${stmt.type_name()}')
		}
	}
}

// typeinfo_from_poly_instance builds the `TInfo` of a `.<...>` instance from template.
fn (c &Cat) typeinfo_from_poly_instance(code_ast &ast.AST, t types.Deferred, visited []string) !TInfo {
	key := ScopeKey.from_id(if t.scope_id != '' { t.scope_id } else { code_ast.scope_id })
	fqi := c.bake_find_poly_type(t, key) or {
		return error('unknown polymorphic type "${t.ident}"')
	}
	template := c.poly_types[fqi] or { return error('unknown polymorphic type "${fqi}"') }
	if template.poly_params.len != t.poly_args.len {
		return error('polymorphic type "${t.ident}" expects ${template.poly_params.len} type argument(s), got ${t.poly_args.len}')
	}
	mut bindings := map[string]types.Type{}
	for i, param in template.poly_params {
		if param.is_value {
			return error('type introspection of "${t.ident}" does not support the value parameter `\$${param.ident}` yet')
		}
		bindings[param.ident] = t.poly_args[i]
	}
	src := template.src
	decl := src.stmt(template.decl_id)
	if decl !is ast.UnionOrStructDeclStmt {
		return error('type introspection of "${t.ident}" is only supported for a struct or union')
	}
	stmt := decl as ast.UnionOrStructDeclStmt
	mut fields := []ast.StructField{cap: stmt.fields.len}
	for field in stmt.fields {
		fields << ast.StructField{
			...field
			type: typeinfo_subst_poly(field.type, bindings)
		}
	}
	mut ti := c.typeinfo_from_struct_decl(&src, stmt, fields, visited)!
	mut order := []string{cap: template.poly_params.len}
	for param in template.poly_params {
		order << param.ident
	}
	ti.name = bake_mangle(template.ident, order, bindings, [])
	return ti
}

// typeinfo_subst_poly returns `t` with every `$T` replaced by the type.
fn typeinfo_subst_poly(t types.Type, bindings map[string]types.Type) types.Type {
	match t {
		types.PolyParam {
			bound := bindings[t.ident] or { return t }
			return bound.with_refs(bound.refs() + t.refs)
		}
		types.Array {
			return types.Array{
				...t
				value_type: typeinfo_subst_poly(t.value_type, bindings)
			}
		}
		types.FixedArray {
			return types.FixedArray{
				...t
				value_type: typeinfo_subst_poly(t.value_type, bindings)
			}
		}
		types.Map {
			return types.Map{
				...t
				key_type:   typeinfo_subst_poly(t.key_type, bindings)
				value_type: typeinfo_subst_poly(t.value_type, bindings)
			}
		}
		else {
			return t
		}
	}
}

// typeinfo_from_type builds the `TInfo` of a (possibly still `Deferred`) `types.Type`.
fn (c &Cat) typeinfo_from_type(code_ast &ast.AST, t types.Type, visited []string, with_sub bool) !TInfo {
	if t.refs() > 0 {
		mut ti := TInfo{
			kind:  w.c_typeinfo_kind_pointer
			name:  t.ident()
			size:  int(c.layout.pointer_size)
			align: int(c.layout.pointer_align)
		}
		// self referencing type (e.g. `struct Node { next &Node }`)
		if with_sub {
			if pointee := c.typeinfo_from_type(code_ast, t.with_refs(t.refs() - 1), visited,
				false)
			{
				ti.elem << pointee
			}
		}
		return ti
	}
	match t {
		types.Primitive {
			return c.typeinfo_primitive('${t.type}') or {
				return error('unsupported primitive "${t.type}" for type introspection')
			}
		}
		types.String {
			return c.typeinfo_from_ident(code_ast, w.c_builtin_string_ident)
		}
		types.Rune {
			return TInfo{
				kind:  w.c_typeinfo_kind_rune
				name:  w.c_builtin_rune_ident
				size:  4
				align: 4
			}
		}
		types.Deferred {
			if t.poly_args.len > 0 {
				return c.typeinfo_from_poly_instance(code_ast, t, visited)
			}
			return c.typeinfo_from_decl_ident(code_ast, t.scope_id, t.ident, visited)
		}
		types.TRef {
			return c.typeinfo_from_decl_ident(code_ast, t.scope_id, t.ident, visited)
		}
		types.Struct {
			mut ti := c.typeinfo_from_decl_ident(code_ast, t.scope_id, t.ident, visited)!
			// TODO: `chan T` is like V's `typeof(<chan>).name` (`chan <T>`), not `sync.Chan.<T>` struct...
			if c.is_chan_type(t) {
				if inst := c.poly_instances[t.ident] {
					if inst.args.len == 1 {
						elem_name := if elem := c.typeinfo_from_type(code_ast, inst.args[0],
							visited, false)
						{
							elem.name
						} else {
							inst.args[0].ident()
						}
						ti.name = 'chan ${elem_name}'
					}
				}
			}
			return ti
		}
		types.Union {
			return c.typeinfo_from_decl_ident(code_ast, t.scope_id, t.ident, visited)
		}
		types.Enum {
			return c.typeinfo_from_decl_ident(code_ast, t.scope_id, t.ident, visited)
		}
		types.Alias {
			return c.typeinfo_from_type(code_ast, t.target_type, visited, with_sub)
		}
		types.Array {
			// layout of the builtin `array` struct
			arr := c.typeinfo_from_decl_ident(code_ast, '', w.c_builtin_array_ident, visited)!
			mut ti := TInfo{
				kind:  w.c_typeinfo_kind_array
				name:  t.ident()
				size:  arr.size
				align: arr.align
			}
			if with_sub {
				if elem := c.typeinfo_from_type(code_ast, t.value_type, visited, false) {
					ti.elem << elem
				}
			}
			return ti
		}
		types.Map {
			// layout of the builtin `map` struct
			m := c.typeinfo_from_decl_ident(code_ast, '', w.c_builtin_map_ident, visited)!
			mut ti := TInfo{
				kind:  w.c_typeinfo_kind_map
				name:  t.ident()
				size:  m.size
				align: m.align
			}
			if with_sub {
				if kti := c.typeinfo_from_type(code_ast, t.key_type, visited, false) {
					ti.key << kti
				}
				if vti := c.typeinfo_from_type(code_ast, t.value_type, visited, false) {
					ti.value << vti
				}
			}
			return ti
		}
		types.FixedArray {
			elem := c.typeinfo_from_type(code_ast, t.value_type, visited, false)!
			mut length := t.len
			if length < 0 && t.len_expr != 0 {
				length_lit := typeinfo_literal_i64(code_ast, code_ast.expr(ast.ExprId(t.len_expr))) or {
					return error('fixed array sizes must be integer literals for type introspection')
				}
				length = int(length_lit)
			}
			if length < 0 {
				return error('unresolved fixed array size for type introspection')
			}
			mut ti := TInfo{
				kind:   w.c_typeinfo_kind_fixed_array
				name:   t.ident()
				size:   align_up(elem.size, elem.align) * length
				align:  elem.align
				length: length
			}
			ti.elem << elem
			return ti
		}
		types.FnType {
			return TInfo{
				kind:  w.c_typeinfo_kind_fn
				name:  t.ident()
				size:  int(c.layout.pointer_size)
				align: int(c.layout.pointer_align)
			}
		}
		types.Nil, types.Void {
			return TInfo{
				kind:  w.c_typeinfo_kind_void
				name:  w.c_builtin_void_ident
				align: 1
			}
		}
		else {
			return error('unsupported type "${t.ident()}" for type introspection')
		}
	}
}

// comptime_typeof_tinfo returns `<inner>` of` expression `typeof(<inner>)` as `TInfo`.
fn (c &Cat) comptime_typeof_tinfo(code_ast &ast.AST, expr ast.CompTimeExpr) !TInfo {
	assert expr.ident == .typeof
	if expr.poly_args.len == 1 {
		// `$typeof(T.<...>)`
		return c.typeinfo_from_type(code_ast, expr.poly_args[0], [], true)
	}
	inner_id := if code_ast.expr(expr.expr) is ast.GroupExpr {
		(code_ast.expr(expr.expr) as ast.GroupExpr).expr
	} else {
		expr.expr
	}
	mut refs := 0
	mut cur_id := inner_id
	for {
		cur := code_ast.expr(cur_id)
		if cur is ast.PrefixExpr && cur.operator.kind == .amp {
			refs++
			cur_id = cur.right
			continue
		}
		break
	}
	inner := code_ast.expr(cur_id)
	is_value := if inner is ast.IdentExpr {
		c.facts.is_ident_a_variable(inner.value, c.facts.key)
	} else {
		true
	}
	if is_value {
		t := c.infer_type_from_expr(code_ast, c.facts.key, inner) or {
			return error('`typeof` could not infer the type of the ${inner.type_name()} value: ${err.msg()}')
		}
		return c.typeinfo_from_type(code_ast, t.with_refs(t.refs() + u8(refs)), [], true)
	}
	if inner is ast.IdentExpr {
		mut ti := c.typeinfo_from_ident(code_ast, inner.value)!
		// `typeof(&T)`
		for _ in 0 .. refs {
			mut wrapped := TInfo{
				kind:  w.c_typeinfo_kind_pointer
				name:  '&${ti.name}'
				size:  int(c.layout.pointer_size)
				align: int(c.layout.pointer_align)
			}
			wrapped.elem << ti
			ti = wrapped
		}
		return ti
	}
	return error('`typeof` currently expects a type identifier, got ${inner.type_name()}')
}

// comptime_expr_typeof evaluates a `typeof(...)` CompTimeExpr and returns an ExprId of the resulting `TypeInfo{...}` init.
fn (mut c Cat) comptime_expr_typeof(mut code_ast ast.AST, expr ast.CompTimeExpr) !ast.ExprId {
	ti := c.comptime_typeof_tinfo(&code_ast, expr)!
	c.facts.stats.comptime.typeof_expr--
	return c.typeinfo_init_expr(mut code_ast, ti, expr.pos)
}

// typeinfo_kv makes one `key: value` entry of a struct init expression.
fn typeinfo_kv(mut code_ast ast.AST, key string, value ast.ExprId, pos w.Pos) ast.KeyValueExpr {
	return ast.KeyValueExpr{
		key:   code_ast.make_expr(ast.IdentExpr{
			pos:      pos
			value:    key
			scope_id: w.c_global_ident
		})
		value: value
	}
}

// typeinfo_kind_expr makes a `TypeInfoKind.<kind>` member expression.
fn typeinfo_kind_expr(mut code_ast ast.AST, kind string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.MemberExpr{
		pos:      pos
		left:     code_ast.make_expr(ast.IdentExpr{
			pos:      pos
			value:    'TypeInfoKind'
			scope_id: w.c_global_ident
		})
		ident:    kind
		scope_id: w.c_global_ident
	})
}

// typeinfo_init_expr builds a `TypeInfo{...}` struct init expression from `ti`.
// NOTE: `fields`/`variants`/`elem`/`key`/`value` is empty since they are compile time only
// (currently only via `$for`) until runtime TypeInfo tables or other is implemented...
fn (mut c Cat) typeinfo_init_expr(mut code_ast ast.AST, ti TInfo, pos w.Pos) ast.ExprId {
	mut fields := []ast.KeyValueExpr{}
	fields << typeinfo_kv(mut code_ast, 'kind', typeinfo_kind_expr(mut code_ast, ti.kind,
		pos), pos)
	fields << typeinfo_kv(mut code_ast, 'name', code_ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  .string
		value: ti.name
	}), pos)
	fields << typeinfo_kv(mut code_ast, 'size', code_ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  .integer
		value: '${ti.size}'
	}), pos)
	fields << typeinfo_kv(mut code_ast, 'is_signed', code_ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  .bool
		value: '${ti.signed}'
	}), pos)
	fields << typeinfo_kv(mut code_ast, 'has_eq', code_ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  .bool
		value: '${ti.has_eq}'
	}), pos)
	fields << typeinfo_kv(mut code_ast, 'length', code_ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  .integer
		value: '${ti.length}'
	}), pos)
	fields << typeinfo_kv(mut code_ast, 'fields', c.make_typeinfo_empty_array_expr(mut code_ast,
		'FieldInfo', pos), pos)
	fields << typeinfo_kv(mut code_ast, 'variants', c.make_typeinfo_empty_array_expr(mut code_ast,
		'EnumVariantInfo', pos), pos)
	fields << typeinfo_kv(mut code_ast, 'attributes', c.make_string_array_expr(mut code_ast,
		ti.attributes, pos), pos)
	fields << typeinfo_kv(mut code_ast, w.c_typeinfo_elem_field, c.typeinfo_sub_info_expr(mut code_ast,
		ti.elem, pos), pos)
	fields << typeinfo_kv(mut code_ast, w.c_typeinfo_key_field, c.typeinfo_sub_info_expr(mut code_ast,
		ti.key, pos), pos)
	fields << typeinfo_kv(mut code_ast, w.c_typeinfo_value_field, c.typeinfo_sub_info_expr(mut code_ast,
		ti.value, pos), pos)
	return code_ast.make_expr(ast.UnionOrStructInitExpr{
		pos:             pos
		type_ident:      w.c_typeinfo_ident
		fields:          fields
		origin_scope_id: w.c_global_ident
	})
}

// typeinfo_sub_info_expr builds the `SubTypeInfo{...}` value init of a pointer/array/map sub info.
// An empty `sub` build the "unknown" default (kind `.void`, name '').
fn (mut c Cat) typeinfo_sub_info_expr(mut code_ast ast.AST, sub []TInfo, pos w.Pos) ast.ExprId {
	s := if sub.len > 0 {
		sub[0]
	} else {
		TInfo{
			kind: w.c_typeinfo_kind_void
		}
	}
	mut fields := []ast.KeyValueExpr{}
	fields << typeinfo_kv(mut code_ast, 'kind', typeinfo_kind_expr(mut code_ast, s.kind,
		pos), pos)
	fields << typeinfo_kv(mut code_ast, 'name', code_ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  .string
		value: s.name
	}), pos)
	fields << typeinfo_kv(mut code_ast, 'size', code_ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  .integer
		value: '${s.size}'
	}), pos)
	fields << typeinfo_kv(mut code_ast, 'is_signed', code_ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  .bool
		value: '${s.signed}'
	}), pos)
	fields << typeinfo_kv(mut code_ast, 'length', code_ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  .integer
		value: '${s.length}'
	}), pos)
	return code_ast.make_expr(ast.UnionOrStructInitExpr{
		pos:             pos
		type_ident:      w.c_typeinfo_sub_ident
		fields:          fields
		origin_scope_id: w.c_global_ident
	})
}

// make_typeinfo_empty_array_expr makes an empty `[]<elem_ident>{}` init expression.
fn (mut c Cat) make_typeinfo_empty_array_expr(mut code_ast ast.AST, elem_ident string, pos w.Pos) ast.ExprId {
	c.facts.stats.desugar.array_init_expr++
	return code_ast.make_expr(ast.ArrayInitExpr{
		pos: pos
		// NOTE: `ArrayInitExpr.type` is the element type
		type: types.Deferred{
			scope_id: w.c_global_ident
			ident:    elem_ident
		}
	})
}

fn (mut c Cat) make_string_array_expr(mut code_ast ast.AST, values []string, pos w.Pos) ast.ExprId {
	c.facts.stats.desugar.array_init_expr++
	mut exprs := []ast.ExprId{cap: values.len}
	for v in values {
		exprs << code_ast.make_expr(ast.BasicLitExpr{
			pos:   pos
			kind:  .string
			value: v
		})
	}
	return code_ast.make_expr(ast.ArrayInitExpr{
		pos:   pos
		type:  types.c_type_string // NOTE: `ArrayInitExpr.type` is the element type
		exprs: exprs
	})
}

fn subst_values_for_field(f TInfoField) []SubstValue {
	return [
		SubstValue{
			path:  ['name']
			kind:  .string
			value: f.name
		},
		SubstValue{
			path:  ['offset']
			value: '${f.offset}'
		},
		SubstValue{
			path:  ['type', 'name']
			kind:  .string
			value: f.info.name
		},
		SubstValue{
			path:  ['type', 'size']
			value: '${f.info.size}'
		},
		SubstValue{
			path:  ['type', 'length']
			value: '${f.info.length}'
		},
		SubstValue{
			path:  ['type', 'is_signed']
			kind:  .bool
			value: '${f.info.signed}'
		},
		SubstValue{
			path:  ['type', 'has_eq']
			kind:  .bool
			value: '${f.info.has_eq}'
		},
		SubstValue{
			path:    ['type', 'kind']
			is_enum: true
			value:   f.info.kind
		},
		SubstValue{
			path:  ['type', w.c_typeinfo_elem_field, 'name']
			kind:  .string
			value: if f.info.elem.len > 0 { f.info.elem[0].name } else { '' }
		},
		SubstValue{
			path:    ['type', w.c_typeinfo_elem_field, 'kind']
			is_enum: true
			value:   if f.info.elem.len > 0 { f.info.elem[0].kind } else { w.c_typeinfo_kind_void }
		},
		SubstValue{
			path:     ['attributes']
			is_array: true
			array:    f.attributes
		},
	]
}

// typeinfo_methods returns `ti`'s methods, excluding polymorphic, `.str()` and operator overloads.
fn (c &Cat) typeinfo_methods(code_ast &ast.AST, ti TInfo) ![]TInfoMethod {
	decl_ast := if ti.decl_ast_scope_id == code_ast.scope_id {
		code_ast
	} else {
		c.typeinfo_ast_of_scope(ti.decl_ast_scope_id) or {
			return error('declaration of `${ti.name}` was not found. Methods are unknown')
		}
	}
	mut methods := []TInfoMethod{}
	mut positions := []w.Pos{}
	for sid in decl_ast.body {
		stmt := decl_ast.stmt(sid)
		if stmt !is ast.DeclStmt {
			continue
		}
		decl := stmt as ast.DeclStmt
		if decl.ident in w.c_op_method_idents {
			continue
		}
		value := decl_ast.expr(decl.value)
		if value !is ast.FnExpr {
			continue
		}
		fe := value as ast.FnExpr
		if !fe.is_method || fe.is_polymorphic() || fe.params[0].type.ident(ptr: false) != ti.name
			|| fe.pos.input_id in c.automagic_str_input_ids {
			continue
		}
		rt := fe.return_type or { types.Type(types.Void{}) }
		value_type := rt.unwrap_option_result()
		return_type := if value_type is types.Void {
			TInfo{
				kind: w.c_typeinfo_kind_void
				name: 'void'
			}
		} else {
			key := ScopeKey.from_id(decl_ast.scope_id)
			c.typeinfo_from_type(decl_ast, c.facts.resolve_type(value_type, key), [],
				false)!
		}
		mut at := positions.len
		for at > 0 && (positions[at - 1].input_id > fe.pos.input_id
			|| (positions[at - 1].input_id == fe.pos.input_id
			&& positions[at - 1].index > fe.pos.index)) {
			at--
		}
		positions.insert(at, fe.pos)
		methods.insert(at, TInfoMethod{
			name:        decl.ident
			attributes:  typeinfo_attr_strings(decl_ast, fe.attributes)
			is_pub:      fe.is_pub
			is_option:   rt is types.OptionType
			is_result:   rt is types.ResultType
			params:      fe.params.len - 1
			return_type: return_type
		})
	}
	return methods
}

fn subst_values_for_method(m TInfoMethod) []SubstValue {
	return [
		SubstValue{
			path:  ['name']
			kind:  .string
			value: m.name
		},
		SubstValue{
			path:  ['is_pub']
			kind:  .bool
			value: '${m.is_pub}'
		},
		SubstValue{
			path:  ['is_option']
			kind:  .bool
			value: '${m.is_option}'
		},
		SubstValue{
			path:  ['is_result']
			kind:  .bool
			value: '${m.is_result}'
		},
		SubstValue{
			path:  ['params', 'len']
			value: '${m.params}'
		},
		SubstValue{
			path:  ['return_type', 'name']
			kind:  .string
			value: m.return_type.name
		},
		SubstValue{
			path:  ['return_type', 'size']
			value: '${m.return_type.size}'
		},
		SubstValue{
			path:  ['return_type', 'is_signed']
			kind:  .bool
			value: '${m.return_type.signed}'
		},
		SubstValue{
			path:    ['return_type', 'kind']
			is_enum: true
			value:   m.return_type.kind
		},
		SubstValue{
			path:     ['attributes']
			is_array: true
			array:    m.attributes
		},
	]
}

fn subst_values_for_variant(v TInfoVariant) []SubstValue {
	return [
		SubstValue{
			path:  ['name']
			kind:  .string
			value: v.name
		},
		SubstValue{
			path:  ['value']
			value: '${v.value}'
		},
	]
}

// comptime_for unrolls a `$for <ident> in typeof(<T>).fields/.variants { ... }` loop.
fn (mut c Cat) comptime_for(mut code_ast ast.AST, stmt ast.CompTimeStmt) ![]ast.StmtId {
	assert stmt.ident == .for
	for_any := code_ast.stmt(stmt.stmt)
	if for_any !is ast.ForStmt {
		return error('(${@FILE_LINE}) `\$for` expects a for-in statement, got ${for_any.type_name()}')
	}
	fs := for_any as ast.ForStmt
	iter_hint := '`\$for` expects `typeof(<T>).fields`, `typeof(<T>).variants` or `typeof(<T>).methods` as its iterable'
	iter := code_ast.expr(fs.cond)
	if iter !is ast.MemberExpr {
		return error(iter_hint)
	}
	member := iter as ast.MemberExpr
	left := code_ast.expr(member.left)
	if left !is ast.CompTimeExpr {
		return error(iter_hint)
	}
	ct := left as ast.CompTimeExpr
	if ct.ident != .typeof {
		return error(iter_hint)
	}
	ti := c.comptime_typeof_tinfo(&code_ast, ct)!
	return c.comptime_for_unroll(mut code_ast, stmt, ti)!
}

// comptime_for_unroll "unrolls" a `$for` loop.
fn (mut c Cat) comptime_for_unroll(mut code_ast ast.AST, stmt ast.CompTimeStmt, ti TInfo) ![]ast.StmtId {
	fs := code_ast.stmt(stmt.stmt) as ast.ForStmt
	member := code_ast.expr(fs.cond) as ast.MemberExpr
	mut items := [][]SubstValue{}
	match member.ident {
		'fields' {
			if ti.kind !in [w.c_typeinfo_kind_struct, w.c_typeinfo_kind_union] {
				return error('`.fields` iteration requires a struct or union type, `${ti.name}` is `.${ti.kind}`')
			}
			for f in ti.fields {
				items << subst_values_for_field(f)
			}
		}
		'variants' {
			if ti.kind != w.c_typeinfo_kind_enum {
				return error('`.variants` iteration requires an enum type, `${ti.name}` is `.${ti.kind}`')
			}
			for v in ti.variants {
				items << subst_values_for_variant(v)
			}
		}
		'methods' {
			if ti.kind !in [w.c_typeinfo_kind_struct, w.c_typeinfo_kind_union, w.c_typeinfo_kind_enum] {
				return error('`.methods` iteration requires a struct, union or enum type, `${ti.name}` is `.${ti.kind}`')
			}
			for m in c.typeinfo_methods(&code_ast, ti)! {
				items << subst_values_for_method(m)
			}
		}
		else {
			return error('`\$for` can only iterate `.fields`, `.variants` or `.methods`, got `.${member.ident}`')
		}
	}
	mut body_ids := []ast.StmtId{}
	for i, item in items {
		copy_id := code_ast.copy_stmt_from(&code_ast, fs.body)
		c.comptime_for_rescope(mut code_ast, copy_id, i)
		mut values := item.clone()
		if code_ast.stmt(copy_id) is ast.BlockStmt {
			for mut v in values {
				if v.is_array {
					v.view = '${c_tmp_comptime_for_view_prefix}${c.comptime_for_view_counter}'
					c.comptime_for_view_counter++
				}
			}
		}
		c.comptime_for_substitute_stmt(mut code_ast, copy_id, fs.ident, values)!
		for v in values {
			if v.view in c.comptime_for_views_used {
				c.comptime_for_views_used.delete(v.view)
				c.comptime_for_add_view(mut code_ast, copy_id, v)!
			}
		}
		c.facts.stats.add(stats(&code_ast, ast.Node(copy_id)))
		body_ids << copy_id
	}
	c.comptime_delete_stmt(mut code_ast, stmt.stmt)
	return body_ids
}

// HACK: V  workaround - do not use
// comptime_for_add_view declares the `::` "view" `v.view` at the start of block `copy_id` on a `[N]string` const.
fn (mut c Cat) comptime_for_add_view(mut code_ast ast.AST, copy_id ast.StmtId, v SubstValue) ! {
	mut blk := code_ast.stmt(copy_id) as ast.BlockStmt
	pos := blk.pos
	scope_id := blk.scope_id
	view_type := types.Type(types.Array{
		value_type: types.c_type_string
	})
	view_init := code_ast.make_expr(ast.ArrayInitExpr{
		pos:  pos
		type: types.c_type_string
	})
	view_decl := ast_decl_typed(mut code_ast, v.view, view_init, view_type, scope_id,
		pos)
	mut vd := code_ast.stmt(view_decl) as ast.DeclStmt
	vd.hints.set(.const)
	code_ast.set_stmt(view_decl, vd)
	c.upsert_var(scope_id, v.view, view_type)!
	c.set_var_const_hint(scope_id, v.view)!
	if v.array.len == 0 {
		blk.body.insert(0, view_decl)
		code_ast.set_stmt(copy_id, blk)
		return
	}
	data_ident := '${v.view}_data'
	data_type := types.Type(types.FixedArray{
		value_type: types.c_type_string
		len:        v.array.len
	})
	mut lits := []ast.ExprId{cap: v.array.len}
	for s in v.array {
		lits << ast_literal(mut code_ast, .string, s, pos)
	}
	data_init := code_ast.make_expr(ast.ArrayInitExpr{
		pos:      pos
		type:     data_type
		exprs:    lits
		is_fixed: true
	})
	data_decl := ast_decl_typed(mut code_ast, data_ident, data_init, data_type, scope_id,
		pos)
	mut d := code_ast.stmt(data_decl) as ast.DeclStmt
	d.hints.set(.const)
	code_ast.set_stmt(data_decl, d)
	c.upsert_var(scope_id, data_ident, data_type)!

	ptr_ident := '${v.view}_ptr'
	ptr_type := view_type.ref()
	ptr_decl := ast_decl_typed(mut code_ast, ptr_ident, ast_addr_of(mut code_ast, ast_ident(mut code_ast,
		v.view, scope_id, pos), pos), ptr_type, scope_id, pos)
	c.upsert_var(scope_id, ptr_ident, ptr_type)!
	data_ptr := ast_addr_of(mut code_ast, ast_index(mut code_ast, ast_ident(mut code_ast,
		data_ident, scope_id, pos), ast_literal(mut code_ast, .integer, '0', pos), pos),
		pos)
	set_data := ast_expr_stmt(mut code_ast, ast_assign(mut code_ast, ast_member(mut code_ast,
		ast_ident(mut code_ast, ptr_ident, scope_id, pos), 'data', scope_id, pos), data_ptr,
		pos), pos)
	set_len := ast_expr_stmt(mut code_ast, ast_assign(mut code_ast, ast_member(mut code_ast,
		ast_ident(mut code_ast, ptr_ident, scope_id, pos), 'len', scope_id, pos), ast_literal(mut code_ast,
		.integer, '${v.array.len}', pos), pos), pos)
	blk.body.insert(0, [data_decl, view_decl, ptr_decl, set_data, set_len])
	code_ast.set_stmt(copy_id, blk)
}

// set_var_const_hint sets var `ident` in `scope_id` as a `::` constant.
fn (mut c Cat) set_var_const_hint(scope_id string, ident string) ! {
	mut scope := c.facts.scope(ScopeKey.from_id(scope_id))
	existing := scope.find(ident) or {
		return error('var "${ident}" not found in scope "${scope.name}"')
	}
	var := existing as types.Var
	mut hints := var.hints
	hints.set(.const)
	scope.update(ident, types.Var{ ...var, hints: hints }) or {
		return error('error updating var "${ident}" in scope "${scope.name}": ${err.msg()}')
	}
}

// comptime_for_rescope gives a resolved `$for` body its own scope.
fn (mut c Cat) comptime_for_rescope(mut code_ast ast.AST, copy_id ast.StmtId, index int) {
	blk := code_ast.stmt(copy_id)
	if blk !is ast.BlockStmt {
		return
	}
	old_scope := (blk as ast.BlockStmt).scope_id
	new_scope := '${old_scope}.__it${index}'
	c.bake_subst_stmt(mut code_ast, copy_id, map[string]types.Type{}, old_scope, new_scope)
	mut b := code_ast.stmt(copy_id) as ast.BlockStmt
	b.is_scoped = true
	code_ast.set_stmt(copy_id, b)
}

fn comptime_for_member_path(code_ast &ast.AST, expr ast.Expr, var_ident string) ?[]string {
	if expr is ast.MemberExpr {
		left := code_ast.expr(expr.left)
		if left is ast.IdentExpr {
			if left.value == var_ident {
				return [expr.ident]
			}
			return none
		}
		mut path := comptime_for_member_path(code_ast, left, var_ident)?
		path << expr.ident
		return path
	}
	return none
}

fn comptime_for_subst_expr(mut code_ast ast.AST, v SubstValue, pos w.Pos) ast.ExprId {
	if v.is_enum {
		return typeinfo_kind_expr(mut code_ast, v.value, pos)
	}
	if v.is_array {
		mut exprs := []ast.ExprId{cap: v.array.len}
		for s in v.array {
			exprs << code_ast.make_expr(ast.BasicLitExpr{
				pos:   pos
				kind:  .string
				value: s
			})
		}
		return code_ast.make_expr(ast.ArrayInitExpr{
			pos:   pos
			type:  types.c_type_string // NOTE: `ArrayInitExpr.type` is the element type
			exprs: exprs
		})
	}
	return code_ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  v.kind
		value: v.value
	})
}

fn (mut c Cat) comptime_for_substitute_stmt(mut code_ast ast.AST, stmt_id ast.StmtId, var_ident string, values []SubstValue) ! {
	if stmt_id == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	match stmt {
		ast.BlockStmt {
			for child_id in stmt.body {
				c.comptime_for_substitute_stmt(mut code_ast, child_id, var_ident, values)!
			}
		}
		ast.ExprStmt {
			c.comptime_for_substitute_expr(mut code_ast, stmt.expr, var_ident, values)!
		}
		ast.DeclStmt {
			c.comptime_for_substitute_expr(mut code_ast, stmt.value, var_ident, values)!
		}
		ast.AssertStmt {
			c.comptime_for_substitute_expr(mut code_ast, stmt.expr, var_ident, values)!
			c.comptime_for_substitute_expr(mut code_ast, stmt.message, var_ident, values)!
		}
		ast.PrintStmt {
			c.comptime_for_substitute_expr(mut code_ast, stmt.expr, var_ident, values)!
		}
		ast.ReturnStmt {
			c.comptime_for_substitute_expr(mut code_ast, stmt.expr, var_ident, values)!
		}
		ast.ForStmt {
			c.comptime_for_substitute_stmt(mut code_ast, stmt.init, var_ident, values)!
			c.comptime_for_substitute_expr(mut code_ast, stmt.cond, var_ident, values)!
			c.comptime_for_substitute_expr(mut code_ast, stmt.incr, var_ident, values)!
			c.comptime_for_substitute_stmt(mut code_ast, stmt.body, var_ident, values)!
		}
		ast.DeferStmt {
			c.comptime_for_substitute_stmt(mut code_ast, stmt.body, var_ident, values)!
		}
		ast.ContextPushStmt {
			c.comptime_for_substitute_stmt(mut code_ast, stmt.body, var_ident, values)!
		}
		ast.CompTimeStmt {
			if stmt.ident == .if {
				inner := code_ast.stmt(stmt.stmt)
				if inner is ast.ExprStmt {
					if_expr := code_ast.expr(inner.expr)
					if if_expr is ast.IfExpr {
						c.comptime_for_substitute_comptime_if(mut code_ast, if_expr, var_ident,
							values)!
						return
					}
				}
			}
			c.comptime_for_substitute_stmt(mut code_ast, stmt.stmt, var_ident, values)!
		}
		else {}
	}
}

fn (mut c Cat) comptime_for_substitute_comptime_if(mut code_ast ast.AST, if_expr ast.IfExpr, var_ident string, values []SubstValue) ! {
	cond_values := values.map(SubstValue{
		...it
		view: ''
	})
	c.comptime_for_substitute_expr(mut code_ast, if_expr.cond, var_ident, cond_values)!
	c.comptime_for_substitute_stmt(mut code_ast, if_expr.body, var_ident, values)!
	for el in if_expr.elseif {
		c.comptime_for_substitute_expr(mut code_ast, el.cond, var_ident, cond_values)!
		c.comptime_for_substitute_stmt(mut code_ast, el.body, var_ident, values)!
	}
	c.comptime_for_substitute_stmt(mut code_ast, if_expr.else, var_ident, values)!
}

fn (mut c Cat) comptime_for_substitute_expr(mut code_ast ast.AST, expr_id ast.ExprId, var_ident string, values []SubstValue) ! {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.MemberExpr {
			if expr.dyn_ident != ast.c_nothing {
				c.comptime_for_substitute_expr(mut code_ast, expr.dyn_ident, var_ident,
					values)!
				dyn := code_ast.expr(expr.dyn_ident)
				if dyn is ast.BasicLitExpr && dyn.kind == .string {
					code_ast.delete_expr(expr.dyn_ident)
					code_ast.set_expr(expr_id, ast.MemberExpr{
						...expr
						ident:     dyn.value
						dyn_ident: ast.c_nothing
					})
				}
				c.comptime_for_substitute_expr(mut code_ast, expr.left, var_ident, values)!
				return
			}
			if path := comptime_for_member_path(&code_ast, expr, var_ident) {
				for v in values {
					if v.path == path {
						if v.view != '' {
							c.comptime_for_views_used[v.view] = true
							code_ast.set_expr(expr_id, ast.IdentExpr{
								pos:      expr.pos
								value:    v.view
								scope_id: expr.scope_id
							})
							return
						}
						new_id := comptime_for_subst_expr(mut code_ast, v, expr.pos)
						code_ast.set_expr(expr_id, code_ast.expr(new_id))
						return
					}
				}
			}
			c.comptime_for_substitute_expr(mut code_ast, expr.left, var_ident, values)!
		}
		ast.IdentExpr {
			if expr.value == var_ident {
				return error('the `\$for` variable `${var_ident}` can only be used via member access (e.g. `${var_ident}.name`) for now')
			}
		}
		ast.StringInterLitExpr {
			for child_id in expr.expr_ids {
				c.comptime_for_substitute_expr(mut code_ast, child_id, var_ident, values)!
			}
		}
		ast.CallExpr {
			c.comptime_for_substitute_expr(mut code_ast, expr.callee, var_ident, values)!
			for arg_id in expr.args {
				c.comptime_for_substitute_expr(mut code_ast, arg_id, var_ident, values)!
			}
			c.comptime_for_substitute_stmt(mut code_ast, expr.or_block, var_ident, values)!
		}
		ast.InfixExpr {
			c.comptime_for_substitute_expr(mut code_ast, expr.left, var_ident, values)!
			c.comptime_for_substitute_expr(mut code_ast, expr.right, var_ident, values)!
		}
		ast.AssignExpr {
			c.comptime_for_substitute_expr(mut code_ast, expr.left, var_ident, values)!
			c.comptime_for_substitute_expr(mut code_ast, expr.right, var_ident, values)!
		}
		ast.PrefixExpr {
			c.comptime_for_substitute_expr(mut code_ast, expr.right, var_ident, values)!
		}
		ast.GroupExpr {
			c.comptime_for_substitute_expr(mut code_ast, expr.expr, var_ident, values)!
		}
		ast.IndexExpr {
			c.comptime_for_substitute_expr(mut code_ast, expr.left, var_ident, values)!
			c.comptime_for_substitute_expr(mut code_ast, expr.index, var_ident, values)!
			c.comptime_for_substitute_stmt(mut code_ast, expr.or_block, var_ident, values)!
		}
		ast.ArrayInitExpr {
			for child_id in expr.exprs {
				c.comptime_for_substitute_expr(mut code_ast, child_id, var_ident, values)!
			}
			c.comptime_for_substitute_expr(mut code_ast, expr.init, var_ident, values)!
			c.comptime_for_substitute_expr(mut code_ast, expr.cap, var_ident, values)!
			c.comptime_for_substitute_expr(mut code_ast, expr.len, var_ident, values)!
			c.comptime_for_substitute_expr(mut code_ast, expr.allocator, var_ident, values)!
		}
		ast.MapInitExpr {
			for kv in expr.kv_exprs {
				c.comptime_for_substitute_expr(mut code_ast, kv.key, var_ident, values)!
				c.comptime_for_substitute_expr(mut code_ast, kv.value, var_ident, values)!
			}
			c.comptime_for_substitute_expr(mut code_ast, expr.allocator, var_ident, values)!
		}
		ast.UnionOrStructInitExpr {
			for kv in expr.fields {
				c.comptime_for_substitute_expr(mut code_ast, kv.value, var_ident, values)!
			}
		}
		ast.IfExpr {
			c.comptime_for_substitute_expr(mut code_ast, expr.match_expr, var_ident, values)!
			c.comptime_for_substitute_expr(mut code_ast, expr.cond, var_ident, values)!
			c.comptime_for_substitute_stmt(mut code_ast, expr.body, var_ident, values)!
			for el in expr.elseif {
				c.comptime_for_substitute_expr(mut code_ast, el.cond, var_ident, values)!
				c.comptime_for_substitute_stmt(mut code_ast, el.body, var_ident, values)!
			}
			c.comptime_for_substitute_stmt(mut code_ast, expr.else, var_ident, values)!
		}
		ast.FnExpr {
			c.comptime_for_substitute_stmt(mut code_ast, expr.body, var_ident, values)!
		}
		ast.CompTimeExpr {
			c.comptime_for_substitute_expr(mut code_ast, expr.expr, var_ident, values)!
		}
		ast.CastExpr {
			c.comptime_for_substitute_expr(mut code_ast, expr.expr, var_ident, values)!
		}
		else {}
	}
}
