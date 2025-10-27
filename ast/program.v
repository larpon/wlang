module ast

pub struct DeclStmtSortInfo {
pub mut:
	decl_stmt DeclStmt
	fn_expr   FnExpr
	ident     string
	heat      int
	calls     int
	weight    int
}

pub struct Program {
pub mut:
	body []Stmt
}

pub fn (mut p Program) todo_fix_stuff() {
	mut has_main := false
	mut new_body := []Stmt{cap: p.body.len}
	mut fn_decls := []DeclStmtSortInfo{}
	mut fn_calls := []ExprStmt{}
	mut fn_call_heat := map[string]int{}
	for body_stmt in p.body {
		if body_stmt is DeclStmt {
			if body_stmt.ident == 'main' {
				has_main = true
			}
			fn_expr := body_stmt.value
			if fn_expr is FnExpr {
				// expr := fn_expr
				used_call_exprs := Expr(fn_expr).used_call_expr()
				used_calls_unfiltered := used_call_exprs.map(it.ident())
				mut used_calls := []string{}
				for used_call in used_calls_unfiltered {
					if used_call == fn_expr.ident {
						// recursive
						continue
					}
					if used_call !in used_calls {
						used_calls << used_call
						fn_call_heat[used_call]++
					}
				}
				// TODO: filter methods?
				fn_decls << DeclStmtSortInfo{
					decl_stmt: body_stmt
					fn_expr:   fn_expr
					ident:     fn_expr.ident
					calls:     used_calls.len
				}
			} else {
				new_body << body_stmt
			}
		} else if body_stmt is ExprStmt {
			if body_stmt.expr is CallExpr {
				fn_calls << body_stmt
			} else {
				new_body << body_stmt
			}
		} else {
			new_body << body_stmt
		}
	}

	if !has_main {
		return
	}

	for mut fn_decl in fn_decls {
		// expr := fn_decl.fn_expr
		if heat := fn_call_heat[fn_decl.ident] {
			fn_decl.heat = heat
		}
		fn_decl.weight = fn_decl.heat - fn_decl.calls
		if fn_decl.ident == 'main' {
			fn_decl.weight = -2 * fn_decls.len
		}
	}

	fn_decls.sort(a.weight > b.weight)

	for fn_decl in fn_decls {
		// eprintln('"${fn_decl.ident}" heat: ${fn_decl.heat} calls: ${fn_decl.calls} weight: ${fn_decl.weight}')
		new_body << fn_decl.decl_stmt
	}

	p.body.clear()
	for new_stmt in new_body {
		p.body << new_stmt
	}

	for fn_call in fn_calls {
		// dump(fn_call)
		p.body << Stmt(fn_call)
	}

	if has_main {
		p.body << Stmt(ExprStmt{
			expr: CallExpr{
				callee: Expr(IdentExpr{
					value: 'main'
				})
			}
		})
	}
}

pub fn (p &Program) scope_string() string {
	mut body := ''
	for stmt in p.body {
		body += '${stmt.scope_string()}'
	}
	return body
}
