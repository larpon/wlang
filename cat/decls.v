// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.facts as _ { Facts, ModuleFacts }

struct Decls {
mut:
	poly_templates            map[string]PolyTemplate    // key: template decl `<scope_id>.<ident>` -> extracted `$T` fn template
	poly_template_idents      map[string]bool            // key: template fn ident -> `$T` template with that fn ident exists
	has_method_poly_templates bool                       // some `$T` template is a method
	poly_types                map[string]PolyType        // key: decl `<scope_id>.<ident>` -> extracted `.<...>` struct/union/enum template
	shadow_methods            map[string]bool            // key: `<scope_id>.<Alias>.<method>` -> registered with `@[shadow]`
	op_method_decls           map[string]w.Pos           // key: `<scope_id>.<Type>.<operator>` -> first decl position
	user_op_idents            map[string]map[string]bool // key: receiver type ident -> operator lexeme -> user operator method defined
	poly_instances            map[string]PolyInstance    // key: (mangled) instance ident (e.g. `Box_int`) -> its template fqi + args
	pub_decls                 map[string]bool            // key: decl `<scope_id>.<ident>` -> is_pub (`$foreign` always `false`)
	pub_scanned               map[string]bool            // key: module scope_id -> top level decls already scanned
	alias_exposable           map[string]bool            // key: `<scope_id>.<ident>` of a type allowed to be aliased via `pub alias`
	alias_exposed             map[string]string          // key: `<scope_id>.<ident>` -> `pub alias` exposing it
}

fn (mut d Decls) merge(src &Decls) {
	for fqi, template in src.poly_templates {
		if fqi !in d.poly_templates {
			d.poly_templates[fqi] = template.own_maps()
		}
	}
	for ident, _ in src.poly_template_idents {
		d.poly_template_idents[ident] = true
	}
	d.has_method_poly_templates = d.has_method_poly_templates || src.has_method_poly_templates
	for fqi, poly_type in src.poly_types {
		if fqi !in d.poly_types {
			d.poly_types[fqi] = poly_type.own_maps()
		}
	}
	for key, _ in src.shadow_methods {
		d.shadow_methods[key] = true
	}
	for key, pos in src.op_method_decls {
		if key !in d.op_method_decls {
			d.op_method_decls[key] = pos
		}
	}
	for type_ident, operators in src.user_op_idents {
		for op, _ in operators {
			d.user_op_idents[type_ident][op] = true
		}
	}
	for mangled, instance in src.poly_instances {
		if mangled !in d.poly_instances {
			d.poly_instances[mangled] = instance
		}
	}
	for key, is_pub in src.pub_decls {
		if key !in d.pub_decls {
			d.pub_decls[key] = is_pub
		}
	}
	for mod_scope, _ in src.pub_scanned {
		d.pub_scanned[mod_scope] = true
	}
	for key, _ in src.alias_exposable {
		d.alias_exposable[key] = true
	}
	for target, alias_ident in src.alias_exposed {
		if target !in d.alias_exposed {
			d.alias_exposed[target] = alias_ident
		}
	}
}

fn (mut d Decls) free_maps() {
	unsafe {
		d.poly_templates.free()
		d.poly_template_idents.free()
		d.poly_types.free()
		d.shadow_methods.free()
		d.op_method_decls.free()
		for _, mut operators in d.user_op_idents {
			operators.free()
		}
		d.user_op_idents.free()
		d.poly_instances.free()
		d.pub_decls.free()
		d.pub_scanned.free()
		d.alias_exposable.free()
		d.alias_exposed.free()
	}
}

fn (mut d Decls) free() {
	unsafe {
		for _, mut template in d.poly_templates {
			template.baked.free()
			template.src.free()
		}
		for _, mut poly_type in d.poly_types {
			poly_type.baked.free()
			poly_type.poly_params.free()
			poly_type.src.free()
		}
		for _, mut instance in d.poly_instances {
			instance.args.free()
		}
	}
	d.free_maps()
}

