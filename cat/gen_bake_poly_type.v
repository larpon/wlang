// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.facts as _ { ScopeKey }
import w.types

pub struct PolyInstance {
pub mut:
	template_ident string       // (e.g. `Box`)
	scope_id       string       // scope id of the instance/template is declared in (e.g. `global.polybox`)
	args           []types.Type // type arguments (e.g. `[int]`)
}

// PolyType represents an polymorphic `struct`/`union`/`enum` (`.<$T>`) declaration
pub struct PolyType {
pub mut:
	ident       string
	scope_id    string // defining scope of the decl (e.g. `global`, `global.main`)
	origin_id   string // scope_id of the AST the template was declared in
	body_index  int
	is_pub      bool
	is_union    bool
	is_enum     bool
	poly_params []ast.PolyParamDecl
	src         ast.AST           // private AST holding the copied template subtree
	decl_id     ast.StmtId        // the decl inside `src`
	baked       map[string]string // bind key -> mangled ident (instantiation cache)
}

fn (mut c Cat) extract_poly_type(mut code_ast ast.AST, stmt_id ast.StmtId, ident string, scope_id string, is_pub bool, is_union bool, is_enum bool, poly_params []ast.PolyParamDecl, body_index int) {
	fqi := '${scope_id}.${ident}'
	if fqi in c.decls.poly_types {
		code_ast.errors << w.make_error(.cat, 'polymorphic type "${ident}" is declared more than once',
			pos: code_ast.stmt(stmt_id).pos
		)
		return
	}
	mut t_ast := ast.AST{}
	t_ast.init_pools()
	t_ast.scope_id = code_ast.scope_id
	decl_id := t_ast.copy_stmt_from(&code_ast, stmt_id)

	orig_stmt := code_ast.stmt(stmt_id)
	if orig_stmt is ast.UnionOrStructDeclStmt {
		mut copied := t_ast.stmt(decl_id) as ast.UnionOrStructDeclStmt
		mut fields := copied.fields.clone()
		for j in 0 .. fields.len {
			fields[j].type = remap_len_exprs(orig_stmt.fields[j].type, &code_ast, mut
				t_ast)
		}
		copied.fields = fields
		t_ast.set_stmt(decl_id, copied)
	}
	c.mi_add_poly_type(fqi, PolyType{
		ident:       ident
		scope_id:    scope_id
		origin_id:   code_ast.scope_id
		body_index:  body_index
		is_pub:      is_pub
		is_union:    is_union
		is_enum:     is_enum
		poly_params: poly_params
		src:         t_ast
		decl_id:     decl_id
	})
	c.comptime_delete_stmt(mut code_ast, stmt_id)
}

fn (mut c Cat) bake_poly_types(mut code_ast ast.AST) !bool {
	if c.decls.poly_types.len == 0 {
		return false
	}
	// TODO: for all these exors/stmts loops it could be an idea to insert skip logic? To avoid the function call(s)?
	mut changed := false
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.UnionOrStructInitExpr && expr.poly_args.len > 0 {
			if c.bake_poly_type_init(mut code_ast, ast.ExprId(u32(i)), expr)! {
				changed = true
			}
		}
	}
	for i := 1; i < code_ast.stmts.len; i++ {
		if c.bake_rewrite_stmt_types(mut code_ast, ast.StmtId(u32(i)))! {
			changed = true
		}
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		if c.bake_rewrite_expr_types(mut code_ast, ast.ExprId(u32(i)))! {
			changed = true
		}
	}
	return changed
}

// bake_poly_type_init bakes *the type* of `init`.
// bake_poly_type_init returns `false` the bake is deferred for a later pass (can happen with module types).
fn (mut c Cat) bake_poly_type_init(mut code_ast ast.AST, id ast.ExprId, init ast.UnionOrStructInitExpr) !bool {
	key := if init.origin_scope_id != '' {
		ScopeKey.from_id(init.origin_scope_id)
	} else {
		ScopeKey.from_id(code_ast.scope_id)
	}
	probe := types.Deferred{
		scope_id: init.origin_scope_id
		ident:    init.type_ident
	}
	fqi := c.bake_find_poly_type(probe, key) or {
		return error('unknown polymorphic type "${init.type_ident}"')
	}
	mangled := c.bake_poly_type(mut code_ast, fqi, init.poly_args, init.pos, key)!
	if mangled == '' {
		return false
	}
	mut new_init := code_ast.expr(id) as ast.UnionOrStructInitExpr
	new_init.type_ident = mangled
	new_init.poly_args = []
	new_init.origin_scope_id = c.decls.poly_types[fqi].scope_id
	code_ast.set_expr(id, new_init)
	return true
}

