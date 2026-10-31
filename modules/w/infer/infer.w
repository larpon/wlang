// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The type inference pass (id-threaded port of `infer/infer.v`): given an AST expression it
// returns the TypeId of the value it evaluates to. Where V returns `types.Type` by value the
// port returns a TypeId; where V matches `ast.Expr` sum-type variants the port matches
// `Expr.kind` on the pooled AST (docs/plans/W_SELFHOST_PORT.md).
$import w
$import w.ast
$import w.facts
$import w.types

pub struct Infer {
	facts &facts.Facts = nil
	ts    &types.Types = nil
}

// make_infer returns an `Infer` over `facts_reg`/`types_reg`.
pub fn make_infer(facts_reg &facts.Facts, types_reg &types.Types) Infer {
	return Infer{
		facts: facts_reg
		ts:    types_reg
	}
}

// map_concrete resolves `t` (aliases + Deferred) and resolves untyped primitives to their default type.
pub fn (c &Infer) map_concrete(tid types.TypeId, scope_id string) types.TypeId {
	rt := c.facts.resolve_type(tid, scope_id, ptr: false, alias: true)
	drec := c.ts.get(rt)
	if drec.kind == .deferred {
		ft := c.facts.find_type(drec.data.type_name.ident, drec.data.type_name.scope_id)
		if ft > 0 {
			found := c.facts.resolve_type(ft, scope_id, ptr: false, alias: true)
			rt = c.ts.with_refs(found, c.ts.refs(found) + drec.refs)
		}
	}
	rec := c.ts.get(rt)
	if rec.kind == .primitive {
		// NOTE: `default_type` answers for the primitive itself, so a `&<untyped>` would
		// come back without its `&` - the reference depth is restored here
		return c.ts.with_refs(c.ts.default_type(rt), rec.refs)
	}
	if rec.kind == .array {
		return c.ts.with_refs(c.ts.add_array(c.map_concrete(rec.data.wrap.value_type, scope_id)), rec.refs)
	}
	if rec.kind == .fixed_array {
		return c.ts.with_refs(c.ts.add_fixed_array(c.map_concrete(rec.data.fa.value_type, scope_id), rec.data.fa.len, rec.data.fa.len_expr), rec.refs)
	}
	if rec.kind == .map_type {
		return c.ts.with_refs(c.ts.add_map(c.map_concrete(rec.data.mp.key_type, scope_id), c.map_concrete(rec.data.mp.value_type, scope_id)), rec.refs)
	}
	return rt
}

// resolve_type recursively replaces deferred types with their concrete types.
// NOTE: the host rebuilds struct/union types by value too, the port's interned records are
// resolved in place when they register (`cat/types.w resolve_struct_fields`).
pub fn (c &Infer) resolve_type(tid types.TypeId, from_scope string) types.TypeId {
	if tid <= 0 || !c.ts.has_deferred(tid) {
		return tid
	}
	rec := c.ts.get(tid)
	match rec.kind {
		.fixed_array {
			return c.ts.with_refs(c.ts.add_fixed_array(c.resolve_type(rec.data.fa.value_type, from_scope), rec.data.fa.len, rec.data.fa.len_expr), rec.refs)
		}
		.deferred {
			lookup := if rec.data.type_name.scope_id != '' { rec.data.type_name.scope_id } else { from_scope }
			r := c.facts.find_object(rec.data.type_name.ident, lookup,
				module_local:     rec.data.type_name.has_module_prefix
				skip_type_scopes: true
			)
			if !r.found() {
				return tid
			}
			obj := c.facts.object_at(r.si, r.oi)
			if obj.kind == .type_obj {
				rkind := c.ts.kind_of(obj.tid)
				// NOTE: For types that can have fields and methods we use TRef (so they can be updated)
				if rkind == .struct_type || rkind == .union_type || rkind == .enum_type || rkind == .alias_type {
					return c.ts.add_tref(c.facts.scopes[r.si].name, rec.data.type_name.ident, rec.refs)
				}
				return c.ts.with_refs(obj.tid, c.ts.refs(obj.tid) + rec.refs)
			}
			if obj.kind == .var_obj && obj.tid > 0 {
				return c.ts.with_refs(obj.tid, c.ts.refs(obj.tid) + rec.refs)
			}
			return tid
		}
		.array {
			return c.ts.with_refs(c.ts.add_array(c.resolve_type(rec.data.wrap.value_type, from_scope)), rec.refs)
		}
		.map_type {
			return c.ts.with_refs(c.ts.add_map(c.resolve_type(rec.data.mp.key_type, from_scope), c.resolve_type(rec.data.mp.value_type, from_scope)), rec.refs)
		}
		.fn_type {
			params := []types.ParamRec{cap: rec.data.fnt.params.len, @allocator: c.ts.allocator}
			for _, p in rec.data.fnt.params {
				params << types.ParamRec{ident: p.ident, tid: c.resolve_type(p.tid, from_scope), is_variadic: p.is_variadic}
			}
			ret := if rec.data.fnt.return_type != types.c_tid_nothing { c.resolve_type(rec.data.fnt.return_type, from_scope) } else { rec.data.fnt.return_type }
			return c.ts.add_fn_like(tid, params, ret, rec.refs)
		}
		.option, .result {
			return c.ts.add(types.TypeRec{
				kind: rec.kind
				refs: rec.refs
				data: types.TypeData{
					wrap: types.WrapData{
						value_type: c.resolve_type(rec.data.wrap.value_type, from_scope)
					}
				}
			})
		}
		else {
			return tid
		}
	}
}

