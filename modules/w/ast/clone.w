// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// NOTE: port: copies what the body reaches, the host copies every node. `free` is the host's `free_deep`
pub fn (a &Ast) clone_deep() &Ast {
	c := new_ast(a.allocator)
	c.kind = a.kind
	c.scope_id = a.scope_id
	for _, sid in a.body {
		c.body << c.copy_stmt_from(a, sid)
	}
	return c
}

// free_expr_arrays frees the arrays of expr `e`, skipping the buffers already in `freed`.
fn (a &Ast) free_expr_arrays(freed #[u64]bool, e Expr) {
	if e.kind == .string_inter {
		free_id_arr(freed, e.data.sinter.strs)
		free_id_arr(freed, e.data.sinter.raws)
		free_id_arr(freed, e.data.sinter.exprs)
		free_id_arr(freed, e.data.sinter.fmts)
	} else if e.kind == .struct_init {
		free_id_arr(freed, e.data.struct_ini.kvs)
		free_id_arr(freed, e.data.struct_ini.poly_args)
	} else if e.kind == .array_init {
		free_id_arr(freed, e.data.array_ini.exprs)
	} else if e.kind == .map_init {
		free_id_arr(freed, e.data.map_ini.kvs)
	} else if e.kind == .fn_expr {
		free_id_arr(freed, e.data.fn_.params)
		free_id_arr(freed, e.data.fn_.captures)
	} else if e.kind == .call {
		free_id_arr(freed, e.data.call.exprs)
		free_id_arr(freed, e.data.call.poly_args)
	} else if e.kind == .comptime_expr {
		free_id_arr(freed, e.data.ct.poly_args)
	} else if e.kind == .if_expr {
		for _, ei in e.data.if_.elseif {
			free_id_arr(freed, ei.prelude)
		}
		free_id_arr(freed, e.data.if_.elseif)
	}
}

// free_stmt_arrays frees the arrays of stmt `st`, skipping the buffers already in `freed`.
fn (a &Ast) free_stmt_arrays(freed #[u64]bool, st Stmt) {
	if st.kind == .block {
		free_id_arr(freed, st.data.block.body)
	} else if st.kind == .for_stmt {
		free_id_arr(freed, st.data.for_.prelude)
	} else if st.kind == .struct_decl {
		free_id_arr(freed, st.data.struct_decl.struct_fields)
		free_id_arr(freed, st.data.struct_decl.poly_params)
	} else if st.kind == .enum_decl {
		free_id_arr(freed, st.data.enum_decl.enum_fields)
		free_id_arr(freed, st.data.enum_decl.poly_params)
	} else if st.kind == .c_block {
		free_id_arr(freed, st.data.cblock.lines)
	}
}
