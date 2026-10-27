// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The polymorphic type (`.<$T>` struct/union/enum) bake, a port of `cat/gen_bake_poly_type.v`.
// NOTE: a `Box.<int>` type reference bakes by mutating its interned `TypeRec` in place, so every
// holder of the tid sees the concrete instance - the host rebuilds the by-value types it walks.
$import w
$import w.ast
$import w.facts
$import w.types

// PolyType represents an polymorphic `struct`/`union`/`enum` (`.<$T>`) declaration
pub struct PolyType {
	ident       string
	scope_id    string // defining scope of the decl (e.g. `global`, `global.main`)
	origin_id   string // the scope of the tree declaring the template (the host's `origin_id`)
	body_index  int
	is_pub      bool
	is_union    bool
	is_enum     bool
	poly_params []ast.PolyParamDecl
	src         &ast.Ast = nil // private AST holding the copied template subtree
	decl_id     ast.StmtId // the decl inside `src`
	baked       #[string]string // bind key -> mangled ident (instantiation cache)
}

// PolyInstance is one baked polymorphic type instance (e.g. `Box_int`).
pub struct PolyInstance {
	template_ident string // (e.g. `Box`)
	scope_id       string // scope id of the instance/template is declared in (e.g. `global.polybox`)
	args           []types.TypeId // type argument TypeIds (e.g. `[int]`)
}

fn (c &Cat) extract_poly_type(code_ast &ast.Ast, stmt_id ast.StmtId, ident string, scope_id string, is_pub bool, is_union bool, is_enum bool, body_index int, pos w.Pos) {
	fqi := c.facts.intern('${scope_id}.${ident}'@(c.allocator))
	if fqi in c.decls.poly_types {
		c.cat_error(code_ast, 'polymorphic type "${ident}" is declared more than once'@error, pos)
		return
	}
	t_ast := ast.new_ast(c.allocator)
	t_ast.scope_id = code_ast.scope_id
	decl_id := t_ast.copy_stmt_from(code_ast, stmt_id)
	orig_stmt := code_ast.stmt(stmt_id)
	if orig_stmt.kind == .struct_decl {
		copied := t_ast.stmt(decl_id)
		fields := t_ast.struct_decl_data(copied).struct_fields.clone(t_ast.allocator)
		for j := 0; j < fields.len; j++ {
			f := fields[j]
			f.tid = c.remap_len_exprs(code_ast.struct_decl_data(orig_stmt).struct_fields[j].tid, code_ast, t_ast)
			fields[j] = f
		}
		t_ast.struct_decl_data(copied).struct_fields = fields
		t_ast.set_stmt(decl_id, copied)
	}
	// the views are into `t_ast`, the template's own tree (the declaration in `code_ast` is deleted below)
	decl := t_ast.stmt(decl_id)
	own_poly_params := if is_enum { t_ast.enum_decl_data(decl).poly_params } else { t_ast.struct_decl_data(decl).poly_params }
	poly_type := &PolyType{
		ident:       ident
		scope_id:    scope_id
		origin_id:   code_ast.scope_id
		body_index:  body_index
		is_pub:      is_pub
		is_union:    is_union
		is_enum:     is_enum
		poly_params: own_poly_params
		src:         t_ast
		decl_id:     decl_id
		baked:       #[string]string{@allocator: c.allocator}
		@allocator:  c.allocator
	}
	c.mi_add_poly_type(fqi, poly_type)
	c.comptime_delete_stmt(code_ast, stmt_id)
}