// infer_type_from_expr returns the TypeId of `expr` if it can be:
// 1. inferred from a literal.
// 2. if the type system already has it recorded.
@[inline]
pub fn (c &Infer) infer_type_from_expr(code_ast &ast.Ast, scope_id string, id ast.ExprId) !types.TypeId {
	return c.infer_type_of_expr(code_ast, scope_id, code_ast.expr(id))!
}

// infer_type_of_expr infers the type of the expression value `expr` (host `infer_type_from_expr`,
// which takes the value: a caller can infer a modified copy of a node, like `resolve_spawn_type`'s
// call without its `spawn`, without adding it to the pool).
pub fn (c &Infer) infer_type_of_expr(code_ast &ast.Ast, scope_id string, expr ast.Expr) !types.TypeId {
	if expr.kind == .nil_lit {
		return c.ts.tid_nil()
	}
	if expr.kind == .basic_lit {
		// Literals *always* start untyped, they get a final type when used in context.
		match expr.data.lit.lit_kind {
			.bool { return c.ts.add_primitive(.untyped_bool) }
			.integer { return c.ts.add_primitive(.untyped_int) }
			.float { return c.ts.add_primitive(.untyped_float) }
			.string, .cstring { return c.ts.tid_string() }
			.rune { return c.ts.add_primitive(.untyped_rune) }
			else { return error('(${@code.file}:${@code.line}) unexpected basic literal kind'@error) }
		}
	}
	if expr.kind == .string_inter {
		return c.ts.tid_string()
	}
	if expr.kind == .struct_init {
		if expr.data.struct_ini.value == w.c_builtin_string_ident {
			return c.ts.tid_string()
		}
		// a `.<...>` init. The host bakes the declaration in the CAT, so
		// its init is plain by that point; the port keeps the composed reference (the host's
		// `&Struct{}` arm keeps `poly_args` the same way)
		if expr.data.struct_ini.poly_args.len > 0 {
			return c.ts.add(types.TypeRec{
				kind: .deferred
				data: types.TypeData{
					type_name: types.TypeNameData{
						scope_id:  expr.data.struct_ini.origin_scope_id
						ident:     expr.data.struct_ini.value
						poly_args: expr.data.struct_ini.poly_args.clone(c.ts.allocator)
					}
				}
			})
		}
		iprim := types.prim_from_ident(expr.data.struct_ini.value)
		if iprim != types.Prim.unknown {
			// `int{}` of a baked `$T` instance is the primitive's zero value
			return c.ts.add_primitive(iprim)
		}
		// NOTE: Do not register here, let CAT resolve it later...
		return c.ts.add_deferred(expr.data.struct_ini.origin_scope_id, expr.data.struct_ini.value, 0)
	}
	if expr.kind == .array_init {
		if expr.data.array_ini.is_fixed {
			return expr.data.array_ini.tid
		}
		// Array element type is inferred from the first element
		elem_type := expr.data.array_ini.tid
		if expr.data.array_ini.exprs.len > 0 && (elem_type <= 0 || c.ts.is_unknown(elem_type)) {
			elem_type = c.infer_type_from_expr(code_ast, scope_id, expr.data.array_ini.exprs[0])!
		}
		return c.ts.add_array(elem_type)
	}
	if expr.kind == .map_init {
		key_type := expr.data.map_ini.key_tid
		value_type := expr.data.map_ini.value_tid
		if expr.data.map_ini.kvs.len > 0 && (key_type <= 0 || c.ts.is_unknown(key_type)) {
			key_type = c.infer_type_from_expr(code_ast, scope_id, expr.data.map_ini.kvs[0].key)!
			value_type = c.infer_type_from_expr(code_ast, scope_id, expr.data.map_ini.kvs[0].value)!
		}
		return c.ts.add_map(key_type, value_type)
	}
	if expr.kind == .ident {
		vt := c.facts.find_var(expr.data.ident.value, expr.data.ident.scope_id)
		if vt > 0 {
			return vt
		}
		tt := c.facts.find_type(expr.data.ident.value, expr.data.ident.scope_id)
		if tt > 0 {
			return tt
		}
		// a bare fn name is a fn value of the declaration's signature type
		ft := c.facts.find_fn_tid(expr.data.ident.value, expr.data.ident.scope_id)
		if ft > 0 {
			return ft
		}
		return c.ts.add_deferred(expr.data.ident.scope_id, expr.data.ident.value, 0)
	}
	if expr.kind == .infix {
		k := expr.data.infix.operator.kind
		if k == .and || k == .or || k == .not || k == .key_in || k == .not_in {
			return c.ts.add_primitive(.untyped_bool)
		}
		if k == .eq || k == .ne || k == .gt || k == .lt || k == .ge || k == .le {
			lt := c.infer_type_from_expr(code_ast, scope_id, expr.data.infix.left)!
			rt := c.infer_type_from_expr(code_ast, scope_id, expr.data.infix.right)!
			if c.ts.is_untyped(lt) && c.ts.is_untyped(rt) {
				return c.ts.add_primitive(.untyped_bool)
			}
			return c.ts.add_primitive(.bool)
		}
		lt := c.infer_type_from_expr(code_ast, scope_id, expr.data.infix.left)!
		rt := c.infer_type_from_expr(code_ast, scope_id, expr.data.infix.right)!
		return c.combine_arithmetic(lt, rt)
	}
	if expr.kind == .prefix {
		k := expr.data.prefix.operator.kind
		if k == .dash || k == .plus || k == .bit_not {
			return c.infer_type_from_expr(code_ast, scope_id, expr.data.prefix.right)!
		}
		if k == .not {
			return c.ts.add_primitive(.untyped_bool)
		}
		if k == .star {
			inner := c.infer_type_from_expr(code_ast, scope_id, expr.data.prefix.right)!
			if c.ts.refs(inner) > 0 {
				return c.ts.with_refs(inner, c.ts.refs(inner) - 1)
			}
			return error('(${@code.file}:${@code.line}) cannot dereference non-pointer type "${c.ts.ident(inner)}"'@error)
		}
		if k == .amp {
			return c.infer_addr_of(code_ast, scope_id, expr.data.prefix.right)!
		}
		return error('(${@code.file}:${@code.line}) type inference for prefix operator is not implemented'@error)
	}
	if expr.kind == .cast_expr {
		return expr.data.group.tid
	}
	if expr.kind == .group {
		return c.infer_type_from_expr(code_ast, scope_id, expr.data.group.left)!
	}
	if expr.kind == .member {
		return c.infer_member(code_ast, scope_id, expr)!
	}
	if expr.kind == .call {
		return c.infer_call(code_ast, scope_id, expr)!
	}
	if expr.kind == .index {
		return c.infer_index(code_ast, scope_id, expr)!
	}
	if expr.kind == .context_expr {
		ctx := c.facts.find_type(w.c_builtin_context_ident, w.c_global_ident)
		if ctx > 0 {
			return ctx
		}
		return error('(${@code.file}:${@code.line}) builtin "${w.c_builtin_context_ident}" type not found'@error)
	}
	if expr.kind == .fn_expr {
		params := []types.ParamRec{cap: code_ast.fn_data(expr).params.len, @allocator: c.ts.allocator}
		for _, prm in code_ast.fn_data(expr).params {
			params << types.ParamRec{ident: prm.ident, tid: prm.tid, is_variadic: prm.is_variadic}
		}
		return c.ts.add_fn(params, code_ast.fn_data(expr).return_tid, 0)
	}
	if expr.kind == .comptime_expr {
		if expr.data.ct.ct_ident == .run {
			// `$run <call>` produces the callee's return value; infer its type so a `::`
			// const bound to it (`x :: $run f()`) types like the host, whose comptime stage
			// has already run it (the port runs `$run` in the compiler)
			return c.infer_type_from_expr(code_ast, scope_id, expr.data.ct.left)!
		}
		if expr.data.ct.ct_ident == .sizeof {
			// HACK: TODO We leave a unresolved `$sizeof` expression for `cgen` to emit as `sizeof(<C type>)`... :( *urgh*
			return c.ts.add_primitive(.int)
		}
		if expr.data.ct.ct_ident == .typeof {
			// `ti := $typeof(T)` contains a builtin `TypeInfo` value
			return c.ts.add_tref(w.c_global_ident, w.c_typeinfo_ident, 0)
		}
		// NOTE: the type of a declaration from an `$if` expressions is decided from the surviving branch once comptime evalutation is done...
		// ... however:
		if expr.data.ct.ct_ident == .if {
			// ... before comptime evaluation an `$if` expression only has a type - if all branches are of the same type ...
			inner := code_ast.expr(expr.data.ct.left)
			if inner.kind == .if_expr {
				branches := []ast.StmtId{cap: inner.data.if.elseif.len + 2, @allocator: c.ts.allocator}
				branches << inner.data.if.body
				for _, ei in inner.data.if.elseif {
					branches << ei.body
				}
				if inner.data.if.else_id != ast.c_nothing {
					branches << inner.data.if.else_id
				}
				t := types.TypeId(0)
				for _, branch in branches {
					bt := c.infer_branch_result_type(code_ast, scope_id, branch) or { continue }
					if t == 0 {
						t = bt
					} else if c.ts.ident(bt) != c.ts.ident(t) {
						branches.free()
						return error('(${@code.file}:${@code.line}) `\$if` expression branches of different types'@error)
					}
				}
				branches.free()
				if t != 0 {
					return t
				}
			}
		}
		return error('(${@code.file}:${@code.line}) type inference for comptime expression is not implemented'@error)
	}
	if expr.kind == .if_expr {
		if t := c.infer_branch_result_type(code_ast, scope_id, expr.data.if.body) {
			return t
		}
		for _, ei in expr.data.if.elseif {
			if t := c.infer_branch_result_type(code_ast, scope_id, ei.body) {
				return t
			}
		}
		if expr.data.if.else_id != ast.c_nothing {
			if t := c.infer_branch_result_type(code_ast, scope_id, expr.data.if.else_id) {
				return t
			}
		}
		return error('(${@code.file}:${@code.line}) could not infer type from any `if` expression branch'@error)
	}
	return error('(${@code.file}:${@code.line}) type inference for expr kind ${int(expr.kind)} is not implemented'@error)
}

