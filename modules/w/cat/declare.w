// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.facts
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

pub enum SymKind {
	variable
	function
	type_decl
}

// Sym is a symbol of a top-level declaration.
pub struct Sym {
	kind              SymKind
	tid               types.TypeId // declared type, fn type or var type (0 until initializer is checked)
	unit              &Unit = nil
	stmt              ast.StmtId // top-level declaration statement
	expr              ast.ExprId // `fn_expr` of a fn or value of a var
	decl_scope_id     string
	key               string // fn scope id of a fn, `<scope>.<ident>` of a var
	is_pub            bool
	is_const          bool
	is_poly           bool // `$T` template
	pos               w.Pos
	receiver_poly_env &PolyEnv = nil
}

pub struct TypeTable {
	tids []types.TypeId
}

@[inline]
fn (t &TypeTable) get(id ast.ExprId) types.TypeId {
	if int(id) < int(t.tids.len) {
		return t.tids[int(id)]
	}
	return 0
}

fn (t &TypeTable) set(id ast.ExprId, tid types.TypeId) {
	if int(id) >= int(t.tids.len) {
		// grows while checked so we grow by half at once
		new_len := int(id) + 1 + int(t.tids.len) / 2
		grown :: []types.TypeId{len: new_len, @allocator: t.tids.allocator}
		mem.memcpy(grown.data, t.tids.data, isize(t.tids.len) * isize(t.tids.elem_size))
		t.tids.free()
		t.tids = grown
	}
	t.tids[int(id)] = tid
}

// unit_of_scope returns the unit of code declared in `scope_id`.
fn (c &Cat) unit_of_scope(scope_id string) &Unit {
	if scope_id.len <= 7 {
		return c.builtin
	}
	end := 7
	for end < int(scope_id.len) && scope_id[end] != `.` && scope_id[end] != `:` {
		end++
	}
	key_segment :: w.str_view(scope_id, 7, end)
	if key_segment == w.c_main_fn_ident {
		return c.program
	}
	if key_segment in c.unit_index_by_key {
		return c.units[c.unit_index_by_key[key_segment]]
	}
	return c.builtin
}

// add_sym declares `ident` in `unit`.
// add_sym returns `false` if it is already declared.
fn (c &Cat) add_sym(unit &Unit, ident string, sym Sym) bool {
	if ident in unit.syms {
		prev := unit.syms[ident]
		if c.is_ffi_lib_sym(prev) && c.is_ffi_lib_sym(sym) {
			// the same library may be declared in all files of a module
			return false
		}
		if sym.unit != nil && int(sym.stmt) in sym.unit.comptime_if_stmts && int(prev.stmt) !in sym.unit.comptime_if_stmts {
			usage :: if prev.kind == .variable { 'Var' } else { 'Type' }
			c.error_details('`\$if` branch "${ident}" redeclares an existing ${usage} in the surrounding scope "${unit.scope_id}" (declared in `${c.pos_str(prev.pos)}`)'@error, sym.pos, 'remove the outer "${ident}" declaration, or rename the one inside the `\$if` branch'@(c.allocator))
		} else if prev.kind == .type_decl && sym.kind == .type_decl {
			c.error('cannot redefine "${ident}" in scope "${unit.scope_id}" as ${c.type_decl_kind(sym)}; already registered as ${c.type_decl_kind(prev)}'@error, sym.pos)
		} else if prev.kind == .function && sym.kind == .function {
			if unit.is_program && ident == w.c_main_fn_ident {
				c.main_error(.redeclared, prev.pos)
			} else {
				c.error('redeclaration of function `${ident}` (declared in `${c.pos_str(prev.pos)}`) is not allowed'@error, sym.pos)
			}
		} else if prev.kind == .function || sym.kind == .function {
			value_pos := if prev.kind == .function { sym.pos } else { prev.pos }
			c.error_details('shadowing of existing function `${ident}` is not allowed'@error, value_pos, 'a function and a value can not share the same name `${ident}`, rename one of them'@(c.allocator))
		} else {
			c.error('redeclaration of `${ident}` (declared in `${c.pos_str(prev.pos)}`) is not allowed'@error, sym.pos)
		}
		return false
	}
	unit.syms[ident] = sym
	return true
}