fn (c &Cat) bake_poly_types(code_ast &ast.Ast) bool {
	if c.decls.poly_types.len == 0 {
		return false
	}
	// TODO: for all these exors/stmts loops it could be an idea to insert skip logic? To avoid the function call(s)?
	changed := false
	for i := ast.ExprId(1); i < code_ast.exprs.len; i++ {
		if code_ast.expr_kind(i) != .struct_init || code_ast.expr_ref(i).data.struct_ini.poly_args.len == 0 {
			continue
		}
		e := code_ast.expr(i)
		if !c.bake_args_have_poly(code_ast, e.data.struct_ini.poly_args) {
			baked := c.bake_poly_type_init(code_ast, i, e)
			if code_ast.has_errors() {
				return changed
			}
			if baked {
				changed = true
			}
		}
	}
	for i := ast.StmtId(1); i < code_ast.stmts.len; i++ {
		stmt_changed := c.bake_rewrite_stmt_types(code_ast, i) or {
			c.cat_error(code_ast, err.msg(), code_ast.stmt(i).pos)
			return changed
		}
		if stmt_changed {
			changed = true
		}
	}
	for i := ast.ExprId(1); i < code_ast.exprs.len; i++ {
		expr_changed := c.bake_rewrite_expr_types(code_ast, i) or {
			c.cat_error(code_ast, err.msg(), code_ast.expr(i).pos)
			return changed
		}
		if expr_changed {
			changed = true
		}
	}
	// the type ids of this tree's scope objects are baked in the registry (not other trees', it is shared)
	// NOTE: port: the host registers them again from the rewritten nodes if `resolve_types` runs again
	for si := 0; si < c.facts.scopes.len; si++ {
		if !c.scope_in_tree(code_ast, c.facts.scopes[si].name) {
			continue
		}
		for oi := 0; oi < c.facts.scopes[si].objects.len; oi++ {
			tid := c.facts.scopes[si].objects[oi].tid
			baked := c.bake_scope_tid(code_ast, tid) or {
				c.cat_error(code_ast, err.msg(), w.Pos{})
				return changed
			}
			if baked {
				changed = true
			}
		}
	}
	return changed
}

// bake_scope_tid bakes the `.<...>` references of scope object type `tid` (also in a fn type's
// parameters and return type), returns `true` if one baked.
fn (c &Cat) bake_scope_tid(code_ast &ast.Ast, tid types.TypeId) !bool {
	if !c.bake_has_poly_arg_ref(code_ast, tid) {
		return false
	}
	deferred := c.bake_type_or_defer(code_ast, tid, w.Pos{}, code_ast.scope_id)!
	return !deferred
}

// scope_in_tree returns `true` if scope `scope_id` belongs to the tree being processed
// (`code_ast`): the tree whose scope id is the longest prefix of it.
// NOTE: port: the host's module `Facts` hold the scopes of their own tree only
fn (c &Cat) scope_in_tree(code_ast &ast.Ast, scope_id string) bool {
	own := code_ast.scope_id
	if !scope_id_below(scope_id, own) {
		return false
	}
	// the tree must be one of the candidates, and no longer candidate may own `scope_id`
	is_candidate := c.program_ast.scope_id == own
	if int(c.program_ast.scope_id.len) > int(own.len) && scope_id_below(scope_id, c.program_ast.scope_id) {
		return false
	}
	for _, m in c.facts.modules {
		cand := m.code_ast.scope_id
		if cand == own {
			is_candidate = true
		} else if int(cand.len) > int(own.len) && scope_id_below(scope_id, cand) {
			return false
		}
	}
	return is_candidate
}

// scope_id_below returns `true` if `scope_id` is `prefix` or a scope below it.
fn scope_id_below(scope_id string, prefix string) bool {
	if prefix.len == 0 {
		return false
	}
	if scope_id.len == prefix.len {
		return scope_id == prefix
	}
	return int(scope_id.len) > int(prefix.len) && scope_id.at(int(prefix.len)) == `.` && scope_id.starts_with(prefix)
}

// bake_type_needs_instance returns `true` if `tid` is a closed `.<...>` reference not baked yet.
fn (c &Cat) bake_type_needs_instance(code_ast &ast.Ast, tid types.TypeId) bool {
	rec := c.types_reg.get(tid)
	return (rec.kind == .tref || rec.kind == .deferred) && rec.data.named.poly_args.len > 0 && !c.bake_args_have_poly(code_ast, rec.data.named.poly_args)
}

