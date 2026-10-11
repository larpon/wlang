// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.facts as _ { Access, ScopeKey, Usage }
import w.types

$if time_cat ? || time_all ? {
	import time
}

pub fn (mut c Cat) resolve_access(mut code_ast ast.AST) {
	c.collect_const_keys(code_ast)
	for _, mod_ast in c.facts.modules {
		c.collect_const_keys(mod_ast)
	}

	// Locate every `$run <CallExpr>` to avoid doing `-1` rt_calls later
	mut comptime_call_ids := map[ast.ExprId]bool{}
	for _, expr in code_ast.exprs {
		if expr is ast.CompTimeExpr {
			if expr.ident == .run {
				inner := code_ast.expr(expr.expr)
				if inner is ast.CallExpr {
					comptime_call_ids[expr.expr] = true
				}
			}
		}
	}

	// Do `MemberExpr`s first so the Call/Ref pass can read each MemberExpr's `method_scope_id`.
	// Should make it possible to detect stuff like method name typo's...
	for i, expr in code_ast.exprs {
		if expr is ast.MemberExpr {
			c.resolve_one_member(mut code_ast, ast.ExprId(u32(i)), expr)
		}
	}

	for i, expr in code_ast.exprs {
		id := ast.ExprId(u32(i))
		match expr {
			ast.CallExpr {
				contrib := if id in comptime_call_ids {
					Usage{
						ct_calls: 1
					}
				} else {
					Usage{
						rt_calls: 1
					}
				}
				c.record_call(mut code_ast, id, expr, contrib)
			}
			ast.IdentExpr {
				c.record_ref_ident(code_ast.scope_id, id, expr)
			}
			ast.InfixExpr {
				if expr.operator.lexeme == '+' {
					// String concatenation calls `str()` on a != string (e.g. `10.str()`).
					scope_id := c.expr_scope_id(code_ast, id) or { code_ast.scope_id }
					c.record_concat_str(code_ast, scope_id, expr.left)
					c.record_concat_str(code_ast, scope_id, expr.right)
				}
			}
			else {}
		}
	}
}

fn (c &Cat) expr_scope_id(code_ast &ast.AST, id ast.ExprId) ?string {
	if id == ast.c_nothing {
		return none
	}
	e := code_ast.expr(id)
	return match e {
		ast.IdentExpr, ast.CallExpr, ast.MemberExpr { e.scope_id }
		ast.InfixExpr { c.expr_scope_id(code_ast, e.left) or { c.expr_scope_id(code_ast, e.right)? } }
		ast.PrefixExpr { c.expr_scope_id(code_ast, e.right)? }
		ast.GroupExpr, ast.CastExpr { c.expr_scope_id(code_ast, e.expr)? }
		ast.IndexExpr { c.expr_scope_id(code_ast, e.left)? }
		else { none }
	}
}

// TODO: remove when string concat 'mon' + 'key' is disallowed
fn (mut c Cat) record_concat_str(code_ast &ast.AST, scope_id string, operand_id ast.ExprId) {
	if operand_id == ast.c_nothing {
		return
	}
	key := ScopeKey.from_id(scope_id)
	operand := code_ast.expr(operand_id)
	otype := c.infer_type_from_expr(code_ast, key, operand) or { return }
	resolved := c.facts.resolve_type(otype, key)
	if resolved.unwrap_alias().default_type() is types.String {
		return
	}
	target := c.str_method_target(resolved, key) or { return }
	c.facts.access_table.add_synthetic(code_ast.scope_id, Access{
		kind:            .fn_call
		parent_scope_id: scope_id
		target_scope_id: target
		contrib:         Usage{
			rt_calls: 1
		}
	})
}

fn (mut c Cat) str_method_target(resolved types.Type, key ScopeKey) ?string {
	base := resolved.with_refs(0)
	if resolved is types.Primitive {
		// Untyped literals (`untyped_float`, `untyped_int`, ...)
		concrete_ident := match resolved.type {
			.untyped_int { w.c_builtin_int_ident }
			.untyped_float { w.c_builtin_f64_ident }
			.untyped_bool { w.c_builtin_bool_ident }
			.untyped_rune { w.c_builtin_rune_ident }
			else { resolved.ident() }
		}
		return c.verify_str_method('${w.c_global_ident}.${concrete_ident}')
	}
	if resolved.is_ref() && (base is types.Primitive || base is types.Void) {
		return c.verify_str_method('${w.c_global_ident}.${resolved.method_receiver_ident()}')
	}

	if base is types.Array || base is types.FixedArray {
		return c.facts.scope_id_of_user_array_method(key, c.concrete_container_ident(resolved,
			key), w.c_str_method)
	}
	type_scope_id := c.facts.scope_id_of(resolved, key) or { return none }
	return c.verify_str_method(type_scope_id)
}

fn (mut c Cat) verify_str_method(type_scope_id string) ?string {
	scope := c.facts.find_scope(ScopeKey.from_id(type_scope_id)) or { return none }
	obj := scope.find(w.c_str_method) or { return none }
	if obj.type() !is types.FnType {
		return none
	}
	return '${type_scope_id}.${w.c_str_method}'
}

// compute_reachable rebuilds `c.reachable`.
pub fn (mut c Cat) compute_reachable(code_ast &ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	mut fn_keys := map[string]bool{}
	c.collect_fn_keys(code_ast, mut fn_keys)
	for _, mod_ast in c.facts.modules {
		c.collect_fn_keys(mod_ast, mut fn_keys)
	}

	for k, _ in c.const_keys {
		fn_keys[k] = true
	}
	mut roots := []string{}
	if c.facts.code.has_fn_main {
		roots << w.c_main_fn_scope_id
	}
	if c.facts.code.has_spawn && c.runtime_backend == .c {
		roots << '${w.c_async_scope_id}.${w.c_async_thread_start_fn}'
		roots << '${w.c_async_scope_id}.${w.c_async_thread_detach_fn}'
		roots << '${w.c_async_scope_id}.${w.c_async_yield_fn}'
		roots << '${w.c_mem_scope_id}.${w.c_mem_thread_arena_fn}'
		roots << '${w.c_mem_scope_id}.${w.c_mem_thread_arena_end_fn}'
	}
	unsafe { c.reachable.free() }
	c.reachable = c.facts.reachable_decls(fn_keys, roots)
	unsafe {
		fn_keys.free()
		roots.free()
	}
}

