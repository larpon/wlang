// The CAT: "Check And Transform"
module cat

import w
import w.ast
import w.facts as _ { CallUsage, Facts, ScopeKey }
import w.types

$if time_cat ? || time_all ? {
	import time
}

@[params]
pub struct FinalizeConfig {}

@[params]
pub struct CatConfig {
pub:
	facts &Facts
}

// TODO: REMOVE if it stays unused (marked 20260108)
@[params]
pub struct CompileTimeConfig {}

pub struct DeclStmtSortInfo {
pub mut:
	decl_stmt ast.DeclStmt
	fn_expr   ast.FnExpr
	ident     string
	heat      int
	usage     CallUsage
	weight    int
}

pub enum Mode {
	imports
	compile_time_execution
}

pub struct Cat {
mut:
	mode  Mode
	facts &Facts
}

pub fn make(config CatConfig) Cat {
	return Cat{
		facts: config.facts
	}
}

// check_main checks specific things related to the main() function.
pub fn (mut c Cat) check_main(mut code_ast ast.AST, node ast.FnExpr) {
	ident := node.ident
	if c.facts.has_main_fn {
		code_ast.error('(${@FILE_LINE}) function "${ident}" can only be declared once in a program',
			pos: node.pos
		)
	}
	if node.captures.len > 0 {
		code_ast.error('(${@FILE_LINE}) function "${ident}" can not be a closure and may thus not capture variables',
			pos: node.pos
		)
	}
	if node.params.len > 0 {
		code_ast.error('(${@FILE_LINE}) function "${ident}" can not take parameters',
			pos: node.pos
		)
	}
	c.facts.has_main_fn = true
}

// finalize finalizes `code_ast` by checking various AST constructs and making various transformations
// to the AST e.g. transformations of `ast.CompTime*` nodes to `ast.*LitExpr`.
// finalize expects `code_ast` to be a full AST.
pub fn (mut c Cat) finalize(mut code_ast ast.AST, config FinalizeConfig) {
	assert c.facts != unsafe { nil }
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	c.prepare(mut code_ast, config)

	$if trace_facts ? {
		if c.facts.has_main_fn {
			eprintln('> facts ${code_ast.type} has main function')
		} else {
			eprintln('> facts ${code_ast.type} has NO main function')
		}
	}

	// NOTE: order is important here. Doing imports first lets us have complete types for each module.
	// This is *extremely* valuable in terms of lowered complexity when completing the rest of a program/module
	c.imports(mut code_ast) or { panic(err) }

	c.complete_types(mut code_ast, config) or { panic(err) }

	c.rewrite(mut code_ast, config)

	c.comptime(mut code_ast) or { panic(err) }

	c.post_comptime(mut code_ast, config)

	assert c.sanity_checks(code_ast) == true
}

// prepare prepares the CAT with data needed in later stages
fn (mut c Cat) prepare(mut code_ast ast.AST, config FinalizeConfig) {
	// if code_ast.type == .module && code_ast.modules.len > 0 {
	// 	code_ast.error('(${@FILE_LINE}) ${code_ast.type} "${code_ast.scope_id}" can not have sub-modules (YET?), only "${w.c_main_fn_scope}" can')
	// }
	for stmt in code_ast.body {
		if stmt is ast.StructDeclStmt {
			c.facts.struct_decls[stmt.scope_id()] = stmt
		}
		if stmt is ast.DeclStmt {
			fn_expr := stmt.value
			if fn_expr is ast.FnExpr {
				if code_ast.type != .program && fn_expr.ident == w.c_main_fn_ident {
					code_ast.error('(${@FILE_LINE}) ${code_ast.type} "${code_ast.scope_id}" can not define a main function, only "${w.c_main_fn_scope}" can',
						pos: fn_expr.pos
					)
				}
				if fn_expr.scope_id() == w.c_main_fn_scope_id {
					c.check_main(mut code_ast, fn_expr)
				}
			}
		}
	}
}

// rewrite rewrites the program AST in various ways that makes the program more reliable.
pub fn (mut c Cat) rewrite(mut code_ast ast.AST, config FinalizeConfig) {
	initial_steps(mut code_ast, mut c.facts, config)
	enrich_struct_init_exprs(mut code_ast, mut c.facts, config)
}