// type_decl_kind returns kind of type declaration `sym`, `Struct`, `Union`, `Enum` or `Alias`.
fn (c &Cat) type_decl_kind(sym Sym) string {
	st := sym.unit.code_ast.stmt(sym.stmt)
	return match st.kind {
		.struct_decl {
			if sym.unit.code_ast.struct_decl_data(st).is_union {
				'Union'
			} else {
				'Struct'
			}
		}
		.enum_decl { 'Enum' }
		else { 'Alias' }
	}
}

// pos_str formats `pos` as `file:line:col`.
fn (c &Cat) pos_str(pos w.Pos) string {
	input :: c.facts.get_input(pos.input_id) or { w.Input{} }
	file :: if input.type == .file { os_file_name(input.source) } else { '<memory>' }
	return '${file}:${pos.line}:${pos.col}'@(c.allocator)
}

// os_file_name returns the last path segment of `path`.
fn os_file_name(path string) string {
	i := int(path.len) - 1
	for i >= 0 && path[i] != `/` && path[i] != `\\` {
		i--
	}
	return w.str_view(path, i + 1, int(path.len))
}

// unit_for_decl returns the unit of a top-level declaration in `scope_id` of `unit`.
@[inline]
fn (c &Cat) unit_for_decl(unit &Unit, scope_id string) &Unit {
	if unit.is_program && scope_id == w.c_global_ident {
		return c.builtin
	}
	return unit
}

// register_foreign_layout registers the `@[size]`/`@[align]` C layout of `@[foreign]` struct or union `struct_data` in `facts`.
fn (c &Cat) register_foreign_layout(unit &Unit, struct_data &ast.StructDeclData) {
	if !struct_data.attributes.has(w.c_attr_foreign) {
		return
	}
	size_attr :: struct_data.attributes.get(w.c_attr_size) or { return }
	size_bytes := c.attr_int(unit.code_ast, size_attr.value)
	if size_bytes <= 0 {
		return
	}
	align_bytes := 0
	if align_attr := struct_data.attributes.get(w.c_attr_align) {
		align_bytes = c.attr_int(unit.code_ast, align_attr.value)
	}
	c.facts.register_foreign_layout(struct_data.scope_id, struct_data.ident, size_bytes, align_bytes)
}

// declare_all declares the top-level code of all units.
fn (c &Cat) declare_all() {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			c.trace_time('declare', sw.elapsed().nanoseconds())
		}
	}
	for unit in c.units {
		c.declare_types(unit)
	}
	if c.has_errors {
		return
	}
	for unit in c.units {
		c.resolve_type_decls(unit)
	}
	c.refresh_ref_copies()
	for unit in c.units {
		c.declare_ffi_libs(unit)
	}
	for unit in c.units {
		c.declare_values(unit)
	}
	c.is_values_declared = true
	c.declare_delayed()
}

// DelayedDecl is a declaration depending on a `$run` constant.
struct DelayedDecl {
	unit &Unit = nil
	sid  ast.StmtId
}

fn (c &Cat) declare_delayed() {
	if c.delayed_decls.len == 0 {
		return
	}
	values := []DelayedDecl{@allocator: c.allocator}
	types_decls := []DelayedDecl{@allocator: c.allocator}
	for decl in c.delayed_decls {
		if decl.unit.code_ast.stmt_kind(decl.sid) == .decl {
			values << decl
		} else {
			types_decls << decl
		}
	}
	c.delayed_decls = values
	for decl in types_decls {
		c.resolve_type_decl(decl.unit, decl.sid)
	}
	c.refreshed_upto = 0
	c.refresh_ref_copies()
	for c.delayed_decls.len > 0 {
		c.declare_delayed_value(0)
	}
}

// declare_delayed_value declares delayed fn or global `index` of `delayed_decls`.
fn (c &Cat) declare_delayed_value(index int) {
	decl :: c.delayed_decls[index]
	c.delayed_decls.delete(index)
	c.declaring_decls << decl
	c.declare_value(decl.unit, decl.sid)
	c.declaring_decls.pop()
}

fn (c &Cat) is_declaring_ident(unit &Unit, name string) bool {
	for decl in c.declaring_decls {
		if c.is_delayed_ident(decl, unit, name) {
			return true
		}
	}
	return false
}