// remove_unreachable_decls drops dead declarations so all backends emit only live code
pub fn (mut c Cat) remove_unreachable_decls(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	c.prune_unreachable_decls(mut code_ast)
	for mod_alias, _ in c.facts.modules {
		mut mod_ast := c.facts.modules[mod_alias]
		if mod_ast.body.len == 0 {
			continue
		}
		c.prune_unreachable_decls(mut mod_ast)
		c.facts.modules[mod_alias] = mod_ast
	}
	c.remove_unreachable_structs(mut code_ast)
}

// TODO: remove enums and aliases somehow?
fn (mut c Cat) remove_unreachable_structs(mut code_ast ast.AST) {
	mut struct_keys := map[string]bool{}
	c.collect_struct_keys(code_ast, mut struct_keys)
	for _, mod_ast in c.facts.modules {
		c.collect_struct_keys(mod_ast, mut struct_keys)
	}
	if struct_keys.len == 0 {
		return
	}
	mod_aliases := c.facts.modules.keys()
	for {
		mut referenced := map[string]bool{}
		c.collect_ast_type_refs(code_ast, mut referenced)
		for alias in mod_aliases {
			mod_ast := c.facts.modules[alias] or { continue }
			c.collect_ast_type_refs(mod_ast, mut referenced)
		}
		mut removed := c.prune_structs(mut code_ast, mut struct_keys, referenced)
		for alias in mod_aliases {
			mut mod_ast := c.facts.modules[alias] or { continue }
			if c.prune_structs(mut mod_ast, mut struct_keys, referenced) {
				c.facts.modules[alias] = mod_ast
				removed = true
			}
		}
		if !removed {
			break
		}
	}
}

fn (c &Cat) collect_struct_keys(code_ast &ast.AST, mut struct_keys map[string]bool) {
	for sid in code_ast.body {
		st := code_ast.stmt(sid)
		if st is ast.UnionOrStructDeclStmt {
			struct_keys[st.scope_id()] = true
		}
	}
}

fn (mut c Cat) collect_ast_type_refs(code_ast &ast.AST, mut referenced map[string]bool) {
	key := ScopeKey.from_id(code_ast.scope_id)
	for sid in code_ast.body {
		c.collect_type_refs_stmt(code_ast, sid, key, mut referenced)
	}
}

fn (mut c Cat) prune_structs(mut code_ast ast.AST, mut struct_keys map[string]bool, referenced map[string]bool) bool {
	mut kept := []ast.StmtId{cap: code_ast.body.len}
	mut removed := false
	for sid in code_ast.body {
		st := code_ast.stmt(sid)
		if st is ast.UnionOrStructDeclStmt {
			k := st.scope_id()
			if k in struct_keys && k !in referenced {
				struct_keys.delete(k)
				removed = true
				continue
			}
		}
		kept << sid
	}
	if removed {
		unsafe { code_ast.body.free() }
		code_ast.body = kept
	}
	return removed
}

fn (mut c Cat) add_type_ref(unresolved types.Type, key ScopeKey, mut referenced map[string]bool) {
	t := c.resolve_type(unresolved, key)
	base := t.with_refs(0)
	match base {
		types.Array {
			c.add_type_ref(base.value_type, key, mut referenced)
			// a `[]T` value is a builtin `array`
			referenced['${w.c_global_ident}.${w.c_builtin_array_ident}'] = true
			return
		}
		types.OptionType, types.ResultType {
			c.add_type_ref(base.value_type, key, mut referenced)
			// an option/result value holds the `IError` of a failed call
			referenced['${w.c_global_ident}.${w.c_builtin_ierror_ident}'] = true
			return
		}
		types.FixedArray {
			c.add_type_ref(base.value_type, key, mut referenced)
			return
		}
		types.Map {
			c.add_type_ref(base.key_type, key, mut referenced)
			c.add_type_ref(base.value_type, key, mut referenced)
			// a `#[K]V` value is a builtin `map`
			referenced['${w.c_global_ident}.${w.c_builtin_map_ident}'] = true
			return
		}
		types.FnType {
			if rt := base.return_type {
				c.add_type_ref(rt, key, mut referenced)
			}
			for p in base.params {
				c.add_type_ref(p.type, key, mut referenced)
			}
			return
		}
		else {}
	}
	if sid := c.facts.scope_id_of(t, key) {
		referenced[sid] = true
	}
}

fn (mut c Cat) collect_type_refs_stmt(code_ast &ast.AST, id ast.StmtId, key ScopeKey, mut referenced map[string]bool) {
	if id == ast.c_nothing {
		return
	}
	st := code_ast.stmt(id)
	match st {
		ast.DeclStmt {
			if st.type_hint != types.c_type_unknown {
				c.add_type_ref(st.type_hint, key, mut referenced)
			} else {
				decl_key := ScopeKey.from_id(if st.scope_id != '' { st.scope_id } else { key.id() })
				var_opt, _ := c.facts.find_var(st.ident, decl_key)
				if var := var_opt {
					c.add_type_ref(var.type, decl_key, mut referenced)
				}
			}
			value := code_ast.expr(st.value)
			if value is ast.FnExpr {
				for p in value.params {
					c.add_type_ref(p.type, key, mut referenced)
				}
				if rt := value.return_type {
					c.add_type_ref(rt, key, mut referenced)
				}
				c.collect_type_refs_stmt(code_ast, value.body, key, mut referenced)
			} else {
				c.collect_type_refs_expr(code_ast, st.value, key, mut referenced)
			}
		}
		ast.UnionOrStructDeclStmt {
			for f in st.fields {
				c.add_type_ref(f.type, key, mut referenced)
				c.collect_type_refs_expr(code_ast, f.default, key, mut referenced)
			}
		}
		ast.AliasDeclStmt {
			c.add_type_ref(st.target_type, key, mut referenced)
		}
		ast.BlockStmt {
			for sid in st.body {
				c.collect_type_refs_stmt(code_ast, sid, key, mut referenced)
			}
		}
		ast.ExprStmt, ast.AssertStmt, ast.PrintStmt, ast.ReturnStmt {
			c.collect_type_refs_expr(code_ast, st.expr, key, mut referenced)
		}
		ast.ForStmt {
			c.collect_type_refs_stmt(code_ast, st.init, key, mut referenced)
			c.collect_type_refs_expr(code_ast, st.cond, key, mut referenced)
			c.collect_type_refs_expr(code_ast, st.incr, key, mut referenced)
			c.collect_type_refs_stmt(code_ast, st.body, key, mut referenced)
		}
		ast.ContextPushStmt, ast.DeferStmt {
			c.collect_type_refs_stmt(code_ast, st.body, key, mut referenced)
		}
		else {}
	}
}

