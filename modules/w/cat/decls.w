// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Ports the host's `cat/decls.v`.
$import mem
$import w
$import w.ast
$import w.dag
$import w.facts

pub struct Decls {
	poly_templates            #[string]&PolyTemplate // key: template decl `<scope_id>.<ident>` -> extracted `$T` fn template
	poly_template_idents      #[string]bool // key: template fn ident -> `$T` template with that fn ident exists
	has_method_poly_templates bool // some `$T` template is a method
	poly_types                #[string]&PolyType // key: decl `<scope_id>.<ident>` -> extracted `.<...>` struct/union/enum template
	shadow_methods            #[string]bool // key: `<scope_id>.<Alias>.<method>` -> registered with `@[shadow]`
	op_method_decls           #[string]w.Pos // key: `<target scope>.<operator>` -> where it was declared
	user_op_idents            #[string]#[string]bool // key: receiver type ident -> operator lexeme -> user operator method defined
	poly_instances            #[string]PolyInstance // key: (mangled) instance ident (e.g. `Box_int`) -> its template fqi + args
	pub_decls                 #[string]bool // key: `<mod scope>.<ident>` -> declared `pub`
	pub_scanned               #[string]bool // module scopes already scanned
	alias_exposed             #[string]string // key: `<mod scope>.<wrapped ident>` -> exposing alias ident
	alias_exposable           #[string]bool // key: `<mod scope>.<ident>` -> `@[foreign]` type a `pub alias` may expose
}

fn make_decls(al mem.Allocator) Decls {
	return Decls{
		poly_templates:       #[string]&PolyTemplate{@allocator: al}
		poly_template_idents: #[string]bool{@allocator: al}
		poly_types:           #[string]&PolyType{@allocator: al}
		shadow_methods:       #[string]bool{@allocator: al}
		op_method_decls:      #[string]w.Pos{@allocator: al}
		user_op_idents:       #[string]#[string]bool{@allocator: al}
		poly_instances:       #[string]PolyInstance{@allocator: al}
		pub_decls:            #[string]bool{@allocator: al}
		pub_scanned:          #[string]bool{@allocator: al}
		alias_exposed:        #[string]string{@allocator: al}
		alias_exposable:      #[string]bool{@allocator: al}
	}
}

fn (d &Decls) merge(src &Decls) {
	for fqi, template in src.poly_templates {
		if !(fqi in d.poly_templates) {
			d.poly_templates[fqi] = template
		}
	}
	for ident, _ in src.poly_template_idents {
		d.poly_template_idents[ident] = true
	}
	d.has_method_poly_templates = d.has_method_poly_templates || src.has_method_poly_templates
	for fqi, poly_type in src.poly_types {
		if !(fqi in d.poly_types) {
			d.poly_types[fqi] = poly_type
		}
	}
	for key, _ in src.shadow_methods {
		d.shadow_methods[key] = true
	}
	for key, pos in src.op_method_decls {
		if !(key in d.op_method_decls) {
			d.op_method_decls[key] = pos
		}
	}
	for type_ident, operators in src.user_op_idents {
		for op, _ in operators {
			d.user_op_idents[type_ident][op] = true
		}
	}
	for mangled, inst in src.poly_instances {
		if !(mangled in d.poly_instances) {
			d.poly_instances[mangled] = inst
		}
	}
	for key, is_pub in src.pub_decls {
		if !(key in d.pub_decls) {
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
		if !(target in d.alias_exposed) {
			d.alias_exposed[target] = alias_ident
		}
	}
}

fn (d &Decls) free_maps() {
	d.poly_templates.free()
	d.poly_template_idents.free()
	d.poly_types.free()
	d.shadow_methods.free()
	d.op_method_decls.free()
	for _, operators in d.user_op_idents {
		operators.free()
	}
	d.user_op_idents.free()
	d.poly_instances.free()
	d.pub_decls.free()
	d.pub_scanned.free()
	d.alias_exposed.free()
	d.alias_exposable.free()
}

fn (d &Decls) free(al mem.Allocator) {
	for _, tmpl in d.poly_templates {
		tmpl.src.free()
		tmpl.baked.free()
		al.free(tmpl)
	}
	for _, pt in d.poly_types {
		pt.src.free()
		pt.baked.free()
		al.free(pt)
	}
	for _, inst in d.poly_instances {
		inst.args.free()
	}
	d.free_maps()
}

// ModuleImportResult represents the product of a module import.
pub struct ModuleImportResult {
	alias_name string
	module_key string
	code_ast   &ast.Ast
	facts      facts.ModuleFacts
	decls      Decls
	temp_ids   #[string]int // key: AST scope id -> id of next temp ident
	imports    dag.Solver
}

fn (c &Cat) mi_add_poly_template(fqi string, template &PolyTemplate, decl_ident string, fn_ident string, is_method bool) {
	c.decls.add_poly_template(fqi, template, decl_ident, fn_ident, is_method)
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].decls.add_poly_template(fqi, template, decl_ident, fn_ident, is_method)
	}
}