fn (c &Cat) declare_delayed_ident(unit &Unit, name string) bool {
	for i, decl in c.delayed_decls {
		if c.is_delayed_ident(decl, unit, name) {
			c.declare_delayed_value(i)
			return true
		}
	}
	return false
}

// is_delayed_ident returns `true` if delayed declaration `decl` declares `name` of `unit`.
fn (c &Cat) is_delayed_ident(decl DelayedDecl, unit &Unit, name string) bool {
	decl_data :: decl.unit.code_ast.stmt(decl.sid).data.decl
	if decl_data.ident != name {
		return false
	}
	decl_unit :: c.unit_for_decl(decl.unit, decl_data.scope_id)
	return decl_unit == unit || decl_unit == c.builtin
}

// is_delayed returns `true` and delays declaration `sid` of `unit`.
fn (c &Cat) is_delayed(unit &Unit, sid ast.StmtId) bool {
	if !c.is_decl_delayed {
		return false
	}
	c.is_decl_delayed = false
	c.delayed_decls << DelayedDecl{
		unit: unit
		sid:  sid
	}
	return true
}

// declare_types registers the struct, union, enum and alias declarations of `unit`.
fn (c &Cat) declare_types(unit &Unit) {
	a := unit.code_ast
	for sid in a.body {
		st := a.stmt(sid)
		match st.kind {
			.struct_decl {
				struct_data := a.struct_decl_data(st)
				decl_unit := c.unit_for_decl(unit, struct_data.scope_id)
				tid := types.TypeId(0)
				is_poly :: struct_data.poly_params.len > 0
				if !is_poly {
					tid = c.ts.add(types.TypeRec{
						kind: if struct_data.is_union { .union_type } else { .struct_type }
						data: types.TypeData{
							st: types.StructData{
								ident:      struct_data.ident
								scope_id:   struct_data.scope_id
								is_foreign: struct_data.attributes.has(w.c_attr_foreign)
							}
						}
					})
				}
				is_added :: c.add_sym(decl_unit, struct_data.ident, Sym{
					kind:          .type_decl
					tid:           tid
					unit:          decl_unit
					stmt:          sid
					decl_scope_id: struct_data.scope_id
					is_pub:        struct_data.is_pub
					is_poly:       is_poly
					pos:           st.pos
				})
				if is_added && !is_poly {
					c.insert_object(struct_data.scope_id, facts.ObjectRec{kind: .type_obj, ident: struct_data.ident, tid: tid})
					c.type_register_declared(tid)
					c.register_foreign_layout(decl_unit, struct_data)
				}
			}
			.enum_decl {
				enum_data :: a.enum_decl_data(st)
				decl_unit := c.unit_for_decl(unit, enum_data.scope_id)
				tid := c.ts.add(types.TypeRec{
					kind: .enum_type
					data: types.TypeData{
						en: types.EnumData{
							ident:    enum_data.ident
							scope_id: enum_data.scope_id
							as_prim:  enum_data.as_prim
						}
					}
				})
				if c.add_sym(decl_unit, enum_data.ident, Sym{
					kind:          .type_decl
					tid:           tid
					unit:          decl_unit
					stmt:          sid
					decl_scope_id: enum_data.scope_id
					is_pub:        enum_data.is_pub
					pos:           st.pos
				}) {
					c.insert_object(enum_data.scope_id, facts.ObjectRec{kind: .type_obj, ident: enum_data.ident, tid: tid})
					c.type_register_declared(tid)
				}
			}
			.alias_decl {
				alias_data :: st.data.alias_decl
				decl_unit := c.unit_for_decl(unit, alias_data.scope_id)
				tid :: c.ts.add(types.TypeRec{
					kind: .alias_type
					data: types.TypeData{
						al: types.AliasData{
							ident:    alias_data.ident
							scope_id: alias_data.scope_id
						}
					}
				})
				c.alias_scope[tid] = alias_data.scope_id
				if c.add_sym(decl_unit, alias_data.ident, Sym{
					kind:          .type_decl
					tid:           tid
					unit:          decl_unit
					stmt:          sid
					decl_scope_id: alias_data.scope_id
					is_pub:        alias_data.is_pub
					pos:           st.pos
				}) {
					c.insert_object(alias_data.scope_id, facts.ObjectRec{kind: .type_obj, ident: alias_data.ident, tid: tid})
				}
			}
			else {
				// values are declared by `declare_values`
			}
		}
	}
}