fn (mut c Cat) collect_type_refs_expr(code_ast &ast.AST, id ast.ExprId, key ScopeKey, mut referenced map[string]bool) {
	if id == ast.c_nothing {
		return
	}
	e := code_ast.expr(id)
	match e {
		ast.UnionOrStructInitExpr {
			lookup_key := if e.origin_scope_id != '' {
				ScopeKey.from_id(e.origin_scope_id)
			} else {
				key
			}
			type_opt, scope := c.facts.find_type(e.type_ident, lookup_key)
			if type_opt != none {
				referenced['${scope.name}.${e.type_ident}'] = true
			}
			for kv in e.fields {
				c.collect_type_refs_expr(code_ast, kv.value, key, mut referenced)
			}
		}
		ast.CastExpr {
			c.add_type_ref(e.type, key, mut referenced)
			c.collect_type_refs_expr(code_ast, e.expr, key, mut referenced)
		}
		ast.InfixExpr {
			c.collect_type_refs_expr(code_ast, e.left, key, mut referenced)
			c.collect_type_refs_expr(code_ast, e.right, key, mut referenced)
		}
		ast.PrefixExpr {
			c.collect_type_refs_expr(code_ast, e.right, key, mut referenced)
		}
		ast.GroupExpr, ast.CompTimeExpr {
			c.collect_type_refs_expr(code_ast, e.expr, key, mut referenced)
		}
		ast.AssignExpr {
			c.collect_type_refs_expr(code_ast, e.left, key, mut referenced)
			c.collect_type_refs_expr(code_ast, e.right, key, mut referenced)
		}
		ast.MemberExpr {
			c.collect_type_refs_expr(code_ast, e.left, key, mut referenced)
		}
		ast.IndexExpr {
			c.collect_type_refs_expr(code_ast, e.left, key, mut referenced)
			c.collect_type_refs_expr(code_ast, e.index, key, mut referenced)
			c.collect_type_refs_stmt(code_ast, e.or_block, key, mut referenced)
		}
		ast.CallExpr {
			if tt := e.thread_type {
				c.add_type_ref(tt, key, mut referenced)
			}
			c.collect_type_refs_expr(code_ast, e.callee, key, mut referenced)
			for arg in e.args {
				c.collect_type_refs_expr(code_ast, arg, key, mut referenced)
			}
			c.collect_type_refs_stmt(code_ast, e.or_block, key, mut referenced)
		}
		ast.ArrayInitExpr {
			c.add_type_ref(e.type, key, mut referenced)
			for ex in e.exprs {
				c.collect_type_refs_expr(code_ast, ex, key, mut referenced)
			}
			c.collect_type_refs_expr(code_ast, e.init, key, mut referenced)
			c.collect_type_refs_expr(code_ast, e.cap, key, mut referenced)
			c.collect_type_refs_expr(code_ast, e.len, key, mut referenced)
		}
		ast.IfExpr {
			c.collect_type_refs_expr(code_ast, e.match_expr, key, mut referenced)
			c.collect_type_refs_expr(code_ast, e.cond, key, mut referenced)
			c.collect_type_refs_stmt(code_ast, e.body, key, mut referenced)
			for elif in e.elseif {
				c.collect_type_refs_expr(code_ast, elif.cond, key, mut referenced)
				c.collect_type_refs_stmt(code_ast, elif.body, key, mut referenced)
			}
			c.collect_type_refs_stmt(code_ast, e.else, key, mut referenced)
		}
		else {}
	}
}

fn (mut c Cat) prune_unreachable_decls(mut code_ast ast.AST) {
	mut kept := []ast.StmtId{cap: code_ast.body.len}
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		if stmt is ast.DeclStmt {
			value := code_ast.expr(stmt.value)
			if value is ast.FnExpr {
				if value.scope_id() !in c.reachable {
					c.facts.mark(ast.Expr(value), .unused)
					code_ast.delete_stmt(stmt_id)
					continue
				}
			} else {
				// Top-level const/var: drop when never referenced.
				key := '${stmt.scope_id}.${stmt.ident}'
				if key in c.const_keys && key !in c.reachable {
					continue
				}
			}
		}
		kept << stmt_id
	}
	unsafe { code_ast.body.free() }
	code_ast.body = kept
}

fn (c &Cat) collect_fn_keys(code_ast &ast.AST, mut keys map[string]bool) {
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		if stmt is ast.DeclStmt {
			value := code_ast.expr(stmt.value)
			if value is ast.FnExpr {
				keys[value.scope_id()] = true
			}
		}
	}
}

