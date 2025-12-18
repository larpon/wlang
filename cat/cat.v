// The CAT: "Check And Transform"
module cat

import w
import w.vm
import w.ast
import w.facts as _ { Facts, ScopeKey }
import w.types

$if time_cat ? || time_all ? {
	import time
}

@[params]
pub struct RunConfig {}

@[params]
pub struct CatConfig {
pub:
	facts &Facts
}

@[params]
pub struct CompileTimeConfig {
	bytecode vm.Fn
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

pub struct Cat {
mut:
	facts        &Facts
	comptime_fns map[string]vm.Fn
}

pub fn make(config CatConfig) Cat {
	return Cat{
		facts: config.facts
	}
}

// check_main checks specific things related to the main() function.
pub fn (mut c Cat) check_main(mut program ast.Program, node ast.FnExpr) {
	ident := node.ident
	if c.facts.has_main_fn {
		program.error('(${@FILE_LINE}) function "${ident}" can only be declared once in a program',
			pos: node.pos
		)
	}
	if node.captures.len > 0 {
		program.error('(${@FILE_LINE}) function "${ident}" can not be a closure and may thus not capture variables',
			pos: node.pos
		)
	}
	if node.params.len > 0 {
		program.error('(${@FILE_LINE}) function "${ident}" can not take parameters',
			pos: node.pos
		)
	}
	c.facts.has_main_fn = true
}

// check_and_transform expects `program` to be a full program AST.
pub fn (mut c Cat) check_and_transform(mut program ast.Program, config RunConfig) {
	assert c.facts != unsafe { nil }
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}

	for stmt in program.body {
		if stmt is ast.StructDeclStmt {
			c.facts.struct_decls[stmt.ident] = stmt
		}
		if stmt is ast.DeclStmt {
			fn_expr := stmt.value
			if fn_expr is ast.FnExpr {
				if fn_expr.scope_id() == w.c_main_fn_scope_id {
					c.check_main(mut program, fn_expr)
				}
			}
		}
	}

	c.complete_types(mut program, config) or { panic(err) }

	c.rewrite(mut program, config)

	c.comptime(mut program) or { panic(err) }
	// return facts
}

// rewrite rewrites the program AST in various ways that makes the program more reliable.
pub fn (mut c Cat) rewrite(mut program ast.Program, config RunConfig) {
	initial_steps(mut program, mut c.facts, config)
	enrich_struct_init_exprs(mut program, mut c.facts, config)
}

struct CtxCallUsage {
pub mut:
	facts      &Facts = unsafe { nil }
	used_calls map[string]map[string]bool
	call_s     map[string]int
}

fn initial_steps(mut p ast.Program, mut facts Facts, config RunConfig) {
	if !facts.has_main_fn {
		return
	}

	mut fn_decls := []DeclStmtSortInfo{}
	mut fn_calls := []ast.CallExpr{}
	mut fn_call_heat := map[string]int{}

	fn_v := fn (mut p ast.Program, mut node ast.Node, user_ptr voidptr) ast.FnVisitControl {
		mut ctx := unsafe { &CtxCallUsage(user_ptr) }
		// mut facts := unsafe { &Facts(user_ptr) }
		mut facts := ctx.facts
		if mut node is ast.Expr {
			if mut node is ast.CallExpr {
				// dump(node)
				call_expr := node
				callee := call_expr.callee
				key := ScopeKey.from_id(call_expr.scope_id)
				match callee {
					ast.IdentExpr {
						ident := callee.value
						obj_opt, scope := facts.find_object(ident, key)
						if obj_opt != none {
							isk := '${scope.name}.${ident}'
							ctx.used_calls[call_expr.scope_id][isk] = call_expr.scope_id == isk
							ctx.call_s[isk]++
						}
					}
					ast.MemberExpr {
						// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
						if callee.left is ast.IdentExpr {
							ident_left := (callee.left as ast.IdentExpr).value
							obj_opt, _ := facts.find_object(ident_left, key)
							if obj_opt != none {
								type := obj_opt.type()
								if type is types.Struct {
									st_type_obj_opt, st_type_obj_scope := facts.find_type(type.ident,
										key)
									if st_type_obj_opt != none {
										sssk := '${st_type_obj_scope.name}.${type.ident}.${callee.ident}'
										ctx.used_calls[call_expr.scope_id][sssk] = call_expr.scope_id == sssk
										ctx.call_s[sssk]++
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
			} else if mut node is ast.IdentExpr {
				ident := node.value
				key := ScopeKey.from_id(node.scope_id())
				type_opt, _ := facts.find_type(ident, key)
				if type_opt != none {
					if type_opt is types.FnType {
						ident_scope_id := key.id()
						ctx.used_calls[node.scope_id][ident_scope_id] = false
						ctx.call_s[ident_scope_id]++
					}
				}
			}
		}
		return ast.FnVisitControl{}
	}
	ctx := &CtxCallUsage{
		facts: facts
	}
	p.visit_node(mut p, fn_v, ctx)

	used_calls := ctx.used_calls.clone()
	call_s := ctx.call_s.clone()

	// TODO: collect call graph (CallExpr) in parser? Now that we added a way to look up what function we are called by...
	// dump(used_calls)

	mut new_program_body := []ast.Stmt{cap: p.body.len}
	for stmt in p.body {
		// TODO: find much much better way to keep the AST + types in sync
		if stmt is ast.DeclStmt {
			fn_expr := stmt.value
			if fn_expr is ast.FnExpr {
				ssk := fn_expr.scope_id()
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
					ident:     fn_expr.scope_id()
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
		if fn_decl.ident == w.c_main_fn_scope_id {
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
		include_function := fn_decl.calls > 0 || fn_decl.ident == '${w.c_main_fn_scope_id}'
		if !include_function {
			facts.mark(ast.Expr(fn_decl.fn_expr), .unused)
		} else {
			new_program_body << fn_decl.decl_stmt
			facts.mark(ast.Expr(fn_decl.fn_expr), .used)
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
				callee:   ast.Expr(ast.IdentExpr{
					value:    w.c_main_fn_ident
					scope_id: w.c_main_fn_scope
				})
				scope_id: w.c_main_fn_scope
			}
		})
	}
}

fn enrich_struct_init_exprs(mut p ast.Program, mut facts Facts, config RunConfig) {
	// NOTE: So... When initializing a struct in code with an empty (or partial) body: `s := Struct{}`
	// We need to set default "0" values for fields not explicitly mentioned.
	// We do that here so the AST contain the values instead of having to look it up somehow independently
	// for each backend. Especially useful for the bytecode compiler.
	fn_v := fn (mut p ast.Program, mut node ast.Node, user_ptr voidptr) ast.FnVisitControl {
		mut facts := unsafe { &Facts(user_ptr) }
		if mut node is ast.Expr {
			if mut node is ast.StructInitExpr {
				ident := node.type_ident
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
