// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module facts

import w
import w.ast

pub enum AccessKind {
	unresolved // TODO: sanity check none of these exists?
	field
	enum_value
	method
	fn_ref
	fn_call
	const_ref
	type_ref
}

pub struct Access {
pub mut:
	kind            AccessKind
	parent_scope_id string // origin scope of the access
	target_scope_id string // e.g. `<scope>.<ident>`, `<type_scope>.<TypeIdent>.<method>`
	contrib         Usage
	// MemberExpr extras used by the VM compiler
	type_scope_id    string
	method_scope_id  string
	reinterpret_type w.Type = .unknown
	// kind == .enum_value
	enum_ident string
	enum_field string
	enum_value i64
}

@[heap]
pub struct AccessTable {
pub mut:
	access    map[ast.ExprId]Access
	synthetic []Access
}

// access_of returns who is accessing `id`, or `none`.
fn (t &AccessTable) access_of(id ast.ExprId) ?Access {
	a := t.access[id] or { return none }
	if a.kind == .unresolved {
		return none
	}
	return a
}

// set_access sets `Access` information `a` for `id`.
fn (mut t AccessTable) set_access(id ast.ExprId, a Access) {
	assert id !in t.access, 'Access already registered for ${id}'
	t.access[id] = a
}

fn (mut t AccessTable) free() {
	unsafe {
		t.access.free()
		t.synthetic.free()
	}
}

// add_synthetic adds an `Access` that has no `ExprId`
// (e.g. the artificial `main()` call the rewrite phase injects)
fn (mut t AccessTable) add_synthetic(a Access) {
	t.synthetic << a
}

// is_method_needed returns `true` when at least one method is referenced/called in `method_scope_id`.
// NOTE: This is used to avoid `ensure_module_compiled` compiling unused methods (they take up global slots).
fn (t &AccessTable) is_method_needed(method_scope_id string) bool {
	for _, a in t.access {
		if a.kind == .method && a.method_scope_id == method_scope_id {
			return true
		}
	}
	return false
}

// set_access stores `a` in the table for `ast_scope_id`.
pub fn (mut mat map[string]&AccessTable) set_access(ast_scope_id string, id ast.ExprId, a Access) {
	mut t := mat[ast_scope_id] or {
		nt := &AccessTable{}
		mat[ast_scope_id] = nt
		nt
	}
	t.set_access(id, a)
}

// access_of returns `Access` map in the table for `ast_scope_id`, or `none`.
pub fn (mat map[string]&AccessTable) access_of(ast_scope_id string, id ast.ExprId) ?Access {
	t := mat[ast_scope_id] or { return none }
	return t.access_of(id)
}

// add_synthetic adds `a` to the map for `ast_scope_id`.
pub fn (mut mat map[string]&AccessTable) add_synthetic(ast_scope_id string, a Access) {
	mut t := mat[ast_scope_id] or {
		nt := &AccessTable{}
		mat[ast_scope_id] = nt
		nt
	}
	t.add_synthetic(a)
}

// is_method_needed scans every AST's table for a `.method` access targeting `method_scope_id`.
pub fn (mat map[string]&AccessTable) is_method_needed(method_scope_id string) bool {
	for _, t in mat {
		if t.is_method_needed(method_scope_id) {
			return true
		}
	}
	return false
}

// free_tables frees every table in `mat` and `mat` itself.
pub fn (mut mat map[string]&AccessTable) free_tables() {
	for _, mut t in mat {
		t.free()
		unsafe { free(t) }
	}
	unsafe { mat.free() }
}

// keep_only frees all access tables *except* those in `scope_ids`.
pub fn (mut mat map[string]&AccessTable) keep_only(scope_ids []string) {
	for scope_id in mat.keys() {
		if scope_id in scope_ids {
			continue
		}
		mat.free_scope(scope_id)
	}
}

pub fn (mut mat map[string]&AccessTable) free_scope(scope_id string) {
	mut t := mat[scope_id] or { return }
	t.free()
	unsafe { free(t) }
	mat.delete(scope_id)
}
