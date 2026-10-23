// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.facts as _ { ScopeKey, Stats }
import w.types

$if time_cat ? || time_all ? {
	import time
}

const c_max_bake_passes = 100
const c_max_bake_instances = 512

pub struct PolyTemplate {
pub mut:
	ident       string
	scope_id    string // defining scope of the DeclStmt (e.g. `global`, `global.mem`)
	origin_id   string // scope_id of the AST the template was declared in
	body_index  int    // (top-level) body index template had (baked copies replace these)
	is_pub      bool
	is_method   bool
	demands_str bool              // a baked body stringifies a `$typeof` value (needs `TypeInfo.str()`)
	src         ast.AST           // private AST holding the copied template subtree
	decl_id     ast.StmtId        // the DeclStmt inside `src`
	baked       map[string]string // bind key -> mangled ident (instantiation cache)
}

enum BakeErrorKind {
	none
	body
	modify_reject
	modify_eval
}

// BakeError represents a failed poly bake
struct BakeError {
	kind    BakeErrorKind
	fqi     string // template fqi e.g. "global.flag.to_struct"
	mangled string // baked instance ident e.g. "to_struct_int"
	msg     string // error (or collected `$error`) text
	pos     w.Pos
}

fn (e BakeError) text() string {
	return match e.kind {
		.none {
			''
		}
		.body {
			e.msg
		}
		.modify_reject {
			msg := if e.msg != '' { e.msg } else { 'type input rejected by `\$modify`' }
			'`\$modify` of polymorphic function "${e.fqi}" rejected type input: ${msg}'
		}
		.modify_eval {
			'`\$modify` of "${e.fqi}" failed to evaluate: ${e.msg}'
		}
	}
}

// PendingModify represents a `$modify` block pending evaluation after a bake pass.
struct PendingModify {
	ast_alias   string // module alias "owner" ('' = the finalized AST)
	modify_body ast.StmtId
	error_msg   string
	err         BakeError
}

// collect_poly_templates extracts every top-level polymorphic fn declaration in `code_ast` into `c.decls.poly_templates` and
// deletes the original nodes (+ stats are subtracted).
fn (mut c Cat) collect_poly_templates(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	mut new_body := []ast.StmtId{cap: code_ast.body.len}
	mut extracted := false
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		mut is_template := false
		if stmt is ast.DeclStmt {
			value := code_ast.expr(stmt.value)
			if value is ast.FnExpr && (value as ast.FnExpr).is_polymorphic() {
				is_template = true
				extracted = true
				fn_expr := value as ast.FnExpr
				fqi := poly_template_method_fqi(fn_expr, stmt.scope_id) or {
					'${stmt.scope_id}.${stmt.ident}'
				}
				if fqi in c.decls.poly_templates {
					code_ast.errors << w.make_error(.cat, 'polymorphic function "${stmt.ident}" is declared more than once',
						pos: stmt.pos
					)
					continue
				}
				mut t_ast := ast.AST{}
				t_ast.init_pools()
				t_ast.scope_id = code_ast.scope_id
				decl_id := t_ast.copy_stmt_from(&code_ast, stmt_id)
				c.mi_add_poly_template(fqi, PolyTemplate{
					ident:       stmt.ident
					scope_id:    stmt.scope_id
					origin_id:   code_ast.scope_id
					body_index:  new_body.len
					is_pub:      stmt.is_pub
					is_method:   fn_expr.is_method
					demands_str: template_demands_typeinfo_str(&t_ast)
					src:         t_ast
					decl_id:     decl_id
				}, stmt.ident, fn_expr)
				c.comptime_delete_stmt(mut code_ast, stmt_id)
			}
		} else if stmt is ast.UnionOrStructDeclStmt && stmt.is_polymorphic() {
			is_template = true
			extracted = true
			c.extract_poly_type(mut code_ast, stmt_id, stmt.ident, stmt.scope_id, stmt.is_pub,
				stmt.is_union, false, stmt.poly_params, new_body.len)
		} else if stmt is ast.EnumDeclStmt && stmt.is_polymorphic() {
			is_template = true
			extracted = true
			c.extract_poly_type(mut code_ast, stmt_id, stmt.ident, stmt.scope_id, stmt.is_pub,
				false, true, stmt.poly_params, new_body.len)
		}
		if !is_template {
			new_body << stmt_id
		}
	}
	if extracted {
		code_ast.body = new_body
	}
}

fn poly_template_method_fqi(fn_expr ast.FnExpr, scope_id string) ?string {
	receiver := fn_expr.receiver()?
	recv_ident := poly_receiver_ident(receiver.type) or { '\$' }
	return '${scope_id}.${recv_ident}.${fn_expr.ident}'
}

fn poly_receiver_ident(t types.Type) ?string {
	base := t.with_refs(0)
	match base {
		types.PolyParam {
			return none
		}
		types.Array {
			return '[]${poly_receiver_ident(base.value_type)?}'
		}
		types.FixedArray {
			return '[]${poly_receiver_ident(base.value_type)?}'
		}
		types.Deferred {
			return base.ident
		}
		else {
			return base.ident()
		}
	}
}

fn (c &Cat) bake_call_receiver_ident(t types.Type) string {
	base := t.with_refs(0)
	match base {
		types.Array {
			return '[]${c.bake_call_receiver_ident(base.value_type)}'
		}
		types.FixedArray {
			return '[]${c.bake_call_receiver_ident(base.value_type)}'
		}
		else {}
	}
	ident := base.ident()
	if inst := c.decls.poly_instances[ident] {
		return inst.template_ident
	}
	return ident
}

// bake_poly_calls locate *calls* to polymorphic templates, "bakes" a concrete copy per type and rewrites each call site.
fn (mut c Cat) bake_poly_calls(mut code_ast ast.AST) !bool {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if c.decls.poly_templates.len == 0 && c.decls.poly_types.len == 0 {
		return false
	}
	mut baked_any := false
	mut pending := []PendingModify{}
	mut passes := 0
	for {
		passes++
		c.bake_deferrals = 0
		if passes > c_max_bake_passes {
			code_ast.errors << w.make_error(.cat, 'polymorphic instantiation did not settle after ${c_max_bake_passes} passes, a template is likely instantiating itself. For example via `fn x(a \$T) { x([a]) }`',
				pos: w.Pos{}
			)
			return false
		}
		mut changed := false
		if c.bake_poly_types(mut code_ast)! {
			changed = true
			c.resolve_types_in(mut code_ast, code_ast.body, ScopeKey.from_id(code_ast.scope_id))!
			c.inject_method_receivers(mut code_ast, code_ast.body)
			c.fill_union_or_struct_init_defaults(mut code_ast)
		}
		mut calls_baked := false
		// NOTE: pool grows during "baking" so new exprs (from baked bodies) are scanned too so templates calling templates *should*
		// resolve in the same pass...
		for i := 1; i < code_ast.exprs.len; i++ {
			expr := code_ast.exprs[i]
			if expr is ast.MemberExpr && c.facts.code.has_chan {
				// `ch.len` / `ch.closed` / `ch.cap` need the (baked) `chan T` type of `ch`
				if c.rewrite_chan_member_at(mut code_ast, ast.ExprId(u32(i)), expr) {
					calls_baked = true
				}
				continue
			}
			if expr is ast.CallExpr {
				id := ast.ExprId(u32(i))
				baked := c.bake_call_site(mut code_ast, id, expr, mut pending) or {
					code_ast.errors << w.make_error(.cat, err.msg(), pos: expr.pos)
					return false
				}
				if code_ast.has_errors() {
					return false
				}
				calls_baked = calls_baked || baked
				// NOTE: *after* `bake_call_site` so `spawn poly_fn(x)` get a *baked* return type. FFS this mess...
				cur := code_ast.expr(id)
				if cur is ast.CallExpr {
					spawn_typed := c.resolve_spawn_type_at(mut code_ast, id, cur) or {
						code_ast.errors << w.make_error(.cat, err.msg(), pos: cur.pos)
						return false
					}
					calls_baked = calls_baked || spawn_typed
				}
			}
		}
		if calls_baked {
			changed = true
			c.resolve_types_in(mut code_ast, code_ast.body, ScopeKey.from_id(code_ast.scope_id))!
			c.inject_method_receivers(mut code_ast, code_ast.body)
			c.fill_union_or_struct_init_defaults(mut code_ast)
		}
		// module instances is baked into their own module AST
		mut mod_aliases := []string{}
		// NOTE: comptime (`$run`) bakes leave call sites *inside* module bodies for the *runtime* bake...
		if code_ast.type == .program && (!c.bake_comptime || c.bake_module_pending) {
			mod_aliases = c.facts.modules.keys()
		}
		for alias in mod_aliases {
			mut mod_ast := c.facts.modules[alias] or { continue }
			res := c.bake_module_call_sites(mut mod_ast, alias, mut pending)!
			changed = changed || res.baked
			if mod_ast.errors.len > 0 {
				// module errors are program errors
				code_ast.errors << mod_ast.errors
				mod_ast.errors = []
				c.facts.modules[alias] = mod_ast
				return false
			}
			c.facts.modules[alias] = mod_ast
			if res.err != '' {
				code_ast.errors << w.make_error(.cat, res.err, pos: res.pos)
				return false
			}
		}
		if !changed {
			if code_ast.type == .program {
				c.bake_module_pending = false
			}
			if c.bake_deferrals > 0 && !c.bake_comptime {
				code_ast.errors << w.make_error(.cat, c.bake_deferred_error,
					pos: c.bake_deferred_pos
				)
				return false
			}
			break
		}
		baked_any = true
	}
	for pm in pending {
		mut e := BakeError{}
		if pm.ast_alias == '' {
			e = c.bake_eval_modify(mut code_ast, pm)
		} else {
			// NOTE: Evaluate `$modify` on the *finalized* AST, not inside the module
			mut mod_ast := c.facts.modules[pm.ast_alias] or { continue }
			prog_modify := code_ast.copy_stmt_from(&mod_ast, pm.modify_body)
			c.facts.stats.add(stats(&code_ast, ast.Node(prog_modify)))
			saved_stats := c.module_stats_push(pm.ast_alias)
			c.comptime_delete_stmt(mut mod_ast, pm.modify_body)
			c.module_stats_pop(pm.ast_alias, saved_stats)
			c.facts.modules[pm.ast_alias] = mod_ast
			e = c.bake_eval_modify(mut code_ast, PendingModify{
				...pm
				ast_alias:   ''
				modify_body: prog_modify
			})
		}
		if e.kind == .none && pm.err.kind != .none {
			// `$modify` accepted type input. Error must be from the deferred body
			e = pm.err
		}
		if e.kind != .none {
			code_ast.errors << w.make_error(.cat, e.text(), pos: e.pos)
			return false
		}
	}
	return baked_any
}