// own_maps returns `t` with a clone of `baked`.
fn (t PolyTemplate) own_maps() PolyTemplate {
	return PolyTemplate{
		...t
		baked: t.baked.clone()
	}
}

// own_maps returns `t` with a clone of `baked`.
fn (t PolyType) own_maps() PolyType {
	return PolyType{
		...t
		baked: t.baked.clone()
	}
}

@[heap]
struct ModuleImportResult {
	alias string
mut:
	ast      ast.AST
	facts    ModuleFacts
	decls    Decls               // the declarations of the module (they are in `Cat.decls` too, see `Cat.module_imports`)
	temp_ids map[string]int      // key: AST scope id -> id of next temp ident
	imports  map[string][]string // the `$import` graph edges (`Cat.module_solver`) of the module
}

fn (mut c Cat) mi_add_poly_template(fqi string, template PolyTemplate, decl_ident string, fn_expr ast.FnExpr) {
	c.decls.add_poly_template(fqi, template, decl_ident, fn_expr)
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.decls.add_poly_template(fqi, template.own_maps(), decl_ident, fn_expr)
	}
}

fn (mut d Decls) add_poly_template(fqi string, template PolyTemplate, decl_ident string, fn_expr ast.FnExpr) {
	d.poly_templates[fqi] = template
	d.poly_template_idents[decl_ident] = true
	d.poly_template_idents[fn_expr.ident] = true
	if fn_expr.is_method {
		d.has_method_poly_templates = true
	}
}

fn (mut c Cat) mi_add_poly_type(fqi string, poly_type PolyType) {
	c.decls.poly_types[fqi] = poly_type
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.decls.poly_types[fqi] = poly_type.own_maps()
	}
}

fn (mut c Cat) mi_add_shadow_method(key string) {
	c.decls.shadow_methods[key] = true
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.decls.shadow_methods[key] = true
	}
}

fn (mut c Cat) mi_add_op_method_decl(key string, pos w.Pos) {
	c.decls.op_method_decls[key] = pos
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.decls.op_method_decls[key] = pos
	}
}

fn (mut c Cat) mi_add_user_op(type_ident string, op string) {
	c.decls.user_op_idents[type_ident][op] = true
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.decls.user_op_idents[type_ident][op] = true
	}
}

fn (mut c Cat) mi_set_poly_template(fqi string, template PolyTemplate) {
	c.decls.poly_templates[fqi] = template
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		if fqi in result.decls.poly_templates {
			result.decls.poly_templates[fqi] = template.own_maps()
		}
	}
}

fn (mut c Cat) mi_set_poly_type(fqi string, poly_type PolyType) {
	c.decls.poly_types[fqi] = poly_type
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		if fqi in result.decls.poly_types {
			result.decls.poly_types[fqi] = poly_type.own_maps()
		}
	}
}

fn (mut c Cat) mi_set_poly_instance(mangled string, instance PolyInstance) {
	c.decls.poly_instances[mangled] = instance
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.decls.poly_instances[mangled] = instance
	}
}

fn (mut c Cat) mi_delete_poly_instance(mangled string) {
	c.decls.poly_instances.delete(mangled)
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.decls.poly_instances.delete(mangled)
	}
}

fn (mut c Cat) mi_set_pub_decl(key string, is_pub bool) {
	c.decls.pub_decls[key] = is_pub
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.decls.pub_decls[key] = is_pub
	}
}

fn (mut c Cat) mi_set_pub_scanned(mod_scope string) {
	c.decls.pub_scanned[mod_scope] = true
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.decls.pub_scanned[mod_scope] = true
	}
}

fn (mut c Cat) mi_set_alias_exposable(key string) {
	c.decls.alias_exposable[key] = true
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.decls.alias_exposable[key] = true
	}
}