fn (mut c Cat) bake_rewrite_stmt_types(mut code_ast ast.AST, id ast.StmtId) !bool {
	stmt := code_ast.stmt(id)
	key := ScopeKey.from_id(code_ast.scope_id)
	match stmt {
		ast.DeclStmt {
			if !stmt.type_hint.has_poly_arg_ref() {
				return false
			}
			mut s := stmt
			baked, deferred := c.bake_type_or_defer(mut code_ast, s.type_hint, s.pos,
				key)!
			if deferred {
				return false
			}
			s.type_hint = baked
			code_ast.set_stmt(id, s)
			return true
		}
		ast.UnionOrStructDeclStmt {
			mut any_changed := false
			mut s := stmt
			mut fields := s.fields.clone()
			for j, f in fields {
				if f.type.has_poly_arg_ref() {
					baked, deferred := c.bake_type_or_defer(mut code_ast, f.type, f.pos,
						key)!
					if !deferred {
						fields[j].type = baked
						any_changed = true
					}
				}
			}
			if any_changed {
				s.fields = fields
				code_ast.set_stmt(id, s)
			}
			return any_changed
		}
		ast.AliasDeclStmt {
			if !stmt.target_type.has_poly_arg_ref() {
				return false
			}
			mut s := stmt
			baked, deferred := c.bake_type_or_defer(mut code_ast, s.target_type, s.pos,
				key)!
			if deferred {
				return false
			}
			s.target_type = baked
			code_ast.set_stmt(id, s)
			return true
		}
		else {
			return false
		}
	}
}

fn (mut c Cat) bake_rewrite_expr_types(mut code_ast ast.AST, id ast.ExprId) !bool {
	expr := code_ast.expr(id)
	key := ScopeKey.from_id(code_ast.scope_id)
	match expr {
		ast.FnExpr {
			mut any_changed := false
			mut e := expr
			mut params := e.params.clone()
			for j, p in params {
				if p.type.has_poly_arg_ref() {
					baked, deferred := c.bake_type_or_defer(mut code_ast, p.type, e.pos,
						key)!
					if !deferred {
						params[j].type = baked
						any_changed = true
					}
				}
			}
			if rt := e.return_type.get() {
				if rt.has_poly_arg_ref() {
					baked, deferred := c.bake_type_or_defer(mut code_ast, rt, e.pos, key)!
					if !deferred {
						e.return_type = types.opt_type(baked)
						any_changed = true
					}
				}
			}
			if any_changed {
				e.params = params
				code_ast.set_expr(id, e)
			}
			return any_changed
		}
		ast.CastExpr {
			if !expr.type.has_poly_arg_ref() {
				return false
			}
			mut e := expr
			baked, deferred := c.bake_type_or_defer(mut code_ast, e.type, e.pos, key)!
			if deferred {
				return false
			}
			e.type = baked
			code_ast.set_expr(id, e)
			return true
		}
		ast.ArrayInitExpr {
			if !expr.type.has_poly_arg_ref() {
				return false
			}
			mut e := expr
			baked, deferred := c.bake_type_or_defer(mut code_ast, e.type, e.pos, key)!
			if deferred {
				return false
			}
			e.type = baked
			code_ast.set_expr(id, e)
			return true
		}
		ast.MapInitExpr {
			if !(expr.key_type.has_poly_arg_ref() || expr.value_type.has_poly_arg_ref()) {
				return false
			}
			mut e := expr
			key_type, key_deferred := c.bake_type_or_defer(mut code_ast, e.key_type, e.pos,
				key)!
			value_type, value_deferred := c.bake_type_or_defer(mut code_ast, e.value_type,
				e.pos, key)!
			if key_deferred || value_deferred {
				return false
			}
			e.key_type = key_type
			e.value_type = value_type
			code_ast.set_expr(id, e)
			return true
		}
		else {
			return false
		}
	}
}