// bake_defer defers call site whose argument type is not resolved yet
fn (mut c Cat) bake_defer(pos w.Pos, msg string) {
	if c.bake_deferrals == 0 {
		c.bake_deferred_error = msg
		c.bake_deferred_pos = pos
	}
	c.bake_deferrals++
}

// bake_register_binding_types registers the *types* of struct/union/enum from a module.
fn (mut c Cat) bake_register_binding_types(bindings map[string]types.Type, call_key ScopeKey, tmpl_scope_id string) ! {
	for _, bound in bindings {
		c.bake_register_binding_type(bound, call_key, tmpl_scope_id)!
	}
}

fn (mut c Cat) bake_register_binding_type(bound types.Type, call_key ScopeKey, tmpl_scope_id string) ! {
	base := c.facts.resolve_type(bound.with_refs(0), call_key, ptr: false, alias: true)
	$if trace_bake ? {
		eprintln('bake_register_binding_type: ${base.debug()} into ${tmpl_scope_id} (from ${call_key.id()})')
	}
	match base {
		types.Array, types.FixedArray {
			c.bake_register_binding_type(base.value_type, call_key, tmpl_scope_id)!
			return
		}
		types.Map {
			c.bake_register_binding_type(base.key_type, call_key, tmpl_scope_id)!
			c.bake_register_binding_type(base.value_type, call_key, tmpl_scope_id)!
			return
		}
		types.Struct, types.Union, types.Enum {}
		else {
			return
		}
	}
	ident := base.ident(ptr: false)
	mut scope := c.facts.scope(ScopeKey.from_id(tmpl_scope_id))
	if scope.find(ident) != none {
		return
	}
	scope.insert(ident, base)!
}

struct ModuleBakeResult {
	baked bool
	err   string
	pos   w.Pos
}

// bake_module_call_sites bakes the polymorphic call sites of an imported module.
fn (mut c Cat) bake_module_call_sites(mut mod_ast ast.AST, alias string, mut pending []PendingModify) !ModuleBakeResult {
	// NOTE: swap stats
	saved_stats := c.module_stats_push(alias)
	saved_baking := c.baking_ast
	c.baking_ast = unsafe { &mod_ast }
	defer {
		c.module_stats_pop(alias, saved_stats)
		c.baking_ast = saved_baking
	}
	mut mod_err := ''
	mut mod_pos := w.Pos{}
	mut mod_baked := false
	if c.bake_poly_types(mut mod_ast)! {
		mod_baked = true
		c.inject_method_receivers(mut mod_ast, mod_ast.body)
		c.fill_union_or_struct_init_defaults(mut mod_ast)
	}
	for i := 1; i < mod_ast.exprs.len; i++ {
		expr := mod_ast.exprs[i]
		if expr is ast.MemberExpr && c.facts.code.has_chan {
			if c.rewrite_chan_member_at(mut mod_ast, ast.ExprId(u32(i)), expr) {
				mod_baked = true
			}
			continue
		}
		if expr is ast.CallExpr {
			if expr.scope_id == '' {
				panic('(${@FILE_LINE}) call expression in module "${alias}" has no scope_id (line ${expr.pos.line})')
			}
			id := ast.ExprId(u32(i))
			// NOTE: `bake_call_site` use originating AST... *sigh*
			baked := c.bake_call_site(mut mod_ast, id, expr, mut pending) or {
				mod_err = err.msg()
				mod_pos = expr.pos
				break
			}
			if mod_ast.has_errors() {
				break
			}
			mod_baked = mod_baked || baked
			cur := mod_ast.expr(id)
			if cur is ast.CallExpr {
				spawn_typed := c.resolve_spawn_type_at(mut mod_ast, id, cur) or {
					mod_err = err.msg()
					mod_pos = cur.pos
					break
				}
				mod_baked = mod_baked || spawn_typed
			}
		}
	}
	if mod_baked && mod_err == '' && !mod_ast.has_errors() {
		c.resolve_types_in(mut mod_ast, mod_ast.body, ScopeKey.from_id(mod_ast.scope_id))!
	}
	return ModuleBakeResult{
		baked: mod_baked
		err:   mod_err
		pos:   mod_pos
	}
}

fn (mut c Cat) bake_call_site(mut code_ast ast.AST, call_id ast.ExprId, call ast.CallExpr, mut pending []PendingModify) !bool {
	fqi := c.bake_find_template(code_ast, call) or { return false }
	tmpl := c.decls.poly_templates[fqi] or { return false }
	decl := tmpl.src.stmt(tmpl.decl_id) as ast.DeclStmt
	fn_expr := tmpl.src.expr(decl.value) as ast.FnExpr

	call_key := ScopeKey.from_id(call.scope_id)
	param_order := bake_poly_param_order(fn_expr)
	mut bindings := map[string]types.Type{}

	if call.poly_args.len > 0 {
		if call.poly_args.len > param_order.len {
			return error('too many type arguments for polymorphic function "${tmpl.ident}": got ${call.poly_args.len}, it has ${param_order.len} type parameter(s)')
		}
		for j, ta in call.poly_args {
			// Bake polymorphic type argument instances (`mem.new.<Box.<int>>()`) first
			resolved := c.bake_type_instance(mut code_ast, ta, call.pos, call_key)!
			bindings[param_order[j]] = c.bake_concrete(resolved, call_key)
		}
	}

	// Infer (remaining?) parameters from the call's argument types
	mut params := fn_expr.params.clone()
	mut args := call.args.clone()
	if tmpl.is_method {
		callee := code_ast.expr(call.callee)
		if callee is ast.MemberExpr && !call.is_receiver_injected {
			args.insert(0, callee.left)
		}
	}

	mut order := []int{cap: params.len}
	mut literal_order := []int{}
	for j, param in params {
		if j >= args.len {
			break
		}
		if param.type is types.PolyParam {
			if code_ast.expr(args[j]) is ast.EnumValueExpr {
				literal_order << j
				continue
			}
			if t := c.infer_type_from_expr(code_ast, call_key, code_ast.expr(args[j])) {
				if prim := c.resolve_type(t, call_key).primitive() {
					if prim in [.untyped_int, .untyped_float, .untyped_rune]! {
						literal_order << j
						continue
					}
				}
			}
		}
		order << j
	}
	order << literal_order
	for j in order {
		param := params[j]
		if !param.type.has_poly_param() {
			continue
		}
		if j in literal_order && param.type is types.PolyParam {
			if bound := bindings[param.type.ident] {
				if code_ast.expr(args[j]) is ast.EnumValueExpr {
					continue
				}
				if prim := bound.primitive() {
					if w.is_number_kind(prim) {
						continue
					}
				}
			}
		}
		arg_type := c.infer_type_from_expr(code_ast, call_key, code_ast.expr(args[j])) or {
			c.bake_defer(call.pos, 'cannot infer type of argument ${j + 1} in call to polymorphic function "${tmpl.ident}": ${err.msg()}')
			return false
		}
		concrete := c.bake_concrete(arg_type, call_key)
		if concrete is types.Deferred {
			c.bake_defer(call.pos, 'cannot infer type of argument ${j + 1} in call to polymorphic function "${tmpl.ident}": `${concrete.ident()}` does not resolve to a type')
			return false
		}
		if !c.bake_unify(param.type, concrete, call_key, mut bindings) {
			if param.type is types.PolyParam {
				if bound := bindings[param.type.ident] {
					if bp := bound.primitive() {
						if ap := concrete.primitive() {
							if w.is_number_kind(bp) && w.is_number_kind(ap) && concrete.refs() == 0 {
								continue
							}
						}
					}
					arg_ident := concrete.fqi() or { concrete.debug() }
					bound_ident := bound.fqi() or { bound.debug() }
					return error('cannot bind type parameter `\$${param.type.ident}` of "${tmpl.ident}": argument ${
						j + 1} is `${arg_ident}` but another argument is already using `\$${param.type.ident}` as `${bound_ident}`')
				}
			}
			return error('cannot bind type parameter of "${tmpl.ident}": argument ${j + 1} type `${concrete.debug()}` does not match parameter type `${param.type.ident()}`')
		}
	}
	for name in param_order {
		if name !in bindings {
			return error('type parameter `\$${name}` of polymorphic function "${tmpl.ident}" could not be inferred, pass it explicitly via `${tmpl.ident}.<...>(...)`')
		}
	}

	// NOTE: `$modify` may statically reassign type parameters before the body is baked
	mut error_msg := ''
	if fn_expr.modify_body != ast.c_nothing {
		c.bake_apply_modify_reassignments(tmpl.src, fn_expr.modify_body, mut bindings,
			call_key)
	}

	if tmpl.is_method {
		mut recv_bound := bake_subst_type(params[0].type, bindings)
		recv_bound = c.bake_type_instance(mut code_ast, recv_bound, call.pos, call_key)!
		recv_bound = c.bake_concrete(recv_bound, call_key)
		tmpl_key := ScopeKey.from_id(tmpl.scope_id)
		resolved_recv := c.facts.resolve_type(recv_bound.with_refs(0), tmpl_key,
			ptr:   false
			alias: true
		)
		// Array receiver (`fn (xs []Box.<$T>) f()`) is a method on the *element* type
		element_recv := if resolved_recv is types.Array {
			resolved_recv.value_type
		} else if resolved_recv is types.FixedArray {
			resolved_recv.value_type
		} else {
			resolved_recv
		}
		base := c.facts.resolve_type(element_recv.with_refs(0), tmpl_key, ptr: false, alias: true)
		if base !is types.Struct && base !is types.Union {
			return error('cannot bake method "${tmpl.ident}" on receiver type `${recv_bound.ident()}`: methods require a struct or union receiver')
		}
	}

	mut tinfos := map[string]TInfo{}
	for name, bound in bindings {
		resolved := c.facts.resolve_type(bound, call_key, ptr: false, alias: true, nested: true)
		ti := c.typeinfo_from_type(code_ast, resolved, [], true) or { continue }
		tinfos[name] = ti
	}

	mut key_parts := []string{cap: param_order.len}
	for name in param_order {
		key_parts << c.bake_type_key(bindings[name] or { types.c_type_void }, call_key)
	}
	bind_key := '|${key_parts.join('|')}'
	mut mangled := tmpl.baked[bind_key] or { '' }
	if mangled == '' {
		if tmpl.baked.len >= c_max_bake_instances {
			return error('polymorphic function "${fqi}" exceeded ${c_max_bake_instances} instantiations, it is likely instantiating itself. For example via `fn x(a \$T) { x([a]) }`')
		}
		mangled = bake_mangle(tmpl.ident, param_order, bindings, [])
		for _, taken in tmpl.baked {
			if taken == mangled {
				// a type with the same name from another module is not the same type
				mangled = bake_mangle(tmpl.ident, param_order, bindings, key_parts)
				break
			}
		}
		mut mut_tmpl := c.decls.poly_templates[fqi] or { return false }
		mut_tmpl.baked[bind_key] = mangled
		c.mi_set_poly_template(fqi, mut_tmpl)
		mut modify_id := ast.StmtId(ast.c_nothing)
		mut body_error := BakeError{}
		mut ast_alias := ''
		if tmpl.origin_id == code_ast.scope_id {
			modify_id, body_error = c.bake_instantiate(mut code_ast, mut_tmpl, mangled,
				bindings, tinfos, call.pos)!
			if code_ast.has_errors() {
				return false
			}
			if modify_id != ast.c_nothing {
				c.bake_resolve_comptime_stmt(mut code_ast, modify_id, tinfos)
				if code_ast.has_errors() {
					return false
				}
			}
		} else {
			if c.comptime_stack.len > 0 {
				// TODO: module finalize runs on the module's *private* facts.
				// instances baked into another module's AST here is lost on merge.
				// See also `bake_module_call_sites`.
				mut mut_tmpl2 := c.decls.poly_templates[fqi] or { return false }
				mut_tmpl2.baked.delete(bind_key)
				c.mi_set_poly_template(fqi, mut_tmpl2)
				c.bake_module_pending = true
				return false
			}
			c.bake_register_binding_types(bindings, call_key, tmpl.scope_id)!
			ast_alias = c.facts.module_alias_for(tmpl.origin_id) or {
				return error('cannot find the module AST owning polymorphic function "${fqi}"')
			}
			ast_alias0 := ast_alias
			mut mod_ast := c.facts.modules[ast_alias] or {
				return error('cannot find module "${ast_alias}" for polymorphic function "${fqi}"')
			}
			saved_stats := c.module_stats_push(ast_alias)
			mut inst_err := ''
			modify_id, body_error = c.bake_instantiate(mut mod_ast, mut_tmpl, mangled,
				bindings, tinfos, call.pos) or {
				inst_err = err.msg()
				ast.StmtId(ast.c_nothing), BakeError{}
			}
			c.module_stats_pop(ast_alias, saved_stats)
			if mod_ast.errors.len > 0 {
				// module errors are program errors
				code_ast.errors << mod_ast.errors
				mod_ast.errors = []
			}
			if inst_err == '' && modify_id != ast.c_nothing && !code_ast.has_errors()
				&& !isnil(c.baking_ast) {
				// NOTE: `code_ast` is a module, `bake_poly_calls` moves the `$modify` to the finalized AST
				saved_mod_stats := c.module_stats_push(ast_alias)
				c.bake_resolve_comptime_stmt(mut mod_ast, modify_id, tinfos)
				c.module_stats_pop(ast_alias, saved_mod_stats)
			} else if inst_err == '' && modify_id != ast.c_nothing && !code_ast.has_errors() {
				// NOTE: Evaluate `$modify` on the *finalized* AST, not inside the module
				prog_modify := code_ast.copy_stmt_from(&mod_ast, modify_id)
				c.facts.stats.add(stats(&code_ast, ast.Node(prog_modify)))
				c.bake_resolve_comptime_stmt(mut code_ast, prog_modify, tinfos)
				saved_mod_stats := c.module_stats_push(ast_alias)
				c.comptime_delete_stmt(mut mod_ast, modify_id)
				c.module_stats_pop(ast_alias, saved_mod_stats)
				modify_id = prog_modify
				ast_alias = ''
			}
			c.facts.modules[ast_alias0] = mod_ast
			if inst_err != '' {
				return error(inst_err)
			}
			if code_ast.has_errors() {
				return false
			}
		}
		if modify_id != ast.c_nothing {
			if ast_alias == '' && !isnil(c.baking_ast) {
				ast_alias = c.facts.module_alias_for(code_ast.scope_id) or {
					return error('cannot find the module AST of the call to polymorphic function "${fqi}"')
				}
			}
			pending << PendingModify{
				ast_alias:   ast_alias
				modify_body: modify_id
				error_msg:   error_msg
				err:         body_error
			}
		}
	}

	mut new_call := code_ast.expr(call_id) as ast.CallExpr
	new_call.poly_args = []
	callee := code_ast.expr(new_call.callee)
	if callee is ast.IdentExpr {
		mut ie := callee
		ie.value = mangled
		code_ast.set_expr(new_call.callee, ie)
	} else if callee is ast.MemberExpr {
		mut me := callee
		me.ident = mangled
		code_ast.set_expr(new_call.callee, me)
	}
	code_ast.set_expr(call_id, new_call)
	return true
}

