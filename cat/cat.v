// The CAT: "Check And Transform"
module cat

import os
import w.lexer
import w.parser
import w.errors
// TODO: ^ only for $load move to other file/function
import w
import w.ast
import w.vm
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
	usage     Usage
}

pub enum Mode {
	imports
	compile_time_execution
}

pub struct Cat {
mut:
	mode           Mode
	facts          &Facts
	tl_vm_compiler vm.Compiler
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
// NOTE: it is strongly adviced that programmers handle any `code_ast.errors` after calling this method
pub fn (mut c Cat) finalize(mut code_ast ast.AST, config FinalizeConfig) {
	assert c.facts != unsafe { nil }
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	c.prepare(mut code_ast, config) or { panic(err) }

	// NOTE: order is important here. Doing imports first lets us have complete types for each module.
	// This is *extremely* valuable in terms of lowered complexity when completing the rest of a program/module
	c.imports(mut code_ast) or { panic(err) }

	c.rewrite(mut code_ast, config) // NOTE: can be moved up currently...

	c.comptime(mut code_ast) or { panic(err) }

	// After compile time, register any missing types
	c.register_missing_types(code_ast.body) or { panic(err) }

	c.post_comptime(mut code_ast, config)

	assert c.sanity_checks(code_ast) == true

	$if trace_facts ? {
		eprintln('> cat ${@FN} done')
	}
}

// prepare prepares the CAT with data needed in later stages
fn (mut c Cat) prepare(mut code_ast ast.AST, config FinalizeConfig) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	// if code_ast.type == .module && code_ast.modules.len > 0 {
	// 	code_ast.error('(${@FILE_LINE}) ${code_ast.type} "${code_ast.scope_id}" can not have sub-modules (YET?), only "${w.c_main_fn_scope}" can')
	// }

