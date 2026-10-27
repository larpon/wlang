// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// NOTE: port: host copies every node. `free` == host `free_deep`
pub fn (a &Ast) clone_deep() &Ast {
	c := new_ast(a.base_allocator)
	c.kind = a.kind
	c.scope_id = a.scope_id
	for _, sid in a.body {
		c.body << c.copy_stmt_from(a, sid)
	}
	return c
}

// own_copy returns a copy of `s` in the tree's arena.
fn (a &Ast) own_copy(s string) string {
	if s.len == 0 {
		return s
	}
	return s.clone(a.allocator)
}

// own_attrs returns `attrs` with idents owned by `a`.
fn (a &Ast) own_attrs(attrs [4]Attribute) [4]Attribute {
	out := attrs
	for i := 0; i < 4; i++ {
		out[i].ident = a.own_copy(attrs[i].ident)
	}
	return out
}

// own_poly_params_strings replaces the idents of `params` (an array of `a`) with copies owned by `a`.
fn (a &Ast) own_poly_params_strings(params []PolyParamDecl) {
	for i := 0; i < params.len; i++ {
		params[i].ident = a.own_copy(params[i].ident)
	}
}

// own_expr_strings replaces the strings of `e` (a node copied in from another tree, its arrays are already
// `a`'s) with copies owned by `a`. Scope ids are interned by `Facts`, they are not the tree's. Error nodes in a tree
// carry no `ErrorData` (only the CAT's returned ones do).
fn (a &Ast) own_expr_strings(e &Expr) {
	match e.kind {
		.basic_lit {
			e.data.lit.value = a.own_copy(e.data.lit.value)
			e.data.lit.raw = a.own_copy(e.data.lit.raw)
			e.data.lit.delim = a.own_copy(e.data.lit.delim)
		}
		.struct_init {
			e.data.struct_ini.value = a.own_copy(e.data.struct_ini.value)
		}
		.ident, .member, .enum_value {
			e.data.ident.value = a.own_copy(e.data.ident.value)
		}
		.infix, .assign {
			e.data.infix.operator.lexeme = a.own_copy(e.data.infix.operator.lexeme)
			e.data.infix.src_op.lexeme = a.own_copy(e.data.infix.src_op.lexeme)
		}
		.prefix {
			e.data.prefix.operator.lexeme = a.own_copy(e.data.prefix.operator.lexeme)
		}
		.comptime_const {
			e.data.ct_const.namespace = a.own_copy(e.data.ct_const.namespace)
			e.data.ct_const.value = a.own_copy(e.data.ct_const.value)
		}
		.if_expr {
			e.data.if.unwrap_ident = a.own_copy(e.data.if.unwrap_ident)
		}
		.chan_expr {
			for i := 0; i < e.data.chan.branches.len; i++ {
				e.data.chan.branches[i].ident = a.own_copy(e.data.chan.branches[i].ident)
			}
		}
		else {}
	}
}

// own_stmt_strings replaces the strings of `st` (see `own_expr_strings`) with copies owned by `a`.
fn (a &Ast) own_stmt_strings(st &Stmt) {
	match st.kind {
		.assert_stmt, .expr_stmt, .return_stmt {
			st.data.es.src = a.own_copy(st.data.es.src)
			st.data.es.fn_name = a.own_copy(st.data.es.fn_name)
		}
		.decl {
			st.data.decl.ident = a.own_copy(st.data.decl.ident)
			st.data.decl.foreign_lib = a.own_copy(st.data.decl.foreign_lib)
			st.data.decl.foreign_symbol = a.own_copy(st.data.decl.foreign_symbol)
		}
		.for_stmt {
			st.data.for.ident = a.own_copy(st.data.for.ident)
			st.data.for.key_ident = a.own_copy(st.data.for.key_ident)
			st.data.for.label = a.own_copy(st.data.for.label)
		}
		.break_stmt, .continue_stmt {
			st.data.scoperef.label = a.own_copy(st.data.scoperef.label)
		}
		.alias_decl {
			st.data.alias_decl.ident = a.own_copy(st.data.alias_decl.ident)
		}
		.c_block {
			st.data.cblock.lib = a.own_copy(st.data.cblock.lib)
			for i := 0; i < st.data.cblock.lines.len; i++ {
				st.data.cblock.lines[i] = a.own_copy(st.data.cblock.lines[i])
			}
		}
		.import_stmt {
			st.data.import.path = a.own_copy(st.data.import.path)
			st.data.import.alias_name = a.own_copy(st.data.import.alias_name)
		}
		else {}
	}
}

// own_fn_strings replaces the strings of the fn data `d` (copied in from another tree) with copies owned by `a`.
fn (a &Ast) own_fn_strings(d &FnExprData) {
	d.value = a.own_copy(d.value)
	d.foreign_lib = a.own_copy(d.foreign_lib)
	d.foreign_symbol = a.own_copy(d.foreign_symbol)
	for i := 0; i < d.params.len; i++ {
		d.params[i].ident = a.own_copy(d.params[i].ident)
	}
	for i := 0; i < d.captures.len; i++ {
		d.captures[i] = a.own_copy(d.captures[i])
	}
	a.own_poly_params_strings(d.poly_params)
	d.attributes = a.own_attrs(d.attributes)
}

// own_sinter_strings replaces the strings of the string interpolation data `d` with copies owned by `a`.
fn (a &Ast) own_sinter_strings(d &StringInterData) {
	d.delim = a.own_copy(d.delim)
	for i := 0; i < d.strs.len; i++ {
		d.strs[i] = a.own_copy(d.strs[i])
	}
	for i := 0; i < d.raws.len; i++ {
		d.raws[i] = a.own_copy(d.raws[i])
	}
	for i := 0; i < d.fmts.len; i++ {
		d.fmts[i] = a.own_copy(d.fmts[i])
	}
}

// own_struct_decl_strings replaces the strings of the struct declaration data `d` with copies owned by `a`.
fn (a &Ast) own_struct_decl_strings(d &StructDeclData) {
	d.ident = a.own_copy(d.ident)
	for i := 0; i < d.struct_fields.len; i++ {
		f := &d.struct_fields[i]
		f.ident = a.own_copy(f.ident)
		f.attributes = a.own_attrs(f.attributes)
	}
	a.own_poly_params_strings(d.poly_params)
	d.attributes = a.own_attrs(d.attributes)
}

// own_enum_decl_strings replaces the strings of the enum declaration data `d` with copies owned by `a`.
fn (a &Ast) own_enum_decl_strings(d &EnumDeclData) {
	d.ident = a.own_copy(d.ident)
	for i := 0; i < d.enum_fields.len; i++ {
		d.enum_fields[i].ident = a.own_copy(d.enum_fields[i].ident)
	}
	a.own_poly_params_strings(d.poly_params)
	d.attributes = a.own_attrs(d.attributes)
}