// bake_find_template returns the template fqi for `call`s callee, or `none`.
fn (c &Cat) bake_find_template(code_ast &ast.AST, call ast.CallExpr) ?string {
	callee := code_ast.expr(call.callee)
	if callee is ast.IdentExpr {
		if callee.value !in c.decls.poly_template_idents {
			return none
		}
		sid := if callee.scope_id != '' { callee.scope_id } else { call.scope_id }
		mut key := ScopeKey.from_id(sid)
		for {
			probe := '${key.id()}.${callee.value}'
			if probe in c.decls.poly_templates {
				return probe
			}
			if key.components() == 0 {
				break
			}
			key.pop()
		}
	} else if callee is ast.MemberExpr {
		if callee.ident !in c.decls.poly_template_idents {
			return none
		}
		left := code_ast.expr(callee.left)
		if left is ast.IdentExpr {
			if module_ast := c.facts.module_ast_of(left.value, ScopeKey.from_id(left.scope_id)) {
				probe := '${module_ast.scope_id}.${callee.ident}'
				if probe in c.decls.poly_templates {
					return probe
				}
			}
		}
		if !c.decls.has_method_poly_templates {
			return none
		}
		// method template `<expr>.<ident>()`
		recv_ident := c.bake_call_receiver_ident(c.bake_call_receiver_type(code_ast, call,
			callee))
		if recv_scope := c.bake_receiver_scope(code_ast, call, callee) {
			if probe := c.bake_probe_method_template(code_ast, call, callee, recv_scope,
				recv_ident)
			{
				return probe
			}
		}
		mut key := ScopeKey.from_id(call.scope_id)
		for {
			if probe := c.bake_probe_method_template(code_ast, call, callee, key.id(),
				recv_ident)
			{
				return probe
			}
			if key.components() == 0 {
				break
			}
			key.pop()
		}
		if !c.bake_receiver_takes_module_template(code_ast, call, callee) {
			return none
		}
		for _, module_ast in c.facts.modules {
			probe := '${module_ast.scope_id}.\$.${callee.ident}'
			if tmpl := c.decls.poly_templates[probe] {
				if tmpl.is_method && tmpl.is_pub
					&& c.bake_receiver_matches(code_ast, call, callee, probe) {
					return probe
				}
			}
		}
	}
	return none
}

// bake_receiver_takes_module_template returns `true` if `callee`s receiver is a struct or union with no `callee.ident` method.
fn (c &Cat) bake_receiver_takes_module_template(code_ast &ast.AST, call ast.CallExpr, callee ast.MemberExpr) bool {
	call_key := ScopeKey.from_id(call.scope_id)
	recv_t := c.bake_call_receiver_type(code_ast, call, callee)
	base := c.facts.resolve_type(recv_t.with_refs(0), call_key, ptr: false, alias: true)
	if base !is types.Struct && base !is types.Union {
		return false
	}
	type_scope_id := c.facts.scope_id_of(base, call_key) or { return false }
	if type_scope := c.facts.scopes[type_scope_id] {
		if _ := type_scope.find(callee.ident) {
			return false
		}
	}
	return true
}

fn (c &Cat) bake_probe_method_template(code_ast &ast.AST, call ast.CallExpr, callee ast.MemberExpr, scope_id string, recv_ident string) ?string {
	for probe in ['${scope_id}.${recv_ident}.${callee.ident}', '${scope_id}.\$.${callee.ident}'] {
		if tmpl := c.decls.poly_templates[probe] {
			if tmpl.is_method && c.bake_receiver_matches(code_ast, call, callee, probe) {
				return probe
			}
		}
	}
	return none
}

fn (c &Cat) bake_call_receiver_type(code_ast &ast.AST, call ast.CallExpr, callee ast.MemberExpr) types.Type {
	recv_id := if call.is_receiver_injected && call.args.len > 0 {
		call.args[0]
	} else {
		callee.left
	}
	call_key := ScopeKey.from_id(call.scope_id)
	raw := c.infer_type_from_expr(code_ast, call_key, code_ast.expr(recv_id)) or {
		return types.c_type_unknown
	}
	return c.bake_concrete(raw, call_key)
}

fn (c &Cat) bake_receiver_matches(code_ast &ast.AST, call ast.CallExpr, callee ast.MemberExpr, fqi string) bool {
	tmpl := c.decls.poly_templates[fqi] or { return false }
	decl := tmpl.src.stmt(tmpl.decl_id)
	if decl !is ast.DeclStmt {
		return false
	}
	value := tmpl.src.expr((decl as ast.DeclStmt).value)
	if value !is ast.FnExpr {
		return false
	}
	fn_expr := value as ast.FnExpr
	if fn_expr.params.len == 0 {
		return false
	}
	recv_param := fn_expr.params[0].type
	if !recv_param.has_poly_param() {
		return true
	}
	recv_id := if call.is_receiver_injected && call.args.len > 0 {
		call.args[0]
	} else {
		callee.left
	}
	call_key := ScopeKey.from_id(call.scope_id)
	recv_type := c.infer_type_from_expr(code_ast, call_key, code_ast.expr(recv_id)) or {
		return true
	}
	mut bindings := map[string]types.Type{}
	return c.bake_unify(recv_param, c.bake_concrete(recv_type, call_key), call_key, mut
		bindings)
}

fn unwrap_array_element(t types.Type) types.Type {
	if t is types.Array {
		return unwrap_array_element(t.value_type.with_refs(0))
	}
	if t is types.FixedArray {
		return unwrap_array_element(t.value_type.with_refs(0))
	}
	return t
}