// bake_has_poly_arg_ref returns `true` if `tid` is a closed `.<...>` reference (V host's `types.Type.has_poly_arg_ref`).
fn (c &Cat) bake_has_poly_arg_ref(code_ast &ast.Ast, tid types.TypeId) bool {
	if tid <= 0 {
		return false
	}
	rec := c.types_reg.get(tid)
	if rec.kind == .tref || rec.kind == .deferred {
		return c.bake_type_needs_instance(code_ast, tid)
	}
	if rec.kind == .array || rec.kind == .option || rec.kind == .result {
		return c.bake_has_poly_arg_ref(code_ast, rec.data.wrap.value_type)
	}
	if rec.kind == .fixed_array {
		return c.bake_has_poly_arg_ref(code_ast, rec.data.fa.value_type)
	}
	if rec.kind == .map_type {
		return c.bake_has_poly_arg_ref(code_ast, rec.data.mp.key_type) || c.bake_has_poly_arg_ref(code_ast, rec.data.mp.value_type)
	}
	if rec.kind == .fn_type {
		for _, param in rec.data.fnt.params {
			if c.bake_has_poly_arg_ref(code_ast, param.tid) {
				return true
			}
		}
		return c.bake_has_poly_arg_ref(code_ast, rec.data.fnt.return_type)
	}
	return false
}

fn (c &Cat) bake_args_have_poly(code_ast &ast.Ast, args []types.TypeId) bool {
	for _, a in args {
		if c.bake_arg_open(code_ast, a) {
			return true
		}
	}
	return false
}

// bake_arg_open returns `true` if a `.<...>` argument still depends on an unbound template
// parameter. A `.<3>`/`.<some_const>` value argument is closed, a `.<N>` one inside a
// template body is not.
fn (c &Cat) bake_arg_open(code_ast &ast.Ast, tid types.TypeId) bool {
	rec := c.types_reg.get(tid)
	if rec.kind == .poly_value {
		if rec.data.poly.expr > 0 {
			if _ := c.eval_const_int(code_ast, rec.data.poly.expr) {
				return false
			}
			return true
		}
		return rec.data.poly.value < 0
	}
	return c.cat_tid_has_poly(tid)
}

// bake_poly_type_init bakes *the type* of `init`.
// bake_poly_type_init returns `false` the bake is deferred for a later pass (can happen with module types).
fn (c &Cat) bake_poly_type_init(code_ast &ast.Ast, id ast.ExprId, init ast.Expr) bool {
	key := if init.data.struct_ini.origin_scope_id != '' {
		init.data.struct_ini.origin_scope_id
	} else {
		code_ast.scope_id
	}
	fqi := c.bake_find_poly_type(init.data.struct_ini.value, key) or {
		c.cat_error(code_ast, 'unknown polymorphic type "${init.data.struct_ini.value}"'@error, init.pos)
		return false
	}
	mangled := c.bake_poly_type(code_ast, fqi, init.data.struct_ini.poly_args, init.pos, key) or {
		c.cat_error(code_ast, err.msg(), init.pos)
		return false
	}
	if mangled == '' {
		return false
	}
	new_init := code_ast.expr(id)
	new_init.data.struct_ini.value = mangled
	new_init.data.struct_ini.poly_args = []types.TypeId{@allocator: c.allocator}
	new_init.data.struct_ini.origin_scope_id = c.decls.poly_types[fqi].scope_id
	code_ast.set_expr(id, new_init)
	return true
}

fn (c &Cat) bake_rewrite_stmt_types(code_ast &ast.Ast, id ast.StmtId) !bool {
	k := code_ast.stmt_kind(id)
	if k != .decl && k != .struct_decl && k != .alias_decl {
		return false
	}
	st := code_ast.stmt(id)
	key := code_ast.scope_id
	match st.kind {
		.decl {
			if !c.bake_has_poly_arg_ref(code_ast, st.data.decl.type_hint_tid) {
				return false
			}
			deferred := c.bake_type_or_defer(code_ast, st.data.decl.type_hint_tid, st.pos, key)!
			return !deferred
		}
		.struct_decl {
			any_changed := false
			for _, f in code_ast.struct_decl_data(st).struct_fields {
				// NOTE: port: the field's `TypeRec` is baked in place, the field keeps its tid
				if c.bake_has_poly_arg_ref(code_ast, f.tid) && !c.bake_type_or_defer(code_ast, f.tid, f.pos, key)! {
					any_changed = true
				}
			}
			return any_changed
		}
		.alias_decl {
			if !c.bake_has_poly_arg_ref(code_ast, st.data.alias_decl.target_tid) {
				return false
			}
			deferred := c.bake_type_or_defer(code_ast, st.data.alias_decl.target_tid, st.pos, key)!
			return !deferred
		}
		else {
			return false
		}
	}
}