fn (mut c Cat) mi_set_alias_exposed(target string, alias_ident string) {
	c.decls.alias_exposed[target] = alias_ident
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.decls.alias_exposed[target] = alias_ident
	}
}

// temp_id returns the id of next temp ident in `code_ast`. Temp idents are unique per AST.
fn (mut c Cat) temp_id(code_ast &ast.AST) int {
	id := c.temp_ids[code_ast.scope_id]
	c.temp_ids[code_ast.scope_id] = id + 1
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		result.temp_ids[code_ast.scope_id] = id + 1
	}
	return id
}

// mi_add_module_import_deps adds `$import` of module `to` by `from` to module graph.
fn (mut c Cat) mi_add_module_import_deps(from string, to string) {
	c.module_solver.add_once(from, [to])
	if c.module_imports.len > 0 {
		mut result := c.module_imports.last()
		if to !in result.imports[from] {
			result.imports[from] << to
		}
	}
}

// facts_for_module_import returns new `Facts` to import a module with, holding the scopes of the merged modules and `builtin`.
fn (mut c Cat) facts_for_module_import() &Facts {
	mut facts := Facts.new()
	facts.env = c.facts.env
	facts.copy_inputs_from(c.facts)
	facts.modules = c.facts.modules.clone()
	facts.ast_stats = c.facts.ast_stats.clone()
	facts.module_scopes = c.facts.module_scopes.clone()
	c.transfer_scopes(mut facts)
	return facts
}

// finalize_module_import finalizes the parsed module `module_ast` of `alias` with the `facts` it was parsed with and returns
// the import result. `facts` is freed.
fn (mut c Cat) finalize_module_import(alias string, module_ast ast.AST, facts &Facts) !&ModuleImportResult {
	mut result := &ModuleImportResult{
		alias: alias
		ast:   module_ast
	}
	c.module_imports << result
	defer {
		c.module_imports.pop()
	}
	c.comptime_finalize_module(mut result.ast, facts) or {
		c.facts.copy_inputs_from(facts)
		unsafe { free(facts) }
		return err
	}
	result.facts = facts.module_facts(c.facts, alias)
	unsafe { free(facts) }
	return result
}

// merge_module_import adds the import result `result` to the CAT.
fn (mut c Cat) merge_module_import(mut result ModuleImportResult, module_file string) ! {
	saved_outer_key := c.facts.key
	c.facts.apply_module_import(result.facts, result.alias) or {
		return error('(${@FILE_LINE}) error in \$import "${module_file}" while merging facts: ${err.msg()}')
	}
	c.facts.default_key()
	if saved_outer_key.components() >= 1 {
		c.facts.key = saved_outer_key
	}
	c.facts.modules[result.alias] = result.ast
	c.add_module_import_result(result)
	if c.module_imports.len > 0 {
		// a module imported while importing another module is part of that module's result
		mut outer := c.module_imports.last()
		outer.add(result)
	}
	result.decls.free_maps()
}

// add_module_import_result adds the CAT state of the import result `result` to `c`.
fn (mut c Cat) add_module_import_result(result &ModuleImportResult) {
	c.decls.merge(result.decls)
	for scope_id, next in result.temp_ids {
		if next > c.temp_ids[scope_id] {
			c.temp_ids[scope_id] = next
		}
	}
	for from, to in result.imports {
		c.module_solver.add_once(from, to)
	}
}

// add adds the CAT state of the result `inner` of an import made while importing `r`'s module to `r`.
fn (mut r ModuleImportResult) add(inner &ModuleImportResult) {
	r.decls.merge(inner.decls)
	for scope_id, next in inner.temp_ids {
		if next > r.temp_ids[scope_id] {
			r.temp_ids[scope_id] = next
		}
	}
	for from, to in inner.imports {
		for module_id in to {
			if module_id !in r.imports[from] {
				r.imports[from] << module_id
			}
		}
	}
}