// bake_receiver_scope returns the scope id where the type of `callee`s receiver is declared, otherwise `none`.
fn (c &Cat) bake_receiver_scope(code_ast &ast.AST, call ast.CallExpr, callee ast.MemberExpr) ?string {
	left := code_ast.expr(callee.left)
	call_key := ScopeKey.from_id(call.scope_id)
	recv_t := c.infer_type_from_expr(code_ast, call_key, left) or { return none }
	// Array receiver (`fn (xs []Box.<$T>) f()`) is declared where its *element* type is...
	recv_base := unwrap_array_element(recv_t.with_refs(0))
	match recv_base {
		types.TRef, types.Deferred {
			return recv_base.scope_id
		}
		types.Struct, types.Union {
			if inst := c.decls.poly_instances[recv_base.ident] {
				return inst.scope_id
			}
			type_scope_id := c.facts.scope_id_of(recv_base, call_key)?
			return type_scope_id.all_before_last('.')
		}
		else {
			return none
		}
	}
}

// bake_poly_param_order returns the order of (distinct) `$T` names of `fn_expr` template signature.
fn bake_poly_param_order(fn_expr ast.FnExpr) []string {
	mut order := []string{}
	for pp in fn_expr.poly_params {
		order << pp.ident
	}
	for param in fn_expr.params {
		bake_collect_poly_params(param.type, mut order)
	}
	if rt := fn_expr.return_type.get() {
		bake_collect_poly_params(rt, mut order)
	}
	return order
}

fn bake_collect_poly_params(t types.Type, mut order []string) {
	match t {
		types.PolyParam {
			if t.ident !in order {
				order << t.ident
			}
		}
		types.Deferred {
			// `$T` nested in a polymorphic type reference (`Box.<$T>` receiver/parameter)
			for ta in t.poly_args {
				bake_collect_poly_params(ta, mut order)
			}
		}
		types.Array, types.FixedArray, types.OptionType, types.ResultType {
			bake_collect_poly_params(t.value_type, mut order)
		}
		types.Map {
			bake_collect_poly_params(t.key_type, mut order)
			bake_collect_poly_params(t.value_type, mut order)
		}
		types.FnType {
			for p in t.params {
				bake_collect_poly_params(p.type, mut order)
			}
			if rt := t.return_type.get() {
				bake_collect_poly_params(rt, mut order)
			}
		}
		else {}
	}
}

// bake_concrete resolves `t` to its typed form as "seen" from `key`
fn (c &Cat) bake_concrete(t types.Type, key ScopeKey) types.Type {
	return c.resolve_type(t, key).default_type()
}

// bake_unify binds all `$T` parameters in `param` to the concrete `arg` type.
fn (c &Cat) bake_unify(param types.Type, arg types.Type, key ScopeKey, mut bindings map[string]types.Type) bool {
	if !param.has_poly_param() {
		return true
	}
	if param is types.PolyParam {
		if arg.refs() < param.refs {
			return false
		}
		bound := arg.with_refs(arg.refs() - param.refs).default_type()
		if existing := bindings[param.ident] {
			if existing.ident() != bound.ident() {
				return false
			}
			// a type with the same name from another module is not the same type
			if e_id := c.facts.resolve_type(existing, key, ptr: false, alias: true).fqi() {
				if b_id := c.facts.resolve_type(bound, key, ptr: false, alias: true).fqi() {
					return e_id == b_id
				}
			}
			if e_sig := type_field_signature(existing) {
				if b_sig := type_field_signature(bound) {
					return e_sig == b_sig
				}
			}
			return true
		}
		bindings[param.ident] = bound
		return true
	}

	if param is types.Deferred && param.poly_args.len > 0 {
		arg_base := arg.with_refs(0)
		inst := c.decls.poly_instances[arg_base.ident()] or { return false }
		if inst.template_ident != param.ident {
			return false
		}
		if inst.args.len != param.poly_args.len {
			return false
		}
		for j, pa in param.poly_args {
			if !c.bake_unify(pa, inst.args[j], key, mut bindings) {
				return false
			}
		}
		return true
	}
	match param {
		types.Array {
			if arg is types.Array {
				return c.bake_unify(param.value_type, arg.value_type, key, mut bindings)
			}
		}
		types.FixedArray {
			if arg is types.FixedArray {
				return c.bake_unify(param.value_type, arg.value_type, key, mut bindings)
			}
		}
		types.Map {
			if arg is types.Map {
				return c.bake_unify(param.key_type, arg.key_type, key, mut bindings)
					&& c.bake_unify(param.value_type, arg.value_type, key, mut bindings)
			}
		}
		types.OptionType {
			if arg is types.OptionType {
				return c.bake_unify(param.value_type, arg.value_type, key, mut bindings)
			}
		}
		types.ResultType {
			if arg is types.ResultType {
				return c.bake_unify(param.value_type, arg.value_type, key, mut bindings)
			}
		}
		types.FnType {
			if arg is types.FnType {
				if param.params.len != arg.params.len {
					return false
				}
				for j, pp in param.params {
					if !c.bake_unify(pp.type, arg.params[j].type, key, mut bindings) {
						return false
					}
				}
				if prt := param.return_type.get() {
					if art := arg.return_type.get() {
						return c.bake_unify(prt, art, key, mut bindings)
					}
					return false
				}
				return true
			}
		}
		else {}
	}
	return false
}

// bake_mangle ensures a C identifier safe instance name, e.g. `max_int`, `new_ref_Point`.
fn bake_mangle(ident string, order []string, bindings map[string]types.Type, scoped []string) string {
	mut out := ident
	for i, name in order {
		type_ident := if i < scoped.len {
			scoped[i]
		} else {
			bound := bindings[name] or { types.c_type_void }
			bound.ident()
		}
		out += '_${bake_sanitize_type_ident(type_ident)}'
	}
	return out
}

// bake_type_key returns the instance key part for `bound`, the fqi of the declared type when known.
fn (c &Cat) bake_type_key(bound types.Type, key ScopeKey) string {
	resolved := c.facts.resolve_type(bound, key, ptr: false, alias: true, nested: true)
	if fqi := resolved.fqi() {
		mut refs := ''
		for _ in 0 .. bound.refs() {
			refs += '&'
		}
		return '${refs}${fqi}'
	}
	return bound.ident()
}

fn bake_sanitize_type_ident(ident string) string {
	mut out := ident.replace('&', 'ref_')
	out = out.replace('[]', 'arr_')
	out = out.replace('#[', 'map_')
	out = out.replace('[', '_').replace(']', '_')
	out = out.replace('.', '_').replace(' ', '_').replace('$', '')
	return out
}

// bake_instantiate replaces template `tmpl` into `code_ast`.
// It also substitutes the types, registers the new fn and inserts the DeclStmt into the body.
// bake_instantiate returns the "detached" `$modify` block id (or c_nothing) and any `BakeError`
fn (mut c Cat) bake_instantiate(mut code_ast ast.AST, tmpl PolyTemplate, mangled string, bindings map[string]types.Type, tinfos map[string]TInfo, pos w.Pos) !(ast.StmtId, BakeError) {
	first_expr := code_ast.exprs.len
	new_id := code_ast.copy_stmt_from(&tmpl.src, tmpl.decl_id)
	// Account for the sugar/comptime nodes the copy brought along
	inst_stats := stats(&code_ast, ast.Node(new_id))
	c.facts.stats.add(inst_stats)
	c.comptime_const_expr_range(mut code_ast, first_expr)
	if inst_stats.desugar.heap_init_expr > 0 {
		// `&T{...}` in the instance desugars to `__heap_alloc` which needs `context.@allocator`...
		c.facts.code.has_context = true
	}

	mut decl := code_ast.stmt(new_id) as ast.DeclStmt
	mut fn_expr := code_ast.expr(decl.value) as ast.FnExpr
	old_fn_scope := fn_expr.scope_id()

	modify_id := fn_expr.modify_body
	fn_expr.modify_body = ast.c_nothing
	fn_expr.poly_params = []
	fn_expr.ident = mangled
	// NOTE: clone before substituting... (copied FnExpr shares params array with the template)
	mut new_params := fn_expr.params.clone()
	for i, param in new_params {
		substituted := bake_subst_type(param.type, bindings)
		new_params[i].type = c.bake_type_instance(mut code_ast, substituted, pos, ScopeKey.from_id(tmpl.scope_id))!
	}
	fn_expr.params = new_params
	if rt := fn_expr.return_type.get() {
		substituted := bake_subst_type(rt, bindings)
		fn_expr.return_type = types.opt_type(c.bake_type_instance(mut code_ast, substituted,
			pos, ScopeKey.from_id(tmpl.scope_id))!)
	}
	decl.ident = mangled
	code_ast.set_expr(decl.value, fn_expr)
	code_ast.set_stmt(new_id, decl)
	new_fn_scope := fn_expr.scope_id()

	// Resolve `$sizeof`/`$typeof` over the used types (the binding may name a type that is not declared in this AST),
	// then substitute bare `T` references and replace scope ids...
	// NOTE: the `$modify` block must resolve *before* the substitution renames `T` - the rename
	// drops the `&` of a reference binding, so a later resolve would report the pointee type.
	if modify_id != ast.c_nothing {
		c.bake_resolve_comptime_stmt(mut code_ast, modify_id, tinfos)
		if code_ast.has_errors() {
			return ast.StmtId(ast.c_nothing), BakeError{}
		}
	}
	mut body_error := BakeError{
		fqi:     '${tmpl.scope_id}.${tmpl.ident}'
		mangled: mangled
		pos:     pos
	}
	errors_before := code_ast.errors.len
	c.bake_resolve_comptime_stmt(mut code_ast, fn_expr.body, tinfos)
	if code_ast.errors.len > errors_before {
		if modify_id == ast.c_nothing {
			return ast.StmtId(ast.c_nothing), BakeError{}
		}
		// prioritize `$modify` errors over AST errors (e.g. `$for` over a non-struct).
		body_error = BakeError{
			...body_error
			kind: .body
			msg:  code_ast.errors[errors_before].text
		}
		code_ast.errors.trim(errors_before)
	}
	if modify_id != ast.c_nothing {
		c.bake_subst_stmt(mut code_ast, modify_id, bindings, old_fn_scope, new_fn_scope)
	}
	if body_error.kind != .none {
		return modify_id, body_error
	}
	c.bake_subst_stmt(mut code_ast, fn_expr.body, bindings, old_fn_scope, new_fn_scope)

	// Insert the instance where the template was declared
	insert_at := if tmpl.origin_id == code_ast.scope_id && tmpl.body_index < code_ast.body.len {
		tmpl.body_index
	} else {
		0
	}
	code_ast.body.insert(insert_at, new_id)
	if tmpl.is_pub {
		c.mi_set_pub_decl('${tmpl.scope_id}.${mangled}', true)
	}

	c.resolve_types_in(mut code_ast, [new_id], ScopeKey.from_id(tmpl.scope_id))!
	c.inject_method_receivers(mut code_ast, [new_id])

	if c.cmp_rewrite_allowed(code_ast) {
		inst_fn := code_ast.expr(decl.value) as ast.FnExpr
		c.rewrite_cmp_fn(mut code_ast, inst_fn)
		if c.rewrite.cmp_rewritten && w.c_cmp_module !in c.facts.modules {
			c.inject_import(mut code_ast, w.c_cmp_module)
		}
	} else if !c.rewrite.is_comptime_compile {
		inst_fn := code_ast.expr(decl.value) as ast.FnExpr
		c.rewrite.cmp_user_ops_only = true
		c.rewrite_cmp_fn(mut code_ast, inst_fn)
		c.rewrite.cmp_user_ops_only = false
	}
	return modify_id, body_error
}

