// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The `$typeof` / `$for` / `$sizeof` engine, a port of `cat/gen_typeinfo.v`. It builds a `TInfo`
// description of a type and rewrites the AST: `$typeof(T)` becomes a `TypeInfo{...}` init and
// `$for` unrolls its body, so neither backend sees a comptime type expression.
$import mem
$import w
$import w.ast
$import w.facts
$import w.types

// TInfo is the CAT type description behind `$typeof`, `$for` and `$sizeof`
pub struct TInfo {
	kind              string // `TypeInfoKind` e.g. 'primitive', 'struct'
	name              string
	size              int
	align             int
	signed            bool
	has_eq            bool // `true`: type has user `==` method defined
	length            int // fixed array length
	fields            []TInfoField
	variants          []TInfoVariant
	// TODO: these could be fixed-size / stack?
	attributes        []string // `@[...]` attributes
	elem              []TInfo // pointer/array/fixed array element info, 0 or 1 items (recursive stack value fields are not allowed)
	key               []TInfo // map key info, 0 or 1 items
	value             []TInfo // map value info, 0 or 1 items
	decl_ast_scope_id string // AST scope id
}

pub struct TInfoField {
	name       string
	offset     int
	info       []TInfo // the field's own info, 0 or 1 items
	attributes []string // `@[...]` attributes
}

pub struct TInfoVariant {
	name  string
	value i64
}

pub struct TInfoMethod {
	name        string
	attributes  []string // `@[...]` attributes
	is_pub      bool
	is_option   bool // returns `?T`, `return_type` is `T`
	is_result   bool // returns `!T`, `return_type` is `T`
	params      int // number of parameters excl. receivers
	return_type TInfo
}

pub struct SubstValue {
	path     []string // member after the loop variable e.g. ['type', 'name']
	kind     ast.BasicLitKind = .integer
	value    string
	is_enum  bool // `value` is `TypeInfoKind`
	is_array bool // substitute with `[]string{...}` literal built from `array`...
	array    []string
	view     string // `[]string` view on a `[N]string` const of `array` in the unrolled block, '' for none
}

c_tmp_comptime_for_view_prefix :: '__ct_for_view_'

