module valid

import w
import w.ast
import w.facts as _ { Facts, Key }
import w.types

@[params]
pub struct CheckConfig {
pub:
	add_main_if_missing bool
}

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
pub fn check_and_prepare(mut p ast.Program, mut facts Facts, config CheckConfig) {
	assert facts != unsafe { nil }

	for stmt in p.body {
		if stmt is ast.StructDeclStmt {
			facts.struct_decls[stmt.ident] = stmt
		}
		if stmt is ast.DeclStmt {
			fn_expr := stmt.value
			if fn_expr is ast.FnExpr {
				if fn_expr.scope_key() == w.c_main_fn_scope_key {
					// NOTE: this check is just leeching on the loop as an optimization
					check_main(mut p, fn_expr, mut facts)
				}
			}
		}
	}
	// facts.reset_key()
	// facts.gather_types(p)

	rewrite(mut p, mut facts, config)

	// return facts
}

// rewrite rewrites the program AST in various ways that makes the program more reliable.
fn rewrite(mut p ast.Program, mut facts Facts, config CheckConfig) {
	assert facts != unsafe { nil }
	initial_steps(mut p, mut facts, config)
	enrich_struct_init_exprs(mut p, mut facts, config)
}

struct CtxMarkCallUsage {
pub mut:
	facts      &Facts = unsafe { nil }
	used_calls map[string]map[string]bool
	call_s     map[string]int
}