	for stmt in code_ast.body {
		match stmt {
			ast.DeclStmt {
				if stmt.value is ast.FnExpr {
					fn_expr := stmt.value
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
			else {}
		}
	}

	$if trace_facts ? {
		if c.facts.has_main_fn {
			eprintln('> facts ${code_ast.type} has main function')
		} else {
			eprintln('> facts ${code_ast.type} has NO main function')
		}
	}

	mut new_body := []ast.Stmt{}

	for stmt in code_ast.body {
		match stmt {
			ast.CompTimeStmt {
				match stmt.ident {
					.load {
						defer {
							c.facts.stats.comptime_stmt--
						}
						// TODO: this can be made into a CAT method and probably be reused in non-top-level `$load <expr>` compile time scenarios
						str_expr := ((stmt.stmt as ast.ExprStmt).expr as ast.StringExpr)
						// NOTE: interpolated string can not be used
						mut code_file_path := str_expr.value
						if !str_expr.hints.has(.compile_time_const) {
							code_ast.error('(${@FILE_LINE}) "\$load" argument "${code_file_path}" is not a constant string',
								pos: str_expr.pos
							)
							return
						}
						if code_file_path.starts_with('.${os.path_separator}')
							|| code_file_path.starts_with('..${os.path_separator}') {
							input_loaded_from := c.facts.get_input(stmt.pos.input_id) or {
								code_ast.error('(${@FILE_LINE}) failed loading relative file "${code_file_path}": ${err.msg()}',
									pos: str_expr.pos
								)
								return
							}
							assert input_loaded_from.type == .file
							code_file_path = os.real_path(os.join_path(input_loaded_from.source.all_before_last(os.path_separator),
								code_file_path))
						}

						// NOTE: "mut facts := c.facts" does not work for a couple of reasons I can think of:
						// * "facts.solver" gets reset when parsing starts (because of p.mode(s)) - so loaded code will not get registered in the solver
						// * if parsed as program something errors with "V panic: (compiler_stmt.v) unexpected ErrorStmt encountered during bytecode compilation"
						//   *after* the CAT finalize stage??
						// mut facts := c.facts

						mut facts := Facts.new()
						defer { unsafe { free(facts) } }

						// module_file := os.join_path(module_path, '${module_ident}.w')
						if !os.is_file(code_file_path) {
							code_ast.error('(${@FILE_LINE}) Expected to find file "${code_file_path}" for "\$load" statement',
								pos: str_expr.pos
							)
							return
						}

						input := w.Input{
							source: code_file_path
							type:   .file
						}

						input_id := c.facts.register_input(input)
						input_u8 := input.to(.buffer_u8)!

						$if dump_source ? {
							eprintln('> cat ${@FN} load file "${code_file_path}" source code:')
							input.dump()
						}

						mut l := lexer.make(
							input_id: input_id
							buffer:   input_u8.buffer_u8
						)
						tokens := l.lex_all()
						if l.errors.len > 0 {
							mut w_errors := ''
							for error in l.errors {
								w_errors += errors.pretty(facts, error) + '\n'
							}
							return error(w_errors.trim('\n'))
						}

						mut p := parser.make(
							tokens:    tokens
							buffer:    l.buffer
							facts:     facts
							reset_key: c.facts.key
						)

						mut file_code_ast := p.parse()!
						// file_code_ast.type = .module
						$if dump_ast ? {
							eprintln('> cat ${@FN} load file "${code_file_path}" AST:')
							file_code_ast.dump()
						}
						if p.errors.len > 0 {
							mut w_errors := ''
							for error in p.errors {
								w_errors += errors.pretty(facts, error) + '\n'
							}
							return error(w_errors.trim('\n'))
						}

						c.facts.merge(facts) or {
							return error('(${@FILE_LINE}) error in \$load "${code_file_path}" while merging facts: ${err.msg()}')
						}

						// c.finalize(mut file_code_ast)
						// if file_code_ast.errors.len > 0 {
						// 	mut w_errors := ''
						// 	for error in file_code_ast.errors {
						// 		w_errors += errors.pretty(facts, error) + '\n'
						// 	}
						// 	return error(w_errors.trim('\n'))
						// }

						$if dump_load ? {
							eprintln('> cat ${@FN} load file "${code_file_path}" AST:')
							file_code_ast.dump()
						}
						new_body << file_code_ast.body
					}
					else {
						new_body << stmt
					}
				}
			}
			else {
				new_body << stmt
			}
		}
	}
	code_ast.body.clear()
	code_ast.body = new_body

	// At this point *all* types should have been resolved
	if c.facts.has_main_fn {
		_ := c.facts.scopes[code_ast.scope_id] or {
			panic('(${@FILE_LINE}) failed looking up scope "${code_ast.scope_id}"')
		}
		// dump(ast_scopes)
	} else {
		if code_ast.type == .module {
			_ := c.facts.scopes[code_ast.scope_id] or {
				panic('(${@FILE_LINE}) failed looking up scope "${code_ast.scope_id}"')
			}
		}
	}

	mut top_level_ordered := c.facts.solver.resolve() or { panic(err) }
	$if dump_top_level_order ? {
		eprintln('> facts cat ${@FN} order of resolved dependencies:')
		// dump(c.facts.solver)
		for fqi in top_level_ordered {
			eprintln('> * ${fqi}')
		}
	}
	if c.facts.has_main_fn {
		mut delete_indicies := []int{cap: code_ast.body.len}
		mut new_top_level := []ast.Stmt{cap: code_ast.body.len}
		mut main_decl_stmt := ast.Stmt(ast.ErrorStmt{
			value: w.WError{
				area: .cat
				text: '(${@FILE_LINE}) no main'
			}
		})
		for i, fqi in top_level_ordered {
			fqi_scope_key := ScopeKey.from_id(fqi)
			module_id := fqi_scope_key.module_id()
			mut type := fqi.all_before_last('.').all_after_last('.')
			if !type.is_title() {
				type = ''
			}
			ident := fqi.all_after_last('.')
			// eprintln('cur i: ${i} fqi: ${fqi}')
			// tl_stmt := code_ast.tl_remove(fqi) or { panic(err) }
			for j, tl_stmt in code_ast.body {
				// dump(tl_stmt)
				if tl_stmt is ast.DeclStmt {
					if tl_stmt.scope_id == module_id && tl_stmt.ident == ident {
						if ident == w.c_main_fn_ident {
							code_ast.body.delete(j)
							delete_indicies << i
							main_decl_stmt = ast.Stmt(tl_stmt)
							break
						}
						value := tl_stmt.value
						if value is ast.FnExpr {
							fn_expr := value
							if fn_expr.is_method {
								st_ident := (fn_expr.params[0].type as types.Struct).ident
								if st_ident == type {
									// dump('found FQI (method) ${fqi}')
								}
							} else {
								if type == '' {
									// dump('found FQI (fn) ${fqi}')
								} else {
									// TODO: fix this in when calling facts.solver.add_once ... somewhere
									// dump('found FQI (field?) ${fqi}')
									continue
								}
							}
						} else if value is ast.IdentExpr {
							// dump('found FQI (ident) ${fqi}')
						} else if value.is_literal() {
							// dump('found FQI (literal) ${fqi}')
						}
						code_ast.body.delete(j)
						delete_indicies << i
						new_top_level << tl_stmt
						break
					}
				} else if tl_stmt is ast.StructDeclStmt {
					if tl_stmt.scope_id == module_id && tl_stmt.ident == ident {
						// dump('found FQI (struct) ${fqi}')
						code_ast.body.delete(j)
						delete_indicies << i
						new_top_level << tl_stmt
						break
					}
				}
			}
		}

		// for i, fqi in top_level_ordered {
		// 	if i !in delete_indicies {
		// 		dump('Ordering did not handle: ${fqi}')
		// 	}
		// }

		new_top_level << code_ast.body
		if code_ast.type == .program {
			new_top_level << main_decl_stmt
		}
		code_ast.body = new_top_level
		// dump(top_level_ordered)
		// dump(code_ast)
	}
}

// register_missing_types walks the AST after compile time constructs like `$if`, `$import` and `$load`, to register missing types.
fn (mut c Cat) register_missing_types(body []ast.Stmt) ! {
	for stmt in body {
		match stmt {
			ast.DeclStmt {
				value := stmt.value
				match value {
					ast.CallExpr {
						callee := value.callee
						if callee is ast.IdentExpr {
							c.try_register_call_decl(stmt.scope_id, stmt.ident, callee.value)!
						}
					}
					ast.CompTimeExpr {
						return error('(${@FILE_LINE}) error call CompTimeExpr should be resolved by now')
					}
					ast.FnExpr {
						block := value.body as ast.BlockStmt
						c.register_missing_types(block.body)!
					}
					else {}
				}
			}
			ast.CompTimeStmt {
				return error('(${@FILE_LINE}) error call CompTimeStmt should be resolved by now')
			}
			else {}
		}
	}
}

fn (mut c Cat) try_register_call_decl(scope_id string, var_ident string, callee_ident string) ! {
	mut scope := c.facts.scopes[scope_id] or { return }
	if scope.find(var_ident) != none {
		return
	}
	sk := ScopeKey.from_id(scope_id)
	type_opt, _ := c.facts.find_type(callee_ident, sk, var_refs: false)
	if type_type := type_opt {
		match type_type {
			types.FnType {
				if fn_rt := type_type.return_type {
					scope.insert(var_ident, types.Var{
						ident: var_ident
						type:  fn_rt
					}) or {
						return error('(${@FILE_LINE}) error inserting "${var_ident}" to scope "${scope.name}": ${err.msg()}')
					}
				}
			}
			else {}
		}
	}
}

pub fn (mut c Cat) post_comptime(mut code_ast ast.AST, config FinalizeConfig) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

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
					// dump(callee)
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
		} else if mut node is ast.MemberExpr {
			// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
			// dump(node)
			callee := node
			key := ScopeKey.from_id(node.scope_id)
			if callee.left is ast.IdentExpr {
				ident_left := (callee.left as ast.IdentExpr).value

				if module_ := facts.modules[ident_left] {
					module_id := module_.scope_id
					module_scope_key := ScopeKey.from_id(module_id)
					type_opt, _ := facts.find_type(callee.ident, module_scope_key)
					if type_opt != none {
						assert type_opt is types.FnType
						ident_scope_id := '${module_id}.${callee.ident}'
						facts.update_usage(node.scope_id, ident_scope_id,
							references: 1
						)
					}
				} else {
					var_opt, _ := facts.find_var(ident_left, key)
					// dump(var_opt)
					if var_opt != none {
						type := var_opt.type
						if type is types.Struct {
							type_opt, type_scope := facts.find_type(type.ident, key)
							if type_opt != none {
								sident_scope_id := '${type_scope.name}.${type.ident}.${callee.ident}'
								facts.update_usage(node.scope_id, sident_scope_id,
									references: 1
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

// rewrite rewrites the program AST in various ways that makes the program more reliable.
pub fn (mut c Cat) rewrite(mut code_ast ast.AST, config FinalizeConfig) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	mut facts := c.facts
	mut fn_decls := []DeclStmtSortInfo{}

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

		// if k.count('main.main') > 0 {
		// 	dump(k)
		// }
		// assert k.count('main.main') == 0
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
		} else {
			new_program_body << stmt
		}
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
			eprintln('>  * ${fn_decl.ident} references: ${fn_decl.usage.references} calls: ${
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