fn (d &Decls) add_poly_template(fqi string, template &PolyTemplate, decl_ident string, fn_ident string, is_method bool) {
	d.poly_templates[fqi] = template
	d.poly_template_idents[decl_ident] = true
	d.poly_template_idents[fn_ident] = true
	if is_method {
		d.has_method_poly_templates = true
	}
}

fn (c &Cat) mi_add_poly_type(fqi string, poly_type &PolyType) {
	c.decls.poly_types[fqi] = poly_type
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].decls.poly_types[fqi] = poly_type
	}
}

fn (c &Cat) mi_add_shadow_method(key string) {
	c.decls.shadow_methods[key] = true
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].decls.shadow_methods[key] = true
	}
}

fn (c &Cat) mi_add_op_method_decl(key string, pos w.Pos) {
	c.decls.op_method_decls[key] = pos
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].decls.op_method_decls[key] = pos
	}
}

fn (c &Cat) mi_add_user_op(type_ident string, op string) {
	c.decls.user_op_idents[type_ident][op] = true
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].decls.user_op_idents[type_ident][op] = true
	}
}

fn (c &Cat) mi_set_poly_instance(mangled string, inst PolyInstance) {
	c.decls.poly_instances[mangled] = inst
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].decls.poly_instances[mangled] = inst
	}
}

fn (c &Cat) mi_delete_poly_instance(mangled string) {
	c.decls.poly_instances.delete(mangled)
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].decls.poly_instances.delete(mangled)
	}
}

fn (c &Cat) mi_set_pub_decl(key string, is_pub bool) {
	c.decls.pub_decls[key] = is_pub
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].decls.pub_decls[key] = is_pub
	}
}

fn (c &Cat) mi_set_pub_scanned(mod_scope string) {
	c.decls.pub_scanned[mod_scope] = true
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].decls.pub_scanned[mod_scope] = true
	}
}

fn (c &Cat) mi_set_alias_exposable(key string) {
	c.decls.alias_exposable[key] = true
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].decls.alias_exposable[key] = true
	}
}

fn (c &Cat) mi_set_alias_exposed(target string, alias_ident string) {
	c.decls.alias_exposed[target] = alias_ident
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].decls.alias_exposed[target] = alias_ident
	}
}

// temp_id returns the id of next temp ident in `code_ast`. Temp idents are unique per AST.
fn (c &Cat) temp_id(code_ast &ast.Ast) int {
	id := c.temp_ids[code_ast.scope_id] or { 0 }
	c.temp_ids[code_ast.scope_id] = id + 1
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].temp_ids[code_ast.scope_id] = id + 1
	}
	return id
}