// bake_subst_type replaces `$T` (`PolyParam`) and bare `T` (`Deferred`) references with the used types.
fn bake_subst_type(t types.Type, bindings map[string]types.Type) types.Type {
	return match t {
		types.PolyParam {
			if bound := bindings[t.ident] {
				bound.with_refs(bound.refs() + t.refs)
			} else {
				types.Type(t)
			}
		}
		types.Deferred {
			if bound := bindings[t.ident] {
				bound.with_refs(bound.refs() + t.refs)
			} else if t.poly_args.len > 0 {
				mut args := []types.Type{cap: t.poly_args.len}
				for ta in t.poly_args {
					args << bake_subst_type(ta, bindings)
				}
				types.Type(types.Deferred{
					...t
					poly_args: args
				})
			} else {
				types.Type(t)
			}
		}
		types.Array {
			types.Type(types.Array{
				value_type: bake_subst_type(t.value_type, bindings)
				refs:       t.refs
			})
		}
		types.FixedArray {
			types.Type(types.FixedArray{
				...t
				value_type: bake_subst_type(t.value_type, bindings)
			})
		}
		types.Map {
			types.Type(types.Map{
				key_type:   bake_subst_type(t.key_type, bindings)
				value_type: bake_subst_type(t.value_type, bindings)
				refs:       t.refs
			})
		}
		types.OptionType {
			types.Type(types.OptionType{
				value_type: bake_subst_type(t.value_type, bindings)
				refs:       t.refs
			})
		}
		types.ResultType {
			types.Type(types.ResultType{
				value_type: bake_subst_type(t.value_type, bindings)
				refs:       t.refs
			})
		}
		types.FnType {
			mut params := []types.Parameter{cap: t.params.len}
			for p in t.params {
				params << types.Parameter{
					...p
					type: bake_subst_type(p.type, bindings)
				}
			}
			rt := if rti := t.return_type.get() {
				?types.Type(bake_subst_type(rti, bindings))
			} else {
				?types.Type(none)
			}
			types.Type(types.FnType{
				params:      params
				return_type: types.opt_type(rt)
				foreign:     t.foreign
				refs:        t.refs
			})
		}
		else {
			t
		}
	}
}

fn bake_subst_scope_id(sid string, old_prefix string, new_prefix string) string {
	if sid == old_prefix {
		return new_prefix
	}
	if sid.starts_with('${old_prefix}.') {
		return new_prefix + sid[old_prefix.len..]
	}
	return sid
}

// bake_subst_stmt walks a baked subtree substituting used types in type positions etc.
fn (mut c Cat) bake_subst_stmt(mut code_ast ast.AST, stmt_id ast.StmtId, bindings map[string]types.Type, old_prefix string, new_prefix string) {
	if stmt_id == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	match stmt {
		ast.BlockStmt {
			mut s := stmt
			s.scope_id = bake_subst_scope_id(s.scope_id, old_prefix, new_prefix)
			code_ast.set_stmt(stmt_id, s)
			for child in stmt.body {
				c.bake_subst_stmt(mut code_ast, child, bindings, old_prefix, new_prefix)
			}
		}
		ast.DeclStmt {
			mut s := stmt
			s.scope_id = bake_subst_scope_id(s.scope_id, old_prefix, new_prefix)
			s.type_hint = bake_subst_type(s.type_hint, bindings)
			code_ast.set_stmt(stmt_id, s)
			c.bake_subst_expr(mut code_ast, stmt.value, bindings, old_prefix, new_prefix)
		}
		ast.ExprStmt, ast.PrintStmt {
			c.bake_subst_expr(mut code_ast, stmt.expr, bindings, old_prefix, new_prefix)
		}
		ast.AssertStmt {
			code_ast.set_stmt(stmt_id, ast.AssertStmt{
				...stmt
				scope_id: bake_subst_scope_id(stmt.scope_id, old_prefix, new_prefix)
			})
			c.bake_subst_expr(mut code_ast, stmt.expr, bindings, old_prefix, new_prefix)
			c.bake_subst_expr(mut code_ast, stmt.message, bindings, old_prefix, new_prefix)
		}
		ast.ReturnStmt {
			c.bake_subst_expr(mut code_ast, stmt.expr, bindings, old_prefix, new_prefix)
		}
		ast.ForStmt {
			c.bake_subst_stmt(mut code_ast, stmt.init, bindings, old_prefix, new_prefix)
			c.bake_subst_expr(mut code_ast, stmt.cond, bindings, old_prefix, new_prefix)
			c.bake_subst_expr(mut code_ast, stmt.incr, bindings, old_prefix, new_prefix)
			c.bake_subst_stmt(mut code_ast, stmt.body, bindings, old_prefix, new_prefix)
		}
		ast.BreakStmt {
			mut s := stmt
			s.scope_id = bake_subst_scope_id(s.scope_id, old_prefix, new_prefix)
			code_ast.set_stmt(stmt_id, s)
		}
		ast.ContinueStmt {
			mut s := stmt
			s.scope_id = bake_subst_scope_id(s.scope_id, old_prefix, new_prefix)
			code_ast.set_stmt(stmt_id, s)
		}
		ast.DeferStmt, ast.ContextPushStmt {
			c.bake_subst_stmt(mut code_ast, stmt.body, bindings, old_prefix, new_prefix)
		}
		ast.CompTimeStmt {
			mut s := stmt
			s.scope_id = bake_subst_scope_id(s.scope_id, old_prefix, new_prefix)
			code_ast.set_stmt(stmt_id, s)
			c.bake_subst_stmt(mut code_ast, stmt.stmt, bindings, old_prefix, new_prefix)
		}
		else {}
	}
}

fn (mut c Cat) bake_subst_expr(mut code_ast ast.AST, expr_id ast.ExprId, bindings map[string]types.Type, old_prefix string, new_prefix string) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.IdentExpr {
			mut e := expr
			e.scope_id = bake_subst_scope_id(e.scope_id, old_prefix, new_prefix)
			if bound := bindings[e.value] {
				// bare `T` used as a type identifier (e.g. `$sizeof(T)`)
				e.value = bound.ident(ptr: false)
			}
			code_ast.set_expr(expr_id, e)
		}
		ast.MemberExpr {
			mut e := expr
			e.scope_id = bake_subst_scope_id(e.scope_id, old_prefix, new_prefix)
			code_ast.set_expr(expr_id, e)
			c.bake_subst_expr(mut code_ast, expr.left, bindings, old_prefix, new_prefix)
		}
		ast.CallExpr {
			// `T(v)` cast to poly identifier `T` (not a call)
			callee0 := code_ast.expr(expr.callee)
			if callee0 is ast.IdentExpr && expr.args.len == 1 && expr.poly_args.len == 0
				&& expr.or_block == ast.c_nothing {
				if bound := bindings[(callee0 as ast.IdentExpr).value] {
					arg := expr.args[0]
					code_ast.set_expr(expr_id, ast.CastExpr{
						pos:  expr.pos
						type: bound
						expr: arg
					})
					code_ast.set_expr(expr.callee, ast.MarkExpr{ pos: expr.pos, kind: .deleted })
					c.bake_subst_expr(mut code_ast, arg, bindings, old_prefix, new_prefix)
					return
				}
			}
			mut e := expr
			e.scope_id = bake_subst_scope_id(e.scope_id, old_prefix, new_prefix)
			mut targs := e.poly_args.clone()
			for j, ta in targs {
				targs[j] = bake_subst_type(ta, bindings)
			}
			e.poly_args = targs
			code_ast.set_expr(expr_id, e)
			c.bake_subst_expr(mut code_ast, expr.callee, bindings, old_prefix, new_prefix)
			for arg in expr.args {
				c.bake_subst_expr(mut code_ast, arg, bindings, old_prefix, new_prefix)
			}
			c.bake_subst_stmt(mut code_ast, expr.or_block, bindings, old_prefix, new_prefix)
		}
		ast.CastExpr {
			mut e := expr
			e.type = bake_subst_type(e.type, bindings)
			code_ast.set_expr(expr_id, e)
			c.bake_subst_expr(mut code_ast, expr.expr, bindings, old_prefix, new_prefix)
		}
		ast.ArrayInitExpr {
			mut e := expr
			e.type = bake_subst_type(e.type, bindings)
			code_ast.set_expr(expr_id, e)
			for child in expr.exprs {
				c.bake_subst_expr(mut code_ast, child, bindings, old_prefix, new_prefix)
			}
			c.bake_subst_expr(mut code_ast, expr.init, bindings, old_prefix, new_prefix)
			c.bake_subst_expr(mut code_ast, expr.cap, bindings, old_prefix, new_prefix)
			c.bake_subst_expr(mut code_ast, expr.len, bindings, old_prefix, new_prefix)
			c.bake_subst_expr(mut code_ast, expr.allocator, bindings, old_prefix, new_prefix)
		}
		ast.MapInitExpr {
			mut e := expr
			e.key_type = bake_subst_type(e.key_type, bindings)
			e.value_type = bake_subst_type(e.value_type, bindings)
			code_ast.set_expr(expr_id, e)
			for kv in expr.kv_exprs {
				c.bake_subst_expr(mut code_ast, kv.key, bindings, old_prefix, new_prefix)
				c.bake_subst_expr(mut code_ast, kv.value, bindings, old_prefix, new_prefix)
			}
			c.bake_subst_expr(mut code_ast, expr.allocator, bindings, old_prefix, new_prefix)
		}
		ast.UnionOrStructInitExpr {
			mut e := expr
			e.origin_scope_id = bake_subst_scope_id(e.origin_scope_id, old_prefix, new_prefix)
			if e.poly_args.len > 0 {
				mut pargs := []types.Type{cap: e.poly_args.len}
				for pa in e.poly_args {
					pargs << bake_subst_type(pa, bindings)
				}
				e.poly_args = pargs
			}
			if bound := bindings[e.type_ident] {
				if bound.is_ref() && e.fields.len == 0 {
					code_ast.set_expr(expr_id, ast.CastExpr{
						pos:          e.pos
						type:         bound
						expr:         code_ast.make_expr(ast.NilExpr{
							pos: e.pos
						})
						is_generated: true
					})
					return
				}
				e.type_ident = bound.ident(ptr: false)
				if bound is types.TRef {
					// The bound type may not be visible from the template's own scope??
					e.origin_scope_id = bound.scope_id
				}
			}
			code_ast.set_expr(expr_id, e)
			for kv in expr.fields {
				c.bake_subst_expr(mut code_ast, kv.key, bindings, old_prefix, new_prefix)
				c.bake_subst_expr(mut code_ast, kv.value, bindings, old_prefix, new_prefix)
			}
		}
		ast.InfixExpr, ast.AssignExpr {
			c.bake_subst_expr(mut code_ast, expr.left, bindings, old_prefix, new_prefix)
			c.bake_subst_expr(mut code_ast, expr.right, bindings, old_prefix, new_prefix)
		}
		ast.PrefixExpr {
			c.bake_subst_expr(mut code_ast, expr.right, bindings, old_prefix, new_prefix)
		}
		ast.IndexExpr {
			c.bake_subst_expr(mut code_ast, expr.left, bindings, old_prefix, new_prefix)
			c.bake_subst_expr(mut code_ast, expr.index, bindings, old_prefix, new_prefix)
			c.bake_subst_stmt(mut code_ast, expr.or_block, bindings, old_prefix, new_prefix)
		}
		ast.GroupExpr, ast.CompTimeExpr {
			c.bake_subst_expr(mut code_ast, expr.expr, bindings, old_prefix, new_prefix)
		}
		ast.IfExpr {
			c.bake_subst_expr(mut code_ast, expr.match_expr, bindings, old_prefix, new_prefix)
			c.bake_subst_expr(mut code_ast, expr.cond, bindings, old_prefix, new_prefix)
			c.bake_subst_stmt(mut code_ast, expr.body, bindings, old_prefix, new_prefix)
			for elif in expr.elseif {
				c.bake_subst_expr(mut code_ast, elif.cond, bindings, old_prefix, new_prefix)
				c.bake_subst_stmt(mut code_ast, elif.body, bindings, old_prefix, new_prefix)
			}
			c.bake_subst_stmt(mut code_ast, expr.else, bindings, old_prefix, new_prefix)
		}
		ast.StringInterLitExpr {
			mut e := expr
			e.scope_id = bake_subst_scope_id(e.scope_id, old_prefix, new_prefix)
			code_ast.set_expr(expr_id, e)
			for child in expr.expr_ids {
				c.bake_subst_expr(mut code_ast, child, bindings, old_prefix, new_prefix)
			}
			c.bake_subst_expr(mut code_ast, expr.at_expr, bindings, old_prefix, new_prefix)
		}
		ast.EnumValueExpr {
			mut e := expr
			e.scope_id = bake_subst_scope_id(e.scope_id, old_prefix, new_prefix)
			code_ast.set_expr(expr_id, e)
		}
		ast.FnExpr {
			mut e := expr
			e.scope_id = bake_subst_scope_id(e.scope_id, old_prefix, new_prefix)
			mut nested_params := e.params.clone()
			for j, param in nested_params {
				nested_params[j].type = bake_subst_type(param.type, bindings)
			}
			e.params = nested_params
			if rt := e.return_type.get() {
				e.return_type = types.opt_type(bake_subst_type(rt, bindings))
			}
			code_ast.set_expr(expr_id, e)
			c.bake_subst_stmt(mut code_ast, expr.body, bindings, old_prefix, new_prefix)
		}
		else {}
	}
}

