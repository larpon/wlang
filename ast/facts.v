module ast

@[noinit]
pub struct Facts {
pub mut:
	has_main_fn  bool
	struct_decls map[string]StructDeclStmt
	decl_stmts   map[string]DeclStmt
	fn_exprs     map[string]FnExpr
}

fn Facts.new() &Facts {
	return &Facts{}
}