fn (c &Cat) bake_rewrite_expr_types(code_ast &ast.Ast, id ast.ExprId) !bool {
	k := code_ast.expr_kind(id)
	if k != .fn_expr && k != .cast_expr && k != .array_init && k != .map_init {
		return false
	}
	e := code_ast.expr(id)
	key := code_ast.scope_id
	match e.kind {
		.fn_expr {
			// NOTE: port: the `TypeRec`s are baked in place, the params keep their tids
			any_changed := false
			for _, prm in code_ast.fn_data(e).params {
				if c.bake_has_poly_arg_ref(code_ast, prm.tid) && !c.bake_type_or_defer(code_ast, prm.tid, e.pos, key)! {
					any_changed = true
				}
			}
			if c.bake_has_poly_arg_ref(code_ast, code_ast.fn_data(e).return_tid)
				&& !c.bake_type_or_defer(code_ast, code_ast.fn_data(e).return_tid, e.pos, key)! {
				any_changed = true
			}
			return any_changed
		}
		.cast_expr {
			if !c.bake_has_poly_arg_ref(code_ast, e.data.group.tid) {
				return false
			}
			deferred := c.bake_type_or_defer(code_ast, e.data.group.tid, e.pos, key)!
			return !deferred
		}
		.array_init {
			if !c.bake_has_poly_arg_ref(code_ast, e.data.array_ini.tid) {
				return false
			}
			deferred := c.bake_type_or_defer(code_ast, e.data.array_ini.tid, e.pos, key)!
			return !deferred
		}
		.map_init {
			if !(c.bake_has_poly_arg_ref(code_ast, e.data.map_ini.key_tid) || c.bake_has_poly_arg_ref(code_ast, e.data.map_ini.value_tid)) {
				return false
			}
			key_deferred := c.bake_type_or_defer(code_ast, e.data.map_ini.key_tid, e.pos, key)!
			value_deferred := c.bake_type_or_defer(code_ast, e.data.map_ini.value_tid, e.pos, key)!
			return !key_deferred && !value_deferred
		}
		else {
			return false
		}
	}
}

// bake_type_instance instantiates every concrete `.<...>` polymorphic type reference inside
// `tid` (the host's `bake_type_instance`). A named reference bakes its instance and the
// `TypeRec` is mutated in place, so every holder of the tid sees the concrete type.
fn (c &Cat) bake_type_instance(code_ast &ast.Ast, tid types.TypeId, pos w.Pos, scope_id string) !types.TypeId {
	_ = c.bake_type_or_defer(code_ast, tid, pos, scope_id)!
	return tid
}