// bake_resolve_comptime_stmt resolves `$sizeof`/`$typeof` nodes in a baked subtree to literals.
fn (mut c Cat) bake_resolve_comptime_stmt(mut code_ast ast.AST, stmt_id ast.StmtId, tinfos map[string]TInfo) {
	if stmt_id == ast.c_nothing {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	match stmt {
		ast.BlockStmt {
			for child in stmt.body {
				c.bake_resolve_comptime_stmt(mut code_ast, child, tinfos)
			}
		}
		ast.DeclStmt {
			c.bake_resolve_comptime_expr(mut code_ast, stmt.value, tinfos)
		}
		ast.ExprStmt, ast.PrintStmt {
			c.bake_resolve_comptime_expr(mut code_ast, stmt.expr, tinfos)
		}
		ast.AssertStmt {
			c.bake_resolve_comptime_expr(mut code_ast, stmt.expr, tinfos)
			c.bake_resolve_comptime_expr(mut code_ast, stmt.message, tinfos)
		}
		ast.ReturnStmt {
			c.bake_resolve_comptime_expr(mut code_ast, stmt.expr, tinfos)
		}
		ast.ForStmt {
			c.bake_resolve_comptime_stmt(mut code_ast, stmt.init, tinfos)
			c.bake_resolve_comptime_expr(mut code_ast, stmt.cond, tinfos)
			c.bake_resolve_comptime_expr(mut code_ast, stmt.incr, tinfos)
			c.bake_resolve_comptime_stmt(mut code_ast, stmt.body, tinfos)
		}
		ast.DeferStmt, ast.ContextPushStmt {
			c.bake_resolve_comptime_stmt(mut code_ast, stmt.body, tinfos)
		}
		ast.CompTimeStmt {
			if stmt.ident == .for {
				c.bake_resolve_comptime_for(mut code_ast, stmt_id, stmt, tinfos)
			} else if stmt.ident == .if {
				c.bake_resolve_comptime_if(mut code_ast, stmt_id, stmt, tinfos)
			} else {
				c.bake_resolve_comptime_stmt(mut code_ast, stmt.stmt, tinfos)
			}
		}
		else {}
	}
}

// bake_resolve_comptime_for unwraps a `$for f in $typeof(T).fields { ... }` loop in template body.
fn (mut c Cat) bake_resolve_comptime_for(mut code_ast ast.AST, stmt_id ast.StmtId, stmt ast.CompTimeStmt, tinfos map[string]TInfo) {
	for_any := code_ast.stmt(stmt.stmt)
	if for_any !is ast.ForStmt {
		code_ast.errors << w.make_error(.cat, '`\$for` expects a for-in statement, got ${for_any.type_name()}',
			pos: stmt.pos
		)
		return
	}
	iter := code_ast.expr((for_any as ast.ForStmt).cond)
	if iter !is ast.MemberExpr {
		code_ast.errors << w.make_error(.cat, '`\$for` expects `\$typeof(<T>).fields`/`.variants`/`.methods` as its iterable',
			pos: stmt.pos
		)
		return
	}
	ct_left := code_ast.expr((iter as ast.MemberExpr).left)
	if ct_left !is ast.CompTimeExpr || (ct_left as ast.CompTimeExpr).ident != .typeof {
		code_ast.errors << w.make_error(.cat, '`\$for` expects `\$typeof(<T>).fields`/`.variants`/`.methods` as its iterable',
			pos: stmt.pos
		)
		return
	}
	ct := ct_left as ast.CompTimeExpr
	operand := bake_comptime_operand_ident(code_ast, ct)
	ti := tinfos[operand] or {
		c.comptime_typeof_tinfo(&code_ast, ct) or {
			code_ast.errors << w.make_error(.cat, err.msg(), pos: stmt.pos)
			return
		}
	}
	body_ids := c.comptime_for_unroll(mut code_ast, stmt, ti) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: stmt.pos)
		return
	}
	c.facts.stats.comptime.for_stmt--
	if body_ids.len > 0 {
		for bid in body_ids {
			c.bake_resolve_comptime_stmt(mut code_ast, bid, tinfos)
		}
		code_ast.set_stmt(stmt_id, ast.BlockStmt{
			pos:       stmt.pos
			body:      body_ids
			is_scoped: false
			scope_id:  '${w.c_unused_scope_id} (.for bake)'
		})
	} else {
		code_ast.set_stmt(stmt_id, ast.SemicolonStmt{
			pos: stmt.pos
		})
	}
}

// bake_resolve_comptime_if evaluates a `$if` in a template body
fn (mut c Cat) bake_resolve_comptime_if(mut code_ast ast.AST, stmt_id ast.StmtId, stmt ast.CompTimeStmt, tinfos map[string]TInfo) {
	expr_stmt := code_ast.stmt(stmt.stmt)
	if expr_stmt !is ast.ExprStmt {
		code_ast.errors << w.make_error(.cat, '`\$if` expects an if statement, got ${expr_stmt.type_name()}',
			pos: stmt.pos
		)
		return
	}
	if_any := code_ast.expr((expr_stmt as ast.ExprStmt).expr)
	if if_any !is ast.IfExpr {
		code_ast.errors << w.make_error(.cat, '`\$if` expects an if statement, got ${if_any.type_name()}',
			pos: stmt.pos
		)
		return
	}
	if_expr := if_any as ast.IfExpr
	// $if trace_comptime ? {
	// 	mut df := ast.Fmt{}
	// 	eprintln('${c.wtrace.indent('>')} cat ${@FN} in ${code_ast.scope_id}: ${df.walk(code_ast,
	// 		stmt_id)}')
	// }
	c.bake_eval_cond(mut code_ast, if_expr.cond, tinfos)
	for ei in if_expr.elseif {
		c.bake_eval_cond(mut code_ast, ei.cond, tinfos)
	}
	if code_ast.has_errors() {
		return
	}
	c.facts.stats.comptime.if_stmt--
	body_ids := c.comptime_if(mut code_ast, stmt) or { return }
	for bid in body_ids {
		c.bake_resolve_comptime_stmt(mut code_ast, bid, tinfos)
	}
	if body_ids.len > 0 {
		code_ast.set_stmt(stmt_id, ast.BlockStmt{
			pos:       stmt.pos
			body:      body_ids
			is_scoped: false
			scope_id:  '${w.c_unused_scope_id} (.if bake)'
		})
	} else {
		code_ast.set_stmt(stmt_id, ast.SemicolonStmt{
			pos: stmt.pos
		})
	}
}

