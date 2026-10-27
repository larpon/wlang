// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast

$if @d.time_cat || @d.time_all {
	$import time
}

fn (c &Cat) generate_auto_methods(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat generate_auto_methods took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	c.collect_user_op_methods(code_ast)
	c.rewrite_cmp_exprs(code_ast)
	if code_ast.has_errors() {
		return
	}
	enum_casts := c.generate_enum_cast_fns(code_ast)
	enum_casts.free()
	if code_ast.has_errors() {
		return
	}
	c.generate_str_methods(code_ast)
}

fn (c &Cat) collect_user_op_methods(code_ast &ast.Ast) {
	c.collect_user_op_methods_in(code_ast, code_ast.body)
	for _, module in c.facts.modules {
		c.collect_user_op_methods_in(module.code_ast, module.code_ast.body)
	}
}

fn (c &Cat) collect_user_op_methods_in(decl_ast &ast.Ast, body []ast.StmtId) {
	for _, sid in body {
		stmt := decl_ast.stmt(sid)
		if stmt.kind != .decl {
			continue
		}
		if stmt.data.decl.ident !in w.c_op_method_idents {
			continue
		}
		value := decl_ast.expr(stmt.data.decl.value)
		if value.kind != .fn_expr {
			continue
		}
		if !decl_ast.fn_data(value).is_method || decl_ast.fn_data(value).params.len == 0 {
			continue
		}
		type_ident := c.types_reg.bare_ident(decl_ast.fn_data(value).params[0].tid)
		c.mi_add_user_op(type_ident, stmt.data.decl.ident)
	}
}