// bake_type_instance returns `t` with its polymorphic type instances baked.
fn (mut c Cat) bake_type_instance(mut code_ast ast.AST, t types.Type, pos w.Pos, key ScopeKey) !types.Type {
	baked, _ := c.bake_type_or_defer(mut code_ast, t, pos, key)!
	return baked
}

// bake_type_or_defer returns `t` with its polymorphic type instances baked. (`true` if deferred)
fn (mut c Cat) bake_type_or_defer(mut code_ast ast.AST, t types.Type, pos w.Pos, key ScopeKey) !(types.Type, bool) {
	match t {
		types.Deferred {
			if t.poly_args.len == 0 {
				return t, false
			}
			fqi := c.bake_find_poly_type(t, key) or {
				return error('unknown polymorphic type "${t.ident}"')
			}
			mangled := c.bake_poly_type(mut code_ast, fqi, t.poly_args, pos, key)!
			if mangled == '' {
				return t, true
			}
			return types.Type(types.Deferred{
				scope_id: c.decls.poly_types[fqi].scope_id
				ident:    mangled
				refs:     t.refs
			}), false
		}
		types.Array {
			value_type, deferred := c.bake_type_or_defer(mut code_ast, t.value_type, pos,
				key)!
			return types.Type(types.Array{
				value_type: value_type
				refs:       t.refs
			}), deferred
		}
		types.FixedArray {
			value_type, deferred := c.bake_type_or_defer(mut code_ast, t.value_type, pos,
				key)!
			return types.Type(types.FixedArray{
				...t
				value_type: value_type
			}), deferred
		}
		types.Map {
			key_type, key_deferred := c.bake_type_or_defer(mut code_ast, t.key_type, pos,
				key)!
			value_type, value_deferred := c.bake_type_or_defer(mut code_ast, t.value_type,
				pos, key)!
			return types.Type(types.Map{
				key_type:   key_type
				value_type: value_type
				refs:       t.refs
			}), key_deferred || value_deferred
		}
		types.OptionType {
			value_type, deferred := c.bake_type_or_defer(mut code_ast, t.value_type, pos,
				key)!
			return types.Type(types.OptionType{
				value_type: value_type
				refs:       t.refs
			}), deferred
		}
		types.ResultType {
			value_type, deferred := c.bake_type_or_defer(mut code_ast, t.value_type, pos,
				key)!
			return types.Type(types.ResultType{
				value_type: value_type
				refs:       t.refs
			}), deferred
		}
		types.FnType {
			mut deferred := false
			mut params := []types.Parameter{cap: t.params.len}
			for param in t.params {
				param_type, param_deferred := c.bake_type_or_defer(mut code_ast, param.type,
					pos, key)!
				deferred = deferred || param_deferred
				params << types.Parameter{
					...param
					type: param_type
				}
			}
			mut return_type := t.return_type
			if rt := t.return_type.get() {
				baked_rt, rt_deferred := c.bake_type_or_defer(mut code_ast, rt, pos, key)!
				deferred = deferred || rt_deferred
				return_type = types.opt_type(baked_rt)
			}
			return types.Type(types.FnType{
				...t
				params:      params
				return_type: return_type
			}), deferred
		}
		else {
			return t, false
		}
	}
}

fn remap_len_exprs(t types.Type, from &ast.AST, mut to ast.AST) types.Type {
	match t {
		types.FixedArray {
			mut fa := types.FixedArray{
				...t
				value_type: remap_len_exprs(t.value_type, from, mut to)
			}
			if fa.len < 0 && fa.len_expr != u32(ast.c_nothing) {
				fa.len_expr = u32(to.copy_expr_from(from, ast.ExprId(fa.len_expr)))
			}
			return types.Type(fa)
		}
		types.Array {
			return types.Type(types.Array{
				value_type: remap_len_exprs(t.value_type, from, mut to)
				refs:       t.refs
			})
		}
		types.Map {
			return types.Type(types.Map{
				key_type:   remap_len_exprs(t.key_type, from, mut to)
				value_type: remap_len_exprs(t.value_type, from, mut to)
				refs:       t.refs
			})
		}
		else {
			return t
		}
	}
}