// bake_eval_cond resolves `$typeof`/`$sizeof`
fn (mut c Cat) bake_eval_cond(mut code_ast ast.AST, cond ast.ExprId, tinfos map[string]TInfo) {
	c.comptime_resolve_const_expr_at(mut code_ast, cond) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: code_ast.expr(cond).pos_bug())
		return
	}
	if code_ast.expr(cond) is ast.BasicLitExpr {
		return
	}
	c.bake_resolve_comptime_expr(mut code_ast, cond, tinfos)
	pos := code_ast.expr(cond).pos_bug()
	sub_stats := stats(&code_ast, ast.Node(cond))
	c.optimized_cond_eval(mut code_ast, cond)
	c.comptime_resolve_const_expr_at(mut code_ast, cond) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: pos)
		return
	}
	reduced := code_ast.expr(cond)
	mut settled := false
	mut result := false
	if reduced is ast.BasicLitExpr && reduced.kind == .bool {
		result = reduced.value == 'true'
		settled = true
	}
	if settled {
		c.facts.stats.minus(sub_stats)
		code_ast.set_expr(cond, ast.BasicLitExpr{
			pos:   pos
			kind:  .bool
			value: if result { 'true' } else { 'false' }
		})
		return
	}
	// NOTE: in the middle of a bake, fn decls may call/refer unbaked template idents (or `cmp.*`)
	// And the module being baked *into* must not be rewritten by the eval either. So we do filtering and "juggling" here
	mut marked_alias := ''
	if code_ast.type == .module {
		if alias := c.facts.module_alias_for(code_ast.scope_id) {
			c.facts.modules[alias] = code_ast
			if alias !in c.comptime_rewritten_modules {
				c.comptime_rewritten_modules[alias] = true
				marked_alias = alias
			}
		}
	}
	defer {
		if marked_alias != '' {
			c.comptime_rewritten_modules.delete(marked_alias)
		}
	}

	saved_stats := c.facts.stats
	c.facts.stats = Stats{}
	errors_before := code_ast.errors.len
	$if trace_bake ? {
		mut df := ast.Fmt{}
		eprintln('${@FN} VM eval in ${code_ast.scope_id}: ${df.expr(code_ast, cond)}')
	}
	if c.program_ast != unsafe { nil } && code_ast.scope_id != c.program_ast.scope_id {
		mut prog := c.program_ast
		prog_errors_before := prog.errors.len
		prog_cond := prog.copy_expr_from(&code_ast, cond)
		c.facts.stats.add(stats(prog, ast.Node(prog_cond)))
		result = c.bake_eval_on(mut prog, prog_cond)
		c.comptime_delete_expr(mut prog, prog_cond)
		// the evaluation errors are errors of the tree holding `cond`
		if prog.errors.len > prog_errors_before {
			code_ast.errors << prog.errors[prog_errors_before..]
			prog.errors.trim(prog_errors_before)
		}
	} else {
		cond_copy := code_ast.copy_expr_from(&code_ast, cond)
		c.facts.stats.add(stats(&code_ast, ast.Node(cond_copy)))
		result = c.bake_eval_on(mut code_ast, cond_copy)
		c.comptime_delete_expr(mut code_ast, cond_copy)
	}

	eval_desugar := c.facts.stats.desugar
	c.facts.stats = saved_stats
	c.facts.stats.desugar.add(eval_desugar)
	if code_ast.errors.len > errors_before {
		return
	}
	c.facts.stats.minus(stats(&code_ast, ast.Node(cond)))
	code_ast.set_expr(cond, ast.BasicLitExpr{
		pos:   pos
		kind:  .bool
		value: if result { 'true' } else { 'false' }
	})
}

fn (mut c Cat) bake_eval_on(mut target ast.AST, cond ast.ExprId) bool {
	mut eval_body := []ast.StmtId{cap: target.body.len}
	for sid in bake_filter_eval_body(&target, target.body) {
		cid := target.copy_stmt_from(&target, sid)
		c.facts.stats.add(stats(&target, ast.Node(cid)))
		eval_body << cid
	}
	saved_body := target.body
	target.body = eval_body
	result := c.comptime_if_eval_condition(mut target, cond) or { false }
	target.body = saved_body
	for cid in eval_body {
		c.comptime_delete_stmt(mut target, cid)
	}
	return result
}

fn bake_filter_eval_body(code_ast &ast.AST, body []ast.StmtId) []ast.StmtId {
	mut out := []ast.StmtId{cap: body.len}
	for sid in body {
		s := code_ast.stmt(sid)
		match s {
			ast.DeclStmt {
				if code_ast.expr(s.value) is ast.FnExpr {
					continue
				}
			}
			ast.UnionOrStructDeclStmt, ast.EnumDeclStmt, ast.AliasDeclStmt, ast.ImportStmt {}
			else {
				continue
			}
		}
		out << sid
	}
	return out
}

// optimized_cond_eval reduces certain expressions known at comptime *without* a VM.
fn (mut c Cat) optimized_cond_eval(mut code_ast ast.AST, expr_id ast.ExprId) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.MemberExpr {
			c.optimized_cond_eval(mut code_ast, expr.left)
			left := code_ast.expr(expr.left)
			if left is ast.UnionOrStructInitExpr && !left.is_union {
				for kv in left.fields {
					k := code_ast.expr(kv.key)
					if k is ast.IdentExpr && k.value == expr.ident {
						code_ast.set_expr(expr_id, code_ast.expr(kv.value))
						code_ast.set_expr(kv.value, ast.MarkExpr{ pos: expr.pos, kind: .deleted })
						return
					}
				}
			}
		}
		ast.InfixExpr {
			c.optimized_cond_eval(mut code_ast, expr.left)
			c.optimized_cond_eval(mut code_ast, expr.right)
			op := expr.operator.kind
			// literal comparisons are evaluated in `comptime_resolve_const_expr_at`, which the
			// caller runs right after this bake specific pass
			if op !in [.eq, .ne] {
				return
			}
			lv := c.bake_enum_value_ref(code_ast, expr.left) or { return }
			rv := c.bake_enum_value_ref(code_ast, expr.right) or { return }
			if lv.enum_ident != rv.enum_ident {
				return
			}
			res := if op == .eq { lv.field == rv.field } else { lv.field != rv.field }
			code_ast.set_expr(expr_id, ast.BasicLitExpr{
				pos:   expr.pos
				kind:  .bool
				value: if res { 'true' } else { 'false' }
			})
		}
		ast.PrefixExpr {
			c.optimized_cond_eval(mut code_ast, expr.right)
		}
		ast.GroupExpr {
			c.optimized_cond_eval(mut code_ast, expr.expr)
		}
		else {}
	}
}

struct EnumValueRef {
	enum_ident string
	field      string
}

// bake_enum_value_ref returns the enum/field idents of an `Enum.field` member expression.
fn (c &Cat) bake_enum_value_ref(code_ast &ast.AST, expr_id ast.ExprId) ?EnumValueRef {
	expr := code_ast.expr(expr_id)
	if expr is ast.MemberExpr {
		left := code_ast.expr(expr.left)
		if left is ast.IdentExpr {
			t_opt, _ := c.facts.find_type(left.value, ScopeKey.from_id(expr.scope_id))
			if t := t_opt {
				if t.unwrap_alias() is types.Enum {
					return EnumValueRef{
						enum_ident: left.value
						field:      expr.ident
					}
				}
			}
		}
	}
	return none
}

fn bake_comptime_operand_ident(code_ast &ast.AST, expr ast.CompTimeExpr) string {
	if expr.expr == ast.c_nothing {
		// `$sizeof(&T)` / `$sizeof([N]T)`
		return ''
	}
	inner := code_ast.expr(expr.expr)
	if inner is ast.GroupExpr {
		g := code_ast.expr(inner.expr)
		if g is ast.IdentExpr {
			return g.value
		}
	} else if inner is ast.IdentExpr {
		return inner.value
	}
	return ''
}

// bake_resolve_offsetof_expr resolves an `$offsetof(<T>.<field>)` in a baked body.
fn (mut c Cat) bake_resolve_offsetof_expr(mut code_ast ast.AST, expr_id ast.ExprId, expr ast.CompTimeExpr, tinfos map[string]TInfo) {
	mut inner := code_ast.expr(expr.expr)
	if inner is ast.GroupExpr {
		inner = code_ast.expr((inner as ast.GroupExpr).expr)
	}
	if inner !is ast.MemberExpr {
		return
	}
	member := inner as ast.MemberExpr
	left := code_ast.expr(member.left)
	if left !is ast.IdentExpr {
		return
	}
	ti := tinfos[(left as ast.IdentExpr).value] or { return }
	for f in ti.fields {
		if f.name == member.ident {
			c.facts.stats.comptime.offsetof_expr--
			code_ast.set_expr(expr_id, ast.BasicLitExpr{
				pos:   expr.pos
				kind:  .integer
				value: '${f.offset}'
			})
			return
		}
	}
	code_ast.errors << w.make_error(.cat, '`\$offsetof`: "${ti.name}" has no field "${member.ident}"',
		pos: expr.pos
	)
	return
}