fn (c &Cat) insert_object(scope_id string, obj facts.ObjectRec) {
	if !c.facts.insert(scope_id, obj) {
		panic('(${@code.file}:${@code.line}) unexpected second object `${obj.ident}` in scope "${scope_id}"')
	}
}

fn (c &Cat) resolve_type_decls(unit &Unit) {
	for sid in unit.code_ast.body {
		c.resolve_type_decl(unit, sid)
	}
}

// resolve_type_decl resolves the types used by struct, union, enum or alias declaration `sid`.
fn (c &Cat) resolve_type_decl(unit &Unit, sid ast.StmtId) {
	a := unit.code_ast
	st := a.stmt(sid)
	c.is_decl_delayed = false
	match st.kind {
		.struct_decl {
			struct_data := a.struct_decl_data(st)
			if struct_data.poly_params.len > 0 {
				return
			}
			decl_unit := c.unit_for_decl(unit, struct_data.scope_id)
			tid := decl_unit.syms[struct_data.ident].tid
			fields := []types.TypeField{cap: int(struct_data.struct_fields.len), @allocator: c.ts.allocator}
			for i, field in struct_data.struct_fields {
				field_tid :: c.type_resolve_in(field.tid, struct_data.scope_id, field.pos, 'type', ' for field `${field.ident}`'@(c.allocator))
				struct_data.struct_fields[i].tid = field_tid
				fields << types.TypeField{
					ident:        field.ident
					tid:          field_tid
					default_expr: field.default_id
				}
			}
			if c.is_delayed(unit, sid) {
				return
			}
			rec := c.ts.get(tid)
			rec.data.st.fields = fields
			c.ts.set(tid, rec)
		}
		.enum_decl {
			enum_data :: a.enum_decl_data(st)
			decl_unit := c.unit_for_decl(unit, enum_data.scope_id)
			c.type_resolve_enum(decl_unit.syms[enum_data.ident].tid)
			c.is_delayed(unit, sid)
		}
		.alias_decl {
			alias_data :: st.data.alias_decl
			decl_unit :: c.unit_for_decl(unit, alias_data.scope_id)
			c.resolve_alias(decl_unit.syms[alias_data.ident])
			c.is_delayed(unit, sid)
		}
		else {
			// values are resolved by `declare_values`
		}
	}
}

// declare_ffi_libs registers `$system_library`/`$library` globals of `unit`.
fn (c &Cat) declare_ffi_libs(unit &Unit) {
	for sid in unit.code_ast.body {
		if is_ffi_lib_decl(unit.code_ast, sid) {
			c.declare_value(unit, sid)
		}
	}
}

// declare_values registers the fns, methods and globals of `unit`.
fn (c &Cat) declare_values(unit &Unit) {
	for sid in unit.code_ast.body {
		if unit.code_ast.stmt_kind(sid) == .decl && !is_ffi_lib_decl(unit.code_ast, sid) {
			c.declare_value(unit, sid)
		}
	}
}

// is_ffi_lib_decl returns `true` if `sid` in `a` is a `$system_library`/`$library` global declaration.
fn is_ffi_lib_decl(a &ast.Ast, sid ast.StmtId) bool {
	if a.stmt_kind(sid) != .decl {
		return false
	}
	value :: a.stmt(sid).data.decl.value
	if value == ast.c_nothing || a.expr_kind(value) != .comptime_expr {
		return false
	}
	ct_ident :: a.expr(value).data.ct.ct_ident
	return ct_ident == .system_library || ct_ident == .library
}