pub fn (mut c Cat) post_comptime(mut code_ast ast.AST, config FinalizeConfig) {
	// TODO: does not do what it should yet... The idea is to remove unused functions that where only used at compile time
	mut facts := c.facts

	facts.stats.used_calls.clear()
	code_ast.visit_node(mut code_ast, fn_usage_collect, facts)

	used_calls := unsafe { &facts.stats.used_calls } // .clone()
	mut call_s := map[string]CallUsage{}
	for _, used_scopes in used_calls {
		for k, used_call in used_scopes {
			call_s[k].references += used_call.references
			call_s[k].rt_calls += used_call.rt_calls
			call_s[k].ct_calls += used_call.ct_calls
		}
	}

	$if trace_facts ? {
		eprintln('> facts === POST COMPILE TIME ===')

		if used_calls.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, call_usage in call_s {
			assert call_usage.ct_calls == 0
			eprintln('>  * ${ident} references: ${call_usage.references} calls: ${call_usage.rt_calls} (runtime) ${call_usage.ct_calls} (comptime)')
		}
	}

	// for fn_decl in fn_decls {
	// 	include_function := fn_decl.usage.rt_calls > 0 || fn_decl.usage.references > 0
	// 		|| fn_decl.ident == w.c_main_fn_scope_id
	// 	if !include_function {
	// 		facts.mark(ast.Expr(fn_decl.fn_expr), .unused)
	// 	} else {
	// 		new_program_body << fn_decl.decl_stmt
	// 		facts.mark(ast.Expr(fn_decl.fn_expr), .used)
	// 	}
	// }
}