fn (mut c Cat) resolve_one_member(mut code_ast ast.AST, id ast.ExprId, expr ast.MemberExpr) {
	if expr.scope_id == '' {
		panic('(${@FILE_LINE}) MemberExpr ExprId=${id} ident=`${expr.ident}` has blank scope_id')
	}
	key := ScopeKey.from_id(expr.scope_id)
	left_expr := code_ast.expr(expr.left)

	if left_expr is ast.IdentExpr {
		if module_ast := c.facts.module_ast_of(left_expr.value, key) {
			// `pos.line == 0` is compiler injected nodes (e.g. rewrite added), only check user space source access
			if expr.pos.line > 0 && !c.module_symbol_access(module_ast, expr.ident) {
				code_ast.errors << w.make_error(.cat, '`${left_expr.value}.${expr.ident}` is private to module `${left_expr.value}`. Make it `pub` to export it',
					pos: expr.pos
				)
			} else if expr.pos.line > 0 && !c.is_module_top_level_decl(module_ast, expr.ident)
				&& !c.ident_is_object(left_expr.value, key) {
				code_ast.errors << w.make_error(.cat, '`${expr.ident}` is not declared in module `${left_expr.value}`',
					pos: expr.pos
				)
			}
			c.record_module_const_ref(code_ast, expr, module_ast.scope_id)
			c.record_module_fn_ref(code_ast, expr, module_ast.scope_id)
			return
		}
	}

	if access := c.resolve_enum_member_access(code_ast, expr, key) {
		c.facts.access_table.set_access(code_ast.scope_id, id, Access{
			kind:       .enum_value
			enum_ident: access.enum_type.ident
			enum_field: expr.ident
			enum_value: access.enum_type.get_field(expr.ident) or { return }.value
		})
		return
	}

	left_type := c.infer_type_from_expr(code_ast, key, left_expr) or { return }
	left_type_resolved := c.resolve_type(left_type, key)
	mut resolved := c.facts.resolve_type(left_type_resolved, key)
	ref_kept := c.facts.resolve_type(left_type, key, ptr: false)
	if ref_kept.is_ref() {
		base := ref_kept.with_refs(0)
		if base is types.Primitive || base is types.Void {
			resolved = ref_kept
		}
	}
	if resolved is types.Alias {
		if c.record_alias_method(code_ast.scope_id, id, resolved, expr.ident, expr.scope_id,
			key)
		{
			return
		}
	}

	target := if resolved is types.Alias {
		c.facts.resolve_type(resolved, key, alias: true)
	} else {
		resolved
	}
	mut member_type := target.default_type()

	if member_type is types.String {
		found, _ := c.facts.find_type(w.c_builtin_string_ident, ScopeKey.from_id(w.c_global_ident))
		if string_type := found {
			member_type = string_type
		}
	}

	def_type := c.member_def_type(left_expr, key) or { member_type }
	receiver_type := if resolved is types.Alias { resolved } else { member_type }
	c.classify_member_access(mut code_ast, id, expr, member_type, def_type, receiver_type,
		key)
}

fn (c &Cat) member_def_type(left_expr ast.Expr, key ScopeKey) ?types.Type {
	if left_expr is ast.IdentExpr {
		var_opt, _ := c.facts.find_var(left_expr.value, key, refs: true)
		if v := var_opt {
			return v.type
		}
	}
	return none
}

fn (mut c Cat) record_module_const_ref(code_ast &ast.AST, expr ast.MemberExpr, module_scope_id string) {
	target := '${module_scope_id}.${expr.ident}'
	if target !in c.const_keys {
		return
	}
	c.facts.access_table.add_synthetic(code_ast.scope_id, Access{
		kind:            .const_ref
		parent_scope_id: expr.scope_id
		target_scope_id: target
		contrib:         Usage{
			references: 1
		}
	})
}

// record_module_fn_ref records `module.fn` as a reference to the module fn.
fn (mut c Cat) record_module_fn_ref(code_ast &ast.AST, expr ast.MemberExpr, module_scope_id string) {
	type_opt, scope := c.facts.find_type(expr.ident, ScopeKey.from_id(module_scope_id),
		skip_type_scopes: true
	)
	t := type_opt or { return }
	if t !is types.FnType || scope.name != module_scope_id {
		return
	}
	c.facts.access_table.add_synthetic(code_ast.scope_id, Access{
		kind:            .fn_ref
		parent_scope_id: expr.scope_id
		target_scope_id: '${module_scope_id}.${expr.ident}'
		contrib:         Usage{
			references: 1
		}
	})
}

// module_symbol_access returns `true` if (top level) `ident` in `module_ast` is `pub` and can be accessed from
// another module, `false` otherwise.
fn (mut c Cat) module_symbol_access(module_ast &ast.AST, ident string) bool {
	c.scan_module_access(module_ast)
	key := '${module_ast.scope_id}.${ident}'
	if key !in c.pub_decls {
		return true
	}
	if c.pub_decls[key] {
		return true
	}
	return key in c.alias_exposed
}

// is_module_top_level_decl returns `true` if `ident` is a top level declaration in `module_ast`.
fn (mut c Cat) is_module_top_level_decl(module_ast &ast.AST, ident string) bool {
	c.scan_module_access(module_ast)
	return '${module_ast.scope_id}.${ident}' in c.pub_decls
}

// ident_is_object returns `true` if `ident` resolves to a type object from scope `key`.
fn (c &Cat) ident_is_object(ident string, key ScopeKey) bool {
	obj, _ := c.facts.find_object(ident, key)
	return obj != none
}

// scan_module_access caches the (`pub`) access modifier of all top-level declarations in `module_ast`.
fn (mut c Cat) scan_module_access(module_ast &ast.AST) {
	mod_scope := module_ast.scope_id
	if mod_scope in c.pub_scanned {
		return
	}
	c.pub_scanned[mod_scope] = true
	for stmt_id in module_ast.body {
		c.scan_access_modifiers(module_ast, stmt_id, mod_scope)
	}
	// pub polymorphic templates (`collect_poly_templates`)
	for _, tmpl in c.poly_templates {
		if tmpl.scope_id == mod_scope && !tmpl.is_method {
			c.pub_decls['${mod_scope}.${tmpl.ident}'] = tmpl.is_pub
		}
	}
	for _, pt in c.poly_types {
		if pt.scope_id == mod_scope {
			c.pub_decls['${mod_scope}.${pt.ident}'] = pt.is_pub
		}
	}
}