// declare_value registers the fn, method or global of declaration `sid`.
fn (c &Cat) declare_value(unit &Unit, sid ast.StmtId) {
	a := unit.code_ast
	st :: a.stmt(sid)
	c.is_decl_delayed = false
	decl := st.data.decl
	decl_unit := c.unit_for_decl(unit, decl.scope_id)
	if decl.value != ast.c_nothing && a.expr_kind(decl.value) == .fn_expr {
		c.declare_fn(decl_unit, sid, decl.value)
		c.is_delayed(unit, sid)
		return
	}
	key :: c.facts.intern('${decl.scope_id}.${decl.ident}'@(c.facts.allocator))
	tid := types.TypeId(0)
	if decl.type_hint_tid > 0 {
		tid = c.type_resolve(decl.type_hint_tid, decl.scope_id, st.pos)
		if c.is_delayed(unit, sid) {
			return
		}
		a.stmt_ref(sid).data.decl.type_hint_tid = tid
	}
	if decl.value != ast.c_nothing && a.expr_kind(decl.value) == .comptime_expr {
		comptime_data :: a.expr(decl.value).data.ct
		if comptime_data.ct_ident == .system_library || comptime_data.ct_ident == .library {
			lib_name :: c.comptime_string(decl_unit, decl.scope_id, comptime_data.left) or {
				directive :: if comptime_data.ct_ident == .library { '\$library' } else { '\$system_library' }
				c.error('`${directive}` argument is not a constant string'@error, st.pos)
				decl.ident
			}
			decl_unit.ffi_libs[decl.ident] = FFILib{
				name:      lib_name
				is_system: comptime_data.ct_ident == .system_library
			}
			tid = c.ts.add(types.TypeRec{
				kind: .ffi_lib
				data: types.TypeData{
					ffi: types.FFIData{
						ident:    decl.ident
						ffi_user: comptime_data.ct_ident == .library
					}
				}
			})
		}
	}
	if decl.foreign_lib != '' && tid > 0 && decl.foreign_getter {
		c.check_foreign_getter(decl, tid, st.pos)
	}
	is_added :: c.add_sym(decl_unit, decl.ident, Sym{
		kind:          .variable
		tid:           tid
		unit:          decl_unit
		stmt:          sid
		expr:          decl.value
		decl_scope_id: decl.scope_id
		key:           key
		is_pub:        decl.is_pub
		is_const:      decl.hints.has(.const)
		pos:           st.pos
	})
	if !is_added || tid <= 0 {
		return
	}
	if decl.foreign_lib != '' {
		c.insert_object(decl.scope_id, facts.ObjectRec{
			kind:    .var_obj
			ident:   decl.ident
			tid:     tid
			hints:   decl.hints
			foreign: c.foreign_of(decl_unit, decl.foreign_lib, if decl.foreign_symbol != '' { decl.foreign_symbol } else { decl.ident }, decl.foreign_getter)
		})
	} else {
		c.insert_object(decl.scope_id, facts.ObjectRec{kind: .var_obj, ident: decl.ident, tid: tid, hints: decl.hints})
	}
}

fn (c &Cat) foreign_lib_type(unit &Unit, lib string) types.TypeId {
	if lib_sym := c.lookup_top(unit, lib) {
		return lib_sym.tid
	}
	return 0
}

// FFILib is a library declared by a `$system_library`/`$library` variable.
pub struct FFILib {
	name      string
	is_system bool
}

// foreign_of returns the foreign info of a `$foreign <lib_var> ['symbol']` declaration in `unit`.
fn (c &Cat) foreign_of(unit &Unit, lib_var string, symbol string, is_getter bool) types.Foreign {
	lib := FFILib{
		name: lib_var
	}
	lib_unit := unit
	if lib_var !in unit.ffi_libs && lib_var in c.builtin.ffi_libs {
		lib_unit = c.builtin
	}
	if lib_var in lib_unit.ffi_libs {
		lib = lib_unit.ffi_libs[lib_var]
	}
	return types.Foreign{
		type:      c.foreign_lib_type(unit, lib_var)
		symbol:    symbol
		is_getter: is_getter
		lib:       lib.name
		is_system: lib.is_system
	}
}

// lookup_top returns top-level declaration `ident` visible in `unit`, or `none`.
fn (c &Cat) lookup_top(unit &Unit, ident string) ?Sym {
	if ident in unit.syms {
		return unit.syms[ident]
	}
	if ident in c.builtin.syms {
		return c.builtin.syms[ident]
	}
	return none
}

// has_top returns `true` if `ident` is a top-level declaration visible in `unit`.
@[inline]
fn (c &Cat) has_top(unit &Unit, ident string) bool {
	return ident in unit.syms || ident in c.builtin.syms
}