// TODO: find a much nicer solution for this.
fn fn_usage_collect(mut code_ast ast.AST, mut node ast.Node, user_ptr voidptr) ast.FnVisitControl {
	mut facts := unsafe { &Facts(user_ptr) }
	if mut node is ast.Expr {
		if mut node is ast.CompTimeExpr {
			if node.ident == .run {
				call_expr := (node.expr as ast.CallExpr)
				callee := call_expr.callee
				key := ScopeKey.from_id(call_expr.scope_id)
				match callee {
					ast.IdentExpr {
						ident := callee.value
						type_opt, scope := facts.find_type(ident, key)
						if type_opt != none {
							assert type_opt is types.FnType
							isk := '${scope.name}.${ident}'
							mut call_usage := facts.stats.used_calls[call_expr.scope_id][isk] or {
								CallUsage{}
							}
							call_usage.is_recursive = call_expr.scope_id == isk
							// call_usage.references++
							call_usage.ct_calls++
							call_usage.rt_calls--
							facts.stats.used_calls[call_expr.scope_id][isk] = call_usage
						}
					}
					// ast.MemberExpr {
					// 	// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
					// 	if callee.left is ast.IdentExpr {
					// 		ident_left := (callee.left as ast.IdentExpr).value
					//
					// 		if module_ := facts.modules[ident_left] {
					// 			module_id := module_.scope_id
					// 			module_scope_key := ScopeKey.from_id(module_id)
					// 			obj_opt, _ := facts.find_object(callee.ident, module_scope_key)
					// 			if obj_opt != none {
					// 				isk := '${module_id}.${callee.ident}'
					// 				mut call_usage := facts.stats.used_calls[call_expr.scope_id][isk] or {
					// 					panic('WHOOPS') // CallUsage{}
					// 				}
					// 				call_usage.is_recursive = false // call_expr.scope_id == isk
					// 				// call_usage.references++
					// 				call_usage.ct_calls++
					// 				call_usage.rt_calls--
					// 				facts.stats.used_calls[call_expr.scope_id][isk] = call_usage
					// 			}
					// 		} else {
					// 			obj_opt, _ := facts.find_object(ident_left, key)
					// 			if obj_opt != none {
					// 				type := obj_opt.type()
					// 				if type is types.Struct {
					// 					st_type_obj_opt, st_type_obj_scope := facts.find_type(type.ident,
					// 						key)
					// 					if st_type_obj_opt != none {
					// 						sssk := '${st_type_obj_scope.name}.${type.ident}.${callee.ident}'
					// 						mut call_usage := facts.stats.used_calls[call_expr.scope_id][sssk] or {
					// 							panic('WHOOPS') // CallUsage{}
					// 						}
					// 						call_usage.is_recursive = call_expr.scope_id == sssk
					// 						// call_usage.references++
					// 						call_usage.ct_calls++
					// 						call_usage.rt_calls--
					// 						facts.stats.used_calls[call_expr.scope_id][sssk] = call_usage
					// 					}
					// 				}
					// 			}
					// 		}
					// 	} else {
					// 		panic('(${@FILE_LINE}) unexpected type "${callee.left.type_name()}" of left hand side of `MemberExpr` of member ${callee.ident}')
					// 	}
					// }
					// ast.FnExpr {
					// 	ident := callee.ident
					// 	obj_opt, scope := facts.find_object(ident, key)
					// 	if obj_opt != none {
					// 		isk := '${scope.name}.${ident}'
					// 		mut call_usage := facts.stats.used_calls[call_expr.scope_id][isk] or {
					// 			panic('WHOOPS') // CallUsage{}
					// 		}
					// 		call_usage.is_recursive = call_expr.scope_id == isk
					// 		// call_usage.references++
					// 		call_usage.ct_calls++
					// 		call_usage.rt_calls--
					// 		facts.stats.used_calls[call_expr.scope_id][isk] = call_usage
					// 	}
					// }
					// ast.CallExpr {
					// 	mut n := ast.Expr(callee)
					// 	fn_usage_collect(mut code_ast, mut n, user_ptr)
					// }
					else {
						panic('(${@FILE_LINE}) unsupported CallExpr callee: ${callee.type_name()}')
					}
				}
			}
		}
		if mut node is ast.CallExpr {
			// dump(node)
			call_expr := node
			callee := call_expr.callee
			key := ScopeKey.from_id(call_expr.scope_id)
			match callee {
				ast.IdentExpr {
					ident := callee.value
					type_opt, scope := facts.find_type(ident, key)
					if type_opt != none {
						assert type_opt is types.FnType
						isk := '${scope.name}.${ident}'
						mut call_usage := facts.stats.used_calls[call_expr.scope_id][isk] or {
							CallUsage{}
						}
						call_usage.is_recursive = call_expr.scope_id == isk
						// call_usage.references++
						call_usage.rt_calls++
						facts.stats.used_calls[call_expr.scope_id][isk] = call_usage
					}
				}
				ast.MemberExpr {
					// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
					if callee.left is ast.IdentExpr {
						ident_left := (callee.left as ast.IdentExpr).value

						if module_ := facts.modules[ident_left] {
							module_id := module_.scope_id
							module_scope_key := ScopeKey.from_id(module_id)
							type_opt, _ := facts.find_type(callee.ident, module_scope_key)
							if type_opt != none {
								assert type_opt is types.FnType
								isk := '${module_id}.${callee.ident}'
								mut call_usage := facts.stats.used_calls[call_expr.scope_id][isk] or {
									CallUsage{}
								}
								call_usage.is_recursive = false // call_expr.scope_id == isk
								// call_usage.references++
								call_usage.rt_calls++
								facts.stats.used_calls[call_expr.scope_id][isk] = call_usage
							}
						} else {
							var_opt, _ := facts.find_var(ident_left, key)
							if var_opt != none {
								type := var_opt.type
								if type is types.Struct {
									type_opt, type_scope := facts.find_type(type.ident,
										key)
									if type_opt != none {
										sssk := '${type_scope.name}.${type.ident}.${callee.ident}'
										mut call_usage := facts.stats.used_calls[call_expr.scope_id][sssk] or {
											CallUsage{}
										}
										call_usage.is_recursive = call_expr.scope_id == sssk
										// call_usage.references++
										call_usage.rt_calls++
										facts.stats.used_calls[call_expr.scope_id][sssk] = call_usage
									}
								}
							}
						}
					} else {
						panic('(${@FILE_LINE}) unexpected type "${callee.left.type_name()}" of left hand side of `MemberExpr` of member ${callee.ident}')
					}
				}
				ast.FnExpr {
					ident := callee.ident
					type_opt, scope := facts.find_type(ident, key)
					if type_opt != none {
						assert type_opt is types.FnType
						isk := '${scope.name}.${ident}'
						mut call_usage := facts.stats.used_calls[call_expr.scope_id][isk] or {
							CallUsage{}
						}
						call_usage.is_recursive = call_expr.scope_id == isk
						call_usage.references++
						call_usage.rt_calls++
						facts.stats.used_calls[call_expr.scope_id][isk] = call_usage
					}
				}
				ast.CallExpr {
					mut n := ast.Expr(callee)
					fn_usage_collect(mut code_ast, mut n, user_ptr)
				}
				else {
					panic('(${@FILE_LINE}) unsupported CallExpr callee: ${callee.type_name()}')
				}
			}
		} else if mut node is ast.IdentExpr {
			ident := node.value
			key := ScopeKey.from_id(node.scope_id())
			type_opt, scope := facts.find_type(ident, key)
			if type_opt != none {
				if type_opt is types.FnType {
					ident_scope_id := '${scope.name}.${ident}'
					mut call_usage := facts.stats.used_calls[node.scope_id][ident_scope_id] or {
						CallUsage{}
					}
					// call_usage.is_recursive = false
					call_usage.references++
					facts.stats.used_calls[node.scope_id][ident_scope_id] = call_usage
				}
			}
		}
	}
	return ast.FnVisitControl{}
}

