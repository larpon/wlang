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
	// MemberExpr extras used by the VM compiler
	type_scope_id    string
	method_scope_id  string
	reinterpret_type types.Prim
	// kind == .enum_value
	enum_ident       string
	enum_value       i64
}

pub struct AccessTable {
	access    #[ast.ExprId]Access
	allocator mem.Allocator
}

// new_access_table returns a heap allocated `AccessTable`.
pub fn new_access_table(allocator mem.Allocator) &AccessTable {
	alloc :: __pick_allocator(allocator, context.@allocator)
	return &AccessTable{
		access:     #[ast.ExprId]Access{@allocator: alloc}
		allocator:  alloc
		@allocator: alloc
	}
}

// access_of returns who is accessing `id`, or `none`.
fn (t &AccessTable) access_of(id ast.ExprId) ?Access {
	a :: t.access[id] or { return none }
	if a.kind == .unresolved {
		return none
	}
	return a
}

fn (t &AccessTable) free() {
	t.access.free()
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

// access_of returns the `Access` the table for `ast_scope_id` holds for `id`, or `none`.
pub fn (mat #[string]&AccessTable) access_of(ast_scope_id string, id ast.ExprId) ?Access {
	t := mat[ast_scope_id] or { return none }
	return t.access_of(id)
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
pub fn (mat &#[string]&AccessTable) free_tables() {
	for _, t in mat {
		al := t.allocator
		t.free()
		al.free(t)
	}
	mat.free()
}

// set_access_once_owned stores `a` for `id` in `ast_scope_id` table. Any strings of `a` live as long as Facts
pub fn (f &Facts) set_access_once_owned(ast_scope_id string, id ast.ExprId, a Access, allocator mem.Allocator) {
	t := f.access_table[ast_scope_id] or {
		nt :: new_access_table(allocator)
		f.access_table[ast_scope_id] = nt
		nt
	}

	if id in t.access {
		return
	}
	t.access[id] = a
}