// declare_fn registers the fn or method `fn_expr` declared by `sid`.
fn (c &Cat) declare_fn(unit &Unit, sid ast.StmtId, fn_expr ast.ExprId) {
	a := unit.code_ast
	st :: a.stmt(sid)
	fn_data := a.fn_data(a.expr(fn_expr))
	is_poly := fn_data.poly_params.len > 0 || c.has_poly_params(fn_data)
	tid := types.TypeId(0)
	if !is_poly {
		tid = c.fn_type(unit, fn_data, st.pos)
		if c.is_decl_delayed {
			return
		}
	}
	key := ast.fn_scope_id(c.ts, fn_data)
	sym := Sym{
		kind:          .function
		tid:           tid
		unit:          unit
		stmt:          sid
		expr:          fn_expr
		decl_scope_id: fn_data.scope_id
		key:           key
		is_pub:        fn_data.is_pub
		is_poly:       is_poly
		pos:           st.pos
	}
	if fn_data.is_method && is_poly {
		c.declare_poly_method(unit, sym, fn_data)
		return
	}
	if fn_data.is_method {
		type_scope := facts.parent_scope_id(key)
		mkey :: c.method_key(type_scope, fn_data.value)
		if mkey in c.methods && is_operator_ident(fn_data.value) {
			c.error_details('duplicate operator method `${fn_data.value}` for `${c.type_source_name(c.ts.with_refs(fn_data.params[0].tid, 0))}`'@error, st.pos, 'value and reference receivers share one method entry, declare only one `${fn_data.value}` per type'@(c.allocator))
			return
		}
		if mkey in c.methods {
			c.method_redeclaration_error(fn_data.value, c.methods[mkey], sym)
			return
		}
		c.methods[mkey] = sym
		if tid > 0 {
			c.insert_object(type_scope, facts.ObjectRec{kind: .fn_obj, ident: fn_data.value, tid: tid})
		}
		return
	}
	if c.add_sym(unit, fn_data.value, sym) && tid > 0 {
		c.insert_object(fn_data.scope_id, facts.ObjectRec{kind: .fn_obj, ident: fn_data.value, tid: tid})
	}
}

// method_key returns the key of method `name` declared in type scope `type_scope`.
@[inline]
fn (c &Cat) method_key(type_scope string, name string) string {
	return c.facts.intern('${type_scope}.${name}'@(c.facts.allocator))
}

// has_poly_params returns `true` if a parameter or the return type of `fn_data` uses `$T`.
fn (c &Cat) has_poly_params(fn_data &ast.FnExprData) bool {
	for param in fn_data.params {
		if c.is_poly_type(param.tid) {
			return true
		}
	}
	return c.is_poly_type(fn_data.return_tid)
}

// is_poly_type returns `true` if `tid` contains a `$T` type parameter.
fn (c &Cat) is_poly_type(tid types.TypeId) bool {
	if tid <= 0 {
		return false
	}
	rec :: c.ts.get(tid)
	match rec.kind {
		.poly_param, .poly_value {
			return true
		}
		.array, .option, .result {
			return c.is_poly_type(rec.data.wrap.value_type)
		}
		.fixed_array {
			return c.is_poly_type(rec.data.fa.value_type)
		}
		.map_type {
			return c.is_poly_type(rec.data.mp.key_type) || c.is_poly_type(rec.data.mp.value_type)
		}
		.fn_type {
			for param in rec.data.fnt.params {
				if c.is_poly_type(param.tid) {
					return true
				}
			}
			return c.is_poly_type(rec.data.fnt.return_type)
		}
		.tref, .deferred {
			for poly_arg in rec.data.type_name.poly_args {
				if c.is_poly_type(poly_arg) {
					return true
				}
			}
		}
		else {}
	}
	return false
}