// combine_arithmetic returns the result TypeId of an infix arithmetic/bitwise expression.
fn (c &Infer) combine_arithmetic(lt types.TypeId, rt types.TypeId) types.TypeId {
	lrec := c.ts.get(c.ts.unwrap_alias(lt))
	rrec := c.ts.get(c.ts.unwrap_alias(rt))
	// pointer arithmetic (`&u8 + i`) keeps the pointer operand's type - a ref is neither an
	// integer nor a float kind, so the host's `combine_arithmetic_types` falls through to the
	// left operand unchanged; the port must guard on `refs` to do the same
	if lrec.kind == .primitive && lrec.refs == 0 && rrec.kind == .primitive && rrec.refs == 0 {
		combined := types.combine_arithmetic_types(lrec.data.prim.prim, rrec.data.prim.prim)
		if combined == lrec.data.prim.prim {
			return lt
		}
		if combined == rrec.data.prim.prim {
			return rt
		}
		return c.ts.add_primitive(combined)
	}
	if rrec.refs > 0 && lrec.refs == 0 {
		return rt
	}
	return lt
}

fn (c &Infer) error_msg_ref_depth(t types.TypeId) string {
	return '`${c.ts.ident(c.ts.with_refs(t, 0))}` is already at the maximum reference depth of ${types.c_max_refs} `&`, it is likely instantiating itself. For example via `fn x(a \$T) { x(&a) }`'@error
}