// typeinfo_attr_strings returns the attribute idents of `@[x: y]` as `x: y`.
fn (c &Cat) typeinfo_attr_strings(code_ast &ast.Ast, attrs [4]ast.Attribute) []string {
	out := []string{@allocator: c.allocator}
	for _, attribute in attrs {
		if attribute.ident == '' {
			continue
		}
		if attribute.value == ast.c_nothing {
			out << attribute.ident
			continue
		}
		value := code_ast.expr(attribute.value)
		if value.kind == .basic_lit {
			out << c.facts.intern('${attribute.ident}: ${value.data.lit.value}'@(c.allocator))
		} else if value.kind == .ident {
			out << c.facts.intern('${attribute.ident}: ${value.data.ident.value}'@(c.allocator))
		} else {
			out << attribute.ident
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
fn typeinfo_primitive(ident string, ptr_size int, al mem.Allocator) ?TInfo {
	size := match ident {
		'i8', 'u8', 'bool', 'char' { 1 }
		'i16', 'u16' { 2 }
		'i32', 'int', 'u32', 'f32' { 4 }
		'i64', 'u64', 'f64' { 8 }
		'isize', 'usize' { ptr_size }
		else { 0 }
	}
	if size == 0 {
		return none
	}
	signed_idents :[6]string: [6]string{'i8', 'i16', 'i32', 'int', 'i64', 'isize'}
	return TInfo{
		kind:       w.c_typeinfo_kind_primitive
		name:       ident
		size:       size
		align:      size
		signed:     ident in signed_idents
		fields:     []TInfoField{@allocator: al}
		variants:   []TInfoVariant{@allocator: al}
		attributes: []string{@allocator: al}
		elem:       []TInfo{@allocator: al}
		key:        []TInfo{@allocator: al}
		value:      []TInfo{@allocator: al}
	}
}

// typeinfo_literal_i64 returns the compile time integer value of `expr`, if it is a literal.
fn typeinfo_literal_i64(code_ast &ast.Ast, expr ast.Expr) ?i64 {
	if expr.kind == .basic_lit && expr.data.lit.lit_kind == .integer {
		return expr.data.lit.value.i64()
	}
	if expr.kind == .prefix && expr.data.prefix.operator.kind == .dash {
		inner := code_ast.expr(expr.data.prefix.right)
		if inner.kind == .basic_lit && inner.data.lit.lit_kind == .integer {
			return -inner.data.lit.value.i64()
		}
	}
	return none
}

// typeinfo_from_ident resolves a type identifier (e.g. `int`, `string`, `Point`) to its `TInfo`.
fn (c &Cat) typeinfo_from_ident(code_ast &ast.Ast, ident string) !TInfo {
	if ti := typeinfo_primitive(ident, int(c.layout.pointer_size), c.allocator) {
		return ti
	}
	if ident == w.c_builtin_rune_ident {
		return c.tinfo_new(w.c_typeinfo_kind_rune, w.c_builtin_rune_ident, 4, 4)
	}
	if ident == w.c_builtin_string_ident {
		// layout of the builtin `string` struct, but kind/name stay `string`
		st := c.typeinfo_from_decl_ident(code_ast, '', w.c_builtin_string_ident, c.no_visited()) or {
			c.tinfo_new('', '', 16, 8)
		}
		ti := c.tinfo_new(w.c_typeinfo_kind_string, w.c_builtin_string_ident, st.size, st.align)
		c.free_tinfo(st)
		return ti
	}
	return c.typeinfo_from_decl_ident(code_ast, '', ident, c.no_visited())!
}

// tinfo_new returns a `TInfo` with its arrays allocated and nothing else set.
fn (c &Cat) tinfo_new(kind string, name string, size int, align int) TInfo {
	return TInfo{
		kind:       kind
		name:       name
		size:       size
		align:      align
		fields:     []TInfoField{@allocator: c.allocator}
		variants:   []TInfoVariant{@allocator: c.allocator}
		attributes: []string{@allocator: c.allocator}
		elem:       []TInfo{@allocator: c.allocator}
		key:        []TInfo{@allocator: c.allocator}
		value:      []TInfo{@allocator: c.allocator}
	}
}

// free_tinfo frees the arrays of `ti` and of every nested info (their strings are pooled).
fn (c &Cat) free_tinfo(ti TInfo) {
	for _, f in ti.fields {
		for _, fi in f.info {
			c.free_tinfo(fi)
		}
		f.info.free()
		f.attributes.free()
	}
	ti.fields.free()
	ti.variants.free()
	ti.attributes.free()
	for _, e in ti.elem {
		c.free_tinfo(e)
	}
	ti.elem.free()
	for _, k in ti.key {
		c.free_tinfo(k)
	}
	ti.key.free()
	for _, v in ti.value {
		c.free_tinfo(v)
	}
	ti.value.free()
}

// typeinfo_methods returns `ti`'s methods, excluding polymorphic, `.str()` and operator overloads.
fn (c &Cat) typeinfo_methods(code_ast &ast.Ast, ti TInfo) ![]TInfoMethod {
	decl_ast := code_ast
	if ti.decl_ast_scope_id != code_ast.scope_id {
		decl_ast = c.typeinfo_ast_of_scope(ti.decl_ast_scope_id) or {
			return error('declaration of `${ti.name}` was not found. Methods are unknown'@error)
		}
	}
	ts := c.types_reg
	methods := []TInfoMethod{@allocator: c.allocator}
	positions := []w.Pos{@allocator: c.allocator}
	defer {
		positions.free()
	}
	for _, sid in decl_ast.body {
		stmt := decl_ast.stmt(sid)
		if stmt.kind != .decl || stmt.data.decl.ident in w.c_op_method_idents {
			continue
		}
		value := decl_ast.expr(stmt.data.decl.value)
		if value.kind != .fn_expr {
			continue
		}
		fe := decl_ast.fn_data(value)
		if !fe.is_method || c.fn_expr_is_poly_template(decl_ast.fn_data(value)) || ts.bare_ident(fe.params[0].tid) != ti.name
			|| int(value.pos.input_id) in c.automagic_str_input_ids {
			continue
		}
		rt := fe.return_tid
		value_tid := if rt > 0 { ts.unwrap_option_result(rt) } else { rt }
		return_type := TInfo{}
		if value_tid <= 0 || ts.kind_of(value_tid) == .void_type {
			return_type = c.tinfo_new(w.c_typeinfo_kind_void, 'void', 0, 0)
		} else {
			visited := c.no_visited()
			return_type = c.typeinfo_from_type(decl_ast, c.facts.resolve_type(value_tid, decl_ast.scope_id), visited, false) or {
				visited.free()
				c.free_tinfo_methods(methods)
				return err
			}
			visited.free()
		}
		at := int(positions.len)
		for at > 0 && (positions[at - 1].input_id > value.pos.input_id || (positions[at - 1].input_id == value.pos.input_id && positions[at - 1].index > value.pos.index)) {
			at--
		}
		positions.insert(at, value.pos)
		methods.insert(at, TInfoMethod{
			name:        stmt.data.decl.ident
			attributes:  c.typeinfo_attr_strings(decl_ast, fe.attributes)
			is_pub:      fe.is_pub
			is_option:   rt > 0 && ts.kind_of(rt) == .option
			is_result:   rt > 0 && ts.kind_of(rt) == .result
			params:      int(fe.params.len) - 1
			return_type: return_type
		})
	}
	return methods
}

// free_tinfo_methods frees `methods` and their infos.
fn (c &Cat) free_tinfo_methods(methods []TInfoMethod) {
	for _, m in methods {
		m.attributes.free()
		c.free_tinfo(m.return_type)
	}
	methods.free()
}

// no_visited returns an empty `visited` list for the recursion guard.
fn (c &Cat) no_visited() []string {
	return []string{@allocator: c.allocator}
}

fn (c &Cat) typeinfo_find_decl_id(decl_ast &ast.Ast, ident string) ?ast.StmtId {
	for _, stmt_id in decl_ast.body {
		k := decl_ast.stmt_kind(stmt_id)
		if k != .struct_decl && k != .enum_decl && k != .alias_decl {
			continue
		}
		stmt := decl_ast.stmt_ref(stmt_id)
		if stmt.kind == .struct_decl && decl_ast.struct_decl_data(*stmt).ident == ident {
			return stmt_id
		}
		if stmt.kind == .enum_decl && decl_ast.enum_decl_data(*stmt).ident == ident {
			return stmt_id
		}
		if stmt.kind == .alias_decl && stmt.data.alias_decl.ident == ident {
			return stmt_id
		}
	}
	return none
}

// typeinfo_ast_of_scope returns the AST of the module that declares `scope_id`, otherwise `none`.
fn (c &Cat) typeinfo_ast_of_scope(scope_id string) ?&ast.Ast {
	if c.baking_ast != nil && c.baking_ast.scope_id == scope_id {
		return c.baking_ast
	}
	for _, m in c.facts.modules {
		if m.code_ast.scope_id == scope_id {
			return m.code_ast
		}
	}
	if c.program_ast != nil && c.program_ast.scope_id == scope_id {
		return c.program_ast
	}
	return none
}

fn (c &Cat) typeinfo_from_decl_ident(code_ast &ast.Ast, scope_id string, ident string, visited []string) !TInfo {
	dot := ident.last_index('.') or { -1 }
	plain := if dot >= 0 { w.str_view(ident, dot + 1, int(ident.len)) } else { ident }
	if plain in visited {
		return error('recursive value type "${plain}", use a reference (`&${plain}`) instead'@error)
	}
	// a type declared in another module is looked up in that module first...
	if scope_id != '' && scope_id != code_ast.scope_id {
		if decl_ast := c.typeinfo_ast_of_scope(scope_id) {
			if stmt_id := c.typeinfo_find_decl_id(decl_ast, plain) {
				return c.typeinfo_from_decl(code_ast, decl_ast, stmt_id, visited)!
			}
		}
	}
	if stmt_id := c.typeinfo_find_decl_id(code_ast, plain) {
		return c.typeinfo_from_decl(code_ast, code_ast, stmt_id, visited)!
	}
	if c.baking_ast != nil && c.baking_ast.scope_id != code_ast.scope_id {
		if stmt_id := c.typeinfo_find_decl_id(c.baking_ast, plain) {
			return c.typeinfo_from_decl(code_ast, c.baking_ast, stmt_id, visited)!
		}
	}
	for _, m in c.facts.modules {
		if m.code_ast == code_ast {
			// NOTE: `code_ast` may *be* this module
			continue
		}
		if c.baking_ast != nil && m.code_ast == c.baking_ast {
			continue
		}
		if stmt_id := c.typeinfo_find_decl_id(m.code_ast, plain) {
			return c.typeinfo_from_decl(code_ast, m.code_ast, stmt_id, visited)!
		}
	}
	if c.program_ast != nil && c.program_ast != code_ast {
		if stmt_id := c.typeinfo_find_decl_id(c.program_ast, plain) {
			return c.typeinfo_from_decl(code_ast, c.program_ast, stmt_id, visited)!
		}
	}
	return error('unknown type "${ident}", type introspection supports primitives, `string` and declared struct/union/enum/alias types'@error)
}

// typeinfo_from_struct_decl returns the `TInfo` of `stmt`, computing C-ABI field offsets and sizes.
fn (c &Cat) typeinfo_from_struct_decl(code_ast &ast.Ast, stmt ast.Stmt, fields []ast.StructField, visited []string) !TInfo {
	sd := code_ast.struct_decl_data(stmt)
	vis := visited.clone(c.allocator)
	defer {
		vis.free()
	}
	vis << sd.ident
	kind := if sd.is_union { w.c_typeinfo_kind_union } else { w.c_typeinfo_kind_struct }
	ti := c.tinfo_new(kind, sd.ident, 0, 1)
	ti.has_eq = c.decls.user_op_idents[sd.ident][w.c_op_eq]
	ti.attributes = c.typeinfo_attr_strings(code_ast, sd.attributes)
	ti.decl_ast_scope_id = code_ast.scope_id
	offset := 0
	for _, field in fields {
		fti := c.typeinfo_from_type(code_ast, field.tid, vis, true) or {
			c.free_tinfo(ti)
			return err
		}
		falign := if fti.align > 0 { fti.align } else { 1 }
		foffset := if sd.is_union { 0 } else { align_up(offset, falign) }
		finfo := []TInfo{@allocator: c.allocator}
		finfo << fti
		ti.fields << TInfoField{
			name:       field.ident
			offset:     foffset
			info:       finfo
			attributes: c.typeinfo_attr_strings(code_ast, field.attributes)
		}
		if falign > ti.align {
			ti.align = falign
		}
		if sd.is_union {
			if fti.size > offset {
				offset = fti.size
			}
		} else {
			offset = foffset + fti.size
		}
	}
	ti.size = align_up(offset, ti.align)
	layout_key := '${sd.scope_id}.${sd.ident}' // scratch
	defer {
		context.@allocator.free(layout_key.str)
	}
	if layout_key in c.layout.foreign {
		// `@[foreign; size: X; align: Y]` *declared* C layout
		cl := c.layout.foreign[layout_key]
		ti.size = cl.size
		if cl.align > 0 {
			ti.align = cl.align
		}
	} else if sd.attributes.has(w.c_attr_foreign) {
		struct_kind := if sd.is_union { 'union' } else { 'struct' }
		c.free_tinfo(ti)
		return error('`${sd.ident}` is a `@[${w.c_attr_foreign}]` C ${struct_kind} without `@[${w.c_attr_size}: <bytes>]`, so its C size is unknown'@error)
	}
	return ti
}

// typeinfo_from_decl returns `TInfo` of a struct/union/enum/alias declaration, computing C-ABI field offsets and sizes.
fn (c &Cat) typeinfo_from_decl(code_ast &ast.Ast, decl_ast &ast.Ast, stmt_id ast.StmtId, visited []string) !TInfo {
	stmt := decl_ast.stmt(stmt_id)
	if stmt.kind == .struct_decl {
		return c.typeinfo_from_struct_decl(decl_ast, stmt, decl_ast.struct_decl_data(stmt).struct_fields, visited)!
	}
	if stmt.kind == .enum_decl {
		ed := decl_ast.enum_decl_data(stmt)
		backing := typeinfo_primitive(types.prim_name(ed.as_prim), int(c.layout.pointer_size), c.allocator) or {
			c.tinfo_new('', '', 4, 4)
		}
		ti := c.tinfo_new(w.c_typeinfo_kind_enum, ed.ident, backing.size, backing.align)
		ti.signed = backing.signed
		ti.decl_ast_scope_id = decl_ast.scope_id
		next := i64(0)
		for _, field in ed.enum_fields {
			value := next
			if field.value_id != ast.c_nothing {
				value = typeinfo_literal_i64(decl_ast, decl_ast.expr(field.value_id)) or {
					return error('enum "${ed.ident}" variant "${field.ident}" has a non-literal value, not supported by type introspection yet'@error)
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
	if stmt.kind == .alias_decl {
		return c.typeinfo_from_type(code_ast, stmt.data.alias_decl.target_tid, visited, true)!
	}
	return error('(${@code.file}:${@code.line}) unexpected declaration kind ${int(stmt.kind)}'@error)
}

// typeinfo_from_poly_instance builds the `TInfo` of a `.<...>` instance from template.
fn (c &Cat) typeinfo_from_poly_instance(code_ast &ast.Ast, tid types.TypeId, visited []string) !TInfo {
	rec := c.types_reg.get(tid)
	key := if rec.data.named.scope_id != '' { rec.data.named.scope_id } else { code_ast.scope_id }
	fqi := c.bake_find_poly_type(rec.data.named.ident, key) or {
		return error('unknown polymorphic type "${rec.data.named.ident}"'@error)
	}
	template := c.decls.poly_types[fqi]
	if template.poly_params.len != rec.data.named.poly_args.len {
		return error('polymorphic type "${rec.data.named.ident}" expects ${template.poly_params.len} type argument(s), got ${rec.data.named.poly_args.len}'@error)
	}
	bindings := #[string]types.TypeId{@allocator: c.allocator}
	order := []string{cap: template.poly_params.len, @allocator: c.allocator}
	defer {
		bindings.free()
		order.free()
	}
	for i, param in template.poly_params {
		if param.is_value {
			return error('type introspection of "${rec.data.named.ident}" does not support the value parameter `\$${param.ident}` yet'@error)
		}
		bindings[param.ident] = rec.data.named.poly_args[i]
		order << param.ident
	}
	decl := template.src.stmt(template.decl_id)
	if decl.kind != .struct_decl {
		return error('type introspection of "${rec.data.named.ident}" is only supported for a struct or union'@error)
	}
	fields := []ast.StructField{cap: template.src.struct_decl_data(decl).struct_fields.len, @allocator: code_ast.allocator}
	for _, field in template.src.struct_decl_data(decl).struct_fields {
		fields << ast.StructField{
			pos:        field.pos
			ident:      field.ident
			tid:        c.typeinfo_subst_poly(code_ast, field.tid, bindings)
			default_id: field.default_id
			attributes: field.attributes
		}
	}
	ti := c.typeinfo_from_struct_decl(template.src, decl, fields, visited)!
	fields.free()
	ti.name = c.bake_mangle(template.ident, order, bindings, []string{})
	return ti
}

// typeinfo_subst_poly returns `tid` with every `$T` replaced by the type.
// NOTE: the host substitutes the `$T` of an array, fixed array or map element on the by-value
// type, the port's `subst_poly_tid` builds the substituted records for every composite kind.
fn (c &Cat) typeinfo_subst_poly(code_ast &ast.Ast, tid types.TypeId, bindings #[string]types.TypeId) types.TypeId {
	return c.subst_poly_tid(code_ast, tid, bindings)
}

fn (c &Cat) typeinfo_from_type(code_ast &ast.Ast, tid types.TypeId, visited []string, with_sub bool) !TInfo {
	ts := c.types_reg
	if ts.refs(tid) > 0 {
		ti := c.tinfo_new(w.c_typeinfo_kind_pointer, ts.ident(tid), int(c.layout.pointer_size), int(c.layout.pointer_align))
		// self referencing type (e.g. `struct Node { next &Node }`)
		if with_sub {
			pointee := c.typeinfo_from_type(code_ast, ts.with_refs(tid, ts.refs(tid) - 1), visited, false) or { TInfo{} }
			if pointee.kind != '' {
				ti.elem << pointee
			}
		}
		return ti
	}
	rec := ts.get(tid)
	if rec.kind == .primitive {
		return typeinfo_primitive(types.prim_name(rec.data.prim.prim), int(c.layout.pointer_size), c.allocator) or {
			return error('unsupported primitive "${types.prim_name(rec.data.prim.prim)}" for type introspection'@error)
		}
	}
	if rec.kind == .string_type {
		return c.typeinfo_from_ident(code_ast, w.c_builtin_string_ident)!
	}
	if rec.kind == .rune_type {
		return c.tinfo_new(w.c_typeinfo_kind_rune, w.c_builtin_rune_ident, 4, 4)
	}
	if rec.kind == .tref || rec.kind == .deferred {
		if rec.data.named.poly_args.len > 0 {
			return c.typeinfo_from_poly_instance(code_ast, tid, visited)!
		}
		return c.typeinfo_from_decl_ident(code_ast, rec.data.named.scope_id, rec.data.named.ident, visited)!
	}
	if rec.kind == .struct_type || rec.kind == .union_type {
		ti := c.typeinfo_from_decl_ident(code_ast, rec.data.st.scope_id, rec.data.st.ident, visited)!
		// TODO: `chan T` is like V's `typeof(<chan>).name` (`chan <T>`), not `sync.Chan.<T>` struct...
		if c.is_chan_type(tid) {
			if inst := c.decls.poly_instances[rec.data.st.ident] {
				if inst.args.len == 1 {
					elem := c.typeinfo_from_type(code_ast, inst.args[0], visited, false) or { TInfo{} }
					elem_name := if elem.name != '' { elem.name } else { ts.ident(inst.args[0]) }
					ti.name = c.facts.intern('chan ${elem_name}'@(c.allocator))
				}
			}
		}
		return ti
	}
	if rec.kind == .enum_type {
		return c.typeinfo_from_decl_ident(code_ast, rec.data.en.scope_id, rec.data.en.ident, visited)!
	}
	if rec.kind == .alias_type {
		return c.typeinfo_from_type(code_ast, rec.data.al.value_type, visited, with_sub)!
	}
	if rec.kind == .array {
		// layout of the builtin `array` struct
		arr := c.typeinfo_from_decl_ident(code_ast, '', w.c_builtin_array_ident, visited)!
		ti := c.tinfo_new(w.c_typeinfo_kind_array, ts.ident(tid), arr.size, arr.align)
		c.free_tinfo(arr)
		if with_sub {
			elem := c.typeinfo_from_type(code_ast, rec.data.wrap.value_type, visited, false) or { TInfo{} }
			if elem.kind != '' {
				ti.elem << elem
			}
		}
		return ti
	}
	if rec.kind == .map_type {
		// layout of the builtin `map` struct
		m := c.typeinfo_from_decl_ident(code_ast, '', w.c_builtin_map_ident, visited)!
		ti := c.tinfo_new(w.c_typeinfo_kind_map, ts.ident(tid), m.size, m.align)
		c.free_tinfo(m)
		if with_sub {
			key := c.typeinfo_from_type(code_ast, rec.data.mp.key_type, visited, false) or { TInfo{} }
			if key.kind != '' {
				ti.key << key
			}
			value := c.typeinfo_from_type(code_ast, rec.data.mp.value_type, visited, false) or { TInfo{} }
			if value.kind != '' {
				ti.value << value
			}
		}
		return ti
	}
	if rec.kind == .fixed_array {
		elem := c.typeinfo_from_type(code_ast, rec.data.fa.value_type, visited, false)!
		length := rec.data.fa.len
		if length < 0 && rec.data.fa.len_expr != 0 {
			length_lit := typeinfo_literal_i64(code_ast, code_ast.expr(rec.data.fa.len_expr)) or {
				c.free_tinfo(elem)
				return error('fixed array sizes must be integer literals for type introspection'@error)
			}
			length = int(length_lit)
		}
		if length < 0 {
			c.free_tinfo(elem)
			return error('unresolved fixed array size for type introspection'@error)
		}
		ti := c.tinfo_new(w.c_typeinfo_kind_fixed_array, ts.ident(tid), align_up(elem.size, elem.align) * length, elem.align)
		ti.length = length
		ti.elem << elem
		return ti
	}
	if rec.kind == .fn_type {
		return c.tinfo_new(w.c_typeinfo_kind_fn, ts.ident(tid), int(c.layout.pointer_size), int(c.layout.pointer_align))
	}
	if rec.kind == .nil_type || rec.kind == .void_type {
		return c.tinfo_new(w.c_typeinfo_kind_void, w.c_builtin_void_ident, 0, 1)
	}
	return error('unsupported type "${ts.ident(tid)}" for type introspection'@error)
}

// comptime_typeof_tinfo returns `<inner>` of` expression `typeof(<inner>)` as `TInfo`.
fn (c &Cat) comptime_typeof_tinfo(code_ast &ast.Ast, expr ast.Expr) !TInfo {
	assert expr.data.ct.ct_ident == .typeof
	if expr.data.ct.poly_args.len == 1 {
		// `$typeof(T.<...>)`
		return c.typeinfo_from_type(code_ast, expr.data.ct.poly_args[0], c.no_visited(), true)!
	}
	inner_id := if code_ast.expr(expr.data.ct.left).kind == .group {
		code_ast.expr(expr.data.ct.left).data.group.left
	} else {
		expr.data.ct.left
	}
	refs := 0
	cur_id := inner_id
	for {
		cur := code_ast.expr(cur_id)
		if cur.kind == .prefix && cur.data.prefix.operator.kind == .amp {
			refs++
			cur_id = cur.data.prefix.right
			continue
		}
		break
	}
	inner := code_ast.expr(cur_id)

	value_scope := typeof_value_scope_id(inner)
	is_value := if inner.kind == .ident {
		value_scope != '' && c.facts.find_var(inner.data.ident.value, value_scope) > 0
	} else {
		value_scope != ''
	}
	if is_value {
		t := c.infer.infer_type_from_expr(code_ast, value_scope, cur_id) or {
			return error('`typeof` could not infer the type of the ${ast.expr_type_name(inner.kind)} value: ${err.msg()}'@error)
		}
		return c.typeinfo_from_type(code_ast, c.types_reg.with_refs(t, c.types_reg.refs(t) + refs), c.no_visited(), true)!
	}
	if inner.kind == .ident {
		ti := c.typeinfo_from_ident(code_ast, inner.data.ident.value)!
		// `typeof(&T)`
		for _ in 0..refs {
			wrapped := c.tinfo_new(w.c_typeinfo_kind_pointer, c.facts.intern('&${ti.name}'@(c.allocator)), int(c.layout.pointer_size), int(c.layout.pointer_align))
			wrapped.elem << ti
			ti = wrapped
		}
		return ti
	}
	return error('`typeof` currently expects a type identifier, got ${ast.expr_type_name(inner.kind)}'@error)
}

// typeof_value_scope_id returns the scope id of a `$typeof(<value>)` operand, else ''.
fn typeof_value_scope_id(e ast.Expr) string {
	if e.kind == .ident || e.kind == .member {
		return e.data.ident.scope_id
	}
	if e.kind == .call {
		return e.data.call.scope_id
	}
	return ''
}

// comptime_expr_typeof evaluates a `typeof(...)` CompTimeExpr and returns an ExprId of the resulting `TypeInfo{...}` init.
fn (c &Cat) comptime_expr_typeof(code_ast &ast.Ast, expr ast.Expr) !ast.ExprId {
	ti := c.comptime_typeof_tinfo(code_ast, expr)!
	c.facts.stats.comptime.typeof_expr--
	id := c.typeinfo_init_expr(code_ast, ti, expr.pos)
	c.free_tinfo(ti)
	return id
}

// typeinfo_kv makes one `key: value` entry of a struct init expression.
fn (c &Cat) typeinfo_kv(code_ast &ast.Ast, key string, value ast.ExprId, pos w.Pos) ast.KeyValue {
	return ast.KeyValue{
		key:   ast_ident(code_ast, key, w.c_global_ident, pos)
		value: value
	}
}

// typeinfo_kind_expr makes a `TypeInfoKind.<kind>` member expression.
fn (c &Cat) typeinfo_kind_expr(code_ast &ast.Ast, kind string, pos w.Pos) ast.ExprId {
	return ast_member(code_ast, ast_ident(code_ast, 'TypeInfoKind', w.c_global_ident, pos), kind, w.c_global_ident, pos)
}

// typeinfo_lit makes a basic literal expression of `kind`.
fn (c &Cat) typeinfo_lit(code_ast &ast.Ast, kind ast.BasicLitKind, value string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  pos
		data: ast.ExprData{
			lit: ast.BasicLitData{lit_kind: kind, value: value}
		}
	})
}

// typeinfo_init_expr builds a `TypeInfo{...}` struct init expression from `ti`.
// NOTE: `fields`/`variants`/`elem`/`key`/`value` is empty since they are compile time only
// (currently only via `$for`) until runtime TypeInfo tables or other is implemented...
fn (c &Cat) typeinfo_init_expr(code_ast &ast.Ast, ti TInfo, pos w.Pos) ast.ExprId {
	fields := []ast.KeyValue{@allocator: code_ast.allocator}
	fields << c.typeinfo_kv(code_ast, 'kind', c.typeinfo_kind_expr(code_ast, ti.kind, pos), pos)
	fields << c.typeinfo_kv(code_ast, 'name', c.typeinfo_lit(code_ast, .string, ti.name, pos), pos)
	fields << c.typeinfo_kv(code_ast, 'size', c.typeinfo_lit(code_ast, .integer, c.facts.intern('${ti.size}'@(c.allocator)), pos), pos)
	fields << c.typeinfo_kv(code_ast, 'is_signed', c.typeinfo_lit(code_ast, .bool, bool_lit_text(ti.signed), pos), pos)
	fields << c.typeinfo_kv(code_ast, 'has_eq', c.typeinfo_lit(code_ast, .bool, bool_lit_text(ti.has_eq), pos), pos)
	fields << c.typeinfo_kv(code_ast, 'length', c.typeinfo_lit(code_ast, .integer, c.facts.intern('${ti.length}'@(c.allocator)), pos), pos)
	fields << c.typeinfo_kv(code_ast, 'fields', c.make_typeinfo_empty_array_expr(code_ast, 'FieldInfo', pos), pos)
	fields << c.typeinfo_kv(code_ast, 'variants', c.make_typeinfo_empty_array_expr(code_ast, 'EnumVariantInfo', pos), pos)
	fields << c.typeinfo_kv(code_ast, 'attributes', c.make_string_array_expr(code_ast, ti.attributes, pos), pos)
	fields << c.typeinfo_kv(code_ast, w.c_typeinfo_elem_field, c.typeinfo_sub_info_expr(code_ast, ti.elem, pos), pos)
	fields << c.typeinfo_kv(code_ast, w.c_typeinfo_key_field, c.typeinfo_sub_info_expr(code_ast, ti.key, pos), pos)
	fields << c.typeinfo_kv(code_ast, w.c_typeinfo_value_field, c.typeinfo_sub_info_expr(code_ast, ti.value, pos), pos)
	return code_ast.make_expr(ast.Expr{
		kind: .struct_init
		pos:  pos
		data: ast.ExprData{
			struct_ini: ast.StructInitData{
				value:           w.c_typeinfo_ident
				origin_scope_id: w.c_global_ident
				kvs:             fields
			}
		}
	})
}

// typeinfo_sub_info_expr builds the `SubTypeInfo{...}` value init of a pointer/array/map sub info.
// An empty `sub` build the "unknown" default (kind `.void`, name '').
fn (c &Cat) typeinfo_sub_info_expr(code_ast &ast.Ast, sub []TInfo, pos w.Pos) ast.ExprId {
	s := if sub.len > 0 { sub[0] } else { c.tinfo_new(w.c_typeinfo_kind_void, '', 0, 0) }
	fields := []ast.KeyValue{@allocator: code_ast.allocator}
	fields << c.typeinfo_kv(code_ast, 'kind', c.typeinfo_kind_expr(code_ast, s.kind, pos), pos)
	fields << c.typeinfo_kv(code_ast, 'name', c.typeinfo_lit(code_ast, .string, s.name, pos), pos)
	fields << c.typeinfo_kv(code_ast, 'size', c.typeinfo_lit(code_ast, .integer, c.facts.intern('${s.size}'@(c.allocator)), pos), pos)
	fields << c.typeinfo_kv(code_ast, 'is_signed', c.typeinfo_lit(code_ast, .bool, bool_lit_text(s.signed), pos), pos)
	fields << c.typeinfo_kv(code_ast, 'length', c.typeinfo_lit(code_ast, .integer, c.facts.intern('${s.length}'@(c.allocator)), pos), pos)
	return code_ast.make_expr(ast.Expr{
		kind: .struct_init
		pos:  pos
		data: ast.ExprData{
			struct_ini: ast.StructInitData{
				value:           w.c_typeinfo_sub_ident
				origin_scope_id: w.c_global_ident
				kvs:             fields
			}
		}
	})
}

fn (c &Cat) make_typeinfo_empty_array_expr(code_ast &ast.Ast, elem_ident string, pos w.Pos) ast.ExprId {
	c.facts.stats.desugar.array_init_expr++
	elem_tid := c.types_reg.add_deferred(w.c_global_ident, elem_ident, 0)
	return code_ast.make_expr(ast.Expr{
		kind: .array_init
		pos:  pos
		data: ast.ExprData{
			array_ini: ast.ArrayInitData{
				tid:   elem_tid // NOTE: `ArrayInitData.tid` is the element type
				exprs: []ast.ExprId{@allocator: code_ast.allocator}
			}
		}
	})
}

fn (c &Cat) make_string_array_expr(code_ast &ast.Ast, values []string, pos w.Pos) ast.ExprId {
	c.facts.stats.desugar.array_init_expr++
	exprs := []ast.ExprId{cap: values.len, @allocator: code_ast.allocator}
	for _, v in values {
		exprs << c.typeinfo_lit(code_ast, .string, v, pos)
	}
	return code_ast.make_expr(ast.Expr{
		kind: .array_init
		pos:  pos
		data: ast.ExprData{
			array_ini: ast.ArrayInitData{
				tid:   c.types_reg.tid_string() // NOTE: `ArrayInitData.tid` is the element type
				exprs: exprs
			}
		}
	})
}

// subst_path makes a `SubstValue` path array from up to three segments ('' = unused).
fn (c &Cat) subst_path(a string, b string, d string) []string {
	p := []string{cap: 3, @allocator: c.allocator}
	p << a
	if b != '' {
		p << b
	}
	if d != '' {
		p << d
	}
	return p
}

// free_subst_values frees the path/array buffers of `values` (their strings are pooled).
fn (c &Cat) free_subst_values(values []SubstValue) {
	for _, v in values {
		v.path.free()
	}
	values.free()
}

// subst_values_for_field returns the substitution values of one `$for` field item.
fn (c &Cat) subst_values_for_field(f TInfoField) []SubstValue {
	fi := if f.info.len > 0 {
		f.info[0]
	} else {
		c.tinfo_new(w.c_typeinfo_kind_void, '', 0, 0)
	}
	elem_name := if fi.elem.len > 0 { fi.elem[0].name } else { '' }
	elem_kind := if fi.elem.len > 0 { fi.elem[0].kind } else { w.c_typeinfo_kind_void }
	out := []SubstValue{cap: 11, @allocator: c.allocator}
	out << SubstValue{
		path:  c.subst_path('name', '', '')
		kind:  .string
		value: f.name
	}
	out << SubstValue{
		path:  c.subst_path('offset', '', '')
		value: c.facts.intern('${f.offset}'@(c.allocator))
	}
	out << SubstValue{
		path:  c.subst_path('type', 'name', '')
		kind:  .string
		value: fi.name
	}
	out << SubstValue{
		path:  c.subst_path('type', 'size', '')
		value: c.facts.intern('${fi.size}'@(c.allocator))
	}
	out << SubstValue{
		path:  c.subst_path('type', 'length', '')
		value: c.facts.intern('${fi.length}'@(c.allocator))
	}
	out << SubstValue{
		path:  c.subst_path('type', 'is_signed', '')
		kind:  .bool
		value: c.facts.intern('${fi.signed}'@(c.allocator))
	}
	out << SubstValue{
		path:  c.subst_path('type', 'has_eq', '')
		kind:  .bool
		value: c.facts.intern('${fi.has_eq}'@(c.allocator))
	}
	out << SubstValue{
		path:    c.subst_path('type', 'kind', '')
		is_enum: true
		value:   fi.kind
	}
	out << SubstValue{
		path:  c.subst_path('type', w.c_typeinfo_elem_field, 'name')
		kind:  .string
		value: elem_name
	}
	out << SubstValue{
		path:    c.subst_path('type', w.c_typeinfo_elem_field, 'kind')
		is_enum: true
		value:   elem_kind
	}
	out << SubstValue{
		path:     c.subst_path('attributes', '', '')
		is_array: true
		array:    f.attributes
	}
	return out
}

// subst_values_for_method returns the substitution values of one `$for` method item.
fn (c &Cat) subst_values_for_method(m TInfoMethod) []SubstValue {
	out := []SubstValue{cap: 10, @allocator: c.allocator}
	out << SubstValue{
		path:  c.subst_path('name', '', '')
		kind:  .string
		value: m.name
	}
	out << SubstValue{
		path:  c.subst_path('is_pub', '', '')
		kind:  .bool
		value: c.facts.intern('${m.is_pub}'@(c.allocator))
	}
	out << SubstValue{
		path:  c.subst_path('is_option', '', '')
		kind:  .bool
		value: c.facts.intern('${m.is_option}'@(c.allocator))
	}
	out << SubstValue{
		path:  c.subst_path('is_result', '', '')
		kind:  .bool
		value: c.facts.intern('${m.is_result}'@(c.allocator))
	}
	out << SubstValue{
		path:  c.subst_path('params', 'len', '')
		value: c.facts.intern('${m.params}'@(c.allocator))
	}
	out << SubstValue{
		path:  c.subst_path('return_type', 'name', '')
		kind:  .string
		value: m.return_type.name
	}
	out << SubstValue{
		path:  c.subst_path('return_type', 'size', '')
		value: c.facts.intern('${m.return_type.size}'@(c.allocator))
	}
	out << SubstValue{
		path:  c.subst_path('return_type', 'is_signed', '')
		kind:  .bool
		value: c.facts.intern('${m.return_type.signed}'@(c.allocator))
	}
	out << SubstValue{
		path:    c.subst_path('return_type', 'kind', '')
		is_enum: true
		value:   m.return_type.kind
	}
	out << SubstValue{
		path:     c.subst_path('attributes', '', '')
		is_array: true
		array:    m.attributes
	}
	return out
}

// subst_values_for_variant returns the substitution values of one `$for` variant item.
fn (c &Cat) subst_values_for_variant(v TInfoVariant) []SubstValue {
	out := []SubstValue{cap: 2, @allocator: c.allocator}
	out << SubstValue{
		path:  c.subst_path('name', '', '')
		kind:  .string
		value: v.name
	}
	out << SubstValue{
		path:  c.subst_path('value', '', '')
		value: c.facts.intern('${v.value}'@(c.allocator))
	}
	return out
}

// comptime_for_member_path appends the member path after the loop variable (`f.type.name` ->
// `['type', 'name']`) to `path` and returns `true`, or `false` if `e` is not rooted at it.
// NOTE: the host returns the path as `?[]string`, the port appends into a caller owned array.
fn (c &Cat) comptime_for_member_path(code_ast &ast.Ast, e ast.Expr, var_ident string, path []string) bool {
	if e.kind != .member {
		return false
	}
	left := code_ast.expr(e.data.ident.left)
	if left.kind == .ident {
		if left.data.ident.value != var_ident {
			return false
		}
		path << e.data.ident.value
		return true
	}
	if !c.comptime_for_member_path(code_ast, left, var_ident, path) {
		return false
	}
	path << e.data.ident.value
	return true
}

// comptime_for_subst_expr makes the literal expression a substituted member read becomes.
fn (c &Cat) comptime_for_subst_expr(code_ast &ast.Ast, v SubstValue, pos w.Pos) ast.ExprId {
	if v.is_enum {
		return c.typeinfo_kind_expr(code_ast, v.value, pos)
	}
	if v.is_array {
		exprs := []ast.ExprId{cap: v.array.len, @allocator: code_ast.allocator}
		for _, str in v.array {
			exprs << c.typeinfo_lit(code_ast, .string, str, pos)
		}
		// NOTE: `ArrayInitData.tid` is the array type
		return code_ast.make_expr(ast.Expr{
			kind: .array_init
			pos:  pos
			data: ast.ExprData{
				array_ini: ast.ArrayInitData{
					tid:   c.types_reg.tid_string() // NOTE: `ArrayInitData.tid` is the element type
					exprs: exprs
				}
			}
		})
	}
	return c.typeinfo_lit(code_ast, v.kind, v.value, pos)
}

// comptime_for_substitute_comptime_if substitutes the `$if` chain `s` and returns `true`, `false` if `s` is no `$if`.
fn (c &Cat) comptime_for_substitute_comptime_if(code_ast &ast.Ast, s ast.Stmt, var_ident string, values []SubstValue) bool {
	if s.data.ct.ct_ident != .if {
		return false
	}
	inner := code_ast.stmt(s.data.ct.stmt_body)
	if inner.kind != .expr_stmt {
		return false
	}
	e := code_ast.expr(inner.data.es.expr)
	if e.kind != .if_expr {
		return false
	}
	// a condition gets a literal, not the view
	cond_values := values.clone(c.allocator)
	defer {
		cond_values.free()
	}
	for i, _ in cond_values {
		cond_values[i].view = ''
	}
	c.comptime_for_substitute_expr(code_ast, e.data.if.cond, var_ident, cond_values)
	for _, el in e.data.if.elseif {
		c.comptime_for_substitute_expr(code_ast, el.cond, var_ident, cond_values)
	}
	c.comptime_for_substitute_stmt(code_ast, e.data.if.body, var_ident, values)
	for _, el in e.data.if.elseif {
		c.comptime_for_substitute_stmt(code_ast, el.body, var_ident, values)
	}
	c.comptime_for_substitute_stmt(code_ast, e.data.if.else_id, var_ident, values)
	return true
}

// comptime_for_substitute_stmt substitutes `<var>.<member>` reads in an unrolled `$for` body.
fn (c &Cat) comptime_for_substitute_stmt(code_ast &ast.Ast, id ast.StmtId, var_ident string, values []SubstValue) {
	if id == ast.c_nothing {
		return
	}
	s := code_ast.stmt(id)
	match s.kind {
		.block {
			for _, sid in s.data.block.body {
				c.comptime_for_substitute_stmt(code_ast, sid, var_ident, values)
			}
		}
		.decl {
			c.comptime_for_substitute_expr(code_ast, s.data.decl.value, var_ident, values)
		}
		.assert_stmt, .expr_stmt, .return_stmt {
			c.comptime_for_substitute_expr(code_ast, s.data.es.expr, var_ident, values)
			c.comptime_for_substitute_expr(code_ast, s.data.es.message, var_ident, values)
		}
		.print_stmt {
			c.comptime_for_substitute_expr(code_ast, s.data.print.expr, var_ident, values)
		}
		.for_stmt {
			c.comptime_for_substitute_stmt(code_ast, s.data.for.init, var_ident, values)
			c.comptime_for_substitute_expr(code_ast, s.data.for.cond, var_ident, values)
			c.comptime_for_substitute_expr(code_ast, s.data.for.incr, var_ident, values)
			c.comptime_for_substitute_stmt(code_ast, s.data.for.stmt_body, var_ident, values)
		}
		.context_push, .defer_stmt {
			c.comptime_for_substitute_stmt(code_ast, s.data.defer.stmt_body, var_ident, values)
		}
		.comptime_stmt {
			if c.comptime_for_substitute_comptime_if(code_ast, s, var_ident, values) {
				return
			}
			c.comptime_for_substitute_stmt(code_ast, s.data.ct.stmt_body, var_ident, values)
		}
		else {}
	}
}

fn (c &Cat) comptime_for_substitute_expr(code_ast &ast.Ast, id ast.ExprId, var_ident string, values []SubstValue) {
	if id == ast.c_nothing {
		return
	}
	e := code_ast.expr(id)
	match e.kind {
		.member {
			if e.data.ident.dyn_ident != ast.c_nothing {
				c.comptime_for_substitute_expr(code_ast, e.data.ident.dyn_ident, var_ident, values)
				dyn := code_ast.expr(e.data.ident.dyn_ident)
				if dyn.kind == .basic_lit && dyn.data.lit.lit_kind == .string {
					// `.$(f.name)` folds to a plain member read
					updated := e
					updated.data.ident.value = dyn.data.lit.value
					updated.data.ident.dyn_ident = ast.c_nothing
					code_ast.set_expr(id, updated)
					code_ast.set_expr(e.data.ident.dyn_ident, ast.Expr{
						kind: .mark
						pos:  e.pos
						data: ast.ExprData{
							mark: ast.MarkData{mark_kind: .deleted}
						}
					})
				}
				c.comptime_for_substitute_expr(code_ast, e.data.ident.left, var_ident, values)
				return
			}
			path := []string{cap: 3, @allocator: c.allocator}
			if c.comptime_for_member_path(code_ast, e, var_ident, path) {
				for _, v in values {
					if !subst_path_eq(v.path, path) {
						continue
					}
					if v.view != '' {
						c.comptime_for_views_used[v.view] = true
						code_ast.set_expr(id, ast.Expr{
							kind: .ident
							pos:  e.pos
							data: ast.ExprData{
								ident: ast.IdentData{value: v.view, scope_id: e.data.ident.scope_id, dyn_ident: ast.c_nothing}
							}
						})
						path.free()
						return
					}
					new_id := c.comptime_for_subst_expr(code_ast, v, e.pos)
					code_ast.set_expr(id, code_ast.expr(new_id))
					code_ast.set_expr(new_id, ast.Expr{
						kind: .mark
						pos:  e.pos
						data: ast.ExprData{
							mark: ast.MarkData{mark_kind: .deleted}
						}
					})
					path.free()
					return
				}
			}
			path.free()
			c.comptime_for_substitute_expr(code_ast, e.data.ident.left, var_ident, values)
		}
		.ident {
			if e.data.ident.value == var_ident {
				c.cat_error(code_ast, 'the `\$for` variable `${var_ident}` can only be used via member access (e.g. `${var_ident}.name`) for now'@error, e.pos)
			}
		}
		.string_inter {
			for _, x in code_ast.sinter_data(e).exprs {
				c.comptime_for_substitute_expr(code_ast, x, var_ident, values)
			}
			c.comptime_for_substitute_expr(code_ast, code_ast.sinter_data(e).at_expr, var_ident, values)
		}
		.call {
			c.comptime_for_substitute_expr(code_ast, e.data.call.left, var_ident, values)
			for _, x in e.data.call.exprs {
				c.comptime_for_substitute_expr(code_ast, x, var_ident, values)
			}
			c.comptime_for_substitute_stmt(code_ast, e.data.call.or_block, var_ident, values)
		}
		.infix, .assign {
			c.comptime_for_substitute_expr(code_ast, e.data.infix.left, var_ident, values)
			c.comptime_for_substitute_expr(code_ast, e.data.infix.right, var_ident, values)
		}
		.prefix {
			c.comptime_for_substitute_expr(code_ast, e.data.prefix.right, var_ident, values)
		}
		.group, .cast_expr {
			c.comptime_for_substitute_expr(code_ast, e.data.group.left, var_ident, values)
		}
		.index {
			c.comptime_for_substitute_expr(code_ast, e.data.index.left, var_ident, values)
			c.comptime_for_substitute_expr(code_ast, e.data.index.right, var_ident, values)
			c.comptime_for_substitute_stmt(code_ast, e.data.index.or_block, var_ident, values)
		}
		.array_init {
			for _, x in e.data.array_ini.exprs {
				c.comptime_for_substitute_expr(code_ast, x, var_ident, values)
			}
			c.comptime_for_substitute_expr(code_ast, e.data.array_ini.init_id, var_ident, values)
			c.comptime_for_substitute_expr(code_ast, e.data.array_ini.cap_id, var_ident, values)
			c.comptime_for_substitute_expr(code_ast, e.data.array_ini.len_id, var_ident, values)
			c.comptime_for_substitute_expr(code_ast, e.data.array_ini.alloc_id, var_ident, values)
		}
		.map_init {
			for _, kv in e.data.map_ini.kvs {
				c.comptime_for_substitute_expr(code_ast, kv.key, var_ident, values)
				c.comptime_for_substitute_expr(code_ast, kv.value, var_ident, values)
			}
			c.comptime_for_substitute_expr(code_ast, e.data.map_ini.alloc_id, var_ident, values)
		}
		.struct_init {
			for _, kv in e.data.struct_ini.kvs {
				c.comptime_for_substitute_expr(code_ast, kv.value, var_ident, values)
			}
		}
		.if_expr {
			c.comptime_for_substitute_expr(code_ast, e.data.if.match_expr, var_ident, values)
			c.comptime_for_substitute_expr(code_ast, e.data.if.cond, var_ident, values)
			c.comptime_for_substitute_stmt(code_ast, e.data.if.body, var_ident, values)
			for _, el in e.data.if.elseif {
				c.comptime_for_substitute_expr(code_ast, el.cond, var_ident, values)
				c.comptime_for_substitute_stmt(code_ast, el.body, var_ident, values)
			}
			c.comptime_for_substitute_stmt(code_ast, e.data.if.else_id, var_ident, values)
		}
		.fn_expr {
			c.comptime_for_substitute_stmt(code_ast, code_ast.fn_data(e).body, var_ident, values)
		}
		.comptime_expr {
			c.comptime_for_substitute_expr(code_ast, e.data.ct.left, var_ident, values)
		}
		else {}
	}
}

// subst_path_eq returns `true` if the two member paths are identical.
fn subst_path_eq(a []string, b []string) bool {
	if a.len != b.len {
		return false
	}
	for i, x in a {
		if x != b[i] {
			return false
		}
	}
	return true
}

// comptime_for unrolls a `$for <ident> in typeof(<T>).fields/.variants { ... }` loop.
fn (c &Cat) comptime_for(code_ast &ast.Ast, stmt ast.Stmt) ![]ast.StmtId {
	assert stmt.data.ct.ct_ident == .for
	for_any := code_ast.stmt(stmt.data.ct.stmt_body)
	if for_any.kind != .for_stmt {
		return error('(${@code.file}:${@code.line}) `\$for` expects a for-in statement, got ${ast.stmt_type_name(for_any.kind)}'@error)
	}
	iter_hint := '`\$for` expects `typeof(<T>).fields`, `typeof(<T>).variants` or `typeof(<T>).methods` as its iterable'
	iter := code_ast.expr(for_any.data.for.cond)
	if iter.kind != .member {
		return error(iter_hint)
	}
	left := code_ast.expr(iter.data.ident.left)
	if left.kind != .comptime_expr {
		return error(iter_hint)
	}
	if left.data.ct.ct_ident != .typeof {
		return error(iter_hint)
	}
	ti := c.comptime_typeof_tinfo(code_ast, left)!
	body_ids := c.comptime_for_unroll(code_ast, stmt, ti) or {
		c.free_tinfo(ti)
		return err
	}
	c.free_tinfo(ti)
	return body_ids
}

// comptime_for_unroll "unrolls" a `$for` loop.
fn (c &Cat) comptime_for_unroll(code_ast &ast.Ast, stmt ast.Stmt, ti TInfo) ![]ast.StmtId {
	fs := code_ast.stmt(stmt.data.ct.stmt_body)
	member := code_ast.expr(fs.data.for.cond)
	items := [][]SubstValue{@allocator: c.allocator}
	// the substitution values of `.methods` items use the attribute arrays of `methods`
	methods := []TInfoMethod{@allocator: c.allocator}
	defer {
		for _, item in items {
			c.free_subst_values(item)
		}
		items.free()
		c.free_tinfo_methods(methods)
	}
	if member.data.ident.value == 'fields' {
		if ti.kind != w.c_typeinfo_kind_struct && ti.kind != w.c_typeinfo_kind_union {
			return error('`.fields` iteration requires a struct or union type, `${ti.name}` is `.${ti.kind}`'@error)
		}
		for _, f in ti.fields {
			items << c.subst_values_for_field(f)
		}
	} else if member.data.ident.value == 'variants' {
		if ti.kind != w.c_typeinfo_kind_enum {
			return error('`.variants` iteration requires an enum type, `${ti.name}` is `.${ti.kind}`'@error)
		}
		for _, v in ti.variants {
			items << c.subst_values_for_variant(v)
		}
	} else if member.data.ident.value == 'methods' {
		if ti.kind != w.c_typeinfo_kind_struct && ti.kind != w.c_typeinfo_kind_union && ti.kind != w.c_typeinfo_kind_enum {
			return error('`.methods` iteration requires a struct, union or enum type, `${ti.name}` is `.${ti.kind}`'@error)
		}
		methods = c.typeinfo_methods(code_ast, ti)!
		for _, m in methods {
			items << c.subst_values_for_method(m)
		}
	} else {
		return error('`\$for` can only iterate `.fields`, `.variants` or `.methods`, got `.${member.data.ident.value}`'@error)
	}
	body_ids := []ast.StmtId{cap: items.len, @allocator: code_ast.allocator}
	for i, item in items {
		copy_id := code_ast.copy_stmt(fs.data.for.stmt_body)
		c.comptime_for_rescope(code_ast, copy_id, i)
		if code_ast.stmt(copy_id).kind == .block {
			for j, v in item {
				if v.is_array {
					item[j].view = c.facts.intern('${c_tmp_comptime_for_view_prefix}${c.temp_id(code_ast)}'@(c.allocator))
				}
			}
		}
		c.comptime_for_substitute_stmt(code_ast, copy_id, fs.data.for.ident, item)
		for _, v in item {
			if v.view in c.comptime_for_views_used {
				c.comptime_for_views_used.delete(v.view)
				c.comptime_for_add_view(code_ast, copy_id, v)!
			}
		}
		c.facts.stats.add(stats_stmt(code_ast, code_ast.stmt(copy_id)))
		body_ids << copy_id
	}
	c.comptime_delete_stmt(code_ast, stmt.data.ct.stmt_body)
	return body_ids
}

// comptime_for_add_view declares the `::` "view" `v.view` at the start of block `copy_id` on a `[N]string` const.
fn (c &Cat) comptime_for_add_view(code_ast &ast.Ast, copy_id ast.StmtId, v SubstValue) ! {
	blk := code_ast.stmt(copy_id)
	pos := blk.pos
	scope_id := blk.data.block.scope_id
	view_tid := c.types_reg.add_array(c.types_reg.tid_string())
	view_init := code_ast.make_expr(ast.Expr{
		kind: .array_init
		pos:  pos
		data: ast.ExprData{
			array_ini: ast.ArrayInitData{
				tid: c.types_reg.tid_string() // NOTE: `ArrayInitData.tid` is the element type
			}
		}
	})
	view_decl := ast_decl_typed(code_ast, v.view, view_init, view_tid, scope_id, pos)
	vd := code_ast.stmt(view_decl)
	vd.data.decl.hints = vd.data.decl.hints.set(.const)
	code_ast.set_stmt(view_decl, vd)
	c.upsert_var(scope_id, v.view, view_tid)!
	c.set_var_const_hint(scope_id, v.view)!

	blk.data.block.body = blk.data.block.body.clone(code_ast.allocator)
	if v.array.len == 0 {
		blk.data.block.body.insert(0, view_decl)
		code_ast.set_stmt(copy_id, blk)
		return
	}
	data_ident := c.facts.intern('${v.view}_data'@(c.allocator))
	data_tid := c.types_reg.add_fixed_array(c.types_reg.tid_string(), v.array.len, 0)
	lits := []ast.ExprId{cap: v.array.len, @allocator: code_ast.allocator}
	for _, str in v.array {
		lits << ast_literal(code_ast, .string, str, pos)
	}
	data_init := code_ast.make_expr(ast.Expr{
		kind: .array_init
		pos:  pos
		data: ast.ExprData{
			array_ini: ast.ArrayInitData{
				tid:      data_tid
				exprs:    lits
				is_fixed: true
			}
		}
	})
	data_decl := ast_decl_typed(code_ast, data_ident, data_init, data_tid, scope_id, pos)
	d := code_ast.stmt(data_decl)
	d.data.decl.hints = d.data.decl.hints.set(.const)
	code_ast.set_stmt(data_decl, d)
	c.upsert_var(scope_id, data_ident, data_tid)!

	ptr_ident := c.facts.intern('${v.view}_ptr'@(c.allocator))
	ptr_tid := c.types_reg.with_refs(view_tid, 1)
	ptr_decl := ast_decl_typed(code_ast, ptr_ident, ast_addr_of(code_ast, ast_ident(code_ast, v.view, scope_id, pos), pos), ptr_tid, scope_id, pos)
	c.upsert_var(scope_id, ptr_ident, ptr_tid)!
	data_ptr := ast_addr_of(code_ast, ast_index(code_ast, ast_ident(code_ast, data_ident, scope_id, pos), ast_literal(code_ast, .integer, '0', pos), pos), pos)
	set_data := ast_expr_stmt(code_ast, ast_assign(code_ast, ast_member(code_ast, ast_ident(code_ast, ptr_ident, scope_id, pos), 'data', scope_id, pos), data_ptr, pos), pos)
	len_lit := ast_literal(code_ast, .integer, c.facts.intern('${v.array.len}'@(c.allocator)), pos)
	set_len := ast_expr_stmt(code_ast, ast_assign(code_ast, ast_member(code_ast, ast_ident(code_ast, ptr_ident, scope_id, pos), 'len', scope_id, pos), len_lit, pos), pos)
	blk.data.block.body.insert(0, data_decl)
	blk.data.block.body.insert(1, view_decl)
	blk.data.block.body.insert(2, ptr_decl)
	blk.data.block.body.insert(3, set_data)
	blk.data.block.body.insert(4, set_len)
	code_ast.set_stmt(copy_id, blk)
}

// set_var_const_hint sets var `ident` in `scope_id` as a `::` constant.
fn (c &Cat) set_var_const_hint(scope_id string, ident string) ! {
	r := c.facts.find_in_scope(ident, scope_id)
	if !r.found() {
		return error('var "${ident}" not found in scope "${scope_id}"'@error)
	}
	existing := c.facts.object_at(r.si, r.oi)
	hints := existing.hints.set(.const)
	if !c.facts.update(scope_id, facts.ObjectRec{
		kind:    .var_obj
		ident:   ident
		tid:     existing.tid
		hints:   hints
		foreign: existing.foreign
	}) {
		return error('error updating var "${ident}" in scope "${scope_id}"'@error)
	}
}

// comptime_for_rescope gives a resolved `$for` body its own scope.
fn (c &Cat) comptime_for_rescope(code_ast &ast.Ast, copy_id ast.StmtId, index int) {
	blk := code_ast.stmt(copy_id)
	if blk.kind != .block {
		return
	}
	old_scope := blk.data.block.scope_id
	new_scope := c.facts.intern('${old_scope}.__it${index}'@(c.allocator))
	c.bake_remap_scope_in_stmt(code_ast, copy_id, old_scope, new_scope)
	b := code_ast.stmt(copy_id)
	b.data.block.is_scoped = true
	code_ast.set_stmt(copy_id, b)
}