// fn_type resolves parameter and return types of `fn_data` in place and returns its fn type.
fn (c &Cat) fn_type(unit &Unit, fn_data &ast.FnExprData, pos w.Pos) types.TypeId {
	params := []types.ParamRec{cap: int(fn_data.params.len), @allocator: c.ts.allocator}
	for i, param in fn_data.params {
		param_tid :: c.type_resolve(param.tid, fn_data.scope_id, param.pos)
		fn_data.params[i].tid = param_tid
		params << types.ParamRec{
			ident:       param.ident
			tid:         param_tid
			is_variadic: param.is_variadic
		}
	}
	ret := types.TypeId(0)
	if fn_data.return_tid > 0 {
		ret = c.type_resolve(fn_data.return_tid, fn_data.scope_id, pos)
		fn_data.return_tid = ret
	}
	tid := c.ts.add_fn(params, ret, 0)
	if fn_data.foreign_lib != '' || fn_data.attributes.has(w.c_attr_noreturn) {
		rec := c.ts.get(tid)
		if fn_data.foreign_lib != '' {
			rec.data.fnt.foreign = c.foreign_of(unit, fn_data.foreign_lib, if fn_data.foreign_symbol != '' { fn_data.foreign_symbol } else { fn_data.value }, fn_data.foreign_getter)
		}
		rec.data.fnt.is_noreturn = fn_data.attributes.has(w.c_attr_noreturn)
		c.ts.set(tid, rec)
	}
	return tid
}

// declare_poly_method registers a method of a struct template (`fn (b &Box.<$T>) m()`) or with a `$T`
// receiver (`fn (r &$T) m()`).
fn (c &Cat) declare_poly_method(unit &Unit, sym Sym, fn_data &ast.FnExprData) {
	recv_tid := fn_data.params[0].tid
	rec := c.ts.get(recv_tid)
	if rec.kind == .poly_param {
		if fn_data.value in c.poly_recv_methods {
			c.method_redeclaration_error(fn_data.value, c.poly_recv_methods[fn_data.value], sym)
			return
		}
		c.poly_recv_methods[fn_data.value] = sym
		return
	}
	if rec.kind == .array && rec.refs == 0 {
		elem_rec := c.ts.get(rec.data.wrap.value_type)
		if (elem_rec.kind == .deferred || elem_rec.kind == .tref) && elem_rec.data.type_name.poly_args.len > 0 {
			ident := elem_rec.data.type_name.ident
			if template_sym := c.lookup_top(c.unit_of_scope(fn_data.scope_id), ident) {
				c.add_poly_method('[]${template_sym.decl_scope_id}.${ident}.${fn_data.value}'@(c.allocator), sym)
				return
			}
		}
	}
	if (rec.kind == .deferred || rec.kind == .tref) && rec.data.type_name.poly_args.len > 0 {
		ident := rec.data.type_name.ident
		if template_sym := c.lookup_top(c.unit_of_scope(fn_data.scope_id), ident) {
			c.add_poly_method('${template_sym.decl_scope_id}.${ident}.${fn_data.value}'@(c.allocator), sym)
			return
		}
	}
	saved :: c.poly_env
	c.poly_env = c.new_poly_env()
	recv := c.type_resolve(recv_tid, fn_data.scope_id, sym.pos)
	c.poly_env = saved
	method_key :: c.method_key(c.type_scope(recv), fn_data.value)
	if method_key in c.methods {
		c.method_redeclaration_error(fn_data.value, c.methods[method_key], sym)
		return
	}
	c.methods[method_key] = sym
}

// add_poly_method adds template method `sym` with key `key` to `poly_methods`.
fn (c &Cat) add_poly_method(key string, sym Sym) {
	if key in c.poly_methods {
		c.method_redeclaration_error(facts.last_scope_segment(key), c.poly_methods[key], sym)
		return
	}
	c.poly_methods[key] = sym
}

fn (c &Cat) method_redeclaration_error(name string, prev Sym, sym Sym) {
	c.error('redeclaration of method `${name}` (declared in `${c.pos_str(prev.pos)}`) is not allowed'@error, sym.pos)
}

// is_ffi_lib_sym returns `true` for a `$system_library`/`$library` variable.
fn (c &Cat) is_ffi_lib_sym(sym Sym) bool {
	if sym.kind != .variable || sym.expr == ast.c_nothing {
		return false
	}
	a := sym.unit.code_ast
	e :: a.expr(sym.expr)
	return e.kind == .comptime_expr && (e.data.ct.ct_ident == .system_library || e.data.ct.ct_ident == .library)
}