// infer_addr_of infers `&<expr>`'s type (a pointer to the operand's type).
fn (c &Infer) infer_addr_of(code_ast &ast.Ast, scope_id string, right_id ast.ExprId) !types.TypeId {
	right := code_ast.expr(right_id)
	if right.kind == .struct_init {
		init_scope := if right.data.struct_ini.origin_scope_id != '' {
			right.data.struct_ini.origin_scope_id
		} else {
			scope_id
		}

		// `&Box.<int>{}` keeps the instance's `.<...>` arguments, like the host
		if right.data.struct_ini.poly_args.len > 0 {
			return c.ts.add(types.TypeRec{
				kind: .deferred
				refs: 1
				data: types.TypeData{
					type_name: types.TypeNameData{
						scope_id:  init_scope
						ident:     right.data.struct_ini.value
						poly_args: right.data.struct_ini.poly_args.clone(c.ts.allocator)
					}
				}
			})
		}
		found := c.facts.find_type(right.data.struct_ini.value, init_scope)
		if found > 0 {
			return c.ts.add_tref(init_scope, right.data.struct_ini.value, 1)
		}
		return c.ts.add_deferred(init_scope, right.data.struct_ini.value, 1)
	}
	inner := c.infer_type_from_expr(code_ast, scope_id, right_id)!
	return c.ts.ref_to(inner) or { return error(c.error_msg_ref_depth(inner)) }
}

pub struct ResolvedEnumAccess {
	enum_tid         types.TypeId
	defined_scope_id string
	label            string // name of the enum, e.g. `Shape` or `mem.AllocatorMode`
}

// resolve_enum_member_access returns the enum type referenced by `expr` or `none` if the type is not an enum.
pub fn (c &Infer) resolve_enum_member_access(code_ast &ast.Ast, expr ast.Expr, scope_id string) ?ResolvedEnumAccess {
	left := code_ast.expr(expr.data.ident.left)
	if left.kind == .ident {
		r := c.facts.find_object(left.data.ident.value, scope_id)
		if !r.found() {
			return none
		}
		obj := c.facts.object_at(r.si, r.oi)
		if obj.kind != .type_obj || obj.tid <= 0 {
			return none
		}
		type_scope := c.facts.scopes[r.si].name
		unwrapped := c.facts.resolve_type(obj.tid, type_scope, ptr: false, alias: true)
		if c.ts.kind_of(unwrapped) != .enum_type {
			return none
		}
		return ResolvedEnumAccess{
			enum_tid:         unwrapped
			defined_scope_id: type_scope
			label:            left.data.ident.value
		}
	}
	if left.kind == .member {
		inner_left := code_ast.expr(left.data.ident.left)
		if inner_left.kind != .ident {
			return none
		}
		module_ast := c.facts.module_ast_of(inner_left.data.ident.value, inner_left.data.ident.scope_id) or {
			return none
		}
		mod_scope := module_ast.scope_id
		r := c.facts.find_in_scope(left.data.ident.value, mod_scope)
		if !r.found() {
			return none
		}
		obj := c.facts.object_at(r.si, r.oi)
		if obj.kind != .type_obj || obj.tid <= 0 {
			return none
		}
		type_scope := c.facts.scopes[r.si].name
		unwrapped := c.facts.resolve_type(obj.tid, mod_scope, ptr: false, alias: true)
		if c.ts.kind_of(unwrapped) != .enum_type {
			return none
		}
		return ResolvedEnumAccess{
			enum_tid:         unwrapped
			defined_scope_id: type_scope
			label:            c.ts.intern('${inner_left.data.ident.value}.${left.data.ident.value}'@(c.ts.base_allocator))
		}
	}
	return none
}

// infer_member infers a member access `<left>.<ident>`.
fn (c &Infer) infer_member(code_ast &ast.Ast, scope_id string, expr ast.Expr) !types.TypeId {
	ident := expr.data.ident.value
	left := code_ast.expr(expr.data.ident.left)
	// `Enum.field` / `module.Enum.field`: make a tref to the enum type.
	if access := c.resolve_enum_member_access(code_ast, expr, scope_id) {
		lbl := access.label
		dot := -1
		for i := 0; i < int(lbl.len); i = i + 1 {
			if lbl.at(i) == u8(46) { // `.`
				dot = i
			}
		}
		bare := if dot < 0 {
			lbl
		} else {
			c.ts.intern(lbl.substr(dot + 1, int(lbl.len), c.ts.base_allocator))
		}
		return c.ts.add_tref(access.defined_scope_id, bare, 0)
	}

	if left.kind == .ident {
		if module_ast := c.facts.module_ast_of(left.data.ident.value, scope_id) {
			msid := module_ast.scope_id
			mgt := c.facts.find_var(ident, msid)
			if mgt > 0 {
				return c.facts.resolve_type(mgt, msid)
			}
			// `module.fn` as a value
			r := c.facts.find_object(ident, msid)
			if r.found() && c.facts.scopes[r.si].name == msid {
				ft := c.facts.find_fn_tid(ident, msid)
				if ft > 0 {
					return ft
				}
			}
		}
	}
	// `T.method` method value
	if left.kind == .ident {
		ft := c.type_method_fn_type(left, ident, scope_id)
		if ft > 0 {
			return ft
		}
	}
	left_type := c.infer_type_from_expr(code_ast, scope_id, expr.data.ident.left)!
	resolved := c.facts.resolve_type(left_type, scope_id, alias: true)
	rec := c.ts.get(resolved)
	if rec.kind == .struct_type || rec.kind == .union_type {
		for _, fld in rec.data.st.fields {
			if fld.ident == ident {
				return fld.tid
			}
		}
	}
	if rec.kind == .array || rec.kind == .fixed_array {
		if t := c.builtin_field_type(w.c_builtin_array_ident, ident) {
			return t
		}
	}
	if rec.kind == .string_type {
		if t := c.builtin_field_type(w.c_builtin_string_ident, ident) {
			return t
		}
	}
	if rec.kind == .map_type {
		if t := c.builtin_field_type(w.c_builtin_map_ident, ident) {
			return t
		}
	}
	return error('(${@code.file}:${@code.line}) type `${c.ts.ident(resolved)}` has no field `${ident}`'@error)
}