fn (mut c Cat) scan_access_modifiers(module_ast &ast.AST, stmt_id ast.StmtId, mod_scope string) {
	stmt := module_ast.stmt(stmt_id)
	match stmt {
		ast.DeclStmt {
			val := module_ast.expr(stmt.value)
			if val is ast.FnExpr && val.is_method {
				return
			}
			// `$foreign` symbols are /should never be exported. They must be wrapped in a W function
			c.pub_decls['${mod_scope}.${stmt.ident}'] = if stmt.foreign != none {
				false
			} else {
				stmt.is_pub
			}
		}
		ast.UnionOrStructDeclStmt {
			c.pub_decls['${mod_scope}.${stmt.ident}'] = stmt.is_pub
			if stmt.attributes.has(w.c_attr_foreign) {
				c.alias_exposable['${mod_scope}.${stmt.ident}'] = true
			}
		}
		ast.EnumDeclStmt {
			c.pub_decls['${mod_scope}.${stmt.ident}'] = stmt.is_pub
			if stmt.attributes.has(w.c_attr_foreign) {
				c.alias_exposable['${mod_scope}.${stmt.ident}'] = true
			}
		}
		ast.AliasDeclStmt {
			c.pub_decls['${mod_scope}.${stmt.ident}'] = stmt.is_pub
			if stmt.is_pub {
				target := '${mod_scope}.${stmt.target_type.ident()}'
				if target !in c.alias_exposed {
					c.alias_exposed[target] = stmt.ident
				}
			}
		}
		ast.CompTimeStmt {
			c.scan_access_modifiers(module_ast, stmt.stmt, mod_scope)
		}
		ast.BlockStmt {
			for sid in stmt.body {
				c.scan_access_modifiers(module_ast, sid, mod_scope)
			}
		}
		else {}
	}
}

// check_symbol_access errors when a `pub` declaration exposes/leaks a private (missing `pub`) within the same module.
fn (mut c Cat) check_symbol_access(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if code_ast.type != .module {
		return
	}
	c.scan_module_access(code_ast)
	mod_scope := code_ast.scope_id
	mut exposed_by := map[string]string{}
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.DeclStmt {
				if !stmt.is_pub {
					continue
				}
				val := code_ast.expr(stmt.value)
				if val is ast.FnExpr {
					for i, p in val.params {
						if val.is_method && i == 0 {
							continue
						}
						c.check_symbol_access_leak_type(mut code_ast, mod_scope, p.type,
							stmt.pos, stmt.ident)
					}
					if rt := val.return_type {
						c.check_symbol_access_leak_type(mut code_ast, mod_scope, rt, stmt.pos,
							stmt.ident)
					}
				} else if !stmt.type_hint.is_unknown() {
					c.check_symbol_access_leak_type(mut code_ast, mod_scope, stmt.type_hint,
						stmt.pos, stmt.ident)
				}
			}
			ast.UnionOrStructDeclStmt {
				if !stmt.is_pub {
					continue
				}
				for field in stmt.fields {
					c.check_symbol_access_leak_type(mut code_ast, mod_scope, field.type,
						stmt.pos, stmt.ident)
				}
			}
			ast.AliasDeclStmt {
				if !stmt.is_pub {
					continue
				}
				target_ident := stmt.target_type.ident()
				target := '${mod_scope}.${target_ident}'
				private := target in c.pub_decls && !c.pub_decls[target]
				if !private || target !in c.alias_exposable {
					c.check_symbol_access_leak_type(mut code_ast, mod_scope, stmt.target_type,
						stmt.pos, stmt.ident)
					continue
				}
				if first := exposed_by[target] {
					code_ast.errors << w.make_error(.cat, '`${target_ident}` is already exposed by `${w.c_keyword_alias_ident} ${first}`',
						pos:     stmt.pos
						details: w.Details{
							text: 'module is only allowed to expose type `pub ${w.c_keyword_alias_ident}` once. Use `${first}`'
						}
					)
					continue
				}
				exposed_by[target] = stmt.ident
			}
			else {}
		}
	}
}

fn (mut c Cat) check_symbol_access_leak_type(mut code_ast ast.AST, mod_scope string, t types.Type, pos w.Pos, owner string) {
	ident := t.ident()
	if ident == '' {
		return
	}
	key := '${mod_scope}.${ident}'
	if key in c.pub_decls && !c.pub_decls[key] {
		code_ast.errors << w.make_error(.cat, '`pub` declaration `${owner}` exposes private type `${ident}`. Mark `${ident}` as `pub` too',
			pos: pos
		)
	}
}

// record_alias_method records a `.method` access on an `alias`
fn (mut c Cat) record_alias_method(ast_scope_id string, id ast.ExprId, alias_type types.Type, ident string, parent_scope_id string, key ScopeKey) bool {
	alias_scope_id := c.facts.scope_id_of(alias_type, key) or { return false }
	alias_scope := c.facts.find_scope(ScopeKey.from_id(alias_scope_id)) or { return false }
	obj := alias_scope.find(ident) or { return false }
	if obj.type() !is types.FnType {
		return false
	}
	method_scope_id := '${alias_scope_id}.${ident}'
	c.facts.access_table.set_access(ast_scope_id, id, Access{
		kind:            .method
		parent_scope_id: parent_scope_id
		target_scope_id: method_scope_id
		contrib:         Usage{
			references: 1
		}
		type_scope_id:   alias_scope_id
		method_scope_id: method_scope_id
	})
	return true
}

// classify_member_access classifies access for `expr.ident` on `resolved`.
fn (mut c Cat) classify_member_access(mut code_ast ast.AST, id ast.ExprId, expr ast.MemberExpr, resolved types.Type, def_type types.Type, receiver_type types.Type, key ScopeKey) {
	method_def_type := if receiver_type is types.Alias { resolved } else { def_type }
	match resolved {
		types.Struct {
			if resolved.has_field(expr.ident) {
				c.record_field(mut code_ast, id, def_type, expr, key, w.Type.unknown)
				return
			}
			c.record_method(mut code_ast, id, receiver_type, method_def_type, expr, key)
		}
		types.Union {
			if resolved.has_field(expr.ident) {
				ft := resolved.get_field_type(expr.ident).unwrap_alias()
				reinterpret_type := if ft is types.Primitive { ft.type } else { w.Type.unknown }
				c.record_field(mut code_ast, id, def_type, expr, key, reinterpret_type)
				return
			}
			c.record_method(mut code_ast, id, receiver_type, method_def_type, expr, key)
		}
		types.Enum {
			c.record_method(mut code_ast, id, receiver_type, method_def_type, expr, key)
		}
		types.Primitive {
			// primitives have no fields but member access could be a builtin method (e.g. `b.to_lower()`).
			c.try_record_method(mut code_ast, id, def_type, expr, key)
		}
		types.Array, types.FixedArray {
			// generated (or user space) `[]T` method like `str()`
			if method_scope_id := c.facts.scope_id_of_user_array_method(key, c.concrete_container_ident(resolved,
				key), expr.ident)
			{
				c.record_container_method(code_ast.scope_id, id, expr, method_scope_id)
				return
			}
			c.check_builtin_container_member(mut code_ast, expr, resolved, receiver_type,
				w.c_builtin_array_ident, key)
		}
		types.Map {
			if method_scope_id := c.facts.scope_id_of_user_map_method(key, c.concrete_container_ident(resolved,
				key), expr.ident)
			{
				c.record_container_method(code_ast.scope_id, id, expr, method_scope_id)
				return
			}
			c.check_builtin_container_member(mut code_ast, expr, resolved, receiver_type,
				w.c_builtin_map_ident, key)
		}
		else {}
	}
}

