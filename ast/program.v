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
mut:
	facts &Facts = unsafe { nil }
pub mut:
	body   []Stmt
	errors []w.WError
}

pub fn (mut p Program) todo_fix_stuff() {
	p.check()

	assert p.facts != unsafe { nil }
	p.todo_fix_orders_if_has_main_fn()
	p.todo_fix_struct_inits()
}

struct FixStructsContext {
pub mut:
	struct_decls        map[string]StructDeclStmt
	struct_method_decls map[string]FnExpr
}

pub type FnVisitNode = fn (mut Program, mut Node, voidptr)

fn (mut p Program) check() {
	p.facts = &Facts{}
	assert p.facts != unsafe { nil }

	fn_v := fn (mut p Program, mut node Node, _ voidptr) {
		if mut node is Expr {
			if mut node is FnExpr {
				ident := node.ident
				p.facts.fn_exprs[ident] = node
				if ident == w.c_main_fn_ident {
					if p.facts.has_main_fn {
						p.error('(${@FILE_LINE}) function "${ident}" can only be declared once in a program',
							pos: node.pos
						)
					}
					if node.captures.len > 0 {
						p.error('(${@FILE_LINE}) function "${ident}" can not be a closure and may thus not capture variables',
							pos: node.pos
						)
					}
					if node.params.len > 0 {
						p.error('(${@FILE_LINE}) function "${ident}" can not take parameters',
							pos: node.pos
						)
					}
					p.facts.has_main_fn = true
				}
			}
		} else if mut node is Stmt {
			if mut node is StructDeclStmt {
				p.facts.struct_decls[node.ident] = node
			} else if mut node is DeclStmt {
				p.facts.decl_stmts[node.ident] = node
			}
		}
	}
	for mut body_stmt in p.body {
		p.visit_node(mut body_stmt, fn_v, unsafe { nil })
	}
}

fn (mut p Program) todo_fix_struct_inits() {
	// So... When initializing a struct in code with an empty (or partial) body: `s := Struct{}`
	// We need to set default "0" values for fields not explicitly mentioned.
	// We do that here so the AST contain the values instead of having to look it up somehow independently
	// for each backend. Especially useful for the bytecode compiler.
	struct_decls := unsafe { p.facts.struct_decls }
	mut struct_method_decls := map[string]FnExpr{} // struct ident -> function
	for _, decl_stmt in p.facts.decl_stmts {
		if decl_stmt.value is FnExpr {
			if receiver := decl_stmt.value.receiver {
				struct_method_decls[receiver.ident] = decl_stmt.value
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
							node.add_field(field.ident, default)
						}
					}
				}
				for _, method_fn_expr in context.struct_method_decls {
					if !node.has_method(method_fn_expr.ident) {
						node.add_method(method_fn_expr)
					}
				}
			}
		}
	}
	for mut body_stmt in p.body {
		p.visit_node(mut body_stmt, fn_v, fsc)
	}
}

fn (mut p Program) todo_fix_orders_if_has_main_fn() {
	if !p.facts.has_main_fn {
		return
	}
	mut new_program_body := []Stmt{cap: p.body.len}
	mut fn_decls := []DeclStmtSortInfo{}
	mut fn_calls := []ExprStmt{}
	mut fn_call_heat := map[string]int{}
	for stmt in p.body {
		if stmt is DeclStmt {
			fn_expr := stmt.value
			if fn_expr is FnExpr {
				// expr := fn_expr
				used_call_exprs := Expr(fn_expr).used_call_expr()
				dump(used_call_exprs)
				used_calls_unfiltered := used_call_exprs.map(it.unique_ident())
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
					decl_stmt: stmt
					fn_expr:   fn_expr
					ident:     fn_expr.ident
					calls:     used_calls.len
				}
			} else {
				new_program_body << stmt
			}
		} else if stmt is ExprStmt {
			if stmt.expr is CallExpr {
				fn_calls << stmt
			} else {
				new_program_body << stmt
			}
		} else {
			new_program_body << stmt
		}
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
			new_program_body << fn_decl.decl_stmt
		} else {
			call_type := fn_decl.fn_expr.call_type()
			if node := p.facts.decl_stmts[fn_decl.ident] {
				if node.value is FnExpr {
					node_call_type := node.value.call_type()
					if call_type == node_call_type {
						p.facts.decl_stmts.delete(fn_decl.ident)
					}
				}
			}
			eprintln('Skipping unused ${call_type} "${fn_decl.ident}"')
		}
	}

	p.body.clear()
	for new_stmt in new_program_body {
		p.body << new_stmt
	}

	for fn_call in fn_calls {
		// dump(fn_call)
		p.body << Stmt(fn_call)
	}

	p.body << Stmt(ExprStmt{
		expr: CallExpr{
			callee: Expr(IdentExpr{
				value: w.c_main_fn_ident
			})
		}
	})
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