// builtin_field_type returns the TypeId of field `ident` on builtin type `type_ident`, or none.
fn (c &Infer) builtin_field_type(type_ident string, ident string) ?types.TypeId {
	btid := c.facts.find_type(type_ident, w.c_global_ident)
	if btid <= 0 {
		return none
	}
	rec := c.ts.get(btid)
	if rec.kind != .struct_type {
		return none
	}
	for _, fld in rec.data.st.fields {
		if fld.ident == ident {
			return fld.tid
		}
	}
	return none
}

// container_method_return_type returns the return TypeId of builtin `array`/`map` method `ident`, or none.
fn (c &Infer) container_method_return_type(ident string, recv types.TypeId) ?types.TypeId {
	if c.ts.kind_of(recv) == .map_type {
		if ident == w.c_map_method_clone {
			return recv
		}
		return none
	}
	if c.ts.kind_of(recv) != .array {
		return none
	}
	if ident == w.c_builtin_array_method_clone || ident == w.c_builtin_array_method_slice_view
		|| ident == w.c_builtin_array_method_slice_clone {
		return recv
	}
	if ident == w.c_builtin_array_method_pop {
		return c.ts.get(recv).data.wrap.value_type
	}
	return none
}

// concrete_container_ident returns `resolved`'s `ident()`.
// Untyped element/key/value primitives gets their concrete defaults:
// - `[]untyped int` -> `[]int`
// - `#[untyped int]untyped int` -> `#[int]int`
pub fn (c &Infer) concrete_container_ident(resolved types.TypeId, scope_id string) string {
	rec := c.ts.get(resolved)
	if rec.kind == .map_type {
		return c.ts.ident(c.ts.add_map(c.map_concrete(rec.data.mp.key_type, scope_id), c.map_concrete(rec.data.mp.value_type, scope_id)))
	}
	if rec.kind == .array {
		return c.ts.ident(c.ts.add_array(c.map_concrete(rec.data.wrap.value_type, scope_id)))
	}
	return c.ts.ident(resolved)
}

// array_method_scope_id returns the scope id of user/generated method `method` of array `resolved` (`[]T`/`[N]T`), '' otherwise.
pub fn (c &Infer) array_method_scope_id(resolved types.TypeId, scope_id string, method string) string {
	arr_ident := c.concrete_container_ident(resolved, scope_id)
	rec := c.ts.get(resolved)
	elem_scope_id := ''
	if rec.kind == .array || rec.kind == .fixed_array {
		value_type := if rec.kind == .array { rec.data.wrap.value_type } else { rec.data.fa.value_type }
		elem := c.ts.get(c.map_concrete(value_type, scope_id))
		if elem.kind == .struct_type || elem.kind == .union_type {
			elem_scope_id = elem.data.st.scope_id
		} else if elem.kind == .enum_type {
			elem_scope_id = elem.data.en.scope_id
		}
	}
	if elem_scope_id != '' {
		candidate := '${elem_scope_id}.${arr_ident}'@temp
		if c.facts.find_in_scope(method, candidate).found() {
			return c.facts.intern('${candidate}.${method}'@(c.facts.allocator))
		}
	}
	return c.facts.scope_id_of_user_array_method(scope_id, arr_ident, method)
}

// user_container_method_return_tid returns the return TypeId of a user declared method on an
// array/map receiver type (`fn (a []int) sum() int`), or none.
fn (c &Infer) user_container_method_return_tid(recv types.TypeId, method string, scope_id string) ?types.TypeId {
	rec := c.ts.get(recv)
	ident := c.concrete_container_ident(recv, scope_id)
	mid := if rec.kind == .map_type {
		c.facts.scope_id_of_user_map_method(scope_id, ident, method)
	} else if rec.kind == .array || rec.kind == .fixed_array {
		c.array_method_scope_id(recv, scope_id, method)
	} else {
		''
	}
	if mid == '' {
		return none
	}
	mt := c.facts.find_fn_tid(method, facts.parent_scope_id(mid))
	if mt <= 0 {
		return none
	}
	return c.fn_return_tid(mt, scope_id)
}