fn bake_subst_value_type(t types.Type, value_bindings map[string]int, src &ast.AST) types.Type {
	if value_bindings.len == 0 {
		return t
	}
	match t {
		types.FixedArray {
			mut fa := types.FixedArray{
				...t
				value_type: bake_subst_value_type(t.value_type, value_bindings, src)
			}
			if fa.len < 0 && fa.len_expr != u32(ast.c_nothing) {
				len_e := src.expr(ast.ExprId(fa.len_expr))
				if len_e is ast.IdentExpr {
					if v := value_bindings[len_e.value] {
						fa.len = v
						fa.len_expr = u32(ast.c_nothing)
					}
				}
			}
			return types.Type(fa)
		}
		types.Array {
			return types.Type(types.Array{
				value_type: bake_subst_value_type(t.value_type, value_bindings, src)
				refs:       t.refs
			})
		}
		types.Map {
			return types.Type(types.Map{
				key_type:   bake_subst_value_type(t.key_type, value_bindings, src)
				value_type: bake_subst_value_type(t.value_type, value_bindings, src)
				refs:       t.refs
			})
		}
		else {
			return t
		}
	}
}

// bake_find_poly_type returns the type template fqi for `t` (`Deferred` reference), or `none`.
fn (c &Cat) bake_find_poly_type(t types.Deferred, key ScopeKey) ?string {
	scope_id := if t.scope_id.contains(w.c_scope_qualifier) {
		c.facts.qualified_scope_id(t.scope_id)?
	} else {
		t.scope_id
	}
	mut k := if scope_id != '' { ScopeKey.from_id(scope_id) } else { key }
	for {
		probe := '${k.id()}.${t.ident}'
		if probe in c.decls.poly_types {
			return probe
		}
		if k.components() == 0 {
			break
		}
		k.pop()
	}
	return none
}

// bake_poly_type returns the instance ident of template `fqi` with `raw_args`, or `''` if a module.
fn (mut c Cat) bake_poly_type(mut code_ast ast.AST, fqi string, raw_args []types.Type, pos w.Pos, key ScopeKey) !string {
	agg := c.decls.poly_types[fqi] or { return error('unknown polymorphic type "${fqi}"') }
	if agg.poly_params.len != raw_args.len {
		return error('polymorphic type "${agg.ident}" expects ${agg.poly_params.len} type argument(s), got ${raw_args.len}')
	}
	mut bindings := map[string]types.Type{} // type params (`$T`)
	mut value_bindings := map[string]int{} // comptime value params (`$N int`)
	mut resolved_args := []types.Type{cap: raw_args.len}
	mut mangled := agg.ident
	mut args_deferred := false
	for j, tp in agg.poly_params {
		raw := raw_args[j]
		if tp.is_value {
			val := c.bake_eval_value_arg(code_ast, raw, key) or {
				return error('polymorphic type "${agg.ident}" value parameter `\$${tp.ident}`: ${err.msg()}')
			}
			value_bindings[tp.ident] = val
			resolved_args << types.Type(types.PolyValue{
				value: val
			})
			mangled += '_${val}'
		} else {
			if raw is types.PolyValue {
				return error('polymorphic type "${agg.ident}" type parameter `\$${tp.ident}` expects a type argument, got the value `${raw.value}`')
			}
			resolved, deferred := c.bake_type_or_defer(mut code_ast, raw, pos, key)!
			args_deferred = args_deferred || deferred
			concrete := c.bake_concrete(resolved, key)
			bindings[tp.ident] = concrete
			resolved_args << concrete
			mangled += '_${bake_sanitize_type_ident(concrete.ident())}'
		}
	}
	if args_deferred {
		return ''
	}
	if m := agg.baked[mangled] {
		return m
	}
	// Cache BEFORE baking fields :)
	mut mut_agg := agg
	mut_agg.baked[mangled] = mangled
	c.mi_set_poly_type(fqi, mut_agg)
	c.mi_set_poly_instance(mangled, PolyInstance{
		template_ident: agg.ident
		scope_id:       agg.scope_id
		args:           resolved_args
	})
	if agg.origin_id == code_ast.scope_id {
		c.bake_instantiate_poly_type(mut code_ast, mut_agg, mangled, bindings, value_bindings,
			key, pos)!
	} else {
		if c.comptime_stack.len > 0 {
			// TODO: module finalize runs on the module's *private* facts.
			// instances baked into another module's AST here is lost on merge.
			// See also `bake_call_site`.
			// Undo the cache entry and let the program level bake it *sigh* what a fucking mess.
			mut undo_agg := c.decls.poly_types[fqi] or {
				return error('unknown polymorphic type "${fqi}"')
			}
			undo_agg.baked.delete(mangled)
			c.mi_set_poly_type(fqi, undo_agg)
			c.mi_delete_poly_instance(mangled)
			c.bake_module_pending = true
			return ''
		}
		ast_alias := c.facts.module_alias_for(agg.origin_id) or {
			return error('cannot find the module AST owning polymorphic type "${fqi}"')
		}
		mut mod_ast := c.facts.modules[ast_alias] or {
			return error('cannot find module "${ast_alias}" for polymorphic type "${fqi}"')
		}
		saved_stats := c.module_stats_push(ast_alias)
		mut inst_err := ''
		c.bake_instantiate_poly_type(mut mod_ast, mut_agg, mangled, bindings, value_bindings,
			ScopeKey.from_id(agg.scope_id), pos) or { inst_err = err.msg() }
		c.module_stats_pop(ast_alias, saved_stats)
		c.facts.modules[ast_alias] = mod_ast
		if inst_err != '' {
			return error(inst_err)
		}
	}
	return mangled
}