fn initial_steps(mut code_ast ast.AST, mut facts Facts, config FinalizeConfig) {
	mut fn_decls := []DeclStmtSortInfo{}
	mut fn_calls := []ast.CallExpr{}
	mut fn_call_heat := map[string]int{}

	facts.stats.used_calls.clear()
	code_ast.visit_node(mut code_ast, fn_usage_collect, facts)

	// used_calls := unsafe { &facts.stats.used_calls }// .clone()
	used_calls := facts.stats.used_calls.clone()
	mut call_s := map[string]CallUsage{}
	for _, used_scopes in used_calls {
		for k, used_call in used_scopes {
			// TODO: this is an important sanity check to have but it is expensive...
			for mod_name in facts.modules.keys() {
				assert k.count('${mod_name}.${mod_name}') == 0
			}
			assert k.count('main.main') == 0
			call_s[k].references += used_call.references
			call_s[k].rt_calls += used_call.rt_calls
			call_s[k].ct_calls += used_call.ct_calls
		}
	}

	// TODO: collect call graph (CallExpr) in parser? Now that we added a way to look up what function we are called by...
	// dump(used_calls)

	mut new_program_body := []ast.Stmt{cap: code_ast.body.len}
	for stmt in code_ast.body {
		if stmt is ast.DeclStmt {
			fn_expr := stmt.value
			if fn_expr is ast.FnExpr {
				ssk := fn_expr.scope_id()
				for _, calls in used_calls {
					if call := calls[ssk] {
						if call.is_recursive {
							continue
						}
						fn_call_heat[ssk]++
					}
				}
				fn_decls << DeclStmtSortInfo{
					decl_stmt: stmt
					fn_expr:   fn_expr
					ident:     ssk
					usage:     call_s[ssk]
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
		fn_decl.weight = fn_decl.heat - (fn_decl.usage.rt_calls + fn_decl.usage.references)
		if fn_decl.ident == w.c_main_fn_scope_id {
			fn_decl.weight = -2 * fn_decls.len
		}
	}

	if facts.has_main_fn {
		fn_decls.sort(a.weight > b.weight)
	}

	$if trace_facts ? {
		eprintln('> facts === PRE COMPILE TIME ===')
		if code_ast.type == .program {
			for mod_id, _ in facts.fn_cache {
				eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") compiled bytecode "${mod_id}"')
			}
		}

		if used_calls.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, call_usage in call_s {
			eprintln('>  * ${ident} references: ${call_usage.references} calls: ${call_usage.rt_calls} (runtime) ${call_usage.ct_calls} (comptime)')
		}
		if fn_decls.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") functions heat:')
		} else {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") functions heat (no fn declarations)')
		}
		for fn_decl in fn_decls {
			eprintln('>  * ${fn_decl.ident} weight: ${fn_decl.weight} heat: ${fn_decl.heat} references: ${fn_decl.usage.references} calls: ${fn_decl.usage.rt_calls} (runtime) ${fn_decl.usage.ct_calls} (comptime)')
		}
	}

	for fn_decl in fn_decls {
		include_function := fn_decl.usage.rt_calls > 0 || fn_decl.usage.references > 0
			|| fn_decl.ident == w.c_main_fn_scope_id
		if !include_function {
			facts.mark(ast.Expr(fn_decl.fn_expr), .unused)
		} else {
			new_program_body << fn_decl.decl_stmt
			facts.mark(ast.Expr(fn_decl.fn_expr), .used)
		}
	}

	// TODO: remove unused fn decls for scripts (!facts.has_main_fn)
	if facts.has_main_fn {
		code_ast.body.clear()
		for stmt in new_program_body {
			code_ast.body << stmt
		}

		for fn_call in fn_calls {
			code_ast.body << ast.Stmt(ast.ExprStmt{
				expr: fn_call
			})
		}

		code_ast.body << ast.Stmt(ast.ExprStmt{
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

fn enrich_struct_init_exprs(mut code_ast ast.AST, mut facts Facts, config FinalizeConfig) {
	// NOTE: So... When initializing a struct in code with an empty (or partial) body: `s := Struct{}`
	// We need to set default "0" values for fields not explicitly mentioned.
	// We do that here so the AST contain the values instead of having to look it up somehow independently
	// for each backend. Especially useful for the bytecode compiler.
	fn_v := fn (mut code_ast ast.AST, mut node ast.Node, user_ptr voidptr) ast.FnVisitControl {
		mut facts := unsafe { &Facts(user_ptr) }
		if mut node is ast.Expr {
			if mut node is ast.StructInitExpr {
				ident := '${code_ast.scope_id}.${node.type_ident}'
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
	code_ast.visit_node(mut code_ast, fn_v, facts)
}
