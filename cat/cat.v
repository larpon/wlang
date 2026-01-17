// The CAT: "Check And Transform"
module cat

import w
import w.ast
import w.facts as _ { Facts, ScopeKey, Usage }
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
	usage     Usage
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

	usages := facts.stats.usages.clone()
	calls := facts.calls()

	$if trace_facts ? {
		eprintln('> facts === POST COMPILE TIME *BEFORE* (${code_ast.type} "${code_ast.scope_id}") ===')

		if usages.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, usage in calls {
			assert usage.ct_calls == 0
			if usage.references == 1 && usage.rt_calls == 0 && usage.ct_calls == 0 {
				eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
					usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime) **TODO: UNUSED, COULD BE REMOVED FROM AST**')
			} else {
				eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
					usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime)')
			}
		}
	}

	// TODO: assert that the stats *BEFORE* a clean run is the same as *AFTER* this will ensure data integrity.
	facts.stats.usages.clear()
	code_ast.visit_node(mut code_ast, usage_collect_cb, facts)

	usages_after := facts.stats.usages.clone()
	calls_after := facts.calls()

	// assert usages_after == usages
	// assert calls_after == calls

	$if trace_facts ? {
		eprintln('> facts === POST COMPILE TIME *AFTER* (${code_ast.type} "${code_ast.scope_id}") ===')
		if usages_after.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, usage in calls_after {
			assert usage.ct_calls == 0
			eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
				usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime)')
		}
	}

	// dump(facts.scopes)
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
fn usage_collect_cb(mut code_ast ast.AST, mut node ast.Node, user_ptr voidptr) ast.FnVisitControl {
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
							ident_scope_id := '${scope.name}.${ident}'
							facts.update_usage(call_expr.scope_id, ident_scope_id,
								ct_calls: 1
								// NOTE: this is hack because of how the AST is traversed.
								// Currently we can only do comptime on ASTs that can actually run. So programs
								// that have a main function have to have their definition orders resolved/sorted
								// since W allows e.g. method definitions before definition of the receiver
								// (but only in programs with a main). Usage collection is currently used for this ordering,
								// so for some reason the function is also counted as a runtime call when the tree is traversed.
								rt_calls: -1
							)
						}
					}
					else {
						panic('(${@FILE_LINE}) unsupported CallExpr callee: ${callee.type_name()}')
					}
				}
			}
		} else if mut node is ast.CallExpr {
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
						ident_scope_id := '${scope.name}.${ident}'
						facts.update_usage(call_expr.scope_id, ident_scope_id,
							rt_calls: 1
						)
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
								ident_scope_id := '${module_id}.${callee.ident}'
								facts.update_usage(call_expr.scope_id, ident_scope_id,
									rt_calls: 1
								)
							}
						} else {
							var_opt, _ := facts.find_var(ident_left, key)
							// dump(var_opt)
							if var_opt != none {
								type := var_opt.type
								if type is types.Struct {
									type_opt, type_scope := facts.find_type(type.ident,
										key)
									if type_opt != none {
										sident_scope_id := '${type_scope.name}.${type.ident}.${callee.ident}'
										facts.update_usage(call_expr.scope_id, sident_scope_id,
											rt_calls: 1
										)
									}
								} else {
									panic('(${@FILE_LINE}) unhandled type "${type.type_name()}" of left hand side of `MemberExpr` of member ${callee.ident}')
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
						ident_scope_id := '${scope.name}.${ident}'
						facts.update_usage(call_expr.scope_id, ident_scope_id,
							references: 1
						)
					}
				}
				ast.CallExpr {
					mut n := ast.Expr(callee)
					usage_collect_cb(mut code_ast, mut n, user_ptr)
				}
				else {
					panic('(${@FILE_LINE}) unsupported CallExpr callee: ${callee.type_name()}')
				}
			}
		} else if mut node is ast.IdentExpr {
			ident := node.value
			type_opt, scope := facts.find_type(ident, ScopeKey.from_id(node.scope_id()))
			if type_opt != none {
				if type_opt is types.FnType {
					ident_scope_id := '${scope.name}.${ident}'
					facts.update_usage(node.scope_id, ident_scope_id, references: 1)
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

	facts.stats.usages.clear()
	code_ast.visit_node(mut code_ast, usage_collect_cb, facts)

	// usages := unsafe { &facts.stats.usages }// .clone()
	usages := facts.stats.usages.clone()
	call_s := facts.calls()

	// TODO: these are important sanity checks to have, but expensive...
	for k in call_s.keys() {
		for mod_name in facts.modules.keys() {
			assert k.count('${mod_name}.${mod_name}') == 0
		}
		assert k.count('main.main') == 0
	}

	// TODO: `facts.stats.usage` probably is a better fit and metric; find a better way to remove unused stuff from the AST...
	// The type system can be used to locate functions also...
	mut new_program_body := []ast.Stmt{cap: code_ast.body.len}
	for stmt in code_ast.body {
		if stmt is ast.DeclStmt {
			fn_expr := stmt.value
			if fn_expr is ast.FnExpr {
				ssk := fn_expr.scope_id()
				for _, calls in usages {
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
		// TODO: bite it and do a full dependency graph on top-level statements (except in no-main/script mode)
		fn_decls.sort(a.weight > b.weight)
	}

	$if trace_facts ? {
		eprintln('> facts === PRE COMPILE TIME (${code_ast.type} "${code_ast.scope_id}") ===')
		if code_ast.type == .program {
			for mod_id, _ in facts.fn_cache {
				eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") compiled bytecode "${mod_id}"')
			}
		}

		if usages.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, usage in call_s {
			eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
				usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime)')
		}
		if fn_decls.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") functions heat:')
		} else {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") functions heat (no fn declarations)')
		}
		for fn_decl in fn_decls {
			eprintln('>  * ${fn_decl.ident} weight: ${fn_decl.weight} heat: ${fn_decl.heat} references: ${fn_decl.usage.references} calls: ${
				fn_decl.usage.ct_calls + fn_decl.usage.rt_calls} (${fn_decl.usage.ct_calls} comptime / ${fn_decl.usage.rt_calls} runtime)')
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
		// TODO: this sorting should be done *before* `imports` since then all code will be compilable from there?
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
		facts.update_usage(w.c_main_fn_scope, w.c_main_fn_scope_id, references: 1, rt_calls: 1)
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
				// key := ScopeKey.from_id('${stmt.scope_id}.${ident}')
				// type_type, scope := facts.find_type_or_error(ident, key) or {
				// 	panic('(${@FILE_LINE}) could not find type for ${ident}')
				// }
				ident := '${code_ast.scope_id}.${node.type_ident}'
				if decl := facts.struct_decls[ident] {
					for field in decl.fields {
						if !node.has_field(field.ident) {
							default := if default_expr := field.default {
								default_expr
							} else {
								field.default_value()
							}
							node.add_field(field.ident, ident, default)
						}
					}
				}
			}
		}
		return ast.FnVisitControl{}
	}
	code_ast.visit_node(mut code_ast, fn_v, facts)
}
