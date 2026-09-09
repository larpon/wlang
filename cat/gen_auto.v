// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast

$if time_cat ? || time_all ? {
	import time
}

fn (mut c Cat) generate_auto_methods(mut code_ast ast.AST) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	c.collect_user_op_methods(code_ast)
	c.rewrite_cmp_exprs(mut code_ast)
	if code_ast.has_errors() {
		return
	}
	_ := c.generate_enum_cast_fns(mut code_ast)!
	if code_ast.has_errors() {
		return
	}
	c.generate_str_methods(mut code_ast)!
}

fn (mut c Cat) collect_user_op_methods(code_ast ast.AST) {
	c.collect_user_op_methods_in(&code_ast, code_ast.body)
	for _, module_ast in c.facts.modules {
		c.collect_user_op_methods_in(&module_ast, module_ast.body)
	}
}

fn (mut c Cat) collect_user_op_methods_in(decl_ast &ast.AST, body []ast.StmtId) {
	for sid in body {
		stmt := decl_ast.stmt(sid)
		if stmt !is ast.DeclStmt {
			continue
		}
		decl := stmt as ast.DeclStmt
		if decl.ident !in w.c_op_method_idents {
			continue
		}
		value := decl_ast.expr(decl.value)
		if value !is ast.FnExpr {
			continue
		}
		fe := value as ast.FnExpr
		if !fe.is_method || fe.params.len == 0 {
			continue
		}
		type_ident := fe.params[0].type.ident(ptr: false)
		c.user_op_idents[type_ident][decl.ident] = true
	}
}