// infer_call infers a call's result (the callee's unwrapped return type).
fn (c &Infer) infer_call(code_ast &ast.Ast, scope_id string, expr ast.Expr) !types.TypeId {
	if expr.data.call.is_spawn {
		// `spawn <call>` is a `thread` and not the call return type
		if expr.data.call.thread_tid > 0 {
			return c.facts.resolve_type(expr.data.call.thread_tid, scope_id, ptr: false)
		}
		return error('(${@code.file}:${@code.line}) the `thread` type of `spawn` is not resolved yet...'@error)
	}
	callee := code_ast.expr(expr.data.call.left)
	if callee.kind == .ident {
		ft := c.facts.find_fn_tid(callee.data.ident.value, callee.data.ident.scope_id)
		if ft > 0 {
			return c.fn_return_tid(ft, scope_id)
		}
		tt := c.facts.find_type(callee.data.ident.value, callee.data.ident.scope_id)
		if tt > 0 {
			// `<Type>(<expr>)` cast
			return tt
		}
		vt := c.facts.find_var(callee.data.ident.value, callee.data.ident.scope_id)
		if vt > 0 {
			resolved := c.facts.resolve_type(vt, scope_id, alias: true)
			if c.ts.kind_of(resolved) == .fn_type {
				return c.fn_return_tid(resolved, scope_id)
			}
		}
		return error('(${@code.file}:${@code.line}) cannot infer return type of call to "${callee.data.ident.value}"'@error)
	}
	if callee.kind == .member {
		return c.infer_member_call(code_ast, scope_id, callee)!
	}
	// calling a fn value: an immediately invoked `fn () T {...}()`, a fn typed field, ...
	callee_type := c.infer_type_from_expr(code_ast, scope_id, expr.data.call.left) or {
		c.ts.tid_unknown()
	}

	// unwrap (possible) `alias X = fn(...)`
	resolved_callee := c.facts.resolve_type(callee_type, scope_id, alias: true)
	if c.ts.kind_of(resolved_callee) == .fn_type {
		return c.fn_return_tid(resolved_callee, scope_id)
	}
	return error('(${@code.file}:${@code.line}) type inference for call (unhandled callee) is not implemented'@error)
}

// infer_member_call infers a `<left>.<method>(...)` call's result.
fn (c &Infer) infer_member_call(code_ast &ast.Ast, scope_id string, callee ast.Expr) !types.TypeId {
	left := code_ast.expr(callee.data.ident.left)
	if left.kind == .ident {
		if module_ast := c.facts.module_ast_of(left.data.ident.value, scope_id) {
			// `<mod>.<fn>()` / `<mod>.<Type>(x)`
			mod_scope := module_ast.scope_id
			ft := c.facts.find_fn_tid(callee.data.ident.value, mod_scope)
			if ft > 0 {
				return c.fn_return_tid(ft, mod_scope)
			}
			tt := c.facts.find_type(callee.data.ident.value, mod_scope)
			if tt > 0 {
				return tt
			}
		}
	}
	// method on the receiver's type scope
	recv_type := c.infer_type_from_expr(code_ast, scope_id, callee.data.ident.left)!
	if left.kind == .ident && c.ts.kind_of(recv_type) == .deferred
		&& c.facts.find_var(left.data.ident.value, scope_id) <= 0 {
		return error('(${@code.file}:${@code.line}) cannot infer receiver type for method ".${callee.data.ident.value}"'@error)
	}
	// a bare array/fixed array/map receiver answers the builtin method special cases first (the
	// host checks `container_method_return_type` before the receiver scope; an alias receiver
	// stays an alias here, so its own methods still win below)
	alias_kept := c.facts.resolve_type(recv_type, scope_id)
	akind := c.ts.kind_of(alias_kept)
	if akind == .array || akind == .fixed_array || akind == .map_type {
		if t := c.user_container_method_return_tid(alias_kept, callee.data.ident.value, scope_id) {
			return t
		}
		if t := c.container_method_return_type(callee.data.ident.value, alias_kept) {
			return t
		}
	}
	// `resolve_member` checks the receiver's own scope before unwrapping an alias, so an
	// alias' methods win over the aliased type's (`alias Builder = []u8` has its own `clone`)
	if info := c.facts.resolve_member(recv_type, callee.data.ident.value, scope_id) {
		if info.method_scope_id != '' {
			mt := c.facts.find_fn_tid(callee.data.ident.value, info.method_scope_id)
			if mt > 0 {
				return c.fn_return_tid(mt, scope_id)
			}
		}
	}
	resolved := c.facts.resolve_type(recv_type, scope_id, alias: true)
	// a user declared method on an array/map receiver type lives at `<scope>.[]T` / `<scope>.#[K]V`
	if t := c.user_container_method_return_tid(resolved, callee.data.ident.value, scope_id) {
		return t
	}
	if t := c.container_method_return_type(callee.data.ident.value, resolved) {
		return t
	}
	recv_scope := c.facts.scope_id_of(resolved, scope_id)
	if recv_scope != '' {
		mt := c.facts.find_fn_tid(callee.data.ident.value, recv_scope)
		if mt > 0 {
			return c.fn_return_tid(mt, scope_id)
		}
	}
	// method declared *outside* the scope of its receiver type (and the port's integer
	// primitive `u8`/`int` method fallback)...
	if mt := c.resolve_method_fn_type(code_ast, scope_id, callee) {
		return c.fn_return_tid(mt, scope_id)
	}
	// a fn typed *field* callee (`ops.op(5)`) has the field's fn type
	fldt := c.infer_member(code_ast, scope_id, callee) or { -1 }
	if fldt > 0 {
		fresolved := c.facts.resolve_type(fldt, scope_id, alias: true)
		if c.ts.kind_of(fresolved) == .fn_type {
			return c.fn_return_tid(fresolved, scope_id)
		}
	}
	// implicit `.str()` of all types except `string`
	if callee.data.ident.value == w.c_str_method && c.ts.kind_of(resolved) != .string_type {
		return c.ts.tid_string()
	}
	return error('(${@code.file}:${@code.line}) cannot infer return type of method ".${callee.data.ident.value}"'@error)
}