fn (mut c Cat) bake_resolve_comptime_expr(mut code_ast ast.AST, expr_id ast.ExprId, tinfos map[string]TInfo) {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.CompTimeExpr {
			if expr.ident !in [w.CompileTimeIdent.sizeof, .typeof, .offsetof] {
				return
			}
			if expr.ident == .offsetof {
				c.bake_resolve_offsetof_expr(mut code_ast, expr_id, expr, tinfos)
				return
			}
			operand := bake_comptime_operand_ident(code_ast, expr)
			if ti := tinfos[operand] {
				if expr.ident == .sizeof {
					c.facts.stats.comptime.sizeof_expr--
					code_ast.set_expr(expr_id, ast.BasicLitExpr{
						pos:   expr.pos
						kind:  .integer
						value: '${ti.size}'
					})
				} else {
					c.facts.stats.comptime.typeof_expr--
					init_id := c.typeinfo_init_expr(mut code_ast, ti, expr.pos)
					code_ast.set_expr(expr_id, code_ast.expr(init_id))
					// NOTE: the init slot is now an orphan twin *sharing* the copy's children - mark
					// it, or a later delete of the copy leaves it with dead keys that pool walks
					// (e.g. `fill_union_or_struct_init_defaults`) would re-fill, unbalancing stats
					code_ast.set_expr(init_id, ast.MarkExpr{ pos: expr.pos, kind: .deleted })
				}
				return
			}
			if expr.ident == .sizeof {
				resolved_id := c.comptime_expr_sizeof(mut code_ast, expr) or {
					code_ast.errors << w.make_error(.cat, err.msg(), pos: expr.pos)
					return
				}
				code_ast.set_expr(expr_id, code_ast.expr(resolved_id))
			} else {
				resolved_id := c.comptime_expr_typeof(mut code_ast, expr) or {
					code_ast.errors << w.make_error(.cat, err.msg(), pos: expr.pos)
					return
				}
				code_ast.set_expr(expr_id, code_ast.expr(resolved_id))
				code_ast.set_expr(resolved_id, ast.MarkExpr{ pos: expr.pos, kind: .deleted })
			}
		}
		ast.InfixExpr, ast.AssignExpr {
			c.bake_resolve_comptime_expr(mut code_ast, expr.left, tinfos)
			c.bake_resolve_comptime_expr(mut code_ast, expr.right, tinfos)
		}
		ast.PrefixExpr {
			c.bake_resolve_comptime_expr(mut code_ast, expr.right, tinfos)
		}
		ast.CallExpr {
			c.bake_resolve_comptime_expr(mut code_ast, expr.callee, tinfos)
			for arg in expr.args {
				c.bake_resolve_comptime_expr(mut code_ast, arg, tinfos)
			}
			c.bake_resolve_comptime_stmt(mut code_ast, expr.or_block, tinfos)
		}
		ast.CastExpr, ast.GroupExpr {
			c.bake_resolve_comptime_expr(mut code_ast, expr.expr, tinfos)
		}
		ast.MemberExpr {
			// `$typeof(T).name`/`.size`/`.kind` to literal
			left := code_ast.expr(expr.left)
			if left is ast.CompTimeExpr && left.ident == .typeof {
				operand := bake_comptime_operand_ident(code_ast, left as ast.CompTimeExpr)
				if ti := tinfos[operand] {
					if expr.ident == 'name' {
						c.facts.stats.comptime.typeof_expr--
						code_ast.set_expr(expr_id, ast.BasicLitExpr{
							pos:   expr.pos
							kind:  .string
							value: ti.name
						})
						return
					}
					if expr.ident == 'size' {
						c.facts.stats.comptime.typeof_expr--
						code_ast.set_expr(expr_id, ast.BasicLitExpr{
							pos:   expr.pos
							kind:  .integer
							value: '${ti.size}'
						})
						return
					}
					if expr.ident == 'has_eq' {
						c.facts.stats.comptime.typeof_expr--
						code_ast.set_expr(expr_id, ast.BasicLitExpr{
							pos:   expr.pos
							kind:  .bool
							value: '${ti.has_eq}'
						})
						return
					}
					if expr.ident == 'kind' {
						c.facts.stats.comptime.typeof_expr--
						kind_id := typeinfo_kind_expr(mut code_ast, ti.kind, expr.pos)
						code_ast.set_expr(expr_id, code_ast.expr(kind_id))
						code_ast.set_expr(kind_id, ast.MarkExpr{ pos: expr.pos, kind: .deleted })
						return
					}
				}
			}
			c.bake_resolve_comptime_expr(mut code_ast, expr.left, tinfos)
			c.bake_resolve_comptime_expr(mut code_ast, expr.dyn_ident, tinfos)
		}
		ast.IndexExpr {
			c.bake_resolve_comptime_expr(mut code_ast, expr.left, tinfos)
			c.bake_resolve_comptime_expr(mut code_ast, expr.index, tinfos)
		}
		ast.IfExpr {
			c.bake_resolve_comptime_expr(mut code_ast, expr.cond, tinfos)
			c.bake_resolve_comptime_stmt(mut code_ast, expr.body, tinfos)
			for elif in expr.elseif {
				c.bake_resolve_comptime_expr(mut code_ast, elif.cond, tinfos)
				c.bake_resolve_comptime_stmt(mut code_ast, elif.body, tinfos)
			}
			c.bake_resolve_comptime_stmt(mut code_ast, expr.else, tinfos)
		}
		ast.StringInterLitExpr {
			for child in expr.expr_ids {
				c.bake_resolve_comptime_expr(mut code_ast, child, tinfos)
			}
			c.bake_resolve_comptime_expr(mut code_ast, expr.at_expr, tinfos)
		}
		ast.UnionOrStructInitExpr {
			for kv in expr.fields {
				c.bake_resolve_comptime_expr(mut code_ast, kv.value, tinfos)
			}
		}
		else {}
	}
}

// HACK: this is a bit *meh* but it works for now...
// bake_apply_modify_reassignments applies static `T = <TypeIdent>` reassignments found at the
// top level of a `$modify` block (evaluated against the *template* AST, before instantiation).
fn (mut c Cat) bake_apply_modify_reassignments(src ast.AST, modify_id ast.StmtId, mut bindings map[string]types.Type, key ScopeKey) {
	block := src.stmt(modify_id)
	if block is ast.BlockStmt {
		for child in block.body {
			stmt := src.stmt(child)
			if stmt is ast.ExprStmt {
				e := src.expr(stmt.expr)
				if e is ast.AssignExpr {
					left := src.expr(e.left)
					right := src.expr(e.right)
					if left is ast.IdentExpr && right is ast.IdentExpr {
						if left.value in bindings && (w.is_type_ident(right.value)
							|| w.is_primitive_type_ident(right.value)) {
							mut resolved := types.Type(types.Deferred{
								ident: right.value
							})
							if w.is_primitive_type_ident(right.value) {
								if prim := w.Type.from(right.value) {
									resolved = types.Type(types.primitive(prim))
								}
							} else {
								resolved = c.bake_concrete(resolved, key)
							}
							bindings[left.value] = resolved
						}
					}
				}
			}
		}
	}
}

// TODO: all this $modify logic could be better...
// bake_strip_modify_errors recursively deletes `$error` statements from a `$modify` block and
// returns the first message found. `$error` in `$modify` is reported when the block returns `false`.
fn (mut c Cat) bake_strip_modify_errors(mut code_ast ast.AST, stmt_id ast.StmtId, msg_in string) string {
	mut error_msg := msg_in
	if stmt_id == ast.c_nothing {
		return error_msg
	}
	stmt := code_ast.stmt(stmt_id)
	match stmt {
		ast.CompTimeStmt {
			if stmt.ident == .error {
				if error_msg == '' {
					inner := code_ast.stmt(stmt.stmt)
					if inner is ast.ExprStmt {
						inner_expr := code_ast.expr(inner.expr)
						err_expr := if inner_expr is ast.GroupExpr {
							code_ast.expr(inner_expr.expr)
						} else {
							inner_expr
						}
						if msg := c.comptime_expr_text(mut code_ast, err_expr, stmt.pos) {
							error_msg = msg
						}
					}
				}
				c.comptime_delete_stmt(mut code_ast, stmt_id)
			}
		}
		ast.BlockStmt {
			mut b := stmt
			mut kept := []ast.StmtId{cap: b.body.len}
			for child in b.body {
				error_msg = c.bake_strip_modify_errors(mut code_ast, child, error_msg)
				if code_ast.stmt(child) !is ast.MarkStmt {
					kept << child
				}
			}
			b.body = kept
			code_ast.set_stmt(stmt_id, b)
		}
		ast.ExprStmt {
			e := code_ast.expr(stmt.expr)
			if e is ast.IfExpr {
				error_msg = c.bake_strip_modify_errors(mut code_ast, e.body, error_msg)
				for elif in e.elseif {
					error_msg = c.bake_strip_modify_errors(mut code_ast, elif.body, error_msg)
				}
				error_msg = c.bake_strip_modify_errors(mut code_ast, e.else, error_msg)
			}
		}
		ast.ForStmt {
			error_msg = c.bake_strip_modify_errors(mut code_ast, stmt.body, error_msg)
		}
		else {}
	}
	return error_msg
}

// bake_eval_modify evaluate (like $run) `$modify` block in a comptime VM.
// The block *must* produce a `bool`.
fn (mut c Cat) bake_eval_modify(mut code_ast ast.AST, pm PendingModify) BakeError {
	// Strip already applied static reassignments and collect `$error` messages
	mut error_msg := c.bake_strip_modify_errors(mut code_ast, pm.modify_body, pm.error_msg)
	block := code_ast.stmt(pm.modify_body)
	if block is ast.BlockStmt {
		mut b := block
		mut kept := []ast.StmtId{cap: b.body.len}
		for child in b.body {
			stmt := code_ast.stmt(child)
			if stmt is ast.MarkStmt {
				continue
			}
			if stmt is ast.ExprStmt {
				e := code_ast.expr(stmt.expr)
				if e is ast.AssignExpr {
					left := code_ast.expr(e.left)
					right := code_ast.expr(e.right)
					if left is ast.IdentExpr && right is ast.IdentExpr
						&& (w.is_type_ident(left.value) || w.is_primitive_type_ident(left.value))
						&& (w.is_type_ident(right.value) || w.is_primitive_type_ident(right.value)) {
						// `T = <type>` reassignment already applied
						c.comptime_delete_stmt(mut code_ast, child)
						continue
					}
				}
			}
			kept << child
		}
		b.body = kept
		b.is_scoped = false
		b.scope_id = '${code_ast.scope_id}.${w.c_poly_modify_fn_prefix}${pm.err.mangled}'
		code_ast.set_stmt(pm.modify_body, b)
	}

	fn_ident := '${w.c_poly_modify_fn_prefix}${pm.err.mangled}'
	fn_id := code_ast.make_expr(ast.FnExpr{
		pos:         pm.err.pos
		ident:       fn_ident
		scope_id:    code_ast.scope_id
		body:        pm.modify_body
		return_type: types.opt_type(types.Type(types.primitive(.bool)))
	})
	decl_id := code_ast.make_stmt(ast.DeclStmt{
		pos:      pm.err.pos
		ident:    fn_ident
		scope_id: code_ast.scope_id
		value:    fn_id
	})
	code_ast.body << decl_id
	c.resolve_types_in(mut code_ast, [decl_id], ScopeKey.from_id(code_ast.scope_id)) or {
		return BakeError{
			...pm.err
			kind: .modify_eval
			msg:  err.msg()
		}
	}

	call_id := code_ast.make_expr(ast.CallExpr{
		pos:      pm.err.pos
		callee:   code_ast.make_expr(ast.IdentExpr{
			pos:      pm.err.pos
			value:    fn_ident
			scope_id: code_ast.scope_id
		})
		scope_id: code_ast.scope_id
	})
	c.facts.stats.comptime.run_expr++
	errors_before := code_ast.errors.len
	lit_id, _ := c.comptime_expr_run(mut code_ast, ast.CompTimeExpr{
		pos:   pm.err.pos
		ident: .run
		expr:  call_id
	}, '') or {
		msg := code_ast.errors[errors_before].text
		code_ast.errors.trim(errors_before)
		return BakeError{
			...pm.err
			kind: .modify_eval
			msg:  msg
		}
	}
	lit := code_ast.expr(lit_id)
	accepted := lit is ast.BasicLitExpr && lit.kind == .bool && lit.value == 'true'

	// Remove the temporary eval fn again
	c.comptime_delete_stmt(mut code_ast, decl_id)
	for i, sid in code_ast.body {
		if sid == decl_id {
			code_ast.body.delete(i)
			break
		}
	}

	if !accepted {
		return BakeError{
			...pm.err
			kind: .modify_reject
			msg:  error_msg
		}
	}
	return BakeError{}
}