// bake_type_or_defer bakes the `.<...>` references in `tid` like `bake_type_instance`.
// bake_type_or_defer returns `true` if type is deferred to a later stage.
fn (c &Cat) bake_type_or_defer(code_ast &ast.Ast, tid types.TypeId, pos w.Pos, scope_id string) !bool {
	if tid <= 0 {
		return false
	}
	rec := c.types_reg.get(tid)
	if rec.kind == .tref || rec.kind == .deferred {
		if rec.data.named.poly_args.len == 0 || c.bake_args_have_poly(code_ast, rec.data.named.poly_args) {
			return false
		}
		lookup := if rec.data.named.scope_id != '' { rec.data.named.scope_id } else { scope_id }
		fqi := c.bake_find_poly_type(rec.data.named.ident, lookup) or {
			return error('unknown polymorphic type "${rec.data.named.ident}"'@error)
		}
		mangled := c.bake_poly_type(code_ast, fqi, rec.data.named.poly_args, pos, lookup)!
		if mangled == '' {
			return true
		}
		c.types_reg.set(tid, types.TypeRec{
			kind: .tref
			refs: rec.refs
			data: types.TypeData{
				named: types.NamedData{
					scope_id: c.decls.poly_types[fqi].scope_id
					ident:    mangled
				}
			}
		})
		return false
	}
	if rec.kind == .array || rec.kind == .option || rec.kind == .result {
		return c.bake_type_or_defer(code_ast, rec.data.wrap.value_type, pos, scope_id)!
	}
	if rec.kind == .fixed_array {
		return c.bake_type_or_defer(code_ast, rec.data.fa.value_type, pos, scope_id)!
	}
	if rec.kind == .map_type {
		key_deferred := c.bake_type_or_defer(code_ast, rec.data.mp.key_type, pos, scope_id)!
		value_deferred := c.bake_type_or_defer(code_ast, rec.data.mp.value_type, pos, scope_id)!
		return key_deferred || value_deferred
	}
	if rec.kind == .fn_type {
		deferred := false
		for _, param in rec.data.fnt.params {
			deferred = c.bake_type_or_defer(code_ast, param.tid, pos, scope_id)! || deferred
		}
		return c.bake_type_or_defer(code_ast, rec.data.fnt.return_type, pos, scope_id)! || deferred
	}
	return false
}

// remap_len_exprs returns `tid` with the `len_expr` of every unresolved fixed array in it copied
// from `from` into `to` (a template's private AST).
fn (c &Cat) remap_len_exprs(tid types.TypeId, from &ast.Ast, to &ast.Ast) types.TypeId {
	if tid <= 0 {
		return tid
	}
	rec := c.types_reg.get(tid)
	if rec.kind == .fixed_array {
		inner := c.remap_len_exprs(rec.data.fa.value_type, from, to)
		len_expr := if rec.data.fa.len < 0 && rec.data.fa.len_expr != ast.c_nothing {
			to.copy_expr_from(from, rec.data.fa.len_expr)
		} else {
			rec.data.fa.len_expr
		}
		if inner == rec.data.fa.value_type && len_expr == rec.data.fa.len_expr {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_fixed_array(inner, rec.data.fa.len, len_expr), rec.refs)
	}
	if rec.kind == .array {
		inner := c.remap_len_exprs(rec.data.wrap.value_type, from, to)
		if inner == rec.data.wrap.value_type {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_array(inner), rec.refs)
	}
	if rec.kind == .map_type {
		key := c.remap_len_exprs(rec.data.mp.key_type, from, to)
		value := c.remap_len_exprs(rec.data.mp.value_type, from, to)
		if key == rec.data.mp.key_type && value == rec.data.mp.value_type {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_map(key, value), rec.refs)
	}
	return tid
}

fn (c &Cat) bake_subst_value_type(tid types.TypeId, binds #[string]types.TypeId, src &ast.Ast) types.TypeId {
	if binds.len == 0 || tid <= 0 {
		return tid
	}
	rec := c.types_reg.get(tid)
	if rec.kind == .fixed_array {
		inner := c.bake_subst_value_type(rec.data.fa.value_type, binds, src)
		flen := rec.data.fa.len
		len_expr := rec.data.fa.len_expr
		if flen < 0 && len_expr != ast.c_nothing {
			len_e := src.expr(len_expr)
			if len_e.kind == .ident {
				if lb := binds[len_e.data.ident.value] {
					if c.types_reg.kind_of(lb) == .poly_value {
						flen = c.types_reg.get(lb).data.poly.value
						len_expr = ast.c_nothing
					}
				}
			}
		}
		if inner == rec.data.fa.value_type && flen == rec.data.fa.len {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_fixed_array(inner, flen, len_expr), rec.refs)
	}
	if rec.kind == .array {
		inner := c.bake_subst_value_type(rec.data.wrap.value_type, binds, src)
		if inner == rec.data.wrap.value_type {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_array(inner), rec.refs)
	}
	if rec.kind == .map_type {
		k := c.bake_subst_value_type(rec.data.mp.key_type, binds, src)
		v := c.bake_subst_value_type(rec.data.mp.value_type, binds, src)
		if k == rec.data.mp.key_type && v == rec.data.mp.value_type {
			return tid
		}
		return c.types_reg.with_refs(c.types_reg.add_map(k, v), rec.refs)
	}
	return tid
}

