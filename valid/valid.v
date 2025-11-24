module valid

import w
import w.ast
import w.types

pub struct DeclStmtSortInfo {
pub mut:
	decl_stmt ast.DeclStmt
	fn_expr   ast.FnExpr
	ident     string
	heat      int
	calls     int
	weight    int
}

fn check_main(mut p ast.Program, mut node ast.FnExpr, mut facts Facts) {
	ident := node.ident
	if facts.has_main_fn {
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
	facts.has_main_fn = true
}

pub fn check(mut p ast.Program, mut facts Facts) &Facts {
	assert facts != unsafe { nil }

	facts.gather_types(p)

	fn_v := fn (mut p ast.Program, mut node ast.Node, user_ptr voidptr) ast.FnVisitControl {
		mut facts := unsafe { &Facts(user_ptr) }
		if mut node is ast.Expr {
			if mut node is ast.FnExpr {
				ident := node.ident
				facts.fn_exprs[ident] = node
				if ident == w.c_main_fn_ident {
					check_main(mut p, mut node, mut facts)
				}
			}
		} else if mut node is ast.Stmt {
			if mut node is ast.StructDeclStmt {
				facts.struct_decls[node.ident] = node
			} else if mut node is ast.DeclStmt {
				facts.decl_stmts[node.ident] = node
			}
		}
		return ast.FnVisitControl{}
	}
	p.visit_node(mut p, fn_v, facts)

	up(mut p, mut facts)

	return facts
}

pub fn up(mut p ast.Program, mut facts Facts) {
	assert facts != unsafe { nil }
	todo_fix_orders_if_has_main_fn(mut p, mut facts)
	todo_fix_struct_inits(mut p, mut facts)
}

struct FixStructsContext {
pub mut:
	struct_decls        map[string]ast.StructDeclStmt
	struct_method_decls map[string]ast.FnExpr
}

fn todo_fix_struct_inits(mut p ast.Program, mut facts Facts) {
	// So... When initializing a struct in code with an empty (or partial) body: `s := Struct{}`
	// We need to set default "0" values for fields not explicitly mentioned.
	// We do that here so the AST contain the values instead of having to look it up somehow independently
	// for each backend. Especially useful for the bytecode compiler.
	struct_decls := unsafe { facts.struct_decls }
	mut struct_method_decls := map[string]ast.FnExpr{} // struct ident -> function
	for _, decl_stmt in facts.decl_stmts {
		if decl_stmt.value is ast.FnExpr {
			if receiver := decl_stmt.value.receiver {
				struct_method_decls[receiver.ident] = decl_stmt.value
			}
		}
	}

	fsc := &FixStructsContext{
		struct_decls:        struct_decls
		struct_method_decls: struct_method_decls
	}
	fn_v := fn (mut p ast.Program, mut node ast.Node, user_ptr voidptr) ast.FnVisitControl {
		mut context := unsafe { &FixStructsContext(user_ptr) }
		if mut node is ast.Expr {
			if mut node is ast.StructInitExpr {
				ident := (node.type as types.Struct).ident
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
		return ast.FnVisitControl{}
	}
	p.visit_node(mut p, fn_v, fsc)
}

fn todo_fix_orders_if_has_main_fn(mut p ast.Program, mut facts Facts) {
	if !facts.has_main_fn {
		return
	}
	mut new_program_body := []ast.Stmt{cap: p.body.len}
	mut fn_decls := []DeclStmtSortInfo{}
	mut fn_calls := []ast.ExprStmt{}
	mut fn_call_heat := map[string]int{}

	mut k := c_default_key

	for stmt in p.body {
		if stmt is ast.DeclStmt {
			fn_expr := stmt.value
			if fn_expr is ast.FnExpr {
				// expr := fn_expr
				used_call_exprs := ast.Expr(fn_expr).used_call_expr()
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
		} else if stmt is ast.ExprStmt {
			if stmt.expr is ast.CallExpr {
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
			if node := facts.decl_stmts[fn_decl.ident] {
				if node.value is ast.FnExpr {
					node_call_type := node.value.call_type()
					if call_type == node_call_type {
						facts.decl_stmts.delete(fn_decl.ident)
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
		p.body << ast.Stmt(fn_call)
	}

	p.body << ast.Stmt(ast.ExprStmt{
		expr: ast.CallExpr{
			callee: ast.Expr(ast.IdentExpr{
				value: w.c_main_fn_ident
			})
		}
	})
}