fn (c &Cat) bake_eval_value_arg(code_ast &ast.AST, raw types.Type, key ScopeKey) !int {
	if raw is types.PolyValue {
		if raw.value >= 0 {
			return raw.value
		}
		if raw.expr != u32(ast.c_nothing) {
			if v := c.eval_const_int(code_ast, ast.ExprId(raw.expr), key) {
				return int(v)
			}
			return error('cannot evaluate value argument to a compile-time integer')
		}
		return error('expects a compile-time integer argument')
	}
	if raw is types.Deferred {
		// A `$N int` value argument written as a const identifier is parsed as a type; evaluate it.
		for sid in code_ast.body {
			s := code_ast.stmt(sid)
			if s is ast.DeclStmt && s.ident == raw.ident && s.value != ast.c_nothing {
				if v := c.eval_const_int(code_ast, s.value, key) {
					return int(v)
				}
			}
		}
		return error('cannot resolve `${raw.ident}` to a compile-time integer')
	}
	return error('expects a compile-time integer argument, got `${raw.ident()}`')
}

fn (mut c Cat) bake_instantiate_poly_type(mut code_ast ast.AST, agg PolyType, mangled string, bindings map[string]types.Type, value_bindings map[string]int, key ScopeKey, pos w.Pos) ! {
	new_id := code_ast.copy_stmt_from(&agg.src, agg.decl_id)
	c.facts.stats.add(stats(&code_ast, ast.Node(new_id)))

	orig_decl := agg.src.stmt(agg.decl_id)
	stmt := code_ast.stmt(new_id)
	if stmt is ast.UnionOrStructDeclStmt {
		mut s := stmt
		s.ident = mangled
		s.poly_params = []
		mut fields := s.fields.clone()
		orig_fields := (orig_decl as ast.UnionOrStructDeclStmt).fields
		for j, f in fields {
			valued := bake_subst_value_type(orig_fields[j].type, value_bindings, agg.src)
			substituted := bake_subst_type(valued, bindings)
			fields[j].type = c.bake_type_instance(mut code_ast, substituted, f.pos, key)!
			c.bake_subst_expr(mut code_ast, f.default, bindings, agg.scope_id, agg.scope_id)
		}
		s.fields = fields
		code_ast.set_stmt(new_id, s)
	} else if stmt is ast.EnumDeclStmt {
		mut s := stmt
		s.ident = mangled
		s.poly_params = []
		code_ast.set_stmt(new_id, s)
	}

	insert_at := if agg.origin_id == code_ast.scope_id && agg.body_index < code_ast.body.len {
		agg.body_index
	} else {
		0
	}
	code_ast.body.insert(insert_at, new_id)
	if agg.is_pub {
		c.mi_set_pub_decl('${agg.scope_id}.${mangled}', true)
	}
	c.resolve_types_in(mut code_ast, [new_id], ScopeKey.from_id(agg.scope_id))!
}
