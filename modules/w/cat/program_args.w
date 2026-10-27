// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w

// set_program_args makes the builtin `__program_args` return the `-d __w_args` value, after `builtin` is imported.
fn (c &Cat) set_program_args() {
	value := c.env.define(w.c_program_args_define) or { return }
	if w.c_builtin_ident !in c.facts.modules {
		panic('`${w.c_builtin_ident}` is not imported')
	}
	builtin_ast := c.facts.modules[w.c_builtin_ident].code_ast
	for _, sid in builtin_ast.body {
		st := builtin_ast.stmt(sid)
		if st.kind != .decl || st.data.decl.ident != w.c_program_args_fn_ident {
			continue
		}
		fn_expr := builtin_ast.expr(st.data.decl.value)
		block := builtin_ast.stmt(builtin_ast.fn_data(fn_expr).body)
		ret := builtin_ast.stmt(block.data.block.body[0])
		lit := builtin_ast.expr_ref(ret.data.es.expr)
		lit.data.lit.value = value
		return
	}
	panic('no `${w.c_program_args_fn_ident}` fn in `${w.c_builtin_ident}`')
}