// check_builtin_container_member checks that `expr.ident` is a field or method of the builtin `builtin_ident` struct.
fn (mut c Cat) check_builtin_container_member(mut code_ast ast.AST, expr ast.MemberExpr, resolved types.Type, receiver_type types.Type, builtin_ident string, key ScopeKey) {
	if expr.ident == '' || expr.ident == w.c_str_method {
		return
	}
	if resolved is types.FixedArray {
		if expr.ident == 'len' {
			return
		}
	} else {
		found, type_scope := c.facts.find_type(builtin_ident, ScopeKey.from_id(w.c_global_ident))
		builtin_type := found or { return }
		if builtin_type is types.Struct && builtin_type.has_field(expr.ident) {
			return
		}
		if method_scope := c.facts.find_scope(ScopeKey.from_id('${type_scope.name}.${builtin_ident}')) {
			if method_scope.find(expr.ident) != none {
				return
			}
		}
	}
	code_ast.errors << w.make_error(.cat, 'type ${c.member_type_name(receiver_type, key)} has no field or method `${expr.ident}`',
		pos: expr.pos
	)
}

// member_type_name returns `tid` (quoted).
fn (c &Cat) member_type_name(t types.Type, key ScopeKey) string {
	if t is types.Alias {
		return '`${t.ident()}` (alias of `${c.facts.resolve_type(t, key, alias: true, ptr: false).ident()}`)'
	}
	return '`${t.ident()}`'
}

// record_container_method records a `.method` access on an array/map receiver.
fn (mut c Cat) record_container_method(scope_id string, id ast.ExprId, expr ast.MemberExpr, method_scope_id string) {
	c.facts.access_table.set_access(scope_id, id, Access{
		kind:            .method
		parent_scope_id: expr.scope_id
		target_scope_id: method_scope_id
		contrib:         Usage{
			references: 1
		}
		method_scope_id: method_scope_id
	})
}

// record_field records a `.field` access.
// `reinterpret_type` is used to have identical bits with C
fn (mut c Cat) record_field(mut code_ast ast.AST, id ast.ExprId, def_type types.Type, expr ast.MemberExpr, key ScopeKey, reinterpret_type w.Type) {
	scope_id := c.facts.scope_id_of(def_type, key) or {
		panic('(${@FILE_LINE}) cannot locate defining scope of type `${def_type.ident()}` for field `${expr.ident}`')
	}
	c.facts.access_table.set_access(code_ast.scope_id, id, Access{
		kind:             .field
		parent_scope_id:  expr.scope_id
		type_scope_id:    scope_id
		reinterpret_type: reinterpret_type
	})
}

// record_method records a `.method` access for `expr.ident`.
fn (mut c Cat) record_method(mut code_ast ast.AST, id ast.ExprId, receiver_type types.Type, def_type types.Type, expr ast.MemberExpr, key ScopeKey) {
	if c.try_record_method(mut code_ast, id, def_type, expr, key) {
		return
	}
	if expr.dyn_ident != ast.c_nothing {
		code_ast.errors << w.make_error(.cat, 'dynamic member access `.\$(<expr>)` could not be resolved at compile time',
			pos:     expr.pos
			details: w.Details{
				text: '`.\$(<expr>)` is only supported inside `\$for`'
			}
		)
		return
	}
	code_ast.errors << w.make_error(.cat, 'type ${c.member_type_name(receiver_type, key)} has no field or method `${expr.ident}`',
		pos: expr.pos
	)
}

// try_record_method records a `.method` access and returns `true` on success, `false` otherwise.
fn (mut c Cat) try_record_method(mut code_ast ast.AST, id ast.ExprId, def_type types.Type, expr ast.MemberExpr, key ScopeKey) bool {
	if expr.ident == '' {
		return false
	}
	scope_id := c.facts.scope_id_of(def_type, key) or { return false }
	mut owner_scope_id := ''
	if type_scope := c.facts.find_scope(ScopeKey.from_id(scope_id)) {
		if _ := type_scope.find(expr.ident) {
			owner_scope_id = scope_id
		}
	}
	if owner_scope_id == '' {
		// method declared *outside* the scope of its receiver type...
		owner_scope_id = c.facts.scope_id_of_outside_method(key, def_type.ident(ptr: false),
			expr.ident) or { return false }
	}
	method_scope_id := '${owner_scope_id}.${expr.ident}'
	c.facts.access_table.set_access(code_ast.scope_id, id, Access{
		kind:            .method
		parent_scope_id: expr.scope_id
		target_scope_id: method_scope_id
		contrib:         Usage{
			references: 1
		}
		type_scope_id:   scope_id
		method_scope_id: method_scope_id
	})
	return true
}

