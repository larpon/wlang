module valid

import w.ast

@[noinit]
pub struct Facts {
pub mut:
	has_main_fn  bool
	struct_decls map[string]ast.StructDeclStmt
	decl_stmts   map[string]ast.DeclStmt
	fn_exprs     map[string]ast.FnExpr
}

fn Facts.new() &Facts {
	return &Facts{}
}