fn initial_steps(mut p ast.Program, mut facts Facts, config CheckConfig) {
	// TODO: ... OMG language dev becomes *hard* when doing magic to ease the use for the end user.
	// change the VM to add struct members that are already compiled (instead of compiling anew in compiler_stmt "if mut value is ast.StructInitExpr")
	// So we need a way to look up the global id of the compiled function instead of facts.get_struct_methods...
	// If we achieve that, this function should not be necessary
	if !facts.has_main_fn {
		mut new_program_body := []ast.Stmt{cap: p.body.len}
		for stmt in p.body {
			if stmt is ast.DeclStmt {
				fn_expr := stmt.value
				if fn_expr is ast.FnExpr {
					facts.used_fn_exprs[fn_expr.scope_key()] = fn_expr
					if fn_expr.receiver == none {
						new_program_body << stmt
					}
				} else {
					new_program_body << stmt
				}
			} else {
				new_program_body << stmt
			}
		}
		p.body.clear()
		for stmt in new_program_body {
			p.body << stmt
		}
		return
	}

	mut fn_decls := []DeclStmtSortInfo{}
	mut fn_calls := []ast.CallExpr{}
	mut fn_call_heat := map[string]int{}

	fn_v := fn (mut p ast.Program, mut node ast.Node, user_ptr voidptr) ast.FnVisitControl {
		mut ctx := unsafe { &CtxMarkCallUsage(user_ptr) }
		// mut facts := unsafe { &Facts(user_ptr) }
		mut facts := ctx.facts
		if mut node is ast.Expr {
			if mut node is ast.CallExpr {
				call_expr := node
				callee := call_expr.callee
				key := Key.from_string(call_expr.caller)
				match callee {
					ast.IdentExpr {
						ident := callee.value
						obj_opt, scope := facts.find_ident(ident, key)
						if obj_opt != none {
							isk := '${scope.name}.${ident}'
							ctx.used_calls[call_expr.caller][isk] = call_expr.caller == isk
							ctx.call_s[isk]++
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
										ctx.used_calls[call_expr.caller][sssk] = call_expr.caller == sssk
										ctx.call_s[sssk]++
									}
								}
							}
						} else {
							panic('(${@FILE_LINE}) unexpected type "${callee.left.type_name()}" of left hand side of `MemberExpr` of member ${callee.ident}')
						}
					}
					else {
						// panic('(${@FILE_LINE}) unsupported CallExpr callee: ${callee.type_name()}')
					}
				}
				for arg in node.args {
					match arg {
						ast.IdentExpr {
							ident := arg.value
							obj_opt, scope := facts.find_ident(ident, key)
							if obj_opt != none {
								isk := '${scope.name}.${ident}'
								ctx.used_calls[call_expr.caller][isk] = call_expr.caller == isk
								ctx.call_s[isk]++
							}
						}
						ast.MemberExpr {
							// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
							if arg.left is ast.IdentExpr {
								ident_left := (arg.left as ast.IdentExpr).value
								obj_opt, _ := facts.find_ident(ident_left, key)
								if obj_opt != none {
									type := obj_opt.type()
									if type is types.Struct {
										st_type_obj_opt, st_type_obj_scope := facts.find_ident(type.ident,
											key)
										if st_type_obj_opt != none {
											sssk := '${st_type_obj_scope.name}.${type.ident}.${arg.ident}'
											ctx.used_calls[call_expr.caller][sssk] = call_expr.caller == sssk
											ctx.call_s[sssk]++
										}
									}
								}
							} else {
								panic('(${@FILE_LINE}) unexpected type "${arg.left.type_name()}" of left hand side of `MemberExpr` of member ${arg.ident}')
							}
						}
						else {
							// panic('(${@FILE_LINE}) unsupported CallExpr arg: ${arg.type_name()}')
						}
					}
				}
			} else if mut node is ast.IdentExpr {
				// dump(node)
				ident := node.value
				key := Key.from_string(node.scope_key())
				obj_opt, _ := facts.find_ident(ident, key)
				if obj_opt != none {
					// dump(obj_opt)
					if obj_opt is types.Type {
						if obj_opt is types.FnType {
							ctx.used_calls[node.scope][key.str()] = false
							ctx.call_s[key.str()]++
						}
					}
					// isk := '${scope.name}.${ident}'
					// ctx.used_calls[call_expr.caller][isk] = call_expr.caller == isk
					// ctx.call_s[isk]++
				}
			}
		}
		return ast.FnVisitControl{}
	}
	ctx := &CtxMarkCallUsage{
		facts: facts
	}
	p.visit_node(mut p, fn_v, ctx)

	used_calls := ctx.used_calls.clone()
	call_s := ctx.call_s.clone()

	mut new_program_body := []ast.Stmt{cap: p.body.len}
	for stmt in p.body {
		// TODO: find much much better way to keep the AST + types in sync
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
			eprintln('> facts function heat:')
		}
		for fn_decl in fn_decls {
			eprintln('>  * ${fn_decl.ident} weight: ${fn_decl.weight} heat: ${fn_decl.heat} calls: ${fn_decl.calls}')
		}
	}

	for fn_decl in fn_decls {
		include_function := fn_decl.calls > 0 || fn_decl.ident == '${w.c_main_fn_scope_key}'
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
			$if trace_facts ? {
				eprintln('> facts skipping unused ${call_type} "${fn_decl.ident}"')
			}
			facts.unused_fn_exprs[fn_decl.fn_expr.scope_key()] = fn_decl.fn_expr
		} else {
			$if trace_facts ? {
				call_type := fn_decl.fn_expr.call_type()
				eprintln('> facts including used ${call_type} "${fn_decl.ident}"')
			}
			new_program_body << fn_decl.decl_stmt
			facts.used_fn_exprs[fn_decl.fn_expr.scope_key()] = fn_decl.fn_expr
		}
	}

	p.body.clear()
	for stmt in new_program_body {
		p.body << stmt
	}

	for fn_call in fn_calls {
		p.body << ast.Stmt(ast.ExprStmt{
			expr: fn_call
		})
	}

	if facts.has_main_fn {
		p.body << ast.Stmt(ast.ExprStmt{
			expr: ast.CallExpr{
				callee: ast.Expr(ast.IdentExpr{
					value: w.c_main_fn_ident
					scope: w.c_main_fn_scope
				})
				caller: w.c_main_fn_scope
			}
		})
	}
}

fn enrich_struct_init_exprs(mut p ast.Program, mut facts Facts, config CheckConfig) {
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
				}
			}
		}
		return ast.FnVisitControl{}
	}
	p.visit_node(mut p, fn_v, facts)
}
