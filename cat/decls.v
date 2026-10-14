// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.facts as _ { Facts }

struct Decls {
mut:
	poly_templates            map[string]PolyTemplate    // key: template decl `<scope_id>.<ident>` -> extracted `$T` fn template
	poly_template_idents      map[string]bool            // key: template fn ident -> `$T` template with that fn ident exists
	has_method_poly_templates bool                       // some `$T` template is a method
	poly_types                map[string]PolyType        // key: decl `<scope_id>.<ident>` -> extracted `.<...>` struct/union/enum template
	shadow_methods            map[string]bool            // key: `<scope_id>.<Alias>.<method>` -> registered with `@[shadow]`
	op_method_decls           map[string]w.Pos           // key: `<scope_id>.<Type>.<operator>` -> first decl position
	user_op_idents            map[string]map[string]bool // key: receiver type ident -> operator lexeme -> user operator method defined
}

fn (mut d Decls) merge(src &Decls) {
	for fqi, template in src.poly_templates {
		if fqi !in d.poly_templates {
			d.poly_templates[fqi] = template
		}
	}
	for ident, _ in src.poly_template_idents {
		d.poly_template_idents[ident] = true
	}
	d.has_method_poly_templates = d.has_method_poly_templates || src.has_method_poly_templates
	for fqi, poly_type in src.poly_types {
		if fqi !in d.poly_types {
			d.poly_types[fqi] = poly_type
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
	}
	d.free_maps()
}

// ModuleResult represents the product of a module import.
@[heap]
struct ModuleResult {
	alias string
mut:
	ast   ast.AST
	facts &Facts
	decls Decls // the declarations of the module (they are in `Cat.decls` too, see `Cat.importing`)
}

// add_poly_template declares the `$T` fn template `template` of fn `fn_expr`.
fn (mut c Cat) add_poly_template(fqi string, template PolyTemplate, decl_ident string, fn_expr ast.FnExpr) {
	c.decls.add_poly_template(fqi, template, decl_ident, fn_expr)
	if c.importing.len > 0 {
		mut result := c.importing.last()
		result.decls.add_poly_template(fqi, template, decl_ident, fn_expr)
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

// add_poly_type declares the `.<$T>` struct/union/enum template `poly_type`.
fn (mut c Cat) add_poly_type(fqi string, poly_type PolyType) {
	c.decls.poly_types[fqi] = poly_type
	if c.importing.len > 0 {
		mut result := c.importing.last()
		result.decls.poly_types[fqi] = poly_type
	}
}

// add_shadow_method declares the `@[shadow]` method `key` (`<scope_id>.<Alias>.<method>`).
fn (mut c Cat) add_shadow_method(key string) {
	c.decls.shadow_methods[key] = true
	if c.importing.len > 0 {
		mut result := c.importing.last()
		result.decls.shadow_methods[key] = true
	}
}

// add_op_method_decl declares the operator method `key` (`<scope_id>.<Type>.<operator>`) at `pos`.
fn (mut c Cat) add_op_method_decl(key string, pos w.Pos) {
	c.decls.op_method_decls[key] = pos
	if c.importing.len > 0 {
		mut result := c.importing.last()
		result.decls.op_method_decls[key] = pos
	}
}

// add_user_op declares a user operator method `op` on the type `type_ident`.
fn (mut c Cat) add_user_op(type_ident string, op string) {
	c.decls.user_op_idents[type_ident][op] = true
	if c.importing.len > 0 {
		mut result := c.importing.last()
		result.decls.user_op_idents[type_ident][op] = true
	}
}

// import_facts returns new `Facts` to import a module with, holding the scopes of the merged modules and `builtin`.
fn (mut c Cat) import_facts() &Facts {
	mut facts := Facts.new()
	facts.env = c.facts.env
	facts.copy_inputs_from(c.facts)
	facts.modules = c.facts.modules.clone()
	facts.ast_stats = c.facts.ast_stats.clone()
	c.transfer_scopes(mut facts)
	return facts
}

// finalize_import finalizes the parsed module `module_ast` of `alias` with its `facts` and returns the import result.
fn (mut c Cat) finalize_import(alias string, module_ast ast.AST, facts &Facts) !&ModuleResult {
	mut result := &ModuleResult{
		alias: alias
		ast:   module_ast
		facts: facts
	}
	c.importing << result
	defer {
		c.importing.pop()
	}
	c.comptime_finalize_module(mut result.ast, facts) or {
		c.facts.copy_inputs_from(facts)
		return err
	}
	return result
}

// merge_import merges the import result `result` into the CAT and frees its `facts`.
fn (mut c Cat) merge_import(mut result ModuleResult, module_file string) ! {
	c.merge_and_restore_key(result.facts) or {
		return error('(${@FILE_LINE}) error in \$import "${module_file}" while merging facts: ${err.msg()}')
	}
	c.facts.merge_modules(result.facts, result.alias)
	if result.alias !in c.facts.ast_stats {
		c.facts.ast_stats[result.alias] = result.facts.stats
	}
	c.decls.merge(result.decls)
	if c.importing.len > 0 {
		// a module imported while importing another module is part of that module's result
		mut outer := c.importing.last()
		outer.decls.merge(result.decls)
	}
	result.decls.free_maps()
	unsafe {
		free(result.facts)
		result.facts = nil
	}
	c.facts.modules[result.alias] = result.ast
}