// bake_named_poly_is_enum returns `true` if named type reference `rec` names an enum
// type template (`enum Opt.<$T>`), whose instances compare primitively.
fn (c &Cat) bake_named_poly_is_enum(rec types.TypeRec, scope_id string) bool {
	lookup := if rec.data.named.scope_id != '' { rec.data.named.scope_id } else { scope_id }
	if fqi := c.bake_find_poly_type(rec.data.named.ident, lookup) {
		return c.decls.poly_types[fqi].is_enum
	}
	return false
}

// bake_find_poly_type returns the type template fqi for `ident` looked up from
// `scope_id` (walking parent scopes), or `none`.
fn (c &Cat) bake_find_poly_type(ident string, scope_id string) ?string {
	sid := if scope_id.contains(w.c_scope_qualifier) { c.facts.qualified_scope_id(scope_id)! } else { scope_id }
	for {
		probe := '${sid}.${ident}' // scratch
		if probe in c.decls.poly_types {
			return c.bake_own_probe(probe)
		}
		context.@allocator.free(probe.str)
		if sid == '' {
			break
		}
		sid = facts.parent_scope_id(sid)
	}
	return none
}

// bake_poly_type bakes (or reuses) the instance of type template `fqi` bound to `raw_args` and returns the instance ident, or `''` if a module finalize defers it to the program bake.
fn (c &Cat) bake_poly_type(code_ast &ast.Ast, fqi string, raw_args []types.TypeId, pos w.Pos, scope_id string) !string {
	agg := c.decls.poly_types[fqi]
	if agg == nil {
		return error('unknown polymorphic type "${fqi}"'@error)
	}
	if agg.poly_params.len != raw_args.len {
		return error('polymorphic type "${agg.ident}" expects ${agg.poly_params.len} type argument(s), got ${raw_args.len}'@error)
	}
	binds := #[string]types.TypeId{@allocator: c.allocator}
	resolved_args := []types.TypeId{cap: raw_args.len, @allocator: c.allocator}
	mangled := agg.ident.clone(c.allocator)
	args_deferred := false
	for j, tp in agg.poly_params {
		raw := raw_args[j]
		rrec := c.types_reg.get(raw)
		if tp.is_value {
			val := c.bake_eval_value_arg(code_ast, raw, scope_id) or {
				c.allocator.free(mangled.str)
				binds.free()
				resolved_args.free()
				return error('polymorphic type "${agg.ident}" value parameter `\$${tp.ident}`: ${err.msg()}'@error)
			}
			vtid := c.types_reg.add(types.TypeRec{
				kind: .poly_value
				data: types.TypeData{
					poly: types.PolyValueData{value: val}
				}
			})
			binds[tp.ident] = vtid
			resolved_args << vtid
			grown := '${mangled}_${val}'@(c.allocator)
			c.allocator.free(mangled.str)
			mangled = grown
		} else {
			if rrec.kind == .poly_value {
				c.allocator.free(mangled.str)
				binds.free()
				resolved_args.free()
				return error('polymorphic type "${agg.ident}" type parameter `\$${tp.ident}` expects a type argument, got the value `${rrec.data.poly.value}`'@error)
			}
			if c.bake_type_or_defer(code_ast, raw, pos, scope_id)! {
				args_deferred = true
			}
			concrete := c.bake_concrete(raw, scope_id)
			binds[tp.ident] = concrete
			resolved_args << concrete
			sane := c.bake_sanitize_type_ident(c.types_reg.ident(concrete))
			grown := '${mangled}_${sane}'@(c.allocator)
			c.allocator.free(mangled.str)
			c.allocator.free(sane.str)
			mangled = grown
		}
	}
	if args_deferred {
		c.allocator.free(mangled.str)
		binds.free()
		resolved_args.free()
		return ''
	}
	mangled = c.facts.intern(mangled)
	if mangled in agg.baked {
		binds.free()
		resolved_args.free()
		return mangled
	}
	if agg.origin_id != code_ast.scope_id && c.comptime_stack.len > 0 {
		// TODO: module finalize runs on the module's *private* facts.
		// instances baked into another module's AST here is lost on merge.
		binds.free()
		resolved_args.free()
		c.bake_module_pending = true
		return ''
	}
	// Cache BEFORE baking fields :)
	agg.baked[mangled] = mangled
	c.mi_set_poly_instance(mangled, PolyInstance{
		template_ident: agg.ident
		scope_id:       agg.scope_id
		args:           resolved_args
	})
	c.bake_instantiate_poly_type(code_ast, agg, mangled, binds, pos) or {
		binds.free()
		return err
	}
	binds.free()
	return mangled
}

