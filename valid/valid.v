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

fn check_main(mut p ast.Program, node ast.FnExpr, mut facts Facts) {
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

pub fn check(mut p ast.Program, mut facts Facts) {
	assert facts != unsafe { nil }

	// Move *all* declared struct methods from program body to their respective struct declaration statements
	mut new_program_body := []ast.Stmt{cap: p.body.len}
	mut methods := []ast.FnExpr{}
	for stmt in p.body {
		if stmt is ast.DeclStmt {
			fn_expr := stmt.value
			if fn_expr is ast.FnExpr {
				if fn_expr.scope_key() == w.c_main_fn_scope_key {
					check_main(mut p, fn_expr, mut facts)
				}
				if _ := fn_expr.receiver {
					methods << fn_expr
					continue
				}
			}
		}
		new_program_body << stmt
	}
	p.body.clear()
	for new_stmt in new_program_body {
		p.body << new_stmt
	}
	for mut stmt in p.body {
		if mut stmt is ast.StructDeclStmt {
			st_sk := stmt.scope_key()
			for i in 0 .. methods.len {
				fn_expr := methods[i]
				fe_sk := fn_expr.scope_type_key()
				if st_sk == fe_sk {
					$if trace_facts ? {
						eprintln('> moving ${fn_expr.scope_key()} to ${stmt.scope_key()}.methods')
					}
					stmt.methods << fn_expr
					methods.delete(i)
				}
			}
			facts.struct_decls[stmt.ident] = stmt
		}
	}
	assert methods.len == 0

	// facts.reset_key()
	// facts.gather_types(p)

	up(mut p, mut facts)

	// return facts
}

pub fn up(mut p ast.Program, mut facts Facts) {
	assert facts != unsafe { nil }
	todo_fix_orders_if_has_main_fn(mut p, mut facts)
	todo_fix_struct_inits(mut p, mut facts)
}

fn todo_fix_struct_inits(mut p ast.Program, mut facts Facts) {
	// NOTE: So... When initializing a struct in code with an empty (or partial) body: `s := Struct{}`
	// We need to set default "0" values for fields not explicitly mentioned.
	// We do that here so the AST contain the values instead of having to look it up somehow independently
	// for each backend. Especially useful for the bytecode compiler.
	fn_v := fn (mut p ast.Program, mut node ast.Node, user_ptr voidptr) ast.FnVisitControl {
		mut facts := unsafe { &Facts(user_ptr) }
		if mut node is ast.Expr {
			if mut node is ast.StructInitExpr {
				ident := (node.type as types.Struct).ident
				if decl := facts.struct_decls[ident] {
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
					for fn_expr in decl.methods {
						sk := fn_expr.scope_key()
						// NOTE: should probably not be filtered if we some day support compiling to "shared" objects/libs
						if _ := facts.unused_fn_exprs[sk] {
							continue
						}
						if !node.has_method(fn_expr.ident) {
							node.add_method(fn_expr)
						} else {
							p.error('(${@FILE_LINE}) duplicate method "${fn_expr.ident}" on struct ${ident} can only be declared once',
								pos: fn_expr.pos
							)
						}
					}
				}
			}
		}
		return ast.FnVisitControl{}
	}
	p.visit_node(mut p, fn_v, facts)
}

fn todo_fix_orders_if_has_main_fn(mut p ast.Program, mut facts Facts) {
	if !facts.has_main_fn {
		return
	}
	mut new_program_body := []ast.Stmt{cap: p.body.len}
	mut fn_decls := []DeclStmtSortInfo{}
	mut fn_calls := []ast.CallExpr{}
	mut fn_call_heat := map[string]int{}

	used_call_exprs := p.used_call_expr() // TODO: gather in facts, since this is also walking the AST...
	mut used_calls := map[string]map[string]bool{}
	mut call_s := map[string]int{}
	for call_expr in used_call_exprs {
		callee := call_expr.callee
		// TODO: make a method or similar for this, find terminology to distiguish going between string (map_key?) <-> Key
		sk := call_expr.caller.split('.')
		key := Key{
			m: sk[0]
			s: sk[1..].clone()
		}
		match callee {
			ast.IdentExpr {
				ident := callee.value
				obj_opt, scope := facts.find_ident(ident, key)
				if obj_opt != none {
					isk := '${scope.name}.${ident}'
					used_calls[call_expr.caller][isk] = call_expr.caller == isk
					call_s[isk]++
				}
			}
			ast.MemberExpr {
				// TODO: make method or function for this.. maybe on facts? (remember other usages!)
				ident_left := (callee.left as ast.IdentExpr).value
				obj_opt, _ := facts.find_ident(ident_left, key)
				if obj_opt != none {
					type := obj_opt.type()
					if type is types.Struct {
						st_type_obj_opt, st_type_obj_scope := facts.find_ident(type.ident,
							key)
						if st_type_obj_opt != none {
							sssk := '${st_type_obj_scope.name}.${type.ident}.${callee.ident}'
							used_calls[call_expr.caller][sssk] = call_expr.caller == sssk
							call_s[sssk]++
						}
					}
				}
			}
			else {
				panic('(${@FILE_LINE}) unsupported CallExpr callee: ${callee.type_name()}')
			}
		}
	}

	for stmt in p.body {
		if stmt is ast.DeclStmt {
			fn_expr := stmt.value
			if fn_expr is ast.FnExpr {
				ssk := fn_expr.scope_key()
				for _, calls in used_calls {
					if recursive := calls[ssk] {
						if recursive {
							continue
						}
						fn_call_heat[ssk]++
					}
				}
				// TODO: filter methods?
				fn_decls << DeclStmtSortInfo{
					decl_stmt: stmt
					fn_expr:   fn_expr
					ident:     fn_expr.scope_key()
					calls:     call_s[ssk] // used_calls.len
				}
			} else {
				new_program_body << stmt
			}
		} else if stmt is ast.ExprStmt {
			if stmt.expr is ast.CallExpr {
				fn_calls << stmt.expr
			} else {
				new_program_body << stmt
			}
		} else {
			new_program_body << stmt
		}
	}

	for mut fn_decl in fn_decls {
		// fn_expr := fn_decl.fn_expr
		if heat := fn_call_heat[fn_decl.ident] {
			fn_decl.heat = heat
		}
		fn_decl.weight = fn_decl.heat - fn_decl.calls
		if fn_decl.ident == w.c_main_fn_scope_key {
			fn_decl.weight = -2 * fn_decls.len
		}
	}

	$if trace_facts ? {
		for fn_decl in fn_decls {
			eprintln('> ${fn_decl.ident} weight: ${fn_decl.weight} heat: ${fn_decl.heat} calls: ${fn_decl.calls}')
		}
	}

	fn_decls.sort(a.weight > b.weight)

	for fn_decl in fn_decls {
		if fn_decl.heat > 0 || fn_decl.ident == '${w.c_main_fn_scope_key}' {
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
			$if trace_facts ? {
				eprintln('> skipping unused ${call_type} "${fn_decl.ident}"')
			}
			facts.unused_fn_exprs[fn_decl.fn_expr.scope_key()] = fn_decl.fn_expr
		}
	}

	p.body.clear()
	for new_stmt in new_program_body {
		p.body << new_stmt
	}

	for fn_call in fn_calls {
		p.body << ast.Stmt(ast.ExprStmt{
			expr: fn_call
		})
	}

	p.body << ast.Stmt(ast.ExprStmt{
		expr: ast.CallExpr{
			callee: ast.Expr(ast.IdentExpr{
				value: w.c_main_fn_ident
			})
			caller: 'main.module' // TODO: this should be a const or other..
		}
	})
}
