module ast

import w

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
	body   []Stmt
	errors []w.WError
}

pub fn (mut p Program) todo_fix_stuff() {
	p.todo_fix_orders_if_has_main_fn()
	p.todo_fix_struct_inits()
}

struct FixStructsContext {
pub mut:
	struct_decls        map[string]StructDeclStmt
	struct_method_decls map[string]FnExpr
}

pub type FnVisitNode = fn (mut Program, mut Node, voidptr)

fn (mut p Program) todo_fix_struct_inits() {
	// So... When initializing a struct in code with an empty (or partial) body: `s := Struct{}`
	// We need to set default "0" values for fields not explicitly mentioned.
	// We do that here so the AST contain the values instead of having to look it up somehow independently
	// for each backend. Especially useful for the bytecode compiler.
	mut struct_decls := map[string]StructDeclStmt{}
	mut struct_method_decls := map[string]FnExpr{} // struct ident -> function
	for body_stmt in p.body {
		if body_stmt is StructDeclStmt {
			struct_decls[body_stmt.ident] = body_stmt
		}
		if body_stmt is DeclStmt {
			if body_stmt.value is FnExpr {
				if receiver := body_stmt.value.receiver {
					struct_method_decls[receiver.ident] = body_stmt.value
				}
			}
		}
	}
	fsc := &FixStructsContext{
		struct_decls:        struct_decls
		struct_method_decls: struct_method_decls
	}
	fn_v := fn (mut p Program, mut node Node, user_ptr voidptr) {
		mut context := unsafe { &FixStructsContext(user_ptr) }
		if mut node is Expr {
			if mut node is StructInitExpr {
				ident := (node.type as UserType).ident
				if decl := context.struct_decls[ident] {
					for field in decl.fields {
						if !node.has_field(field.ident) {
							default := if default_expr := field.default {
								default_expr
							} else {
								field.default_value()
							}

							node.fields << KeyValueExpr{
								key:   IdentExpr{
									value: field.ident
								}
								value: default
							}
						}
					}
				}
				for _, method_fn_expr in context.struct_method_decls {
					if !node.has_method(method_fn_expr.ident) {
						node.methods << KeyValueExpr{
							key:   IdentExpr{
								value: method_fn_expr.ident
							}
							value: method_fn_expr
						}
					}
				}
				//    dump(ident)
			}
		}
	}
	for mut body_stmt in p.body {
		p.visit_node(mut body_stmt, fn_v, fsc)
	}
}

fn (mut p Program) todo_fix_orders_if_has_main_fn() {
	mut has_main := false
	mut new_body := []Stmt{cap: p.body.len}
	mut fn_decls := []DeclStmtSortInfo{}
	mut fn_calls := []ExprStmt{}
	mut fn_call_heat := map[string]int{}
	for body_stmt in p.body {
		if body_stmt is DeclStmt {
			if body_stmt.ident == w.c_main_fn_ident {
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
		if fn_decl.ident == w.c_main_fn_ident {
			fn_decl.weight = -2 * fn_decls.len
		}
	}

	fn_decls.sort(a.weight > b.weight)

	for fn_decl in fn_decls {
		// eprintln('"${fn_decl.ident}" heat: ${fn_decl.heat} calls: ${fn_decl.calls} weight: ${fn_decl.weight}')
		if fn_decl.heat > 0 || fn_decl.ident == w.c_main_fn_ident {
			new_body << fn_decl.decl_stmt
		} else {
			call_type := fn_decl.fn_expr.call_type()
			eprintln('Skipping unused ${call_type} "${fn_decl.ident}"')
		}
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
					value: w.c_main_fn_ident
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

pub fn (mut p Program) visit_node(mut node Node, fun FnVisitNode, ctx voidptr) {
	fun(mut p, mut node, ctx)
	match mut node {
		Expr {
			p.visit_expr(mut node, fun, ctx)
		}
		Stmt {
			p.visit_stmt(mut node, fun, ctx)
		}
		Program {
			for mut stmt in node.body {
				p.visit_stmt(mut stmt, fun, ctx)
			}
		}
	}
}

pub fn (mut p Program) visit_stmt(mut stmt Stmt, fun FnVisitNode, ctx voidptr) {
	fun(mut p, mut stmt, ctx)
	match mut stmt {
		BlockStmt {
			for mut st in stmt.body {
				p.visit_stmt(mut st, fun, ctx)
			}
		}
		DeclStmt {
			p.visit_expr(mut stmt.value, fun, ctx)
		}
		AssertStmt {
			p.visit_expr(mut stmt.expr, fun, ctx)
		}
		PrintStmt {
			p.visit_expr(mut stmt.expr, fun, ctx)
		}
		ForStmt {
			if mut nit := stmt.init {
				p.visit_stmt(mut nit, fun, ctx)
				stmt.init = nit
			}
			if mut cnd := stmt.cond {
				p.visit_expr(mut cnd, fun, ctx)
				stmt.cond = cnd
			}
			if mut inc := stmt.incr {
				p.visit_expr(mut inc, fun, ctx)
				stmt.incr = inc
			}
			p.visit_stmt(mut stmt.body, fun, ctx)
		}
		ExprStmt {
			p.visit_expr(mut stmt.expr, fun, ctx)
		}
		ReturnStmt {
			if mut e := stmt.expr {
				p.visit_expr(mut e, fun, ctx)
				stmt.expr = e
			}
		}
		IfStmt {
			p.visit_expr(mut stmt.cond, fun, ctx)
			p.visit_stmt(mut stmt.body, fun, ctx)
			for mut el in stmt.elseif {
				p.visit_expr(mut el.cond, fun, ctx)
				p.visit_stmt(mut el.body, fun, ctx)
			}
			if mut els := stmt.else {
				p.visit_stmt(mut els, fun, ctx)
				stmt.else = els
			}
		}
		BreakStmt, ContinueStmt, ErrorStmt, SemicolonStmt {}
		StructDeclStmt {
			// for field in stmt.fields {
			// 	fields += '${indents}${field.ident} ${p.type(field.type)}\n'
			// }
		}
	}
}

pub fn (mut p Program) visit_expr(mut expr Expr, fun FnVisitNode, ctx voidptr) {
	fun(mut p, mut expr, ctx)
	match mut expr {
		BoolLitExpr {}
		IntegerLitExpr {}
		FloatLitExpr {}
		StringExpr {}
		StructInitExpr {
			for mut kv_pairs in expr.fields {
				p.visit_expr(mut kv_pairs.key, fun, ctx)
				p.visit_expr(mut kv_pairs.value, fun, ctx)
			}
			for mut kv_pairs in expr.methods {
				p.visit_expr(mut kv_pairs.key, fun, ctx)
				p.visit_expr(mut kv_pairs.value, fun, ctx)
			}
		}
		FnExpr {
			if mut body := expr.body {
				p.visit_stmt(mut body, fun, ctx)
				expr.body = body
			}
		}
		else {}
	}
}