// bake_eval_value_arg evaluates a `.<4>` / `.<some_const>` value argument to its int.
fn (c &Cat) bake_eval_value_arg(code_ast &ast.Ast, raw types.TypeId, scope_id string) !int {
	rec := c.types_reg.get(raw)
	if rec.kind == .poly_value {
		if rec.data.poly.value >= 0 && rec.data.poly.expr == 0 {
			return rec.data.poly.value
		}
		if rec.data.poly.expr > 0 {
			if v := c.eval_const_int(code_ast, rec.data.poly.expr) {
				return int(v)
			}
			return error('cannot evaluate value argument to a compile-time integer'@error)
		}
		return error('expects a compile-time integer argument'@error)
	}
	if rec.kind == .deferred || rec.kind == .tref {
		// A `$N int` value argument written as a const identifier is parsed as a type; evaluate it.
		if v := c.bake_eval_const_ident(code_ast, rec.data.named.ident, code_ast.body) {
			return int(v)
		}
		return error('cannot resolve `${rec.data.named.ident}` to a compile-time integer'@error)
	}
	return error('expects a compile-time integer argument, got `${c.types_reg.ident(raw)}`'@error)
}

fn (c &Cat) bake_eval_const_ident(code_ast &ast.Ast, ident string, body []ast.StmtId) ?i64 {
	for _, sid in body {
		s := code_ast.stmt(sid)
		if s.kind == .decl && s.data.decl.ident == ident && s.data.decl.value != ast.c_nothing {
			if v := c.eval_const_int(code_ast, s.data.decl.value) {
				return v
			}
		}
	}
	return none
}

// bake_instantiate_poly_type copies the type template into the owning body as a concrete
// declaration named `mangled`, substituting the field types, and registers its type object
// like the parser does for a parsed declaration.
fn (c &Cat) bake_instantiate_poly_type(code_ast &ast.Ast, agg &PolyType, mangled string, binds #[string]types.TypeId, pos w.Pos) ! {
	// NOTE: port: see `bake_instantiate`
	mk := c.facts.module_alias_for(agg.origin_id) or { '' }
	if mk == '' || c.module_ast(mk) == code_ast {
		c.bake_instantiate_poly_type_in(code_ast, agg, mangled, binds, pos)!
		return
	}
	saved_stats := c.module_stats_push(mk)
	mod_ast := c.module_ast(mk)
	c.bake_instantiate_poly_type_in(mod_ast, agg, mangled, binds, pos) or {
		c.move_module_errors(mod_ast, code_ast)
		c.module_stats_pop(mk, saved_stats)
		return err
	}
	c.move_module_errors(mod_ast, code_ast)
	c.module_stats_pop(mk, saved_stats)
}