// record_call records a `CallExpr`.
fn (mut c Cat) record_call(mut code_ast ast.AST, id ast.ExprId, expr ast.CallExpr, contrib Usage) {
	callee := code_ast.expr(expr.callee)
	key := ScopeKey.from_id(expr.scope_id)
	match callee {
		ast.IdentExpr {
			type_opt, scope := c.facts.find_type(callee.value, key, skip_type_scopes: true)
			if t := type_opt {
				if t is types.FnType {
					target := '${scope.name}.${callee.value}'
					c.facts.access_table.set_access(code_ast.scope_id, id, Access{
						kind:            .fn_call
						parent_scope_id: expr.scope_id
						target_scope_id: target
						contrib:         contrib
					})
				} else if t is types.Struct || t is types.Union {
					kind := if t is types.Union { 'union' } else { 'struct' }
					c.error_type(mut code_ast, '`${callee.value}(...)` is not a cast, `${callee.value}` is a ${kind} type',
						pos:     callee.pos
						details: w.Details{
							text: 'use `&${callee.value}(<ptr>)` to reinterpret a pointer, or `${callee.value}{...}` to construct a value'
						}
					)
				}
			}
		}
		ast.MemberExpr {
			c.record_call_member(mut code_ast, id, expr, callee, key, contrib)
		}
		ast.FnExpr {
			type_opt, scope := c.facts.find_type(callee.ident, key)
			if t := type_opt {
				if t is types.FnType {
					target := '${scope.name}.${callee.ident}'
					c.facts.access_table.set_access(code_ast.scope_id, id, Access{
						kind:            .fn_call
						parent_scope_id: expr.scope_id
						target_scope_id: target
						contrib:         Usage{
							references: 1
						}
					})
				}
			}
		}
		ast.CallExpr, ast.GroupExpr, ast.IndexExpr {}
		ast.MarkExpr {
			if callee.kind != .deleted {
				panic('${@FILE_LINE} unexpected callee mark ${callee.kind}')
			}
		}
		else {
			panic('${@FILE_LINE} unexpected callee ${callee.type_name()}')
		}
	}
}

// check_field_call checks if a field is called as a method.
fn (mut c Cat) check_field_call(mut code_ast ast.AST, callee ast.MemberExpr, key ScopeKey) {
	field_type := c.infer_type_from_expr(code_ast, key, callee) or { return }
	if !c.facts.resolve_type(field_type, key, alias: true).is_value_type() {
		return
	}
	left_type := c.infer_type_from_expr(code_ast, key, code_ast.expr(callee.left)) or { return }
	left := c.facts.resolve_type(left_type, key)
	if type_scope_id := c.facts.scope_id_of(left, key) {
		if type_scope := c.facts.find_scope(ScopeKey.from_id(type_scope_id)) {
			if _ := type_scope.find(callee.ident) {
				// the checker reports the method shadowing the field
				return
			}
		}
	}
	code_ast.errors << w.make_error(.cat, '`${callee.ident}` is a field of ${c.member_type_name(left,
		key)}, not a method',
		pos:     callee.pos
		details: w.Details{
			text: 'remove the `()` to access the field'
		}
	)
}

fn (mut c Cat) record_call_member(mut code_ast ast.AST, id ast.ExprId, expr ast.CallExpr, callee ast.MemberExpr, key ScopeKey, contrib Usage) {
	if callee.ident == w.c_str_method {
		if left_type := c.infer_type_from_expr(code_ast, key, code_ast.expr(callee.left)) {
			resolved := c.facts.resolve_type(left_type, key, ptr: false, alias: true)
			if !resolved.is_ref() && !left_type.is_ref() && resolved.unwrap_alias() is types.String {
				// NOTE: `fn (it string) str(...)` is not allowed since it shadows the `string.str` *field*. Calling `str()` on a `string` is an error.
				code_ast.errors << w.make_error(.cat, '`string` has no `${w.c_str_method}()` method, a `string` needs no string conversion',
					pos:     callee.pos
					details: w.Details{
						text: 'use `.clone(<allocator>)` if you need a copy of the string'
					}
				)
				return
			}
		}
	}
	if mem_access := c.facts.access_table.access_of(code_ast.scope_id, expr.callee) {
		if mem_access.kind == .method {
			c.facts.access_table.set_access(code_ast.scope_id, id, Access{
				kind:            .fn_call
				parent_scope_id: expr.scope_id
				target_scope_id: mem_access.method_scope_id
				contrib:         contrib
			})
		}
		if mem_access.kind == .field {
			c.check_field_call(mut code_ast, callee, key)
		}
		// .field / .enum_value is currently skipped
		return
	}
	callee_left := code_ast.expr(callee.left)
	match callee_left {
		ast.IdentExpr {
			ident_left := callee_left.value
			if module_ast := c.facts.module_ast_of(ident_left, key) {
				// Module call `mod.f(...)`
				module_id := module_ast.scope_id
				type_opt, _ := c.facts.find_type(callee.ident, ScopeKey.from_id(module_id))
				if t := type_opt {
					if t is types.FnType {
						target := '${module_id}.${callee.ident}'
						c.facts.access_table.set_access(code_ast.scope_id, id, Access{
							kind:            .fn_call
							parent_scope_id: expr.scope_id
							target_scope_id: target
							contrib:         contrib
						})
					}
				}
				return
			}
			var_opt, _ := c.facts.find_var(ident_left, key)
			if v := var_opt {
				mut resolved := c.facts.resolve_type(v.type, key)
				ref_kept := c.facts.resolve_type(v.type, key, ptr: false)
				if ref_kept.is_ref() {
					base := ref_kept.with_refs(0)
					if base is types.Primitive || base is types.Void {
						resolved = ref_kept
					}
				}
				if resolved is types.Alias {
					if info := c.facts.resolve_member(resolved, callee.ident, key) {
						if info.kind == .method {
							c.facts.access_table.set_access(code_ast.scope_id, id, Access{
								kind:            .fn_call
								parent_scope_id: expr.scope_id
								target_scope_id: info.method_scope_id
								contrib:         contrib
							})
							return
						}
					}
					unwrapped := c.facts.resolve_type(resolved, key, alias: true)
					if unwrapped is types.Alias {
						panic('${@FILE_LINE} unexpected code path for alias `${ident_left}.${callee.ident}()` (${resolved.debug()})')
					}
					c.record_call_builtin(code_ast.scope_id, id, expr.scope_id, unwrapped,
						key, callee.ident, contrib)
					return
				}
				c.record_call_builtin(code_ast.scope_id, id, expr.scope_id, resolved,
					key, callee.ident, contrib)
			}
		}
		ast.ContextExpr {
			// `context.method()`
			type_opt, type_scope := c.facts.find_type(w.c_builtin_context_ident, ScopeKey.from_id(w.c_global_ident))
			if type_opt != none {
				target := '${type_scope.name}.${w.c_builtin_context_ident}.${callee.ident}'
				c.facts.access_table.set_access(code_ast.scope_id, id, Access{
					kind:            .fn_call
					parent_scope_id: expr.scope_id
					target_scope_id: target
					contrib:         contrib
				})
			}
		}
		ast.BasicLitExpr {
			lit_type := c.infer_type(code_ast, callee_left) or { return }.default_type()
			c.record_call_builtin(code_ast.scope_id, id, expr.scope_id, lit_type, key,
				callee.ident, contrib)
		}
		// `<expr>.method()` where the receiver is a call result (`f(...).method()`), a field,
		// an index, a group or a cast.
		ast.CallExpr, ast.MemberExpr, ast.IndexExpr, ast.GroupExpr, ast.CastExpr {
			recv_type := c.infer_type_from_expr(code_ast, key, callee_left) or { return }
			resolved := c.facts.resolve_type(recv_type, key)
			if resolved is types.Alias {
				if info := c.facts.resolve_member(resolved, callee.ident, key) {
					if info.kind == .method {
						c.facts.access_table.set_access(code_ast.scope_id, id, Access{
							kind:            .fn_call
							parent_scope_id: expr.scope_id
							target_scope_id: info.method_scope_id
							contrib:         contrib
						})
						return
					}
				}
				unwrapped := c.facts.resolve_type(resolved, key, alias: true)
				c.record_call_builtin(code_ast.scope_id, id, expr.scope_id, unwrapped,
					key, callee.ident, contrib)
			} else if resolved is types.Struct || resolved is types.Union || resolved is types.Enum {
				type_opt, type_scope := c.facts.find_type(resolved.ident(), key,
					module_scopes: true
				)
				if type_opt != none {
					target := '${type_scope.name}.${resolved.ident()}.${callee.ident}'
					c.facts.access_table.set_access(code_ast.scope_id, id, Access{
						kind:            .fn_call
						parent_scope_id: expr.scope_id
						target_scope_id: target
						contrib:         contrib
					})
				}
			} else {
				c.record_call_builtin(code_ast.scope_id, id, expr.scope_id, resolved,
					key, callee.ident, contrib)
			}
		}
		else {}
	}
}