// fn_return_tid returns the unwrapped return TypeId of `fn_tid` (an option/result unwraps),
// or the unknown type for a void fn.
fn (c &Infer) fn_return_tid(fn_tid types.TypeId, scope_id string) types.TypeId {
	rec := c.ts.get(fn_tid)
	if rec.kind != .fn_type {
		return c.ts.tid_unknown()
	}
	rt := rec.data.fnt.return_type
	if rt == types.c_tid_nothing {
		return c.ts.tid_unknown()
	}
	// NOTE: `ptr: false` - a `&T` return keeps its ref depth, `surface != nil` needs it
	return c.ts.unwrap_option_result(c.facts.resolve_type(rt, scope_id, ptr: false))
}

// infer_index infers `<left>[<index>]`'s element type.
fn (c &Infer) infer_index(code_ast &ast.Ast, scope_id string, expr ast.Expr) !types.TypeId {
	left_type := c.infer_type_from_expr(code_ast, scope_id, expr.data.index.left)!
	resolved := c.facts.resolve_type(left_type, scope_id, ptr: false, alias: true)
	rec := c.ts.get(resolved)
	if rec.kind == .array {
		return rec.data.wrap.value_type
	}
	if rec.kind == .fixed_array {
		return rec.data.fa.value_type
	}
	if rec.kind == .map_type {
		return rec.data.mp.value_type
	}
	if c.ts.is_ref(resolved) {
		pointee := c.ts.with_refs(resolved, c.ts.refs(resolved) - 1)
		unwrapped := c.ts.unwrap_alias(pointee)
		if c.ts.refs(pointee) == 0 {
			urec := c.ts.get(unwrapped)
			if urec.kind == .fixed_array {
				return urec.data.fa.value_type
			}
			if urec.kind == .array {
				return urec.data.wrap.value_type
			}
			if urec.kind == .void_type {
				return c.ts.add_primitive(.u8)
			}
			if urec.kind == .primitive && !types.prim_is_typed(urec.data.prim.prim) {
				return c.ts.add_primitive(.u8)
			}
		}
		return pointee
	}
	if rec.kind == .string_type {
		// `str[i]` reads a single byte.
		return c.ts.add_primitive(.u8)
	}
	return error('(${@code.file}:${@code.line}) cannot index type "${c.ts.ident(resolved)}"'@error)
}

// infer_branch_result_type infers (or none) the type produced by an `if` expression branch:
// the type of the block's last expression statement.
pub fn (c &Infer) infer_branch_result_type(code_ast &ast.Ast, scope_id string, branch_id ast.StmtId) ?types.TypeId {
	if branch_id == ast.c_nothing {
		return none
	}
	block := code_ast.stmt(branch_id)
	if block.kind != .block || block.data.block.body.len == 0 {
		return none
	}
	last := code_ast.stmt(block.data.block.body[block.data.block.body.len - 1])
	if last.kind == .expr_stmt {
		t := c.infer_type_from_expr(code_ast, scope_id, last.data.es.expr) or { return none }
		return t
	}
	if last.kind == .decl {
		value := code_ast.expr(last.data.decl.value)
		if value.kind == .fn_expr {
			t := c.infer_type_from_expr(code_ast, scope_id, last.data.decl.value) or { return none }
			return t
		}
	}
	if last.kind == .comptime_stmt {
		if last.data.ct.ct_ident != .if {
			return none
		}
		inner_stmt := code_ast.stmt(last.data.ct.stmt_body)
		if inner_stmt.kind != .expr_stmt {
			panic('(${@code.file}:${@code.line}) malformed comptime `$if`')
		}
		inner_expr := code_ast.expr(inner_stmt.data.es.expr)
		if inner_expr.kind != .if_expr {
			panic('(${@code.file}:${@code.line}) malformed comptime `$if` inner')
		}
		if t := c.infer_branch_result_type(code_ast, scope_id, inner_expr.data.if.body) {
			return t
		}
		for _, ei in inner_expr.data.if.elseif {
			if t := c.infer_branch_result_type(code_ast, scope_id, ei.body) {
				return t
			}
		}
		if inner_expr.data.if.else_id != ast.c_nothing {
			if t := c.infer_branch_result_type(code_ast, scope_id, inner_expr.data.if.else_id) {
				return t
			}
		}
	}
	return none
}

