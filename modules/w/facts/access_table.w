// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Port of the host's `facts/access_table.v`.
$import mem
$import w.types
$import w.ast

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
	kind             AccessKind
	parent_scope_id  string // origin scope of the access
	target_scope_id  string // e.g. `<scope>.<ident>`, `<type_scope>.<TypeIdent>.<method>`
	contrib          Usage
	// MemberExpr extras used by the VM compiler
	type_scope_id    string
	method_scope_id  string
	reinterpret_type types.Prim
	// kind == .enum_value
	enum_ident       string
	enum_field       string
	enum_value       i64
}

pub struct AccessTable {
	access    #[ast.ExprId]Access
	synthetic []Access
	allocator mem.Allocator
}

// new_access_table returns a heap allocated `AccessTable`.
pub fn new_access_table(allocator mem.Allocator) &AccessTable {
	return &AccessTable{
		access:     #[ast.ExprId]Access{@allocator: allocator}
		synthetic:  []Access{@allocator: allocator}
		allocator:  allocator
		@allocator: allocator
	}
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
fn (t &AccessTable) set_access(id ast.ExprId, a Access) {
	assert !(id in t.access), 'Access already registered for ${id}'
	t.access[id] = a
}

fn (t &AccessTable) free() {
	t.access.free()
	t.synthetic.free()
}

// add_synthetic adds an `Access` that has no `ExprId`
// (e.g. the artificial `main()` call the rewrite phase injects)
fn (t &AccessTable) add_synthetic(a Access) {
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

// own_access returns `a` with the strings in the pool of `f`.
fn (f &Facts) own_access(a Access) Access {
	out := a
	out.parent_scope_id = f.intern_copy(a.parent_scope_id)
	out.target_scope_id = f.intern_copy(a.target_scope_id)
	out.type_scope_id = f.intern_copy(a.type_scope_id)
	out.method_scope_id = f.intern_copy(a.method_scope_id)
	out.enum_ident = f.intern_copy(a.enum_ident)
	out.enum_field = f.intern_copy(a.enum_field)
	return out
}

// set_access stores `a` (its strings pooled) in the access table for `ast_scope_id`.
pub fn (f &Facts) set_access(ast_scope_id string, id ast.ExprId, a Access, allocator mem.Allocator) {
	f.access_table.set_access(f.intern_copy(ast_scope_id), id, f.own_access(a), allocator)
}

// add_synthetic adds `a` (its strings pooled) to the access table for `ast_scope_id`.
pub fn (f &Facts) add_synthetic(ast_scope_id string, a Access, allocator mem.Allocator) {
	f.access_table.add_synthetic(f.intern_copy(ast_scope_id), f.own_access(a), allocator)
}

// set_access stores `a` in the table for `ast_scope_id`.
pub fn (mat #[string]&AccessTable) set_access(ast_scope_id string, id ast.ExprId, a Access, allocator mem.Allocator) {
	t := mat[ast_scope_id] or {
		nt := new_access_table(allocator)
		mat[ast_scope_id] = nt
		nt
	}
	t.set_access(id, a)
}

// access_of returns the `Access` the table for `ast_scope_id` holds for `id`, or `none`.
pub fn (mat #[string]&AccessTable) access_of(ast_scope_id string, id ast.ExprId) ?Access {
	t := mat[ast_scope_id] or { return none }
	return t.access_of(id)
}

// add_synthetic adds `a` to the map for `ast_scope_id`.
pub fn (mat #[string]&AccessTable) add_synthetic(ast_scope_id string, a Access, allocator mem.Allocator) {
	t := mat[ast_scope_id] or {
		nt := new_access_table(allocator)
		mat[ast_scope_id] = nt
		nt
	}
	t.add_synthetic(a)
}

// is_method_needed scans every AST's table for a `.method` access targeting `method_scope_id`.
pub fn (mat #[string]&AccessTable) is_method_needed(method_scope_id string) bool {
	for _, t in mat {
		if t.is_method_needed(method_scope_id) {
			return true
		}
	}
	return false
}

// free_tables frees every table in `mat` and `mat` itself.
pub fn (mat #[string]&AccessTable) free_tables() {
	for _, t in mat {
		al := t.allocator
		t.free()
		al.free(t)
	}
	mat.free()
}

// keep_only frees all access tables *except* those in `scope_ids`.
pub fn (mat #[string]&AccessTable) keep_only(scope_ids []string) {
	for scope_id, _ in mat {
		if scope_id in scope_ids {
			continue
		}
		mat.free_scope(scope_id)
	}
}

// free_scope frees the table for `scope_id`.
pub fn (mat #[string]&AccessTable) free_scope(scope_id string) {
	if !(scope_id in mat) {
		return
	}
	t := mat[scope_id] or { return }
	al := t.allocator
	t.free()
	al.free(t)
	mat.delete(scope_id)
}

// set_access_once_owned stores `a` for `id` in `ast_scope_id` table. Any strings of `a` live as long as Facts
pub fn (f &Facts) set_access_once_owned(ast_scope_id string, id ast.ExprId, a Access, allocator mem.Allocator) {
	t := f.access_table[ast_scope_id] or {
		nt := new_access_table(allocator)
		f.access_table[ast_scope_id] = nt
		nt
	}

	if id in t.access {
		return
	}
	t.access[id] = a
}