fn (c &Cat) type_resolve_enum(tid types.TypeId) {
	if tid in c.resolved_enums {
		return
	}
	c.resolved_enums[tid] = true
	enum_type :: c.ts.get(tid).data.en
	decl_unit := c.unit_of_scope(enum_type.scope_id)
	sym :: c.lookup_top(decl_unit, enum_type.ident) or { return }
	a := sym.unit.code_ast
	enum_decl :: a.enum_decl_data(a.stmt(sym.stmt))
	fields :: []types.EnumField{cap: int(enum_decl.enum_fields.len), @allocator: c.ts.allocator}
	next := i64(0)
	saved :: c.cur_enum_fields
	c.cur_enum_fields = fields
	for field in enum_decl.enum_fields {
		if field.value_id != ast.c_nothing {
			value :: c.make_comptime_value_eval(sym.unit, enum_decl.scope_id, field.value_id, false) or {
				if !c.is_decl_delayed {
					c.error(err.msg(), field.pos)
				}
				ComptimeValue{}
			}
			next = value.int_value
		}
		c.cur_enum_fields << types.EnumField{
			ident: field.ident
			value: next
		}
		next++
	}
	if c.is_decl_delayed {
		c.resolved_enums.delete(tid)
		c.cur_enum_fields = saved
		return
	}
	rec := c.ts.get(tid)
	rec.data.en.enum_fields = c.cur_enum_fields
	c.ts.set(tid, rec)
	c.cur_enum_fields = saved
}

fn (c &Cat) resolve_alias(sym Sym) {
	if sym.tid in c.resolved_aliases {
		return
	}
	c.resolved_aliases[sym.tid] = true
	a := sym.unit.code_ast
	st :: a.stmt(sym.stmt)
	if st.kind != .alias_decl {
		return
	}
	alias_data :: st.data.alias_decl
	target :: c.type_resolve(alias_data.target_tid, alias_data.scope_id, st.pos)
	if c.is_decl_delayed {
		c.resolved_aliases.delete(sym.tid)
		return
	}
	value_type := target
	if alias_data.attributes.has(w.c_attr_c_abi) {
		value_type = c.c_abi_fn_type(alias_data.ident, target, st.pos)
	}
	a.stmt_ref(sym.stmt).data.alias_decl.target_tid = value_type
	rec := c.ts.get(sym.tid)
	rec.data.al.value_type = value_type
	c.ts.set(sym.tid, rec)
}

// c_abi_fn_type checks fn type `target` of `@[c_abi]` alias `ident` and returns a copy of it called with the C ABI.
fn (c &Cat) c_abi_fn_type(ident string, target types.TypeId, pos w.Pos) types.TypeId {
	fn_tid := c.type_of_unaliased(target)
	if fn_tid <= 0 || c.ts.kind_of(fn_tid) != .fn_type || c.ts.is_ref(fn_tid) {
		c.error('`@[${w.c_attr_c_abi}]` alias `${ident}` must be a `fn` type, got `${c.type_source_name(target)}`'@error, pos)
		return target
	}
	rec := c.ts.get(fn_tid)
	for param in rec.data.fnt.params {
		if param.is_variadic || !c.is_c_abi_value(param.tid) {
			c.error('`@[${w.c_attr_c_abi}]` alias `${ident}`: parameter `${param.ident}` of type `${c.type_source_name(param.tid)}` must be a C compatible primitive, enum or reference'@error, pos)
		}
	}
	return_type :: rec.data.fnt.return_type
	if return_type != types.c_tid_nothing && !c.ts.is_void(return_type) && !c.is_c_abi_value(return_type) {
		c.error('`@[${w.c_attr_c_abi}]` alias `${ident}`: return type `${c.type_source_name(return_type)}` must be a C compatible primitive, enum or reference'@error, pos)
	}
	c_tid := c.ts.add_fn_like(fn_tid, rec.data.fnt.params, return_type, 0)
	c_rec := c.ts.get(c_tid)
	c_rec.data.fnt.is_c_abi = true
	c.ts.set(c_tid, c_rec)
	return c_tid
}

// is_c_abi_value returns `true` if a C fn can take or return a value of type `tid`.
fn (c &Cat) is_c_abi_value(tid types.TypeId) bool {
	t := c.type_of_unaliased(tid)
	// `t` is `0` for an alias not resolved yet
	if t <= 0 || c.ts.is_ref(t) {
		return true
	}
	kind :: c.ts.kind_of(t)
	return kind == .enum_type || kind == .rune_type || (kind == .primitive && c.type_prim(t).is_typed())
}