// mi_add_module_import_deps adds `$import` of module `to` by `from` to module graph.
fn (c &Cat) mi_add_module_import_deps(from string, to string) {
	deps := []string{cap: 1, @allocator: context.@allocator}
	deps << to
	c.module_solver.add_once(from, deps)
	if c.module_imports.len > 0 {
		c.module_imports[c.module_imports.len - 1].imports.add_once(from, deps)
	}
	deps.free()
}

// facts_for_module_import returns new `Facts` to import a module with, holding the scopes of the merged modules and `builtin`.
fn (c &Cat) facts_for_module_import() &facts.Facts {
	mf := facts.new_module_facts(c.facts)
	mf.copy_inputs_from(c.facts)
	for k, m in c.facts.modules {
		mf.modules[k] = m
	}
	for k, st in c.facts.ast_stats {
		mf.ast_stats[k] = st
	}
	for mk, names in c.facts.module_scopes {
		mf.module_scopes[mk] = names.clone(c.allocator)
	}
	c.transfer_scopes(mf)
	return mf
}

// finalize_module_import finalizes the parsed module `mod_ast` with the facts `mf` it was parsed with and returns the import
// result, the importing code reports the errors of `mod_ast`. `mf` is freed.
fn (c &Cat) finalize_module_import(alias_name string, module_key string, mod_ast &ast.Ast, mf &facts.Facts) &ModuleImportResult {
	result := &ModuleImportResult{
		alias_name: alias_name
		module_key: module_key
		code_ast:   mod_ast
		decls:      make_decls(c.allocator)
		temp_ids:   #[string]int{@allocator: c.allocator}
		imports:    dag.make(c.allocator)
		@allocator: c.allocator
	}
	c.module_imports << result
	c.comptime_finalize_module(mod_ast, mf)
	c.module_imports.pop()
	if mod_ast.has_errors() {
		c.facts.copy_inputs_from(mf)
	} else {
		result.facts = mf.module_facts(c.facts, module_key)
	}
	mf.free()
	return result
}

// merge_module_import adds the import result `result` to the CAT and frees it.
fn (c &Cat) merge_module_import(result &ModuleImportResult) {
	saved_outer_key := c.facts.key.clone(c.allocator)
	c.facts.apply_module_import(result.facts, result.module_key)
	c.facts.default_key()
	if saved_outer_key.len >= 1 {
		c.facts.key.free()
		c.facts.key = saved_outer_key
		c.facts.key_dirty = true
	} else {
		saved_outer_key.free()
	}
	c.facts.modules[c.facts.intern_copy(result.module_key)] = facts.ModuleAst{
		alias_name: c.facts.intern_copy(result.alias_name)
		code_ast:   result.code_ast
	}
	c.add_module_import_result(result)
	if c.module_imports.len > 0 {
		// a module imported while importing another module is part of that module's result
		c.module_imports[c.module_imports.len - 1].add(result)
	}
	c.drop_module_import(result)
}

// add_module_import_result adds the CAT state of the import result `result` to `c`.
fn (c &Cat) add_module_import_result(result &ModuleImportResult) {
	c.decls.merge(&result.decls)
	for scope_id, next in result.temp_ids {
		if next > (c.temp_ids[scope_id] or { 0 }) {
			c.temp_ids[scope_id] = next
		}
	}
	c.module_solver.merge(result.imports)
}

// add adds the CAT state of the result `inner` of an import made while importing `r`'s module to `r`.
fn (r &ModuleImportResult) add(inner &ModuleImportResult) {
	r.decls.merge(&inner.decls)
	for scope_id, next in inner.temp_ids {
		if next > (r.temp_ids[scope_id] or { 0 }) {
			r.temp_ids[scope_id] = next
		}
	}
	r.imports.merge(inner.imports)
}

// drop_module_import frees the import result `result` (not its AST and declarations).
fn (c &Cat) drop_module_import(result &ModuleImportResult) {
	result.decls.free_maps()
	result.temp_ids.free()
	result.imports.free()
	c.allocator.free(result)
}
