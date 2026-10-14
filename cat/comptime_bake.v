// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w.ast

struct ComptimeBakeState {
mut:
	run_scope_id        string
	fn_caches           map[string]map[string]string
	type_caches         map[string]map[string]string
	known_instances     map[string]bool
	module_body_lengths map[string]int
}

// comptime_bake_poly bakes polymorphic fn and type instances on a temporary/*throwaway* comptime (`$run`) AST.
// It is basically one big temporary *do-then-undo* operation...
fn (mut c Cat) comptime_bake_poly(mut run_ast ast.AST) ! {
	if c.decls.poly_templates.len == 0 && c.decls.poly_types.len == 0 {
		return
	}
	mut state := ComptimeBakeState{
		run_scope_id: run_ast.scope_id
	}
	for fqi, tmpl in c.decls.poly_templates {
		if tmpl.origin_id == run_ast.scope_id {
			state.fn_caches[fqi] = tmpl.baked.clone()
		}
	}
	for fqi, pt in c.decls.poly_types {
		if pt.origin_id == run_ast.scope_id {
			state.type_caches[fqi] = pt.baked.clone()
		}
	}
	for mangled, _ in c.decls.poly_instances {
		state.known_instances[mangled] = true
	}
	for alias in c.facts.modules.keys() {
		mod_ast := c.facts.modules[alias] or { continue }
		state.module_body_lengths[alias] = mod_ast.body.len
	}
	saved_bake_comptime := c.bake_comptime
	c.bake_comptime = true
	defer {
		c.bake_comptime = saved_bake_comptime
		c.comptime_bake_rollback(mut state)
	}

	c.comptime_resolve_types(mut run_ast)!
	if run_ast.has_errors() {
		return
	}
	_ := c.bake_poly_calls(mut run_ast)!
}

// comptime_bake_rollback rolls back (restores/undoes) the bake pipeline may have changed at comptime (`$run`).
fn (mut c Cat) comptime_bake_rollback(mut state ComptimeBakeState) {
	for fqi, _ in state.fn_caches {
		mut tmpl := c.decls.poly_templates[fqi] or { continue }
		tmpl.baked = state.fn_caches[fqi].move()
		c.mi_set_poly_template(fqi, tmpl)
	}
	for fqi, _ in state.type_caches {
		mut pt := c.decls.poly_types[fqi] or { continue }
		pt.baked = state.type_caches[fqi].move()
		c.mi_set_poly_type(fqi, pt)
	}
	mut dropped := []string{}
	for mangled, inst in c.decls.poly_instances {
		if mangled in state.known_instances {
			continue
		}
		if pt := c.decls.poly_types['${inst.scope_id}.${inst.template_ident}'] {
			if pt.origin_id == state.run_scope_id {
				dropped << mangled
			}
		}
	}
	for mangled in dropped {
		c.mi_delete_poly_instance(mangled)
	}
	for alias, len_before in state.module_body_lengths {
		mod_ast := c.facts.modules[alias] or { continue }
		if mod_ast.body.len != len_before {
			c.comptime_rewritten_modules.delete(alias)
		}
	}
	unsafe { dropped.free() }
}