// resolve_method_fn_type returns the `fn_type` TypeId of method `callee` (`<recv>.<method>`),
// resolving through the receiver's type scope, or none.
pub fn (c &Infer) resolve_method_fn_type(code_ast &ast.Ast, scope_id string, callee ast.Expr) ?types.TypeId {
	left_expr := code_ast.expr(callee.data.ident.left)
	var_type := types.TypeId(0)
	if left_expr.kind == .ident {
		// every module is in it at once, so a var shadows a module of the same name (`dl := ...`)
		// NOTE: port: the merged module registry stands in for the host's `facts.all_imports`
		var_type = c.facts.find_var(left_expr.data.ident.value, scope_id)
		if var_type <= 0
			&& (c.facts.is_module_ident(left_expr.data.ident.value, scope_id) || left_expr.data.ident.value == w.c_builtin_ident) {
			return none
		}
		if var_type > 0 {
			if c.is_fn_ptr_field(c.facts.resolve_type(var_type, scope_id, ptr: false), callee.data.ident.value, scope_id) {
				return none
			}
		}
	}
	receiver_type := if var_type > 0 && left_expr.data.ident.scope_id == scope_id {
		var_type
	} else {
		c.infer_type_from_expr(code_ast, scope_id, callee.data.ident.left) or { return none }
	}
	ref_resolved := c.facts.resolve_type(receiver_type, scope_id, ptr: false)
	if c.ts.is_ref(ref_resolved) {
		base := c.ts.get(c.ts.with_refs(ref_resolved, 0))
		if base.kind == .primitive || base.kind == .void_type {
			msid := c.facts.scope_id_of(ref_resolved, scope_id)
			if msid != '' {
				ft := c.method_fn_tid(callee.data.ident.value, msid)
				if ft > 0 {
					return ft
				}
			}
			return none
		}
	}
	resolved := c.resolve_type(c.ts.default_type(receiver_type), scope_id)
	rec := c.ts.get(c.ts.with_refs(resolved, 0))
	if rec.kind == .array || rec.kind == .fixed_array {
		mid := c.array_method_scope_id(c.ts.with_refs(resolved, 0), scope_id, callee.data.ident.value)
		if mid != '' {
			ft := c.method_fn_tid(callee.data.ident.value, facts.parent_scope_id(mid))
			if ft > 0 {
				return ft
			}
		}
	}
	if rec.kind == .map_type {
		mid := c.facts.scope_id_of_user_map_method(scope_id, c.concrete_container_ident(c.ts.with_refs(resolved, 0), scope_id), callee.data.ident.value)
		if mid != '' {
			ft := c.method_fn_tid(callee.data.ident.value, facts.parent_scope_id(mid))
			if ft > 0 {
				return ft
			}
		}
	}
	method_scope_id := c.facts.scope_id_of(resolved, scope_id)
	if method_scope_id != '' {
		r := c.facts.find_in_scope(callee.data.ident.value, method_scope_id)
		if r.found() {
			obj := c.facts.object_at(r.si, r.oi)
			if obj.kind == .fn_obj && obj.tid > 0 {
				return obj.tid
			}
		}
	}
	// method declared *outside* the scope of its receiver type...
	full := c.facts.resolve_type(resolved, scope_id)
	fkind := c.ts.kind_of(full)
	if fkind == .struct_type || fkind == .union_type || fkind == .enum_type {
		outside := c.facts.scope_id_of_outside_method(scope_id, c.ts.bare_ident(full), callee.data.ident.value)
		if outside != '' {
			ft := c.method_fn_tid(callee.data.ident.value, outside)
			if ft > 0 {
				return ft
			}
		}
	}
	// `resolved` may still be a `TRef` (e.g. a struct field of alias type)
	if fkind == .alias_type {
		unwrapped := c.facts.resolve_type(full, scope_id, ptr: false, alias: true)
		unwrapped_scope_id := c.facts.scope_id_of(unwrapped, scope_id)
		if unwrapped_scope_id != '' {
			ft := c.method_fn_tid(callee.data.ident.value, unwrapped_scope_id)
			if ft > 0 {
				return ft
			}
		}
	}
	// an integer primitive receiver falls back to the `u8`, then the `int` builtin method
	// NOTE: port: a deliberate port semantic (`docs/MISSING.md`), the host rejects the call
	prec := c.ts.get(c.ts.with_refs(resolved, 0))
	if prec.kind == .primitive
		&& (types.prim_is_integer(prec.data.prim.prim) || prec.data.prim.prim == .untyped_int || prec.data.prim.prim == .untyped_rune) {
		for _, owner in [2]string{'global.u8', 'global.int'} {
			ft := c.method_fn_tid(callee.data.ident.value, owner)
			if ft > 0 {
				return ft
			}
		}
	}
	return none
}

// method_fn_tid returns the fn type of method `ident` found from method scope `scope_id`, or -1.
// type_method_fn_type returns the fn type of method `method` if `left` is a type (not a variable), `-1` otherwise.
// NOTE: port: the host's `find_type_or_error(.., var_refs: false)`
fn (c &Infer) type_method_fn_type(left ast.Expr, method string, scope_id string) types.TypeId {
	if c.facts.find_var(left.data.ident.value, left.data.ident.scope_id) > 0 {
		return -1
	}
	t := c.facts.find_type(left.data.ident.value, left.data.ident.scope_id)
	if t <= 0 {
		return -1
	}
	resolved := c.facts.resolve_type(t, scope_id)
	k := c.ts.kind_of(resolved)
	if k != .struct_type && k != .union_type {
		return -1
	}
	msid := c.facts.scope_id_of(resolved, scope_id)
	if msid == '' {
		return -1
	}
	r := c.facts.find_in_scope(method, msid)
	if !r.found() {
		return -1
	}
	obj := c.facts.object_at(r.si, r.oi)
	if obj.kind != .fn_obj || obj.tid <= 0 {
		return -1
	}
	return obj.tid
}

fn (c &Infer) method_fn_tid(ident string, scope_id string) types.TypeId {
	r := c.facts.find_object(ident, scope_id)
	if !r.found() {
		return -1
	}
	obj := c.facts.object_at(r.si, r.oi)
	if obj.kind != .fn_obj || obj.tid <= 0 {
		return -1
	}
	return obj.tid
}

// is_fn_ptr_field returns `true` if `tid` is a struct/union whose field `ident` contains a fn value.
// NOTE: port: the host's `types.Type.is_fn_ptr_field`, over a TypeId (field types resolve through facts)
pub fn (c &Infer) is_fn_ptr_field(tid types.TypeId, ident string, scope_id string) bool {
	resolved := c.facts.resolve_type(tid, scope_id, ptr: false, alias: true)
	rec := c.ts.get(resolved)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return false
	}
	for _, f in rec.data.st.fields {
		if f.ident == ident {
			ft := c.facts.resolve_type(f.tid, rec.data.st.scope_id, ptr: false, alias: true)
			return c.ts.kind_of(ft) == .fn_type
		}
	}
	return false
}
