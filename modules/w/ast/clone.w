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
		.string_inter {
			e.data.sinter.delim = a.own_copy(e.data.sinter.delim)
			for i := 0; i < e.data.sinter.strs.len; i++ {
				e.data.sinter.strs[i] = a.own_copy(e.data.sinter.strs[i])
			}
			for i := 0; i < e.data.sinter.raws.len; i++ {
				e.data.sinter.raws[i] = a.own_copy(e.data.sinter.raws[i])
			}
			for i := 0; i < e.data.sinter.fmts.len; i++ {
				e.data.sinter.fmts[i] = a.own_copy(e.data.sinter.fmts[i])
			}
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
		.fn_expr {
			e.data.fn_.value = a.own_copy(e.data.fn_.value)
			e.data.fn_.foreign_lib = a.own_copy(e.data.fn_.foreign_lib)
			e.data.fn_.foreign_symbol = a.own_copy(e.data.fn_.foreign_symbol)
			for i := 0; i < e.data.fn_.params.len; i++ {
				e.data.fn_.params[i].ident = a.own_copy(e.data.fn_.params[i].ident)
			}
			for i := 0; i < e.data.fn_.captures.len; i++ {
				e.data.fn_.captures[i] = a.own_copy(e.data.fn_.captures[i])
			}
			a.own_poly_params_strings(e.data.fn_.poly_params)
			e.data.fn_.attributes = a.own_attrs(e.data.fn_.attributes)
		}
		.comptime_const {
			e.data.ct_const.namespace = a.own_copy(e.data.ct_const.namespace)
			e.data.ct_const.value = a.own_copy(e.data.ct_const.value)
		}
		.if_expr {
			e.data.if_.unwrap_ident = a.own_copy(e.data.if_.unwrap_ident)
		}
		.chan_expr {
			for i := 0; i < e.data.chan_.branches.len; i++ {
				e.data.chan_.branches[i].ident = a.own_copy(e.data.chan_.branches[i].ident)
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
			st.data.for_.ident = a.own_copy(st.data.for_.ident)
			st.data.for_.key_ident = a.own_copy(st.data.for_.key_ident)
			st.data.for_.label = a.own_copy(st.data.for_.label)
		}
		.break_stmt, .continue_stmt {
			st.data.scoperef.label = a.own_copy(st.data.scoperef.label)
		}
		.struct_decl {
			st.data.struct_decl.ident = a.own_copy(st.data.struct_decl.ident)
			for i := 0; i < st.data.struct_decl.struct_fields.len; i++ {
				f := &st.data.struct_decl.struct_fields[i]
				f.ident = a.own_copy(f.ident)
				f.attributes = a.own_attrs(f.attributes)
			}
			a.own_poly_params_strings(st.data.struct_decl.poly_params)
			st.data.struct_decl.attributes = a.own_attrs(st.data.struct_decl.attributes)
		}
		.enum_decl {
			st.data.enum_decl.ident = a.own_copy(st.data.enum_decl.ident)
			for i := 0; i < st.data.enum_decl.enum_fields.len; i++ {
				st.data.enum_decl.enum_fields[i].ident = a.own_copy(st.data.enum_decl.enum_fields[i].ident)
			}
			a.own_poly_params_strings(st.data.enum_decl.poly_params)
			st.data.enum_decl.attributes = a.own_attrs(st.data.enum_decl.attributes)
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
			st.data.import_.path = a.own_copy(st.data.import_.path)
			st.data.import_.alias_name = a.own_copy(st.data.import_.alias_name)
		}
		else {}
	}
}
