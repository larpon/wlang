// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Ports the host's `cat/decls.v`.
$import mem
$import w
$import w.ast
$import w.facts

pub struct Decls {
	poly_templates            #[string]&PolyTemplate // key: template decl `<scope_id>.<ident>` -> extracted `$T` fn template
	poly_template_idents      #[string]bool // key: template fn ident -> `$T` template with that fn ident exists
	has_method_poly_templates bool // some `$T` template is a method
	poly_types                #[string]&PolyType // key: decl `<scope_id>.<ident>` -> extracted `.<...>` struct/union/enum template
	shadow_methods            #[string]bool // key: `<scope_id>.<Alias>.<method>` -> registered with `@[shadow]`
	op_method_decls           #[string]w.Pos // key: `<target scope>.<operator>` -> where it was declared
	user_op_idents            #[string]#[string]bool // key: receiver type ident -> operator lexeme -> user operator method defined
}

fn make_decls(al mem.Allocator) Decls {
	return Decls{
		poly_templates:       #[string]&PolyTemplate{@allocator: al}
		poly_template_idents: #[string]bool{@allocator: al}
		poly_types:           #[string]&PolyType{@allocator: al}
		shadow_methods:       #[string]bool{@allocator: al}
		op_method_decls:      #[string]w.Pos{@allocator: al}
		user_op_idents:       #[string]#[string]bool{@allocator: al}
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
	d.free_maps()
}

// ModuleResult represents the product of a module import.
pub struct ModuleResult {
	alias_name string
	module_key string
	code_ast   &ast.Ast
	facts      &facts.Facts
	decls      Decls
}

// add_poly_template declares the `$T` fn template `template` of the fn decl `decl_ident` (fn ident `fn_ident`).
fn (c &Cat) add_poly_template(fqi string, template &PolyTemplate, decl_ident string, fn_ident string, is_method bool) {
	c.decls.add_poly_template(fqi, template, decl_ident, fn_ident, is_method)
	if c.importing.len > 0 {
		c.importing[c.importing.len - 1].decls.add_poly_template(fqi, template, decl_ident, fn_ident, is_method)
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

// add_poly_type declares the `.<$T>` struct/union/enum template `poly_type`.
fn (c &Cat) add_poly_type(fqi string, poly_type &PolyType) {
	c.decls.poly_types[fqi] = poly_type
	if c.importing.len > 0 {
		c.importing[c.importing.len - 1].decls.poly_types[fqi] = poly_type
	}
}

// add_shadow_method declares the `@[shadow]` method `key` (`<scope_id>.<Alias>.<method>`).
fn (c &Cat) add_shadow_method(key string) {
	c.decls.shadow_methods[key] = true
	if c.importing.len > 0 {
		c.importing[c.importing.len - 1].decls.shadow_methods[key] = true
	}
}

// add_op_method_decl declares the operator method `key` (`<target scope>.<operator>`) at `pos`.
fn (c &Cat) add_op_method_decl(key string, pos w.Pos) {
	c.decls.op_method_decls[key] = pos
	if c.importing.len > 0 {
		c.importing[c.importing.len - 1].decls.op_method_decls[key] = pos
	}
}

// add_user_op declares a user operator method `op` on the type `type_ident`.
fn (c &Cat) add_user_op(type_ident string, op string) {
	c.decls.user_op_idents[type_ident][op] = true
	if c.importing.len > 0 {
		c.importing[c.importing.len - 1].decls.user_op_idents[type_ident][op] = true
	}
}

// import_facts returns new `Facts` to import a module with, holding the scopes of the merged modules and `builtin`.
fn (c &Cat) import_facts() &facts.Facts {
	mf := facts.new_module_facts(c.facts)
	mf.copy_inputs_from(c.facts)
	for k, m in c.facts.modules {
		mf.modules[k] = m
	}
	for k, st in c.facts.ast_stats {
		mf.ast_stats[k] = st
	}
	c.transfer_scopes(mf)
	return mf
}

// finalize_import finalizes the parsed module `mod_ast` with its facts `mf` and returns the import result.
fn (c &Cat) finalize_import(alias_name string, module_key string, mod_ast &ast.Ast, mf &facts.Facts) &ModuleResult {
	result := &ModuleResult{
		alias_name: alias_name
		module_key: module_key
		code_ast:   mod_ast
		facts:      mf
		decls:      make_decls(c.allocator)
		@allocator: c.allocator
	}
	c.importing << result
	c.comptime_finalize_module(mod_ast, mf)
	c.importing.pop()
	return result
}

// merge_import merges the import result `result` into the CAT and frees it and its facts.
fn (c &Cat) merge_import(result &ModuleResult) {
	c.merge_and_restore_key(result.facts)
	c.facts.merge_modules(result.facts, result.module_key)
	if !(result.module_key in c.facts.ast_stats) {
		c.facts.ast_stats[result.module_key] = result.facts.stats
	}
	c.decls.merge(&result.decls)
	if c.importing.len > 0 {
		// a module imported while importing another module is part of that module's result
		c.importing[c.importing.len - 1].decls.merge(&result.decls)
	}
	result.decls.free_maps()
	result.facts.free()
	c.facts.modules[result.module_key] = facts.ModuleAst{
		alias_name: result.alias_name
		code_ast:   result.code_ast
	}
	c.allocator.free(result)
}

// drop_import frees the result of an import that failed and its facts.
fn (c &Cat) drop_import(result &ModuleResult) {
	result.decls.free_maps()
	result.facts.free()
	c.allocator.free(result)
}
