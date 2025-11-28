module valid

import w
import w.ast
import w.facts as _ { Facts, Key }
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

// check_main checks specific things related to the main() function.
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

// check_and_prepare expects the program `p` to be a full program AST.
pub fn check_and_prepare(mut p ast.Program, mut facts Facts) {
	assert facts != unsafe { nil }

	// Move *all* declared struct methods from program body to their respective struct declaration statements
	mut new_program_body := []ast.Stmt{cap: p.body.len}
	mut methods := []ast.FnExpr{}
	for stmt in p.body {
		if stmt is ast.DeclStmt {
			fn_expr := stmt.value
			if fn_expr is ast.FnExpr {
				if fn_expr.scope_key() == w.c_main_fn_scope_key {
					// NOTE: this check is just leeching on the loop as an optimization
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
						eprintln('> moving ${fn_expr.scope_key()} to ${stmt.scope_key()}->methods')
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

	rewrite(mut p, mut facts)

	// return facts
}

// rewrite rewrites the program AST in various ways that makes the program more reliable.
fn rewrite(mut p ast.Program, mut facts Facts) {
	assert facts != unsafe { nil }
	initial_steps(mut p, mut facts)
	enrich_struct_init_exprs(mut p, mut facts)
}

fn initial_steps(mut p ast.Program, mut facts Facts) {
	if !facts.has_main_fn {
		return
	}
	mut fn_decls := []DeclStmtSortInfo{}
	mut fn_calls := []ast.CallExpr{}
	mut fn_call_heat := map[string]int{}

	mut used_calls := map[string]map[string]bool{}
	mut call_s := map[string]int{}
	for call_expr in facts.call_exprs {
		callee := call_expr.callee
		key := Key.from_string(call_expr.caller)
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
				// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
				if callee.left is ast.IdentExpr {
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
				} else {
					panic('(${@FILE_LINE}) unexpected type "${callee.left.type_name()}" of left hand side of `MemberExpr` of member ${callee.ident}')
				}
			}
			else {
				panic('(${@FILE_LINE}) unsupported CallExpr callee: ${callee.type_name()}')
			}
		}
	}

	mut new_program_body := []ast.Stmt{cap: p.body.len}
	for stmt in p.body {
		// TODO: find much much better way to keep the AST + types in sync
		if stmt is ast.StructDeclStmt {
			for fn_expr in stmt.methods {
				ssk := fn_expr.scope_key()
				for _, calls in used_calls {
					if recursive := calls[ssk] {
						if recursive {
							continue
						}
						fn_call_heat[ssk]++
					}
				}
				fn_decls << DeclStmtSortInfo{
					decl_stmt: ast.DeclStmt{
						pos:      fn_expr.pos
						ident:    fn_expr.ident
						value:    fn_expr
						is_const: true
					}
					fn_expr:   fn_expr
					ident:     fn_expr.scope_key()
					calls:     call_s[ssk] // used_calls.len
				}
			}
		}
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

	fn_decls.sort(a.weight > b.weight)

	$if trace_facts ? {
		if fn_decls.len > 0 {
			eprintln('> function heat:')
		}
		for fn_decl in fn_decls {
			eprintln('>  * ${fn_decl.ident} weight: ${fn_decl.weight} heat: ${fn_decl.heat} calls: ${fn_decl.calls}')
		}
	}

	for fn_decl in fn_decls {
		include_function := fn_decl.heat > 0 || fn_decl.ident == '${w.c_main_fn_scope_key}'
		if !include_function {
			call_type := fn_decl.fn_expr.call_type()
			if node := facts.decl_stmts[fn_decl.ident] {
				if node.value is ast.FnExpr {
					node_call_type := node.value.call_type()
					if call_type == node_call_type {
						facts.decl_stmts.delete(fn_decl.ident)
					}
				}
			}
			// TODO: find much much better way to keep the AST + types in sync
			if call_type == .method {
				for mut stmt in p.body {
					if mut stmt is ast.StructDeclStmt {
						for i in 0 .. stmt.methods.len {
							fn_expr := stmt.methods[i]
							if fn_expr.scope_key() == fn_decl.fn_expr.scope_key() {
								$if trace_facts ? {
									eprintln('> skipping unused ${call_type} "${fn_decl.ident}"')
								}
								stmt.methods.delete(i)
								// dump(stmt)
								facts.struct_decls[stmt.ident] = stmt
							}
						}
					}
				}
			} else {
				$if trace_facts ? {
					eprintln('> skipping unused ${call_type} "${fn_decl.ident}"')
				}
			}
			facts.unused_fn_exprs[fn_decl.fn_expr.scope_key()] = fn_decl.fn_expr
		} else {
			new_program_body << fn_decl.decl_stmt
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
			caller: w.c_main_fn_scope
		}
	})
}

fn enrich_struct_init_exprs(mut p ast.Program, mut facts Facts) {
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
						if _ := facts.unused_fn_exprs[sk] {
							// NOTE: should probably not be filtered if we some day support compiling to "shared" objects/libs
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
					node.sync_types()
				}
			}
		}
		return ast.FnVisitControl{}
	}
	p.visit_node(mut p, fn_v, facts)
}