// bake_instantiate_poly_type_in is `bake_instantiate_poly_type` in the tree owning the template.
fn (c &Cat) bake_instantiate_poly_type_in(code_ast &ast.Ast, agg &PolyType, mangled string, binds #[string]types.TypeId, pos w.Pos) ! {
	new_id := code_ast.copy_stmt_from(agg.src, agg.decl_id)
	c.facts.stats.add(stats_stmt(code_ast, code_ast.stmt(new_id)))
	st := code_ast.stmt(new_id)
	if st.kind == .struct_decl {
		code_ast.struct_decl_data(st).ident = mangled
		code_ast.struct_decl_data(st).poly_params = []ast.PolyParamDecl{@allocator: code_ast.allocator}
		new_fields := []ast.StructField{cap: code_ast.struct_decl_data(st).struct_fields.len, @allocator: code_ast.allocator}
		for _, f in code_ast.struct_decl_data(st).struct_fields {
			valued := c.bake_subst_value_type(f.tid, binds, agg.src)
			substituted := c.subst_poly_tid(code_ast, valued, binds)
			ftid := c.bake_type_instance(code_ast, substituted, f.pos, agg.scope_id)!
			c.subst_poly_in_expr(code_ast, f.default_id, binds)
			new_fields << ast.StructField{
				pos:        f.pos
				ident:      f.ident
				tid:        ftid
				default_id: f.default_id
				attributes: f.attributes
			}
		}
		code_ast.struct_decl_data(st).struct_fields = new_fields
		code_ast.set_stmt(new_id, st)
		c.bake_register_struct_type_object(agg.scope_id, mangled, agg.is_union, new_fields)
	} else if st.kind == .enum_decl {
		code_ast.enum_decl_data(st).ident = mangled
		code_ast.enum_decl_data(st).poly_params = []ast.PolyParamDecl{@allocator: code_ast.allocator}
		code_ast.set_stmt(new_id, st)
		c.bake_register_enum_type_object(code_ast, agg.scope_id, mangled, code_ast.enum_decl_data(st).as_prim, code_ast.enum_decl_data(st).enum_fields)
	} else {
		return error('(${@code.file}:${@code.line}) unexpected polymorphic type declaration kind'@error)
	}
	c.bake_insert_decl(code_ast, new_id, agg.origin_id, agg.body_index)
	if agg.is_pub {
		c.mi_set_pub_decl(c.facts.intern('${agg.scope_id}.${mangled}'@(c.allocator)), true)
	}
	// resolve instance (field) types in template scope
	ids := [new_id]
	c.resolve_types_in(code_ast, ids, agg.scope_id)
	ids.free()
}

// bake_register_struct_type_object mirrors the parser's `register_struct_type_object`.
fn (c &Cat) bake_register_struct_type_object(scope_id string, ident string, is_union bool, fields []ast.StructField) {
	tfields := []types.TypeField{cap: fields.len, @allocator: c.types_reg.allocator}
	for _, f in fields {
		tfields << types.TypeField{
			ident:        f.ident
			tid:          f.tid
			default_expr: f.default_id
		}
	}
	kind := if is_union { types.TypeKind.union_type } else { types.TypeKind.struct_type }
	tid := c.types_reg.add(types.TypeRec{
		kind: kind
		data: types.TypeData{
			st: types.StructData{
				ident:    ident
				scope_id: scope_id
				fields:   tfields
			}
		}
	})
	c.facts.insert(scope_id, facts.ObjectRec{kind: .type_obj, ident: ident, tid: tid})
}

// bake_register_enum_type_object mirrors the parser's `register_enum_type_object`.
fn (c &Cat) bake_register_enum_type_object(code_ast &ast.Ast, scope_id string, ident string, as_prim types.Prim, fields []ast.EnumFieldDecl) {
	efields := []types.EnumField{cap: fields.len, @allocator: c.types_reg.allocator}
	next := i64(0)
	for _, f in fields {
		// NOTE: only literal `= <int>` values fold here; the compiler re-derives the rest
		if f.value_id != ast.c_nothing {
			ve := code_ast.expr(f.value_id)
			if ve.kind == .basic_lit && ve.data.lit.lit_kind == .integer {
				next = ve.data.lit.value.i64()
			}
		}
		efields << types.EnumField{ident: f.ident, value: next}
		next = next + 1
	}
	tid := c.types_reg.add(types.TypeRec{
		kind: .enum_type
		data: types.TypeData{
			en: types.EnumData{
				ident:       ident
				scope_id:    scope_id
				enum_fields: efields
				as_prim:     as_prim
			}
		}
	})
	c.facts.insert(scope_id, facts.ObjectRec{kind: .type_obj, ident: ident, tid: tid})
}