// record_call_builtin handles method calls whose receiver is a builtin type.
fn (mut c Cat) record_call_builtin(ast_scope_id string, id ast.ExprId, parent_scope_id string, resolved types.Type, key ScopeKey, callee_ident string, contrib Usage) {
	if resolved is types.Primitive {
		if resolved.type !in w.c_typed_primitives {
			return
		}
		target := '${w.c_global_ident}.${resolved.ident()}.${callee_ident}'
		c.facts.access_table.set_access(ast_scope_id, id, Access{
			kind:            .fn_call
			parent_scope_id: parent_scope_id
			target_scope_id: target
			contrib:         contrib
		})
		return
	}
	if resolved.is_ref() {
		base := resolved.with_refs(0)
		if base is types.Primitive || base is types.Void {
			target := '${w.c_global_ident}.${resolved.method_receiver_ident()}.${callee_ident}'
			c.facts.access_table.set_access(ast_scope_id, id, Access{
				kind:            .fn_call
				parent_scope_id: parent_scope_id
				target_scope_id: target
				contrib:         contrib
			})
			return
		}
	}
	if resolved is types.Array || resolved is types.FixedArray {
		if method_scope_id := c.facts.scope_id_of_user_array_method(key, c.concrete_container_ident(resolved,
			key), callee_ident)
		{
			c.facts.access_table.set_access(ast_scope_id, id, Access{
				kind:            .fn_call
				parent_scope_id: parent_scope_id
				target_scope_id: method_scope_id
				contrib:         contrib
			})
			return
		}
		if resolved is types.FixedArray {
			return
		}
	}
	if resolved is types.Map {
		if method_scope_id := c.facts.scope_id_of_user_map_method(key, c.concrete_container_ident(resolved,
			key), callee_ident)
		{
			c.facts.access_table.set_access(ast_scope_id, id, Access{
				kind:            .fn_call
				parent_scope_id: parent_scope_id
				target_scope_id: method_scope_id
				contrib:         contrib
			})
			return
		}
	}
	builtin_ident := match resolved {
		types.Array { w.c_builtin_array_ident }
		types.Map { w.c_builtin_map_ident }
		types.String { w.c_builtin_string_ident }
		types.Rune { w.c_builtin_rune_ident }
		else { return }
	}
	type_opt, type_scope := c.facts.find_type(builtin_ident, ScopeKey.from_id(w.c_global_ident))
	if type_opt != none {
		method_scope := c.facts.find_scope(ScopeKey.from_id('${type_scope.name}.${builtin_ident}')) or {
			return
		}
		if method_scope.find(callee_ident) == none {
			return
		}
		target := '${type_scope.name}.${builtin_ident}.${callee_ident}'
		c.facts.access_table.set_access(ast_scope_id, id, Access{
			kind:            .fn_call
			parent_scope_id: parent_scope_id
			target_scope_id: target
			contrib:         contrib
		})
	}
}

fn (mut c Cat) record_ref_ident(ast_scope_id string, id ast.ExprId, expr ast.IdentExpr) {
	key := ScopeKey.from_id(expr.scope_id())
	obj_opt, scope := c.facts.find_object(expr.value, key)
	obj := obj_opt or { return }
	if obj is types.Type {
		if obj is types.FnType {
			target := '${scope.name}.${expr.value}'
			c.facts.access_table.set_access(ast_scope_id, id, Access{
				kind:            .fn_ref
				parent_scope_id: expr.scope_id
				target_scope_id: target
				contrib:         Usage{
					references: 1
				}
			})
		}
		return
	}
	if obj is types.Var {
		if scope.name !in c.const_scopes {
			return
		}
		target := '${scope.name}.${expr.value}'
		if target in c.const_keys {
			c.facts.access_table.set_access(ast_scope_id, id, Access{
				kind:            .const_ref
				parent_scope_id: expr.scope_id
				target_scope_id: target
				contrib:         Usage{
					references: 1
				}
			})
		}
	}
}

fn (mut c Cat) collect_const_keys(code_ast &ast.AST) {
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		if stmt is ast.DeclStmt {
			value := code_ast.expr(stmt.value)
			module_call := value is ast.CallExpr && code_ast.type == .module
				&& stmt.hints.has(.const)
			if value is ast.BasicLitExpr || value is ast.ArrayInitExpr || module_call {
				c.const_keys['${stmt.scope_id}.${stmt.ident}'] = true
				c.const_scopes[stmt.scope_id] = true
			}
		}
	}
}
